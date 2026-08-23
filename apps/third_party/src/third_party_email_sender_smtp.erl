%%%-------------------------------------------------------------------
%%% @doc Hands a rendered message to the email provider. The adapter production
%%% binds.
%%%
%%% Not yet implemented, and bound anyway -- see
%%% `third_party_oidc_token_verifier_google' for why. Slice 07 fills it in.
%%%
%%% The failure it reports is `permanent'. That is the safe default of the two:
%%% a caller told `transient' would retry a send that can never work, and the
%%% welcome email is not worth an unbounded retry loop against a node that
%%% cannot send mail at all.
%%% @end
%%%-------------------------------------------------------------------
-module(third_party_email_sender_smtp).

-behaviour(third_party_email_sender).

-export([send/1]).

-spec send(third_party_email_sender:message()) ->
    ok | {error, third_party_email_sender:failure()}.
send(_Message) ->
    {error, {permanent, not_implemented}}.
