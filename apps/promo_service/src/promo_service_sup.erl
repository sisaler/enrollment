%%%-------------------------------------------------------------------
%%% @doc Root supervisor for promo_service.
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
-module(promo_service_sup).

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
    %% one_for_one with a deliberately low budget on a deliberately wide window.
    %% This is the money path: a child that keeps dying while attempting Grants
    %% must escalate and page someone, not retry quietly. Three failures in a
    %% minute is already abnormal here, and the unique constraint -- not this
    %% supervisor -- is what keeps a retry from paying twice.
    SupFlags = #{
        strategy => one_for_one,
        intensity => 3,
        period => 60
    },
    {ok, {SupFlags, []}}.
