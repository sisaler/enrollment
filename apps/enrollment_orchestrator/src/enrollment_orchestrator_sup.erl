%%%-------------------------------------------------------------------
%%% @doc Root supervisor for enrollment_orchestrator.
%%%
%%% This module implements the OTP `supervisor' behaviour. In plain language: a
%%% supervisor is a process whose only job is to start other processes, watch
%%% them, and restart them when they die. It never does work itself, so it has
%%% no bugs of its own to crash on -- which is why it is trustworthy enough to
%%% be the thing that decides what happens after a crash.
%%%
%%% Restart strategy and intensity are chosen deliberately below, as the
%%% Definition of Done requires. They are not defaults.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_orchestrator_sup).

-behaviour(supervisor).

-export([start_link/0]).
-export([init/1]).

%% Registering under the module name means any process on this node can reach
%% this supervisor without being handed its pid.
-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, []).

%% Called once by `supervisor:start_link/3' above, in the newly spawned
%% supervisor process, to describe the tree.
-spec init([]) -> {ok, {supervisor:sup_flags(), [supervisor:child_spec()]}}.
init([]) ->
    %% one_for_one: children here are independent. The dynamic supervisor that
    %% will hold one process per enrolling Player (slice 04) must not be torn
    %% down because some sibling died -- that would abort every in-flight
    %% Enrollment on the node at once.
    %%
    %% 5 restarts in 10 seconds: enough to absorb an isolated crash and replay,
    %% but if the tree is failing faster than that the fault is not transient
    %% and escalating to the node is the honest response.
    SupFlags = #{
        strategy => one_for_one,
        intensity => 5,
        period => 10
    },
    {ok, {SupFlags, []}}.
