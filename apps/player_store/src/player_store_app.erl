%%%-------------------------------------------------------------------
%%% @doc The event log that is the source of truth for Player Status
%%%
%%% Player Status is an append-only event log keyed by Player and ordered by a
%%% monotonic sequence; current Status is a fold over that log. This application
%%% owns that log, the Grant table whose unique constraint is the real
%%% exactly-once guarantee, and the transactional outbox.
%%%
%%% This module implements the OTP `application' behaviour. In plain language:
%%% an application is a startable, stoppable unit that the runtime knows how to
%%% boot in dependency order. When the node starts `player_store', the runtime calls
%%% `start/2' here exactly once, and expects back the pid of the root process
%%% of this application's supervision tree. Everything this application ever
%%% runs hangs beneath that pid, which is how the runtime can later stop the
%%% whole thing by stopping one process.
%%% @end
%%%-------------------------------------------------------------------
-module(player_store_app).

-behaviour(application).

-export([start/2, stop/1]).

%% Called by the runtime when this application is started. The return value is
%% the root supervisor's pid; returning anything else aborts the boot loudly,
%% which is what we want -- a half-started application is worse than none.
-spec start(application:start_type(), term()) -> {ok, pid()} | {error, term()}.
start(_StartType, _StartArgs) ->
    player_store_sup:start_link().

%% Called after the supervision tree has already been shut down. There is no
%% state of our own to release: nothing durable lives in a process (see the
%% Definition of Done -- process state is only ever a cache of the event log).
-spec stop(term()) -> ok.
stop(_State) ->
    ok.
