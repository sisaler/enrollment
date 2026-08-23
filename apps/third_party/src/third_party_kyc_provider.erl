%%%-------------------------------------------------------------------
%%% @doc The contract for the third party that runs a Background Check.
%%%
%%% This module declares an OTP `behaviour': the functions an implementation
%%% must export, checked by the compiler, with no code of its own.
%%%
%%% Three callbacks, because the provider is reached in three unrelated ways: we
%%% start a check, we ask again later when it has gone quiet, and we are called
%%% back. The third is a translation rather than a call -- it turns whatever the
%%% provider posted at our webhook into a Check Result this system recognises --
%%% and it lives here because the shape of that payload is the provider's, and
%%% everything provider-shaped belongs behind the seam.
%%% @end
%%%-------------------------------------------------------------------
-module(third_party_kyc_provider).

%% The provider's identifier for a check, which is ours to store and theirs to
%% mint. Opaque on purpose: nothing in this system may parse it.
-type check_id() :: binary().

%% The provider's verdict. Exactly three, and an unrecognised value is not a
%% fourth -- an adapter translates it to `pending_review' rather than guessing,
%% so an unknown verdict reaches a human instead of a branch.
-type check_result() :: approved | rejected | pending_review.

%% What a callback carries once it is ours rather than theirs. `event_id' is the
%% natural key webhook replay protection is enforced on.
-type callback_event() :: #{
    check_id := check_id(),
    result := check_result(),
    event_id := binary()
}.

-export_type([check_id/0, check_result/0, callback_event/0]).

%% Starts a Background Check for a Player. `Subject' carries whatever the
%% provider needs to identify the person; its shape is the adapter's business.
-callback start_check(PlayerId :: binary(), Subject :: map()) ->
    {ok, check_id()} | {error, term()}.

%% Asks for a check's result. `no_result' means the provider has not decided
%% yet, which is different from failing to ask -- the timeout path in slice 13
%% branches on exactly that distinction.
-callback poll_check(check_id()) -> {ok, check_result()} | no_result | {error, term()}.

%% Translates a raw callback payload into a Check Result. Returns an error for
%% anything that is not recognisably this provider speaking, including a payload
%% whose signature did not verify.
-callback translate_callback(Payload :: map()) -> {ok, callback_event()} | {error, term()}.
