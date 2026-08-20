%%%-------------------------------------------------------------------
%%% @doc What the gateway records once a request is finished.
%%%
%%% cowboy calls `on_request_complete/1' after every request, from the process
%%% that owns the connection rather than the one that handled the request. That
%%% is why this is a separate module from `enrollment_gateway_request_m': the
%%% two run in different processes, and everything they share has to be handed
%%% across explicitly. It is also why cowboy is asked to report this rather than
%%% the handler logging its own completion -- cowboy reports a request that
%%% crashed, timed out, or was rejected before reaching a handler, and those are
%%% precisely the requests worth knowing about.
%%%
%%% This module is a plain module, not a process: it runs inside cowboy's
%%% connection process, so it must be cheap and must not block.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_gateway_observability).

-include_lib("kernel/include/logger.hrl").

-export([on_request_complete/1]).

-spec on_request_complete(map()) -> ok.
on_request_complete(
    #{
        req := Req,
        resp_status := Status,
        req_start := Start,
        req_end := End
    } = Metrics
) ->
    ?LOG_INFO(
        #{
            event => http_request_completed,
            method => maps:get(method, Req, undefined),
            path => maps:get(path, Req, undefined),
            %% Parsed into a map rather than logged as a raw string, so that the
            %% redaction pass can act on individual parameters. The OAuth2
            %% callback arrives as a query string carrying an authorization
            %% code, and that code is a credential.
            query => query_params(Req),
            status => Status,
            duration_us => erlang:convert_time_unit(End - Start, native, microsecond)
        },
        correlation_metadata(Metrics)
    ),
    end_span(Metrics, Status);
on_request_complete(#{early_error_time := _} = Metrics) ->
    _ = end_span(Metrics, maps:get(resp_status, Metrics, undefined)),
    %% A request cowboy rejected before it could be routed -- a malformed
    %% request line, oversized headers. There is no handler and no correlation
    %% id, but it must still be visible: a burst of these is a scanner, or a
    %% client we broke.
    ?LOG_WARNING(#{
        event => http_request_rejected,
        reason => maps:get(reason, Metrics, undefined),
        status => maps:get(resp_status, Metrics, undefined)
    });
on_request_complete(_Metrics) ->
    ok.

%%% ------------------------------------------------------------------
%%% Internal
%%% ------------------------------------------------------------------

%% Put here by the middleware over in the request process. Absent only if the
%% request never reached the middleware, in which case there is genuinely no id
%% to report and inventing one would tie this line to nothing.
correlation_metadata(Metrics) ->
    UserData = maps:get(user_data, Metrics, #{}),
    maps:with([correlation_id, trace_id, span_id], UserData).

%% Ending the span here rather than in the request process is what lets the
%% status be recorded on it: the request process has already finished by the
%% time cowboy knows what was actually sent.
%%
%% `set_status' is separate from the status code attribute and means something
%% different: the attribute records what happened, the status records whether
%% we consider it a failure. 5xx is ours, 4xx is the caller's, and marking a
%% Player's malformed request as a service error would make every error-rate
%% dashboard lie.
end_span(Metrics, Status) ->
    case maps:get(user_data, Metrics, #{}) of
        #{span_ctx := SpanCtx} ->
            _ = otel_span:set_attributes(SpanCtx, #{'http.response.status_code' => Status}),
            _ = set_span_status(SpanCtx, Status),
            _ = otel_span:end_span(SpanCtx),
            ok;
        _ ->
            %% No span: the request was rejected before the middleware ran.
            ok
    end.

set_span_status(SpanCtx, Status) when is_integer(Status), Status >= 500 ->
    otel_span:set_status(SpanCtx, opentelemetry:status(error, <<"server error">>));
set_span_status(_SpanCtx, _Status) ->
    ok.

query_params(Req) ->
    try
        maps:from_list(cowboy_req:parse_qs(Req))
    catch
        %% A query string that does not parse is a client error, not a reason to
        %% lose the access log line for the request.
        _Class:_Reason -> #{}
    end.
