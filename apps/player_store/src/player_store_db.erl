%%%-------------------------------------------------------------------
%%% @doc Opens a connection to the Player event log.
%%%
%%% Deliberately thin, and deliberately not a pool. Slice 02 needs one
%%% connection so that migrations can run and a suite can write a row; the slice
%%% that first has concurrent readers is the slice that should choose how they
%%% share connections, with a workload to choose against.
%%%
%%% Where the database is comes from the application environment and nowhere
%%% else. Credentials therefore arrive the way every other secret does -- from
%%% the environment at boot, never from a committed file -- and a test points
%%% this at a container by setting the same key a deployment sets.
%%%
%%% This is a plain module, not an OTP behaviour: the connection it returns is
%%% owned by whichever process asked for it.
%%% @end
%%%-------------------------------------------------------------------
-module(player_store_db).

-export([connect/0, connect/1, close/1]).

%% Everything needed to reach the database. The same shape a deployment puts in
%% `player_store.database' and a test suite gets back from its container.
-type configuration() :: #{
    host := string(),
    port := inet:port_number(),
    database := string(),
    username := string(),
    password := string(),
    _ => _
}.

-export_type([configuration/0]).

%% Connects using the configuration in the application environment.
%%
%% Crashes rather than returning an error when nothing is configured: a node
%% with no database is a node that was deployed wrong, and every caller carrying
%% a branch for it would be a branch nobody can test.
-spec connect() -> {ok, epgsql:connection()} | {error, epgsql:connect_error()}.
connect() ->
    case application:get_env(player_store, database) of
        {ok, Configuration} -> connect(Configuration);
        undefined -> erlang:error({no_database_configured, player_store})
    end.

-spec connect(configuration()) -> {ok, epgsql:connection()} | {error, epgsql:connect_error()}.
connect(#{host := Host, port := Port, database := Database} = Configuration) ->
    epgsql:connect(#{
        host => Host,
        port => Port,
        database => Database,
        username => maps:get(username, Configuration),
        password => maps:get(password, Configuration),
        %% Bounded, per the Definition of Done. A connect that hangs forever
        %% during boot is a node that never reports unhealthy and never starts.
        timeout => 5_000
    }).

-spec close(epgsql:connection()) -> ok.
close(Connection) ->
    epgsql:close(Connection).
