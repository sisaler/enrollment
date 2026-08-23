%%%-------------------------------------------------------------------
%%% @doc Verifies a Google id_token. The adapter production binds.
%%%
%%% Not yet implemented, and bound anyway. Slice 02 builds the seam; slice 03
%%% builds this. Binding the module now means the wiring is provable now -- a
%%% test asserts that production resolves to this module, and slice 03 fills in
%%% a body without touching any configuration.
%%%
%%% It answers `{error, {unavailable, not_implemented}}' rather than raising,
%%% because a caller's response to a verifier that cannot answer is the same
%%% either way: tell the person the sign-in failed. A crash here would reach
%%% them as a blank page instead, which is precisely what slice 03 forbids.
%%% @end
%%%-------------------------------------------------------------------
-module(third_party_oidc_token_verifier_google).

-behaviour(third_party_oidc_token_verifier).

-export([verify/1]).

-spec verify(binary()) ->
    {ok, third_party_oidc_token_verifier:subject()}
    | {error, third_party_oidc_token_verifier:reason()}.
verify(_IdToken) ->
    {error, {unavailable, not_implemented}}.
