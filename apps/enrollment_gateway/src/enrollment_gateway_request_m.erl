%%%-------------------------------------------------------------------
%%% @doc Establishes the correlation identity of an inbound request, before any
%%% other code sees it.
%%%
%%% This is a `cowboy_middleware'. In plain language: cowboy handles a request
%%% by running a short chain of modules and then the handler, and a middleware
%%% is one link in that chain. This one runs after routing (so the path is
%%% known) and before the handler (so everything the handler does inherits what
%%% we set up here).
%%%
%%% What it sets up is the correlation id: the value that ties every log line,
%%% every span and every downstream call belonging to one request together. The
%%% Definition of Done requires it on every line, and the only way to get that
%%% without threading an argument through every function in the codebase is
%%% logger *process* metadata -- a per-process store that logger reads on every
%%% call. cowboy runs each request in its own freshly spawned process, so there
%%% is no previous request's identity to leak from and nothing to clean up.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_gateway_request_m).

-behaviour(cowboy_middleware).

-include_lib("kernel/include/logger.hrl").
-include_lib("opentelemetry_api/include/opentelemetry.hrl").

-export([execute/2]).

-define(HEADER, <<"x-correlation-id">>).
%% The name this application's spans are attributed to in a tracing backend.
-define(TRACER, enrollment_gateway).

%% Long enough for a UUID or a trace id, short enough that a header cannot be
%% used to push megabytes into every log line for the life of a request.
-define(MAX_LENGTH, 128).

-spec execute(cowboy_req:req(), cowboy_middleware:env()) ->
    {ok, cowboy_req:req(), cowboy_middleware:env()}.
execute(Req0, Env) ->
    CorrelationId = correlation_id(Req0),

    %% Continue the caller's trace rather than beginning a new one. The caller
    %% sends a `traceparent' header (the W3C Trace Context standard), and
    %% extracting it makes this request a child of theirs. Skipping this step
    %% would not lose the span -- it would do something worse, and silently:
    %% produce a second, unconnected trace, so that the sign-in a Player started
    %% and the Background Check that answered it look like unrelated events.
    _ = otel_propagator_text_map:extract(maps:to_list(cowboy_req:headers(Req0))),
    SpanCtx = start_span(Req0),
    TraceMetadata = trace_metadata(SpanCtx),

    %% From here to the end of this process, every log call picks these up
    %% automatically, including calls made by domain code that knows nothing
    %% about HTTP. The trace ids join the two halves of an investigation: a
    %% trace shows which request was slow, the logs show what it was doing, and
    %% without a shared id there is no way to line them up.
    ok = logger:update_process_metadata(TraceMetadata#{correlation_id => CorrelationId}),

    %% Echoed so a caller reporting a problem can quote the id, and so a client
    %% that generated its own can confirm we honoured it.
    Req = cowboy_req:set_resp_header(?HEADER, CorrelationId, Req0),

    %% The line logged after the response, and the end of the span, both happen
    %% in the connection process rather than this one -- only there is the
    %% response status known. Process metadata does not cross a process
    %% boundary, so everything that side needs is handed over explicitly. A span
    %% context is a plain value and is safe to send. `cowboy_req:cast/2' is
    %% asynchronous, so it does not make the request wait; it still arrives
    %% first, because messages between one pair of processes keep their order.
    UserData = TraceMetadata#{correlation_id => CorrelationId, span_ctx => SpanCtx},
    ok = cowboy_req:cast({set_options, #{metrics_user_data => UserData}}, Req),

    %% Debug rather than info: one line per request at info level would drown
    %% out everything an on-call engineer is actually looking for. It exists so
    %% that turning the gateway to debug during an incident shows a request
    %% arriving even if it never produces a response.
    ?LOG_DEBUG(#{
        event => http_request_received,
        method => cowboy_req:method(Req),
        path => cowboy_req:path(Req)
    }),
    {ok, Req, Env}.

%%% ------------------------------------------------------------------
%%% Internal
%%% ------------------------------------------------------------------

%% Named for the route rather than the exact path, on purpose: `GET /health' is
%% one thing to look at in a tracing backend, while a name carrying a Player
%% identifier would produce one unique span name per Player and be useless for
%% comparison. Attribute names follow the OpenTelemetry HTTP semantic
%% conventions so that off-the-shelf dashboards understand them.
start_span(Req) ->
    Method = cowboy_req:method(Req),
    Path = cowboy_req:path(Req),
    otel_tracer:start_span(
        opentelemetry:get_application_tracer(?MODULE),
        <<Method/binary, " ", Path/binary>>,
        #{
            kind => ?SPAN_KIND_SERVER,
            attributes => #{
                'http.request.method' => Method,
                'url.path' => Path,
                'url.scheme' => cowboy_req:scheme(Req),
                'network.protocol.version' => protocol_version(Req)
            }
        }
    ).

%% Absent when no tracing SDK is bound -- the applications depend only on the
%% OpenTelemetry API, and with nothing behind it `start_span' returns a context
%% that records nothing. Logging fields that would say `undefined' is worse than
%% omitting them: it looks like a trace that was lost rather than one that was
%% never asked for.
trace_metadata(SpanCtx) when is_record(SpanCtx, span_ctx) ->
    #{
        trace_id => otel_span:hex_trace_id(SpanCtx),
        span_id => otel_span:hex_span_id(SpanCtx)
    };
trace_metadata(_SpanCtx) ->
    #{}.

%% No catch-all clause. cowboy speaks exactly these three versions, so a fourth
%% would mean cowboy changed underneath us -- and crashing on that is the
%% behaviour the Definition of Done asks for. A catch-all would turn an upgrade
%% we need to notice into an attribute quietly reading something unexpected.
protocol_version(Req) ->
    case cowboy_req:version(Req) of
        'HTTP/1.1' -> <<"1.1">>;
        'HTTP/1.0' -> <<"1.0">>;
        'HTTP/2' -> <<"2">>
    end.

%% A correlation id supplied by a caller is external input, and the Definition
%% of Done requires external input to be validated at the boundary before
%% anything downstream may assume it is well formed. Two things depend on that
%% here: the value is written into a response header, where an embedded newline
%% would let a caller inject headers of their own choosing, and it is written
%% into every log line, where an attacker-chosen value could forge log entries.
%% Anything failing validation is replaced rather than rejected -- the caller's
%% request is still valid, they simply do not get to choose the id.
correlation_id(Req) ->
    case cowboy_req:header(?HEADER, Req) of
        undefined ->
            generate();
        Supplied ->
            case is_acceptable(Supplied) of
                true ->
                    Supplied;
                false ->
                    Generated = generate(),
                    ?LOG_WARNING(#{
                        event => correlation_id_rejected,
                        reason => malformed,
                        correlation_id => Generated
                    }),
                    Generated
            end
    end.

is_acceptable(Value) ->
    byte_size(Value) > 0 andalso byte_size(Value) =< ?MAX_LENGTH andalso
        binary:match(Value, [<<"\r">>, <<"\n">>]) =:= nomatch andalso
        is_printable_ascii(Value).

is_printable_ascii(<<>>) ->
    true;
is_printable_ascii(<<Char, Rest/binary>>) when Char >= 16#20, Char =< 16#7E ->
    is_printable_ascii(Rest);
is_printable_ascii(_) ->
    false.

%% 128 random bits, hex encoded. Deliberately the same shape and size as a
%% W3C trace id, so that a correlation id and a trace id look alike in a log
%% search and neither is mistaken for something guessable.
generate() ->
    binary:encode_hex(crypto:strong_rand_bytes(16), lowercase).
