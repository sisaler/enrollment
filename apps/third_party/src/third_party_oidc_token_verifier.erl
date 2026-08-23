%%%-------------------------------------------------------------------
%%% @doc The contract for verifying an OIDC id_token.
%%%
%%% This module declares an OTP `behaviour': a list of functions an
%%% implementation must export. It contains no code of its own. The compiler
%%% checks that a module declaring `-behaviour(third_party_oidc_token_verifier)'
%%% exports every callback below, so a partially-implemented adapter fails the
%%% build rather than a request.
%%%
%%% Verification is the whole contract. A caller receives a Google Subject only
%%% if the token's signature, audience, issuer and expiry have all been checked,
%%% which is why there is no separate `decode' callback for a caller to reach
%%% for by mistake: an unverified token has no representation in this system.
%%% @end
%%%-------------------------------------------------------------------
-module(third_party_oidc_token_verifier).

%% The stable identifier the issuer gives a person. Maps to at most one Player,
%% ever -- see CONTEXT.md.
-type subject() :: binary().

%% Why a token was not trusted. The named reasons are the four checks; anything
%% else is the transport failing rather than the token being wrong, and callers
%% distinguish the two because only the second is worth retrying.
-type reason() ::
    malformed
    | bad_signature
    | expired
    | wrong_audience
    | wrong_issuer
    | {unavailable, term()}.

-export_type([subject/0, reason/0]).

%% Verifies an id_token and returns the subject it belongs to.
-callback verify(IdToken :: binary()) -> {ok, subject()} | {error, reason()}.
