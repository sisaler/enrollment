%%%-------------------------------------------------------------------
%%% @doc Consults a jurisdiction's Self-Exclusion Registry over HTTP. The
%%% adapter production binds.
%%%
%%% Not yet implemented, and bound anyway -- see
%%% `third_party_oidc_token_verifier_google' for why. Slices 10, 11 and 12 bring
%%% GAMSTOP, OASIS and the DGOJ check.
%%%
%%% One module for every register, because which register applies is Country
%%% Rule Set data rather than a choice of adapter.
%%% @end
%%%-------------------------------------------------------------------
-module(third_party_self_exclusion_registry_http).

-behaviour(third_party_self_exclusion_registry).

-export([check/2]).

-spec check(third_party_self_exclusion_registry:registry(), map()) ->
    {ok, third_party_self_exclusion_registry:standing()} | {error, term()}.
check(_Registry, _Subject) ->
    {error, not_implemented}.
