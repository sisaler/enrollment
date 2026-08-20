%%%-------------------------------------------------------------------
%%% @doc Root supervisor for notification_service.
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
-module(notification_service_sup).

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
    %% one_for_one with a deliberately generous budget. Email providers fail
    %% transiently and that is normal traffic, not an incident -- so this tree
    %% tolerates far more restarts than the money path does. It can afford to:
    %% nothing downstream of a Player Status change depends on the mail, which
    %% is exactly why it is its own application.
    SupFlags = #{
        strategy => one_for_one,
        intensity => 10,
        period => 60
    },
    {ok, {SupFlags, []}}.
