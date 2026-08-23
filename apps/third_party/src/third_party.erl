%%%-------------------------------------------------------------------
%%% @doc Resolves which module implements a third party, right now, on this
%%% node.
%%%
%%% Every outbound call to a party we do not own starts here:
%%%
%%%     Verifier = third_party:adapter(oidc_token_verifier),
%%%     Verifier:verify(Token)
%%%
%%% Resolved per call rather than cached, because the answer is configuration
%%% and configuration can change while a node is running -- a test binds a fake
%%% between cases, and an operator can swap a misbehaving adapter without a
%%% restart. The cost is one `application:get_env' and one `maps:find', which is
%%% nothing next to the network call it precedes.
%%%
%%% This is a plain module, not an OTP behaviour: no process of its own.
%%%
%%% ### Why this is the only seam
%%%
%%% Tests bind fakes here, drive the system with real HTTP, and assert on real
%%% Postgres rows and real Kafka messages. Nothing we own is ever mocked, and
%%% there is no second mechanism for replacing a module -- see ADR-0007 and
%%% ADR-0013. A test that needs to replace something we own has found a design
%%% problem, not a missing mocking library.
%%% @end
%%%-------------------------------------------------------------------
-module(third_party).

-export([adapter/1, adapters/0]).

%% The parties we call. Extending this union is how a party joins the seam --
%% ADR-0009 adds `document_store' in slice 20 -- and Dialyzer then rejects a
%% call naming a party nothing implements.
-type party() ::
    kyc_provider
    | self_exclusion_registry
    | email_sender
    | oidc_token_verifier.

-export_type([party/0]).

%% The module implementing `Party' on this node.
%%
%% Raises rather than returning an error, deliberately. An unbound party is a
%% deployment that was configured wrong, not a runtime condition any caller
%% could sensibly handle: the alternative to crashing here is every call site
%% carrying a branch for a case that means the node should never have booted.
-spec adapter(party()) -> module().
adapter(Party) ->
    case maps:find(Party, adapters()) of
        {ok, Module} ->
            Module;
        error ->
            erlang:error({no_adapter_bound, Party}, [Party])
    end.

%% Every party and the module bound to it.
%%
%% Exported so that a test can assert on the seam as a whole: that the set bound
%% in this environment is the set expected, and in particular that a test run
%% has no production adapter left in it.
-spec adapters() -> #{party() => module()}.
adapters() ->
    application:get_env(third_party, adapters, #{}).
