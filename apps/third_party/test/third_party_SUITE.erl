%%%-------------------------------------------------------------------
%%% @doc Proves the seam resolves, and that a test run cannot accidentally be
%%% talking to a real third party.
%%%
%%% The second half is the point. Every other suite in this repository binds
%%% fakes by inheriting `config/test.sys.config'; if a production adapter were
%%% ever left bound there, those suites would go on passing while quietly
%%% reaching for the network. This is the suite that would fail instead.
%%% @end
%%%-------------------------------------------------------------------
-module(third_party_SUITE).

-include_lib("stdlib/include/assert.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([every_party_resolves_to_the_fake_bound_by_the_test_profile/1]).
-export([a_party_nothing_is_bound_for_fails_loudly/1]).
-export([a_fake_answers_a_scripted_answer_once_each/1]).
-export([a_fake_that_runs_off_the_end_of_its_script_says_so/1]).
-export([a_fake_records_what_the_third_party_was_asked/1]).

%% Every party the seam carries today. Written out rather than read from the
%% configuration under test, so that a party silently disappearing from the
%% configuration fails here instead of passing against a shorter list.
-define(PARTIES, [
    kyc_provider,
    self_exclusion_registry,
    email_sender,
    oidc_token_verifier
]).

all() ->
    [
        every_party_resolves_to_the_fake_bound_by_the_test_profile,
        a_party_nothing_is_bound_for_fails_loudly,
        a_fake_answers_a_scripted_answer_once_each,
        a_fake_that_runs_off_the_end_of_its_script_says_so,
        a_fake_records_what_the_third_party_was_asked
    ].

init_per_suite(Config) ->
    {ok, Started} = application:ensure_all_started(third_party),
    ok = third_party_fake:start(),
    [{started_apps, Started} | Config].

end_per_suite(Config) ->
    ok = third_party_fake:stop(),
    lists:foreach(
        fun(App) -> ok = application:stop(App) end,
        lists:reverse(proplists:get_value(started_apps, Config, []))
    ),
    ok.

init_per_testcase(_Case, Config) ->
    ok = third_party_fake:reset(),
    Config.

end_per_testcase(_Case, _Config) ->
    ok.

%% ------------------------------------------------------------------
%% The seam
%% ------------------------------------------------------------------

every_party_resolves_to_the_fake_bound_by_the_test_profile(_Config) ->
    lists:foreach(
        fun(Party) ->
            Module = third_party:adapter(Party),
            %% Named `_fake', which is a convention rather than a mechanism --
            %% so the assertion that matters is the next one.
            ?assertEqual(
                {module, Module},
                code:ensure_loaded(Module),
                {adapter_does_not_exist, Party, Module}
            ),
            %% A fake lives in `test/', a production adapter in `src/'. That is
            %% not a naming convention, it is where the compiler put the file,
            %% and it is what makes this check worth making.
            ?assert(
                lists:suffix("/test/" ++ atom_to_list(Module) ++ ".beam", beam_path(Module)),
                {production_adapter_bound_in_a_test_run, Party, Module}
            )
        end,
        ?PARTIES
    ),
    %% And nothing beyond the four: a party bound but not listed above is a
    %% party nobody has reviewed.
    ?assertEqual(lists:sort(?PARTIES), lists:sort(maps:keys(third_party:adapters()))).

a_party_nothing_is_bound_for_fails_loudly(_Config) ->
    %% Raising beats returning an error here: an unbound party means the node
    %% was configured wrong, and the alternative is every call site carrying a
    %% branch for a case that should have prevented the boot.
    ?assertError(
        {no_adapter_bound, document_store},
        third_party:adapter(document_store)
    ).

%% ------------------------------------------------------------------
%% The fakes
%% ------------------------------------------------------------------

%% One answer per call, in order. This is what lets a test say "the provider
%% returns pending the first time and approved the second" -- which is the
%% behaviour worth testing, and is not expressible with a stub.
a_fake_answers_a_scripted_answer_once_each(_Config) ->
    ok = third_party_fake:script(oidc_token_verifier, verify, [
        {ok, <<"google-subject-1">>},
        {error, expired}
    ]),
    Verifier = third_party:adapter(oidc_token_verifier),

    ?assertEqual({ok, <<"google-subject-1">>}, Verifier:verify(<<"first">>)),
    ?assertEqual({error, expired}, Verifier:verify(<<"second">>)).

a_fake_that_runs_off_the_end_of_its_script_says_so(_Config) ->
    ok = third_party_fake:script(email_sender, send, [ok]),
    Sender = third_party:adapter(email_sender),
    Message = #{
        to => <<"player@example.com">>,
        subject => <<"Welcome">>,
        body => <<"Hello">>,
        locale => <<"en-GB">>
    },

    ?assertEqual(ok, Sender:send(Message)),
    %% A system that called a third party more often than the test described has
    %% done something the test did not ask for, so the fake names that rather
    %% than inventing a plausible answer and hiding it.
    ?assertEqual(
        {error, {fake_script_exhausted, email_sender, send}},
        Sender:send(Message)
    ).

%% What we asked a third party is an outside observation, like a row in Postgres
%% -- not a claim about which of our modules called which.
a_fake_records_what_the_third_party_was_asked(_Config) ->
    ok = third_party_fake:script(self_exclusion_registry, check, [
        {ok, not_excluded},
        {ok, excluded}
    ]),
    Registry = third_party:adapter(self_exclusion_registry),

    _ = Registry:check(gamstop, #{subject => <<"a">>}),
    _ = Registry:check(oasis, #{subject => <<"b">>}),

    ?assertEqual(
        [
            [gamstop, #{subject => <<"a">>}],
            [oasis, #{subject => <<"b">>}]
        ],
        third_party_fake:calls(self_exclusion_registry, check)
    ),
    %% A party nobody called has no calls, rather than an error.
    ?assertEqual([], third_party_fake:calls(kyc_provider, start_check)).

%% ------------------------------------------------------------------
%% Helpers
%% ------------------------------------------------------------------

beam_path(Module) ->
    {Module, _Binary, Path} = code:get_object_code(Module),
    Path.
