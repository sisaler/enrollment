%%%-------------------------------------------------------------------
%%% @doc The email sender the test profile binds.
%%%
%%% One line of its own; the scripting is `third_party_fake'. Slice 07 scripts a
%%% transient failure that clears on a later attempt, which is the distinction
%%% the real contract exists to carry.
%%% @end
%%%-------------------------------------------------------------------
-module(third_party_email_sender_fake).

-behaviour(third_party_email_sender).

-export([send/1]).

-spec send(third_party_email_sender:message()) ->
    ok | {error, third_party_email_sender:failure()}.
send(Message) ->
    third_party_fake:answer(email_sender, send, [Message]).
