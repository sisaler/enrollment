%%%-------------------------------------------------------------------
%%% @doc Proves the test harness: a real Postgres, migrated, written to and read
%%% back, and taken away again afterwards.
%%%
%%% Real Postgres in a container rather than an in-memory substitute, because
%%% the guarantees this system exists to provide are enforced by the database --
%%% a unique constraint is the actual protection against double-granting the
%%% €20, and a fake store would let a test pass while that constraint was
%%% missing. See ADR-0007.
%%%
%%% The assertions here are deliberately about plumbing rather than about
%%% Enrollment. Slice 03 is the first slice with a Player to store; this one
%%% exists so that 03 inherits a working database instead of building one.
%%% @end
%%%-------------------------------------------------------------------
-module(player_store_SUITE).

-include_lib("stdlib/include/assert.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([a_row_written_to_postgres_is_read_back/1]).
-export([every_migration_is_recorded_as_applied/1]).
-export([migrations_are_safe_to_run_twice/1]).
-export([one_google_subject_cannot_map_to_two_players/1]).
-export([the_event_log_is_append_only/1]).

all() ->
    [
        a_row_written_to_postgres_is_read_back,
        every_migration_is_recorded_as_applied,
        migrations_are_safe_to_run_twice,
        one_google_subject_cannot_map_to_two_players,
        the_event_log_is_append_only
    ].

init_per_suite(Config) ->
    %% The container is started here rather than per case: starting Postgres
    %% costs seconds and the cases below do not interfere with each other.
    {ok, Postgres} = postgres_container:start(),
    %% Configured the way a deployed node is configured -- through the
    %% application environment -- so that this suite exercises the same lookup
    %% production uses rather than a path only tests take.
    ok = application:set_env(player_store, database, Postgres),
    {ok, Started} = application:ensure_all_started(player_store),

    %% Migrated once, on a connection that exists only for this. The schema
    %% survives; the connection does not have to.
    {ok, Connection} = player_store_db:connect(),
    ok = player_store_migrations:run(Connection),
    ok = player_store_db:close(Connection),

    [{postgres, Postgres}, {started_apps, Started} | Config].

%% Runs even when a case has failed, which is what "tears down cleanly,
%% including after a failing test" means in Common Test. A suite that crashes
%% before this is covered by `postgres_container:start/0', which removes any
%% container a previous run left behind.
end_per_suite(Config) ->
    lists:foreach(
        fun(App) -> ok = application:stop(App) end,
        lists:reverse(proplists:get_value(started_apps, Config, []))
    ),
    ok = postgres_container:stop(proplists:get_value(postgres, Config)),
    ok.

%% A connection per case, and the reason is not tidiness. `epgsql:connect/1'
%% links the connection process to whoever opened it, and Common Test runs every
%% configuration function and every case in a process of its own -- so a
%% connection opened in `init_per_suite' is already dead by the first case, with
%% `noproc' as the only clue.
init_per_testcase(_Case, Config) ->
    {ok, Connection} = player_store_db:connect(),
    [{connection, Connection} | Config].

end_per_testcase(_Case, Config) ->
    ok = player_store_db:close(proplists:get_value(connection, Config)),
    ok.

%% ------------------------------------------------------------------
%% Cases
%% ------------------------------------------------------------------

a_row_written_to_postgres_is_read_back(Config) ->
    Connection = connection(Config),
    Subject = subject(<<"read-back">>),

    {ok, PlayerId} = insert_player(Connection, Subject),

    ?assertEqual(
        {ok, [{PlayerId, Subject}]},
        select_player(Connection, Subject)
    ).

every_migration_is_recorded_as_applied(Config) ->
    Connection = connection(Config),

    {ok, _Columns, Recorded} = epgsql:squery(
        Connection, "SELECT filename FROM schema_migrations ORDER BY filename"
    ),

    %% The record has to match what is on disk, not merely be non-empty: a
    %% migration that ran without being recorded would run again on the next
    %% boot, and one recorded without running is a schema that does not exist.
    ?assertEqual(
        [list_to_binary(File) || File <- player_store_migrations:files()],
        [Filename || {Filename} <- Recorded]
    ),
    ?assertNotEqual([], Recorded).

%% Migrations run at every boot, so running them against a database that already
%% has them is the normal case rather than an edge one.
migrations_are_safe_to_run_twice(Config) ->
    Connection = connection(Config),
    Before = applied_migrations(Connection),

    ok = player_store_migrations:run(Connection),

    ?assertEqual(Before, applied_migrations(Connection)).

%% The constraint, not an application check performed first. Slice 03 relies on
%% this being enforced by the database: a read-then-write check loses the race
%% between two concurrent sign-ins, and the second insert has to fail on its own.
one_google_subject_cannot_map_to_two_players(Config) ->
    Connection = connection(Config),
    Subject = subject(<<"one-player-only">>),

    {ok, _PlayerId} = insert_player(Connection, Subject),

    Rejected = insert_player(Connection, Subject),
    ?assert(is_unique_violation(Rejected), {expected_unique_violation, Rejected}).

%% Status is a fold over an append-only log (ADR-0002). "Append-only" is a
%% property of the schema here, not a convention the application is trusted to
%% observe -- there is no status column to update, and the log itself refuses.
the_event_log_is_append_only(Config) ->
    Connection = connection(Config),
    Subject = subject(<<"append-only">>),
    {ok, PlayerId} = insert_player(Connection, Subject),

    {ok, 1} = epgsql:equery(
        Connection,
        "INSERT INTO player_status_events (player_id, sequence, status) VALUES ($1, 1, $2)",
        [PlayerId, <<"IDENTITY_OK">>]
    ),

    %% The same sequence twice is the shape a replayed or duplicated write
    %% takes, and it is refused.
    Replayed = epgsql:equery(
        Connection,
        "INSERT INTO player_status_events (player_id, sequence, status) VALUES ($1, 1, $2)",
        [PlayerId, <<"REJECTED">>]
    ),
    ?assert(is_unique_violation(Replayed), {expected_unique_violation, Replayed}),

    %% And nothing can rewrite what was recorded -- not even the superuser this
    %% suite connects as, which is why the schema enforces it with a trigger
    %% rather than by revoking a privilege a superuser ignores.
    ?assertMatch(
        {error, {error, error, <<"P0001">>, raise_exception, _Message, _Extra}},
        epgsql:squery(Connection, "UPDATE player_status_events SET status = 'REJECTED'")
    ).

%% ------------------------------------------------------------------
%% Helpers
%% ------------------------------------------------------------------

connection(Config) ->
    proplists:get_value(connection, Config).

%% Unique per case, so the cases share one container without sharing rows.
subject(Name) ->
    <<"google-subject-", Name/binary>>.

insert_player(Connection, Subject) ->
    case
        epgsql:equery(
            Connection,
            "INSERT INTO players (google_subject) VALUES ($1) RETURNING id",
            [Subject]
        )
    of
        {ok, 1, _Columns, [{PlayerId}]} -> {ok, PlayerId};
        {error, Reason} -> {error, Reason}
    end.

select_player(Connection, Subject) ->
    case
        epgsql:equery(
            Connection,
            "SELECT id, google_subject FROM players WHERE google_subject = $1",
            [Subject]
        )
    of
        {ok, _Columns, Rows} -> {ok, Rows};
        {error, Reason} -> {error, Reason}
    end.

%% Postgres reports a violated unique constraint as SQLSTATE 23505. Matched here
%% rather than at each call site so that the two cases below assert on the same
%% thing by name instead of by copying a six-element tuple.
is_unique_violation({error, {error, error, <<"23505">>, unique_violation, _Message, _Extra}}) ->
    true;
is_unique_violation(_Other) ->
    false.

applied_migrations(Connection) ->
    {ok, _Columns, Rows} = epgsql:squery(
        Connection, "SELECT filename FROM schema_migrations ORDER BY filename"
    ),
    Rows.
