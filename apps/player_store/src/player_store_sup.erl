%%%-------------------------------------------------------------------
%%% @doc Root supervisor for player_store.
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
-module(player_store_sup).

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
    %% rest_for_one, not one_for_one, and the ordering of children is the point.
    %% The database connection pool starts first and the outbox relay starts
    %% after it. If the pool dies, every connection reference the relay is
    %% holding is stale, so the relay must be restarted too -- rest_for_one
    %% restarts exactly the children started *after* the one that died.
    %%
    %% 3 in 10 seconds: a database that is down does not come back inside a
    %% restart loop, and hammering it makes the outage worse.
    SupFlags = #{
        strategy => rest_for_one,
        intensity => 3,
        period => 10
    },
    {ok, {SupFlags, []}}.
