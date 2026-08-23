%%%-------------------------------------------------------------------
%%% @doc Speaks the Background Check provider's HTTP API. The adapter production
%%% binds.
%%%
%%% Not yet implemented, and bound anyway -- see
%%% `third_party_oidc_token_verifier_google' for why. Slices 04, 05 and 13 fill
%%% these three callbacks in.
%%% @end
%%%-------------------------------------------------------------------
-module(third_party_kyc_provider_http).

-behaviour(third_party_kyc_provider).

-export([start_check/2, poll_check/1, translate_callback/1]).

-spec start_check(binary(), map()) ->
    {ok, third_party_kyc_provider:check_id()} | {error, term()}.
start_check(_PlayerId, _Subject) ->
    {error, not_implemented}.

-spec poll_check(third_party_kyc_provider:check_id()) ->
    {ok, third_party_kyc_provider:check_result()} | no_result | {error, term()}.
poll_check(_CheckId) ->
    {error, not_implemented}.

-spec translate_callback(map()) ->
    {ok, third_party_kyc_provider:callback_event()} | {error, term()}.
translate_callback(_Payload) ->
    {error, not_implemented}.
