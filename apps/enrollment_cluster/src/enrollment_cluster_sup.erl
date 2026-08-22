%%%-------------------------------------------------------------------
%%% @doc Root supervisor for cluster membership.
%%%
%%% This module implements the OTP `supervisor' behaviour: a process whose only
%%% job is to start other processes, watch them, and decide what happens when
%%% one dies.
%%%
%%% Two children. The metrics listener is unconditional: every node has one,
%%% because the numbers it reports are properties of a node.
%%%
%%% The discovery poller is started only when discovery is configured. A node
%%% with no discovery host is a single node on purpose -- a test run, a
%%% `rebar3 shell' -- and starting a poller that resolves nothing would turn
%%% that into a stream of resolver failures in the log of every developer who
%%% never asked for a cluster.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_cluster_sup).

-behaviour(supervisor).

-export([start_link/0]).
-export([init/1]).

-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, []).

-spec init([]) -> {ok, {supervisor:sup_flags(), [supervisor:child_spec()]}}.
init([]) ->
    %% one_for_one: the listener and the poller have nothing to do with each
    %% other. A node whose discovery has crashed should still be answering
    %% scrapes -- that is exactly the moment somebody is looking at them.
    %%
    %% 5 restarts in 60 seconds, deliberately generous compared with the
    %% gateway's. The realistic reason discovery dies is that the resolver was
    %% briefly unreachable while the network came up around it, and that is a
    %% condition that does resolve itself. Giving up would strand this node
    %% outside the cluster for as long as it stays alive, which is worse than
    %% restarting into a network that is still settling.
    SupFlags = #{
        strategy => one_for_one,
        intensity => 5,
        period => 60
    },
    {ok, {SupFlags, [enrollment_cluster_admin:child_spec() | discovery_child_specs()]}}.

%% ------------------------------------------------------------------
%% Internal
%% ------------------------------------------------------------------

discovery_child_specs() ->
    case enrollment_cluster_discovery:configuration() of
        disabled ->
            [];
        {ok, Configuration} ->
            [
                #{
                    id => enrollment_cluster_discovery,
                    start => {enrollment_cluster_discovery, start_link, [Configuration]},
                    restart => permanent,
                    %% A poll is a short, interruptible piece of work with
                    %% nothing to flush, so the default five seconds of grace
                    %% would only slow every shutdown down by five seconds.
                    shutdown => 1000,
                    type => worker,
                    modules => [enrollment_cluster_discovery]
                }
            ]
    end.
