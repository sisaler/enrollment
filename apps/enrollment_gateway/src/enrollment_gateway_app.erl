%%%-------------------------------------------------------------------
%%% @doc Application callback for the HTTP edge.
%%%
%%% This module implements the OTP `application' behaviour: the runtime calls
%%% `start/2' once when the node boots this application, and expects the pid of
%%% the root of its supervision tree back. Everything the gateway runs -- the
%%% listener, and every process handling a request -- lives beneath that pid.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_gateway_app).

-behaviour(application).

-export([start/2, stop/1]).

-spec start(application:start_type(), term()) -> {ok, pid()} | {error, term()}.
start(_StartType, _StartArgs) ->
    %% Registered before the tree comes up so that the very first scrape after
    %% boot already reports mailbox lengths. Registration is idempotent, which
    %% matters because an application can be stopped and started again within
    %% one running node.
    ok = prometheus_registry:register_collector(enrollment_gateway_mailbox_collector),
    enrollment_gateway_sup:start_link().

-spec stop(term()) -> ok.
stop(_State) ->
    ok.
