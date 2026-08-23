%%%-------------------------------------------------------------------
%%% @doc Starts a throwaway Postgres in a container for a test suite, and takes
%%% it away again.
%%%
%%% This is Testcontainers, in the sense the spec means it: a real database,
%%% started per suite, on a port nobody chose in advance, gone afterwards. It is
%%% written here rather than taken from hex because the Testcontainers package
%%% on hex is an Elixir library, and an Elixir toolchain in the build and in CI
%%% is a heavy price for a hundred lines of `docker' invocations. The same
%%% reasoning as ADR-0012.
%%%
%%% It lives in `test/' so that nothing in `src/' can reach it: the compiler,
%%% not a review, is what keeps a container runtime out of a release.
%%%
%%% ### Cleaning up, including when a suite dies
%%%
%%% Two mechanisms, because one is not enough. `--rm' removes the container when
%%% it stops, and `stop/1' stops it -- which covers a failing test case, because
%%% Common Test runs `end_per_suite' anyway. It does not cover a suite killed
%%% outright, and a container left running is a port left held. So every
%%% container is labelled, and `start/0' removes any container carrying that
%%% label before starting a new one. A run therefore cleans up after the run
%%% before it, whatever happened to that one.
%%% @end
%%%-------------------------------------------------------------------
-module(postgres_container).

-export([start/0, stop/1]).

%% Pinned, and pinned to the same image `deploy/compose/compose.yaml' runs. A
%% test suite proving behaviour against a different major version from the one
%% the stack runs is a suite proving something about a database nobody deploys.
-define(IMAGE, "postgres:17-alpine").

%% Every container this module starts carries it, which is what makes an orphan
%% from a killed run findable and removable.
-define(LABEL, "enrollment-test-postgres").

%% Local development values with no secret in them. The container is unreachable
%% from outside this machine -- see the `-p 127.0.0.1::5432' below -- and lives
%% for the length of one suite.
-define(DATABASE, "enrollment_test").
-define(USERNAME, "enrollment").
-define(PASSWORD, "enrollment").

%% How long to wait for Postgres to start accepting connections. Generous,
%% because the first run on a machine pulls the image; `docker' does that before
%% the container exists, so this budget only covers the database itself.
-define(READY_TIMEOUT_MS, 60_000).
-define(READY_INTERVAL_MS, 200).

%% What a caller needs to connect, in the shape `player_store_db' reads from the
%% application environment. The caller does not learn the container's id,
%% because a caller with the id would be tempted to reach past this module.
-type connection_details() :: #{
    host := string(),
    port := inet:port_number(),
    database := string(),
    username := string(),
    password := string(),
    container := string()
}.

-export_type([connection_details/0]).

-spec start() -> {ok, connection_details()} | {error, term()}.
start() ->
    ok = remove_orphans(),
    Id = run(),
    case await_ready(Id, deadline()) of
        ok ->
            {ok, #{
                host => "127.0.0.1",
                port => mapped_port(Id),
                database => ?DATABASE,
                username => ?USERNAME,
                password => ?PASSWORD,
                container => Id
            }};
        {error, Reason} ->
            %% Never leave a container behind because it failed to become
            %% ready: that is exactly the case that leaves an orphan holding a
            %% port, and the next run would then be debugging this one.
            _ = docker(["rm", "-f", Id]),
            {error, Reason}
    end.

