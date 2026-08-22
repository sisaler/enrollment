%%%-------------------------------------------------------------------
%%% @doc Exports how long the message queues on this node are.
%%%
%%% This is a `prometheus_collector'. In plain language: rather than a metric
%%% that code increments as things happen, a collector is asked for its numbers
%%% at the moment Prometheus scrapes, and reports whatever is true right then.
%%% That is the right shape here because mailbox lengths are a property of the
%%% VM as it stands, not a count of events that occurred.
%%%
%%% Why this metric matters more than it looks: every Erlang process has a
%%% mailbox, an unbounded queue of messages waiting to be handled. A process
%%% that receives faster than it can process does not slow down or reject work
%%% -- it silently accumulates. Memory climbs, latency climbs, and by the time
%%% the node is in trouble the cause is minutes old. Mailbox length is the
%%% earliest place that shows up, which is why the spec calls it out by name.
%%%
%%% Cardinality is deliberately bounded. Per-process series are exported only
%%% for *registered* processes -- processes with a name, of which a node has a
%%% stable few dozen. Exporting one series per process would mean one series per
%%% enrolling Player at peak, which would cost far more in the metrics system
%%% than the information is worth. The unnamed processes are still covered, by
%%% the node-wide maximum below: the number that actually triggers an alert.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_cluster_mailbox_collector).

-behaviour(prometheus_collector).

-export([deregister_cleanup/1, collect_mf/2]).

-define(PER_PROCESS, erlang_vm_process_message_queue_length).
-define(MAX, erlang_vm_process_message_queue_length_max).
-define(PROCESS_COUNT, erlang_vm_process_count).

%% Called once per scrape. `Callback' is handed one metric family at a time.
-spec collect_mf(prometheus_registry:registry(), prometheus_collector:collect_mf_callback()) -> ok.
collect_mf(_Registry, Callback) ->
    {Named, Max, Count} = scan(),
    Callback(
        prometheus_model_helpers:create_mf(
            ?PER_PROCESS,
            "Length of the message queue of each registered process on this node.",
            gauge,
            [{[{process, Name}], Length} || {Name, Length} <- Named]
        )
    ),
    Callback(
        prometheus_model_helpers:create_mf(
            ?MAX,
            "Length of the longest message queue on this node, over all processes.",
            gauge,
            Max
        )
    ),
    Callback(
        prometheus_model_helpers:create_mf(
            ?PROCESS_COUNT,
            "Number of processes currently alive on this node.",
            gauge,
            Count
        )
    ),
    ok.

%% Required by the behaviour. There is nothing to clean up because this
%% collector owns no state -- it reads the VM at scrape time and keeps nothing.
-spec deregister_cleanup(prometheus_registry:registry()) -> ok.
deregister_cleanup(_Registry) ->
    ok.

%%% ------------------------------------------------------------------
%%% Internal
%%% ------------------------------------------------------------------

%% One pass over every process on the node. This is O(processes) per scrape and
%% that cost is accepted: a scrape happens every fifteen seconds or so, and the
%% alternative -- a process that samples on a timer -- would report numbers from
%% the past and need supervising.
%%
%% A process can exit between being listed and being asked about itself, in
%% which case `process_info/2' returns undefined. That is ordinary, not an
%% error: processes are supposed to come and go.
scan() ->
    lists:foldl(
        fun(Pid, {Named, Max, Count}) ->
            case erlang:process_info(Pid, [message_queue_len, registered_name]) of
                undefined ->
                    {Named, Max, Count};
                [{message_queue_len, Length}, {registered_name, Name}] ->
                    {name_series(Name, Length, Named), erlang:max(Max, Length), Count + 1}
            end
        end,
        {[], 0, 0},
        erlang:processes()
    ).

%% `registered_name' comes back as [] for a process with no name.
name_series([], _Length, Named) -> Named;
name_series(Name, Length, Named) -> [{Name, Length} | Named].
