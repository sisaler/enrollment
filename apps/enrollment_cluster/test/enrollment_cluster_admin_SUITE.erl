%%%-------------------------------------------------------------------
%%% @doc Drives the metrics port over real HTTP, the way a scraper does.
%%%
%%% This is the endpoint Prometheus reads on every node, so the assertions are
%%% the ones a scrape configuration makes: the port answers, it answers in the
%%% format Prometheus parses, and the series it carries are the ones the runtime
%%% dashboard plots.
%%%
%%% It lives here rather than in the gateway's suite because the endpoint lives
%%% here: seven of the eight nodes run no gateway and still have to be scrapable.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_cluster_admin_SUITE).

-include_lib("stdlib/include/assert.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1]).
-export([the_metrics_port_exports_beam_internals/1]).

all() ->
    [the_metrics_port_exports_beam_internals].

init_per_suite(Config) ->
    {ok, _} = application:ensure_all_started(inets),
    %% Port 0 asks the operating system for any free port. Tests must never
    %% depend on a fixed port: two suites on one CI runner would collide.
    ok = application:set_env(enrollment_cluster, admin_port, 0),
    %% No discovery: this suite is about one node's own numbers.
    ok = application:set_env(enrollment_cluster, discovery_host, ""),
    {ok, Started} = application:ensure_all_started(enrollment_cluster),
    Url = "http://127.0.0.1:" ++ integer_to_list(enrollment_cluster_admin:listen_port()),
    [{started_apps, Started}, {base_url, Url} | Config].

end_per_suite(Config) ->
    lists:foreach(
        fun(App) -> ok = application:stop(App) end,
        lists:reverse(proplists:get_value(started_apps, Config, []))
    ),
    ok.

%% Mailbox growth is the leading indicator of overload on the BEAM: a process
%% that cannot keep up accumulates messages long before it runs out of memory or
%% the node dies, so it is the signal that gives an on-call engineer time to act
%% rather than a post-mortem. Run-queue depth and memory are the two that say
%% whether the cause is CPU or allocation.
the_metrics_port_exports_beam_internals(Config) ->
    Url = proplists:get_value(base_url, Config) ++ "/metrics",
    {ok, {{_, Status, _}, Headers, Body}} = httpc:request(get, {Url, []}, [], []),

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
