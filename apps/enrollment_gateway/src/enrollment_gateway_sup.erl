%%%-------------------------------------------------------------------
%%% @doc Root supervisor for the HTTP edge.
%%%
%%% This module implements the OTP `supervisor' behaviour: a process whose only
%%% job is to start other processes, watch them, and decide what happens when
%%% one dies. It runs no application logic itself, which is precisely why it can
%%% be trusted to be the thing still standing after a crash.
%%%
%%% The one child is the HTTP listener. It is started here, under our own tree,
%%% rather than by calling `cowboy:start_clear/3' -- which would attach it to
%%% cowboy's supervision tree instead of ours. The Definition of Done requires
%%% that no process runs unsupervised, and "supervised by a library, somewhere
%%% else" makes the shutdown order during a rolling deploy someone else's
%%% decision.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_gateway_sup).

-behaviour(supervisor).

-export([start_link/0]).
-export([init/1]).

-define(LISTENER, enrollment_gateway_http).

-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, []).

-spec init([]) -> {ok, {supervisor:sup_flags(), [supervisor:child_spec()]}}.
init([]) ->
    %% one_for_one: restart only the child that died. With a single child today
    %% the strategy is indistinguishable from the others, so it is chosen for
    %% what the tree becomes -- future gateway children (rate limiting, webhook
    %% signature key refresh) fail for reasons entirely unrelated to the
    %% listener, and must not take the listener down with them.
    %%
    %% 3 restarts in 10 seconds, deliberately mean. The realistic reason the
    %% listener fails to start is that the port is already taken, and no number
    %% of retries fixes that. Giving up quickly turns it into a loud, visible
    %% boot failure instead of a process quietly respawning forever behind a
    %% health check that never comes up.
    SupFlags = #{
        strategy => one_for_one,
        intensity => 3,
        period => 10
    },
    {ok, {SupFlags, [listener_child_spec()]}}.

%% ------------------------------------------------------------------
%% Internal
%% ------------------------------------------------------------------

listener_child_spec() ->
    Port = application:get_env(enrollment_gateway, http_port, 8080),
    TransportOpts = #{
        socket_opts => [{port, Port}],
        %% Bounded, as the Definition of Done requires: an unbounded accept path
        %% is an outage waiting for traffic. Past this many concurrent
        %% connections ranch stops accepting, so the backlog builds in the
        %% kernel where it is visible and cheap, rather than as BEAM processes.
        max_connections => 1024,
        num_acceptors => 10
    },
    ProtocolOpts = #{
        env => #{dispatch => dispatch()},
        %% The chain every request runs through. Ours sits after the router so
        %% it can log the matched path, and before the handler so everything the
        %% handler does inherits the correlation id it installs.
        middlewares => [cowboy_router, enrollment_gateway_request_m, cowboy_handler],
        %% A stream handler sees the whole life of a request from the connection
        %% process, including requests that crashed or were rejected before any
        %% handler ran. cowboy_metrics_h collects that and hands it to the
        %% callback below; cowboy_stream_h after it is the normal machinery that
        %% actually runs the handler.
        stream_handlers => [cowboy_metrics_h, cowboy_stream_h],
        metrics_callback => fun enrollment_gateway_observability:on_request_complete/1,
        %% Bounded, per the Definition of Done. A client that opens a connection
        %% and never finishes its request would otherwise hold a process
        %% forever, and enough of them are an outage.
        request_timeout => 10_000,
        idle_timeout => 30_000,
        max_keepalive => 100
    },
    ranch:child_spec(?LISTENER, ranch_tcp, TransportOpts, cowboy_clear, ProtocolOpts).

%% The routing table, compiled once at boot rather than per request. '_' matches
%% any host: the gateway sits behind an ingress that has already decided the
%% request belongs to us.
%%
%% `/metrics' is deliberately absent. It is served by
%% `enrollment_cluster_admin', on its own port, on every node -- including the
%% seven that answer no external traffic. Keeping it here as well would mean
%% publishing the one copy of it that sits on a port an ingress can reach.
dispatch() ->
    cowboy_router:compile([
        {'_', [
            {"/health", enrollment_gateway_health_h, []}
        ]}
    ]).
