%%%-------------------------------------------------------------------
%%% @doc Application callback for the single seam.
%%%
%%% This module implements the OTP `application' behaviour: the runtime calls
%%% `start/2' once when the node boots this application, and expects the pid of
%%% the root of its supervision tree back.
%%%
%%% There is nothing to start. The seam is configuration and a set of
%%% behaviours, not a process -- an adapter runs in whichever process called it.
%%% The application exists so that the configuration has an owner and the
%%% behaviours have a home.
%%% @end
%%%-------------------------------------------------------------------
-module(third_party_app).

-behaviour(application).

-export([start/2, stop/1]).

-spec start(application:start_type(), term()) -> {ok, pid()} | {error, term()}.
start(_StartType, _StartArgs) ->
    third_party_sup:start_link().

-spec stop(term()) -> ok.
stop(_State) ->
    ok.