-spec stop(connection_details()) -> ok.
stop(#{container := Id}) ->
    %% `-f', because a database with an open connection does not stop politely
    %% and this container has nothing worth flushing.
    _ = docker(["rm", "-f", Id]),
    ok.

%% ------------------------------------------------------------------
%% Internal
%% ------------------------------------------------------------------

run() ->
    string:trim(
        docker([
            "run",
            "--detach",
            "--rm",
            "--label",
            ?LABEL,
            %% An ephemeral port on the loopback interface only. Ephemeral
            %% because two suites on one CI runner must not collide on a fixed
            %% one; loopback only because a test database should not be
            %% reachable from the network the runner is on.
            "-p",
            "127.0.0.1::5432",
            "-e",
            "POSTGRES_DB=" ?DATABASE,
            "-e",
            "POSTGRES_USER=" ?USERNAME,
            "-e",
            "POSTGRES_PASSWORD=" ?PASSWORD,
            %% Durability bought nothing here and costs every insert an fsync.
            %% The database is deleted in a few seconds either way.
            ?IMAGE,
            "-c",
            "fsync=off",
            "-c",
            "full_page_writes=off"
        ])
    ).

remove_orphans() ->
    case string:trim(docker(["ps", "-aq", "--filter", "label=" ?LABEL])) of
        "" ->
            ok;
        Ids ->
            _ = docker(["rm", "-f" | string:lexemes(Ids, "\n")]),
            ok
    end.

%% The host port Docker chose. Reported as `0.0.0.0:32768' or
%% `127.0.0.1:32768', so the port is what follows the last colon.
mapped_port(Id) ->
    Mapping = string:trim(docker(["port", Id, "5432/tcp"])),
    [FirstLine | _] = string:lexemes(Mapping, "\n"),
    Port = lists:last(string:lexemes(FirstLine, ":")),
    list_to_integer(Port).

%% Polls until the database accepts TCP connections.
%%
%% `-h 127.0.0.1' is the load-bearing flag, and without it this probe lies. The
%% official image starts Postgres once with `listen_addresses' empty, over a
%% unix socket only, to run its initialisation scripts, and then restarts it for
%% real. A `pg_isready' with no host reaches that first server through the
%% socket and reports ready while nothing is listening on TCP at all -- and the
%% suite's first connect then dies with `tcp_closed' halfway through the
%% handshake. Forcing TCP asks the question the suite is actually going to ask.
%%
%% The probe runs inside the container rather than from here because epgsql
%% links its connection process to the caller and exits rather than returning an
%% error when the socket closes mid-handshake, so a failed probe from this side
%% would take the suite down instead of being retried.
await_ready(Id, Deadline) ->
    case
        docker_status([
            "exec", Id, "pg_isready", "-h", "127.0.0.1", "-U", ?USERNAME, "-d", ?DATABASE
        ])
    of
        0 ->
            ok;
        _NotReady ->
            case erlang:monotonic_time(millisecond) < Deadline of
                true ->
                    timer:sleep(?READY_INTERVAL_MS),
                    await_ready(Id, Deadline);
                false ->
                    {error, {postgres_not_ready_within_ms, ?READY_TIMEOUT_MS}}
            end
    end.

deadline() ->
    erlang:monotonic_time(millisecond) + ?READY_TIMEOUT_MS.

%% Runs `docker' and returns its output, raising if it failed.
%%
%% Raising is right for everything except the readiness poll above, which expects
%% failure and therefore uses `docker_status/1'. A `docker' that is not
%% installed, or a daemon that is not running, is not a condition a test suite
%% can do anything sensible about, and the message says which.
docker(Args) ->
    {Status, Output} = docker_run(Args),
    case Status of
        0 -> Output;
        _ -> erlang:error({docker_failed, Args, Status, Output})
    end.

docker_status(Args) ->
    {Status, _Output} = docker_run(Args),
    Status.

docker_run(Args) ->
    Executable =
        case os:find_executable("docker") of
            false -> erlang:error({docker_not_installed, "this suite needs a container runtime"});
            Path -> Path
        end,
    Port = erlang:open_port({spawn_executable, Executable}, [
        {args, Args},
        exit_status,
        stderr_to_stdout,
        binary,
        hide
    ]),
    collect(Port, []).

collect(Port, Acc) ->
    receive
        {Port, {data, Chunk}} ->
            collect(Port, [Chunk | Acc]);
        {Port, {exit_status, Status}} ->
            {Status, binary_to_list(iolist_to_binary(lists:reverse(Acc)))}
    end.
