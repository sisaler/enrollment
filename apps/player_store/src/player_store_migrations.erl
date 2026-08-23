%%%-------------------------------------------------------------------
%%% @doc Applies the schema, in order, exactly once each.
%%%
%%% Migrations are plain `.sql' files in `priv/migrations', applied in filename
%%% order and recorded in a table as they go. Files rather than Erlang, because
%%% the schema is the thing an auditor and a DBA read, and it should be readable
%%% without an Erlang runtime.
%%%
%%% ### The two rules
%%%
%%% Each file runs inside one transaction together with the row that records it.
%%% If the file fails, nothing it did survives *and* it is not marked applied --
%%% the alternative leaves a database half-migrated and a record claiming
%%% otherwise, which is the state nobody can recover from without guessing.
%%%
%%% A file that has already been applied is never applied again, and is never
%%% checked for having changed. Editing an applied migration is therefore
%%% silently ineffective, which is the standard bargain: migrations are
%%% append-only, and a mistake is corrected by a new file.
%%%
%%% This is a plain module: it runs on whichever connection it is handed.
%%% @end
%%%-------------------------------------------------------------------
-module(player_store_migrations).

-export([run/1, files/0]).

%% Records what has been applied. Created by this module rather than by a
%% migration, because it is the thing that decides whether migrations run.
-define(SCHEMA_MIGRATIONS,
    "\n"
    "    CREATE TABLE IF NOT EXISTS schema_migrations (\n"
    "        filename    text        PRIMARY KEY,\n"
    "        applied_at  timestamptz NOT NULL DEFAULT now()\n"
    "    )\n"
).

%% Applies every migration not yet applied.
%%
%% Safe to run at every boot, and expected to be: that is what makes a fresh
%% database and an existing one the same code path.
-spec run(epgsql:connection()) -> ok.
run(Connection) ->
    {ok, [], []} = epgsql:squery(Connection, ?SCHEMA_MIGRATIONS),
    Applied = applied(Connection),
    lists:foreach(
        fun(File) ->
            case lists:member(list_to_binary(File), Applied) of
                true -> ok;
                false -> apply_migration(Connection, File)
            end
        end,
        files()
    ).

%% Every migration on disk, in the order they must be applied.
%%
%% Exported so a test can assert that what was recorded matches what exists --
%% a migration that ran without being recorded runs again next boot, and one
%% recorded without running is a schema that is not there.
-spec files() -> [file:name()].
files() ->
    lists:sort(filelib:wildcard("*.sql", directory())).

%% ------------------------------------------------------------------
%% Internal
%% ------------------------------------------------------------------

directory() ->
    filename:join(code:priv_dir(player_store), "migrations").

applied(Connection) ->
    {ok, _Columns, Rows} = epgsql:squery(Connection, "SELECT filename FROM schema_migrations"),
    [Filename || {Filename} <- Rows].

%% The file and the record of it, in one transaction. Both or neither.
apply_migration(Connection, File) ->
    {ok, Sql} = file:read_file(filename:join(directory(), File)),
    Result = epgsql:with_transaction(Connection, fun(Transaction) ->
        %% `squery' rather than `equery', because a migration is a script and
        %% may contain several statements. It takes no parameters by design:
        %% a migration with a parameter is a data change wearing a schema
        %% change's clothes.
        ok = expect_success(epgsql:squery(Transaction, binary_to_list(Sql))),
        {ok, 1} = epgsql:equery(
            Transaction, "INSERT INTO schema_migrations (filename) VALUES ($1)", [File]
        ),
        ok
    end),
    case Result of
        ok -> ok;
        Other -> erlang:error({migration_failed, File, Other})
    end.

%% `squery' returns one result per statement in the script, so a multi-statement
%% migration returns a list and any error in it has to be found rather than
%% matched on the first element.
expect_success(Results) when is_list(Results) ->
    lists:foreach(fun(Result) -> ok = expect_success(Result) end, Results);
expect_success({error, Reason}) ->
    erlang:error({statement_failed, Reason});
expect_success(_Ok) ->
    ok.
