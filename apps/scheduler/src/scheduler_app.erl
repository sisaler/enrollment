%%%-------------------------------------------------------------------
%%% @doc Arms and fires the Background Check timeout
%%%
%%% On entering KYC_PENDING a timer is armed for the country-configured duration.
%%% A Check Result arriving first cancels it; on expiry the provider is re-polled,
%%% and continued silence moves the Player to Manual Review. The duration is
%%% ordinary configuration, which is why tests can set it to milliseconds and
%%% exercise the real timeout path rather than a faked clock.
%%%
%%% This module implements the OTP `application' behaviour. In plain language:
%%% an application is a startable, stoppable unit that the runtime knows how to
%%% boot in dependency order. When the node starts `scheduler', the runtime calls
%%% `start/2' here exactly once, and expects back the pid of the root process
%%% of this application's supervision tree. Everything this application ever
%%% runs hangs beneath that pid, which is how the runtime can later stop the
%%% whole thing by stopping one process.
%%% @end
%%%-------------------------------------------------------------------
-module(scheduler_app).

-behaviour(application).

-export([start/2, stop/1]).

%% Called by the runtime when this application is started. The return value is
%% the root supervisor's pid; returning anything else aborts the boot loudly,
%% which is what we want -- a half-started application is worse than none.
-spec start(application:start_type(), term()) -> {ok, pid()} | {error, term()}.
start(_StartType, _StartArgs) ->
    scheduler_sup:start_link().

%% Called after the supervision tree has already been shut down. There is no
%% state of our own to release: nothing durable lives in a process (see the
%% Definition of Done -- process state is only ever a cache of the event log).
-spec stop(term()) -> ok.
stop(_State) ->
    ok.
