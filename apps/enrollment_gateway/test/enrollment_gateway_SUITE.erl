%%%-------------------------------------------------------------------
%%% @doc Drives the gateway over real HTTP, the way a real client does.
%%%
%%% This is the only test seam in slice 01. Nothing here reaches inside a
%%% process, asserts that one module called another, or mocks anything we own
%%% (see spec.md, "What makes a good test here"). Every assertion is on
%%% something an outside observer could see: a response, a line in the log
%%% output, a series in the metrics text, or a span handed to an exporter.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_gateway_SUITE).

-include_lib("stdlib/include/assert.hrl").
%% The exporter hands over the SDK's own span record. Including its header is
%% not reaching inside the system under test: an exporter is precisely how spans
%% are observed in production, and this is the shape it is given them in.
-include_lib("opentelemetry/include/otel_span.hrl").

-define(SPAN_COLLECTOR, enrollment_gateway_span_collector).
-define(COMPLETED, <<"http_request_completed">>).

-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([health_reports_200_and_the_running_release_version/1]).
-export([correlation_id_from_the_request_appears_on_every_log_line/1]).
-export([a_request_without_a_correlation_id_is_given_one/1]).
-export([credentials_in_the_query_string_are_never_written_to_the_log/1]).
-export([metrics_endpoint_exports_beam_internals/1]).
-export([one_span_per_request_continues_the_callers_trace/1]).
-export([a_query_key_that_is_not_valid_utf8_does_not_defeat_redaction/1]).

all() ->
    [
        health_reports_200_and_the_running_release_version,
        correlation_id_from_the_request_appears_on_every_log_line,
        a_request_without_a_correlation_id_is_given_one,
        credentials_in_the_query_string_are_never_written_to_the_log,
        metrics_endpoint_exports_beam_internals,
        one_span_per_request_continues_the_callers_trace,
        a_query_key_that_is_not_valid_utf8_does_not_defeat_redaction
    ].

