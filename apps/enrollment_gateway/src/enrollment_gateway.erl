%%%-------------------------------------------------------------------
%%% @doc Public interface of the gateway application.
%%%
%%% Deliberately tiny: the gateway's real interface is HTTP, and this module
%%% exists only for the few facts about the running edge that other code and
%%% operators legitimately need to ask for -- which port it actually bound, and
%%% which release is answering.
%%%
%%% This is a plain module, not an OTP behaviour: no process of its own, just
%%% functions that run in whichever process calls them.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_gateway).

-export([listen_port/0, release_version/0]).

%% The name the HTTP listener is registered under. Used to look the listener up
%% after it has bound, which is the only way to learn the port when the
%% configured port was 0.
-define(LISTENER, enrollment_gateway_http).

%% The port the listener actually bound, which is not necessarily the configured
%% one: a configured port of 0 means "any free port", and the real number is
%% only known after the socket exists.
-spec listen_port() -> inet:port_number().
listen_port() ->
    ranch:get_port(?LISTENER).

%% The version of the release currently running.
%%
%% Three sources, in falling order of authority. `release_version' in the
%% application environment wins if an operator set it explicitly. Otherwise
%% REL_VSN, which the release start script exports, is the release's own idea of
%% its version and is therefore the true answer in production. Failing both --
%% which is the case under `rebar3 ct', where there is no release at all -- we
%% report this application's version, so the endpoint answers honestly rather
%% than erroring in development.
-spec release_version() -> binary().
release_version() ->
    case application:get_env(enrollment_gateway, release_version) of
        {ok, Configured} ->
            to_binary(Configured);
        undefined ->
            case os:getenv("REL_VSN") of
                false -> application_version();
                Vsn -> to_binary(Vsn)
            end
    end.

%% ------------------------------------------------------------------
%% Internal
%% ------------------------------------------------------------------

application_version() ->
    case application:get_key(enrollment_gateway, vsn) of
        {ok, Vsn} -> to_binary(Vsn);
        %% Reachable only if this application is not loaded, in which case
        %% nothing could have called us. Answering "unknown" beats crashing the
        %% one endpoint an operator reaches for when things are already wrong.
        undefined -> <<"unknown">>
    end.

to_binary(Value) when is_binary(Value) -> Value;
to_binary(Value) when is_list(Value) -> list_to_binary(Value);
to_binary(Value) when is_atom(Value) -> atom_to_binary(Value, utf8).
