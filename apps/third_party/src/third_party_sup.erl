%%%-------------------------------------------------------------------
%%% @doc Root supervisor for the single seam.
%%%
%%% This module implements the OTP `supervisor' behaviour: a process whose only
%%% job is to start other processes and decide what happens when one dies.
%%%
%%% It has no children and is expected never to have any. An adapter is a module
%%% whose functions run in the caller's process, so a slow third party blocks
%%% the caller that chose to call it and nothing else -- there is no shared
%%% adapter process to become a queue in front of every outbound call.
%%%
%%% If an adapter ever needs state, it belongs in the application that owns the
%%% call, not here.
%%% @end
%%%-------------------------------------------------------------------
-module(third_party_sup).

-behaviour(supervisor).

-export([start_link/0]).
-export([init/1]).

-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, []).

-spec init([]) -> {ok, {supervisor:sup_flags(), [supervisor:child_spec()]}}.
init([]) ->
    %% one_for_one with a deliberately tiny budget, matching country_rules: this
    %% application is expected to run no processes at all beyond this
    %% supervisor. If something ever does appear here and crashes twice, that is
    %% a bug worth surfacing immediately rather than restarting around.
    SupFlags = #{
        strategy => one_for_one,
        intensity => 1,
        period => 5
    },
    {ok, {SupFlags, []}}.