init_per_suite(Config) ->
    {ok, _} = application:ensure_all_started(inets),
    %% The primary level gates every handler, so a handler asking for debug
    %% gets nothing unless the logger as a whole is willing to produce it.
    PrimaryLevel = maps:get(level, logger:get_primary_config()),
    ok = logger:set_primary_config(level, debug),
    %% The tracing SDK is bound here, not by the applications themselves: the
    %% applications depend only on the OpenTelemetry *API*, so that a test, or a
    %% deployment that does not want tracing, decides what -- if anything --
    %% receives the spans. The simple processor exports each span as it ends
    %% rather than in batches, which is what makes the assertions below possible
    %% without waiting on a batch timer.
    Collector = start_span_collector(),
    ok = application:set_env(opentelemetry, processors, [
        {otel_simple_processor, #{exporter => {otel_exporter_pid, Collector}}}
    ]),
    {ok, _} = application:ensure_all_started(opentelemetry),

    %% Port 0 asks the operating system for any free port. Tests must never
    %% depend on a fixed port: two suites on one CI runner would collide.
    ok = application:set_env(enrollment_gateway, http_port, 0),
    %% All eight applications, not just the gateway. Each has its own
    %% supervision tree, and starting them here means a tree that cannot come up
    %% fails every test in this suite rather than being discovered later, in an
    %% environment where it matters.
    Started = lists:flatmap(
        fun(App) ->
            {ok, AppsStarted} = application:ensure_all_started(App),
            AppsStarted
        end,
        [
            country_rules,
            player_store,
            kyc_service,
            promo_service,
            notification_service,
            scheduler,
            enrollment_orchestrator,
            enrollment_gateway
        ]
    ),
    [{started_apps, Started}, {primary_level, PrimaryLevel}, {base_url, base_url()} | Config].

end_per_suite(Config) ->
    stop_span_collector(),
    ok = logger:set_primary_config(level, proplists:get_value(primary_level, Config, notice)),
    lists:foreach(
        fun(App) -> ok = application:stop(App) end,
        lists:reverse(lists:uniq(proplists:get_value(started_apps, Config, [])))
    ),
    ok.

%% Each case gets its own log sink, configured with the same formatter the
%% release configures in config/sys.config. The test is playing the part of a
%% log collector -- an outside observer of what the node emitted -- rather than
%% inspecting anything inside the running system.
init_per_testcase(Case, Config) ->
    LogFile = filename:join(proplists:get_value(priv_dir, Config), atom_to_list(Case) ++ ".jsonl"),
    ok = logger:add_handler(Case, logger_std_h, #{
        level => debug,
        config => #{type => {file, LogFile}},
        formatter => {enrollment_gateway_log_formatter, #{}}
    }),
    %% Each case starts from an empty set of spans, so a case can assert on
    %% exactly the spans its own request produced.
    ?SPAN_COLLECTOR ! reset,
    [{log_file, LogFile}, {log_handler, Case} | Config].

end_per_testcase(Case, _Config) ->
    _ = logger:remove_handler(Case),
    ok.

health_reports_200_and_the_running_release_version(Config) ->
    {ok, {{_Version, Status, _Reason}, Headers, Body}} = get(Config, "/health"),
    ?assertEqual(200, Status),
    ?assertEqual("application/json", proplists:get_value("content-type", Headers)),
    #{<<"status">> := ReportedStatus, <<"version">> := ReportedVersion} = decode(Body),
    ?assertEqual(<<"ok">>, ReportedStatus),
    %% Deliberately a literal, not a value read back from the application at
    %% test time: asserting against the same source the endpoint reads would
    %% pass no matter what the endpoint reported. The release version is a
    %% contract with whoever is paged at 3am, so changing it should break a test.
    ?assertEqual(<<"0.1.0">>, ReportedVersion).

%% A correlation id is how one enrollment is followed across the gateway, the
%% orchestrator and the services that answer later. The property that matters is
%% not that it is recorded somewhere -- it is that *every* line emitted while the
%% request was being handled carries it, because a line without it is a line
%% nobody can tie back to the Player it was about.
correlation_id_from_the_request_appears_on_every_log_line(Config) ->
    CorrelationId = "cid-" ++ integer_to_list(erlang:unique_integer([positive])),
    {ok, {{_, 200, _}, Headers, _Body}} = get(Config, "/health", [
        {"x-correlation-id", CorrelationId}
    ]),
    %% Echoed back so the caller can quote it in a support ticket without
    %% needing access to our logs.
    ?assertEqual(CorrelationId, proplists:get_value("x-correlation-id", Headers)),

    Expected = list_to_binary(CorrelationId),
    Lines = captured_log_lines(Config),

    %% Two lines at minimum, and they come from different processes: the request
    %% process logs the arrival, the connection process logs the completion.
    %% That split is exactly why "every line carries it" is worth asserting
    %% rather than assuming -- process metadata does not cross process
    %% boundaries, so the second line only carries the id because it was handed
    %% over deliberately.
    Tagged = [Line || Line <- Lines, correlation_id(Line) =:= Expected],
    ?assertEqual(
        [<<"http_request_received">>, ?COMPLETED],
        [maps:get(<<"event">>, Line, undefined) || Line <- Tagged]
    ),

    %% The log file is in time order, so everything emitted between the arrival
    %% and the completion of this request was emitted *while handling it*. None
    %% of it is allowed to be untagged: an untagged line in that window is a
    %% line nobody can tie back to the Enrollment it belongs to.
    lists:foreach(
        fun(Line) -> ?assertEqual(Expected, correlation_id(Line)) end,
        request_window(Lines, Expected)
    ).

%% A caller that supplies no correlation id still gets one, because the
%% alternative is a request whose log lines cannot be joined up at all.
a_request_without_a_correlation_id_is_given_one(Config) ->
    {ok, {{_, 200, _}, Headers, _Body}} = get(Config, "/health"),
    Generated = proplists:get_value("x-correlation-id", Headers),
    ?assertNotEqual(undefined, Generated),
    Lines = captured_log_lines(Config),
    Tagged = [Line || Line <- Lines, correlation_id(Line) =:= list_to_binary(Generated)],
    ?assertNotEqual([], Tagged).

%% The OAuth2 callback this gateway will serve arrives as
%% `/auth/callback?code=...&state=...', and that authorization code is a
%% credential: anyone holding it can complete the sign-in. It must therefore not
%% survive into a log file, which is read by more people, kept for longer, and
%% shipped further than anything else the system produces.
%%
%% The property asserted is deliberately absolute -- the secret appears nowhere
%% in the log output, not merely "not in the field we remembered to check".
credentials_in_the_query_string_are_never_written_to_the_log(Config) ->
    Secret = "authorization-code-that-must-not-be-logged",
    {ok, {{_, 200, _}, _Headers, _Body}} = get(
        Config, "/health?code=" ++ Secret ++ "&state=abc123"
    ),

    Lines = captured_log_lines(Config),
    {ok, Raw} = file:read_file(log_file(Config)),
    ?assertEqual(nomatch, binary:match(Raw, list_to_binary(Secret))),

    [Completed] = completed_lines(Lines),
    Query = maps:get(<<"query">>, Completed),
    ?assertEqual(<<"[REDACTED]">>, maps:get(<<"code">>, Query)),
    %% Redaction has to be selective to be useful: a pass that blanked the whole
    %% map would also pass the assertion above while destroying the log's value.
    ?assertEqual(<<"abc123">>, maps:get(<<"state">>, Query)).

%% Mailbox growth is the leading indicator of overload on the BEAM: a process
%% that cannot keep up accumulates messages long before it runs out of memory or
%% the node dies, so it is the signal that gives an on-call engineer time to act
%% rather than a post-mortem. Run-queue depth and memory are the two that say
%% whether the cause is CPU or allocation.
metrics_endpoint_exports_beam_internals(Config) ->
    {ok, {{_, Status, _}, Headers, Body}} = get(Config, "/metrics"),
    ?assertEqual(200, Status),
    ?assertEqual("text/plain; version=0.0.4", proplists:get_value("content-type", Headers)),
    Exported = list_to_binary(Body),
    lists:foreach(
        fun(Metric) ->
            ?assertNotEqual(nomatch, binary:match(Exported, Metric), {missing_metric, Metric})
        end,
        [
            <<"erlang_vm_memory_bytes">>,
            <<"erlang_vm_statistics_run_queues_length">>,
            <<"erlang_vm_process_message_queue_length">>,
            <<"erlang_vm_process_message_queue_length_max">>
        ]
    ).

%% A trace is how one Enrollment is followed across the gateway, the
%% orchestrator and the services that answer later -- including the ones that
%% answer minutes afterwards, on another node. That only works if an inbound
%% request *continues* the caller's trace instead of starting a fresh one:
%% a new trace id here would sever the request from everything upstream of it,
%% which is exactly the join an incident needs.
one_span_per_request_continues_the_callers_trace(Config) ->
    %% The example traceparent from the W3C Trace Context specification. A known
    %% literal from an independent source, rather than a value this code
    %% generated and then checked against itself.
    TraceId = "4bf92f3577b34da6a3ce929d0e0e4736",
    CallerSpanId = "00f067aa0ba902b7",
    Traceparent = "00-" ++ TraceId ++ "-" ++ CallerSpanId ++ "-01",

    {ok, {{_, 200, _}, _Headers, _Body}} = get(Config, "/health", [{"traceparent", Traceparent}]),

    [Span] = collected_spans(1),
    ?assertEqual(list_to_integer(TraceId, 16), Span#span.trace_id),
    ?assertEqual(list_to_integer(CallerSpanId, 16), Span#span.parent_span_id),
    ?assertEqual(<<"GET /health">>, Span#span.name),
    %% `server' is what marks this span as the receiving end of a call. It is
    %% how a tracing backend can separate the time the caller spent waiting from
    %% the time we spent working.
    ?assertEqual(server, Span#span.kind),
    %% Ended, not merely started: a span that is never ended is never exported,
    %% and the request would silently disappear from the trace.
    ?assertNotEqual(undefined, Span#span.end_time),

    %% The same trace id on the log lines. Without it, a trace tells you which
    %% request was slow and the logs tell you what happened, with no way to join
    %% the two.
    ExpectedTraceId = list_to_binary(TraceId),
    Lines = [
        Line
     || Line <- captured_log_lines(Config), maps:is_key(<<"event">>, Line)
    ],
    ?assertNotEqual([], Lines),
    lists:foreach(
        fun(Line) -> ?assertEqual(ExpectedTraceId, maps:get(<<"trace_id">>, Line, undefined)) end,
        Lines
    ).

%% Redaction must survive a caller who is actively trying to break it. Query
%% keys are percent-decoded into raw bytes, so `%FF' is a field name that is not
%% valid UTF-8 -- and anything in the formatter that assumed text would crash on
%% it. A crashing formatter is worse than a wrong line: logger falls back to
%% printing the entire raw event, redaction included, so one malformed parameter
%% would publish the authorization code sitting next to it.
a_query_key_that_is_not_valid_utf8_does_not_defeat_redaction(Config) ->
    Secret = "authorization-code-that-must-not-be-logged",
    Path = "/health?%FF=x&code=" ++ Secret,
    {ok, {{_, 200, _}, _Headers, _Body}} = get(Config, Path),

    Lines = captured_log_lines(Config),
    {ok, Raw} = file:read_file(log_file(Config)),
    ?assertEqual(nomatch, binary:match(Raw, list_to_binary(Secret))),
    %% Still one JSON object per line: the fallback path emits plain text, so
    %% parsing every line proves the fallback was never reached.
    ?assertNotEqual([], completed_lines(Lines)).

%%% ------------------------------------------------------------------
%%% Helpers
%%% ------------------------------------------------------------------

get(Config, Path) ->
    get(Config, Path, []).

get(Config, Path, Headers) ->
    Url = proplists:get_value(base_url, Config) ++ Path,
    httpc:request(get, {Url, Headers}, [], []).

%% Every line the node emitted during this test case, parsed. Anything that is
%% not valid JSON fails the decode here, which is the point: the standard is
%% structured logs, and a stray unstructured line is a defect.
%% A process that outlives the individual test cases and keeps whatever the span
%% exporter sends it. It has to be a separate process because `init_per_suite'
%% and each test case run in different processes, and the exporter is told one
%% pid at configuration time.
%% The collector times itself out, so by teardown it may already be gone.
%% `exit(undefined, kill)' raises badarg, which would fail end_per_suite and
%% bury whatever actually went wrong in the run.
stop_span_collector() ->
    case whereis(?SPAN_COLLECTOR) of
        undefined -> ok;
        Pid -> exit(Pid, kill)
    end.

start_span_collector() ->
    Pid = spawn(fun() -> collect_spans([]) end),
    %% Registered rather than passed around, because the process that configures
    %% the exporter is not the process that later reads what it collected.
    true = register(?SPAN_COLLECTOR, Pid),
    Pid.

collect_spans(Spans) ->
    receive
        {span, Span} ->
            collect_spans([Span | Spans]);
        reset ->
            collect_spans([]);
        {collected, From} ->
            From ! {spans, lists:reverse(Spans)},
            collect_spans(Spans)
    after 300_000 ->
        %% Idle for far longer than any run of this suite. A collector left
        %% behind by a crashed suite should not outlive it and hold the
        %% registered name against the next run.
        ok
    end.

%% Waits for the expected number of spans. Ending a span and exporting it happen
%% after the response has been written, so the response arriving is not proof
%% the span has been exported yet -- polling here, rather than a fixed sleep,
%% keeps the test both fast and free of a race.
collected_spans(Expected) ->
    collected_spans(Expected, 50).

collected_spans(Expected, 0) ->
    error({timeout_waiting_for_spans, Expected, spans()});
collected_spans(Expected, Attempts) ->
    case spans() of
        Spans when length(Spans) >= Expected -> Spans;
        _ ->
            timer:sleep(100),
            collected_spans(Expected, Attempts - 1)
    end.

spans() ->
    Collector = whereis(?SPAN_COLLECTOR),
    ?assertNotEqual(undefined, Collector, span_collector_exited),
    Collector ! {collected, self()},
    receive
        {spans, Spans} -> Spans
    after 5000 -> error(span_collector_unresponsive)
    end.

%% Flushed first: logger writes asynchronously, so an unsynced file is a race,
%% not a small one.
log_file(Config) ->
    ok = logger_std_h:filesync(proplists:get_value(log_handler, Config)),
    proplists:get_value(log_file, Config).

correlation_id(Line) ->
    maps:get(<<"correlation_id">>, Line, undefined).

%% The lines from the first to the last mention of this correlation id,
%% inclusive -- everything the node emitted while this request was in flight.
request_window(Lines, CorrelationId) ->
    Indexed = lists:enumerate(Lines),
    Positions = [I || {I, Line} <- Indexed, correlation_id(Line) =:= CorrelationId],
    First = hd(Positions),
    Last = lists:last(Positions),
    [Line || {I, Line} <- Indexed, I >= First, I =< Last].

%% The completion line is written by the connection process *after* the response
%% has gone back to the client, so a client that has its response has no
%% guarantee the line exists yet. Polling for it, rather than sleeping, keeps
%% the suite honest about what it is waiting for.
captured_log_lines(Config) ->
    captured_log_lines(Config, 100).

captured_log_lines(Config, 0) ->
    error({timeout_waiting_for_completion_line, read_log_lines(Config)});
captured_log_lines(Config, Attempts) ->
    Lines = read_log_lines(Config),
    case completed_lines(Lines) of
        [] ->
            timer:sleep(50),
            captured_log_lines(Config, Attempts - 1);
        _ ->
            Lines
    end.

completed_lines(Lines) ->
    [Line || Line <- Lines, maps:get(<<"event">>, Line, undefined) =:= ?COMPLETED].

read_log_lines(Config) ->
    {ok, Contents} = file:read_file(log_file(Config)),
    [json:decode(Line) || Line <- binary:split(Contents, <<"\n">>, [global, trim_all])].

decode(Body) ->
    json:decode(iolist_to_binary(Body)).

%% The gateway is asked where it actually bound rather than being told: the
%% configured port is 0, so the real number only exists after the socket does.
base_url() ->
    "http://127.0.0.1:" ++ integer_to_list(enrollment_gateway:listen_port()).
