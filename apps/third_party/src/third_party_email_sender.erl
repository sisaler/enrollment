%%%-------------------------------------------------------------------
%%% @doc The contract for the third party that delivers email.
%%%
%%% This module declares an OTP `behaviour': the functions an implementation
%%% must export, checked by the compiler, with no code of its own.
%%%
%%% The load-bearing part of this contract is that failure has two shapes.
%%% `transient' means asking again may work and the caller should; `permanent'
%%% means it will not and the caller must stop. Collapsing them into one error
%%% produces either a welcome email retried forever against an address that does
%%% not exist, or one abandoned because the provider was briefly busy.
%%% @end
%%%-------------------------------------------------------------------
-module(third_party_email_sender).

%% A message that has already been rendered. Templating and localisation happen
%% before the seam: what crosses it is the text a person will read, so a change
%% of provider cannot change what was said.
-type message() :: #{
    to := binary(),
    subject := binary(),
    body := binary(),
    locale := binary()
}.

%% Retry or do not. Nothing else may be inferred from a failure.
-type failure() :: {transient, term()} | {permanent, term()}.

-export_type([message/0, failure/0]).

-callback send(message()) -> ok | {error, failure()}.
