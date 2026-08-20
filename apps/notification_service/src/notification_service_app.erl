%%%-------------------------------------------------------------------
%%% @doc Sends the welcome email, idempotent on the (Player, template) pair
%%%
%%% Kept a separate application from promo_service on purpose: a failing email
%%% must never block or roll back a granted Promo Credit. The boundary between
%%% them is a supervision tree, not a module boundary (see docs/adr/0001).
%%%
%%% This module implements the OTP `application' behaviour. In plain language:
%%% an application is a startable, stoppable unit that the runtime knows how to
%%% boot in dependency order. When the node starts `notification_service', the runtime calls
%%% `start/2' here exactly once, and expects back the pid of the root process
%%% of this application's supervision tree. Everything this application ever
%%% runs hangs beneath that pid, which is how the runtime can later stop the
%%% whole thing by stopping one process.
%%% @end
%%%-------------------------------------------------------------------
-module(notification_service_app).

-behaviour(application).

-export([start/2, stop/1]).

%% Called by the runtime when this application is started. The return value is
%% the root supervisor's pid; returning anything else aborts the boot loudly,
%% which is what we want -- a half-started application is worse than none.
-spec start(application:start_type(), term()) -> {ok, pid()} | {error, term()}.
start(_StartType, _StartArgs) ->
    notification_service_sup:start_link().

%% Called after the supervision tree has already been shut down. There is no
%% state of our own to release: nothing durable lives in a process (see the
%% Definition of Done -- process state is only ever a cache of the event log).
-spec stop(term()) -> ok.
stop(_State) ->
    ok.
