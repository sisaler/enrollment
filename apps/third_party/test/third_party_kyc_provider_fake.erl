%%%-------------------------------------------------------------------
%%% @doc The Background Check provider the test profile binds.
%%%
%%% Three lines of its own; the scripting is `third_party_fake'. Slices 04, 05
%%% and 13 script it to deliver the same result twice, to deliver a result for a
%%% check nobody started, and never to deliver at all.
%%% @end
%%%-------------------------------------------------------------------
-module(third_party_kyc_provider_fake).

-behaviour(third_party_kyc_provider).

-export([start_check/2, poll_check/1, translate_callback/1]).

-spec start_check(binary(), map()) ->
    {ok, third_party_kyc_provider:check_id()} | {error, term()}.
start_check(PlayerId, Subject) ->
    third_party_fake:answer(kyc_provider, start_check, [PlayerId, Subject]).

-spec poll_check(third_party_kyc_provider:check_id()) ->
    {ok, third_party_kyc_provider:check_result()} | no_result | {error, term()}.
poll_check(CheckId) ->
    third_party_fake:answer(kyc_provider, poll_check, [CheckId]).

-spec translate_callback(map()) ->
    {ok, third_party_kyc_provider:callback_event()} | {error, term()}.
translate_callback(Payload) ->
    third_party_fake:answer(kyc_provider, translate_callback, [Payload]).
