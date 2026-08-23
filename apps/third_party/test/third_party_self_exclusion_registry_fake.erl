%%%-------------------------------------------------------------------
%%% @doc The Self-Exclusion Registry the test profile binds.
%%%
%%% One line of its own; the scripting is `third_party_fake'. The registry to
%%% consult stays an argument here exactly as it is in production, so a test
%%% that scripts GAMSTOP and a test that scripts OASIS use the same fake.
%%% @end
%%%-------------------------------------------------------------------
-module(third_party_self_exclusion_registry_fake).

-behaviour(third_party_self_exclusion_registry).

-export([check/2]).

-spec check(third_party_self_exclusion_registry:registry(), map()) ->
    {ok, third_party_self_exclusion_registry:standing()} | {error, term()}.
check(Registry, Subject) ->
    third_party_fake:answer(self_exclusion_registry, check, [Registry, Subject]).
