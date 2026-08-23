%%%-------------------------------------------------------------------
%%% @doc The OIDC token verifier the test profile binds.
%%%
%%% One line of its own. Everything that makes it useful -- the queue of
%%% answers, the record of what it was asked -- is `third_party_fake', shared
%%% with the other three, which is what keeps a fifth party a file rather than a
%%% rework.
%%%
%%% Slice 03 scripts malformed, expired and wrongly-audienced tokens through it.
%%% @end
%%%-------------------------------------------------------------------
-module(third_party_oidc_token_verifier_fake).

-behaviour(third_party_oidc_token_verifier).

-export([verify/1]).

-spec verify(binary()) ->
    {ok, third_party_oidc_token_verifier:subject()}
    | {error, third_party_oidc_token_verifier:reason()}.
verify(IdToken) ->
    third_party_fake:answer(oidc_token_verifier, verify, [IdToken]).
