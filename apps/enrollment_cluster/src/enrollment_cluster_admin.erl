%%%-------------------------------------------------------------------
%%% @doc The listener every node runs, whichever application it is.
%%%
%%% Serves one route, `/metrics', on its own port. Every node in the cluster has
%%% it, including the seven that answer no external traffic at all, because the
%%% numbers worth watching on the BEAM -- mailbox length, run-queue depth,
%%% memory -- are properties of a node rather than of a request. A scrape target
%%% that covered only the node with an HTTP listener would show one eighth of
%%% the system and give no hint that it was doing so.
%%%
%%% It is a separate port from the gateway's, not a route on it. Metrics reveal
%%% traffic shape, error rates and internal process names, so this port is never
%%% published to the host and never routed by an ingress: it is reachable from
%%% inside the cluster network and from nowhere else. The gateway's own port
%%% stays the only thing external traffic touches.
%%%
%%% This is a plain module, not a process: it describes a child for the
%%% supervisor to start, and answers which port that child actually bound.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_cluster_admin).

-export([child_spec/0, listen_port/0]).

%% The name the listener is registered under, and the only way to learn the port
%% when the configured port was 0.
-define(LISTENER, enrollment_cluster_admin_http).

-spec child_spec() -> supervisor:child_spec().
child_spec() ->
    Port = application:get_env(enrollment_cluster, admin_port, 9091),
    TransportOpts = #{
        socket_opts => [{port, Port}],
        %% Far smaller than the gateway's, deliberately. The only client is a
        %% scraper, one connection at a time; a number large enough to matter
        %% here would mean something had gone badly wrong.
        max_connections => 16,
        num_acceptors => 2
    },
    ProtocolOpts = #{
        env => #{dispatch => dispatch()},
        %% No correlation-id middleware and no metrics stream handler. A scrape
        %% is not a request anybody traces, and counting scrapes in the numbers
        %% the scrape returns is a loop nobody wants to read.
        request_timeout => 10_000,
        idle_timeout => 30_000
    },
    ranch:child_spec(?LISTENER, ranch_tcp, TransportOpts, cowboy_clear, ProtocolOpts).

%% The port the listener actually bound, which is not necessarily the configured
%% one: a configured port of 0 means "any free port", and tests use that.
-spec listen_port() -> inet:port_number().
listen_port() ->
    ranch:get_port(?LISTENER).

%% ------------------------------------------------------------------
%% Internal
%% ------------------------------------------------------------------

dispatch() ->
    cowboy_router:compile([
        {'_', [
            {"/metrics", enrollment_cluster_metrics_h, []}
        ]}
    ]).
