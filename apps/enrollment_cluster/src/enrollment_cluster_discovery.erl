%%%-------------------------------------------------------------------
%%% @doc Finds the other nodes of this cluster and connects to them.
%%%
%%% This module implements the OTP `gen_server' behaviour: a process that owns
%%% some state and handles one message at a time. Here the state is small and
%%% the only message that matters is the timer telling it to look again.
%%%
%%% The loop is three steps. Ask the resolver which addresses answer to a
%%% configured name; turn each address into the node name a node booted at that
%%% address would have; connect to the ones this node is not already talking to.
%%% Erlang distribution is transitive, so connecting to one member of a formed
%%% cluster joins the whole of it -- there is no leader to find and no order to
%%% start nodes in.
%%%
%%% It is a poll rather than a subscription because a DNS resolver has nothing
%%% to subscribe to, and because re-running it is also what repairs a connection
%%% that dropped. That makes the frequency the only tuning knob, and the cost of
%%% a poll one resolver query.
%%%
%%% ### Why not libcluster
%%%
%%% spec.md names `libcluster', which is an Elixir library. Consuming it from a
%%% pure Erlang umbrella means an Elixir toolchain in the build image and in CI,
%%% which is a real cost paid to obtain a strategy that is the fifty lines
%%% below. The strategy implemented here is libcluster's DNS strategy: one name,
%%% resolving to the address of every member, polled. See docs/adr/0012.
%%%
%%% The name is a shared network alias under compose and a headless service in
%%% Kubernetes. Both answer with one address record per member, which is why the
%%% same strategy covers the daily loop and the deployment 26 has to prove.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_cluster_discovery).

-behaviour(gen_server).

-export([start_link/1, configuration/0, peer_nodes/3]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2]).

-include_lib("kernel/include/logger.hrl").

%% What discovery needs to know. Passed in rather than read from the
%% application environment inside the process, so that a test can run the real
%% loop against a name of its own choosing.
-type configuration() :: #{
    host := string(),
    basename := string(),
    interval_ms := pos_integer()
}.

%% `last_error' exists so that an unreachable resolver is reported once rather
%% than on every poll. A cluster that cannot form is worth a log line; the same
%% line twelve times a minute is worth nothing and buries everything else.
-type state() :: #{
    host := string(),
    basename := string(),
    interval_ms := pos_integer(),
    last_error := term()
}.

-export_type([configuration/0]).

-spec start_link(configuration()) -> {ok, pid()} | {error, term()}.
start_link(Configuration) ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, Configuration, []).

%% Reads the application environment and decides whether this node is meant to
%% look for a cluster at all. `disabled' is the answer for a single node -- a
%% test run, a developer's shell -- and is a configuration, not a failure.
-spec configuration() -> disabled | {ok, configuration()}.
configuration() ->
    case string:trim(application:get_env(enrollment_cluster, discovery_host, "")) of
        "" ->
            disabled;
        Host ->
            {ok, #{
                host => Host,
                basename => application:get_env(enrollment_cluster, node_basename, "enrollment"),
                interval_ms => application:get_env(
                    enrollment_cluster, discovery_interval_ms, 5000
                )
            }}
    end.

%% The node names `Addresses' correspond to, excluding this node's own.
%%
%% Exported because it is the step that silently breaks a cluster when it is
%% wrong: a name that differs by one character from the one the remote node
%% booted under fails the distribution handshake, and the symptom is a cluster
%% that never forms rather than an error anyone sees. It is pure, so it is
%% tested directly.
-spec peer_nodes(string(), [inet:ip_address()], node()) -> [node()].
peer_nodes(Basename, Addresses, SelfNode) ->
    Names = [list_to_atom(Basename ++ "@" ++ inet:ntoa(Address)) || Address <- Addresses],
    %% Sorted and deduplicated: a resolver is entitled to repeat itself and to
    %% rotate the order it answers in, and neither is a change in the cluster.
    lists:usort(Names) -- [SelfNode].

%% ------------------------------------------------------------------
%% gen_server
%% ------------------------------------------------------------------

-spec init(configuration()) -> {ok, state()}.
init(#{host := Host, basename := Basename, interval_ms := IntervalMs}) ->
    State = #{
        host => Host,
        basename => Basename,
        interval_ms => IntervalMs,
        last_error => none
    },
    %% Immediately, not after the first interval: a node that has just booted is
    %% precisely the node that is not yet in the cluster.
    _ = self() ! poll,
    {ok, State}.

-spec handle_call(term(), gen_server:from(), state()) -> {reply, {error, unknown_call}, state()}.
handle_call(_Request, _From, State) ->
    %% Nothing asks this process anything. Replying rather than crashing means a
    %% stray call from a console does not restart discovery.
    {reply, {error, unknown_call}, State}.

-spec handle_cast(term(), state()) -> {noreply, state()}.
handle_cast(_Message, State) ->
    {noreply, State}.

-spec handle_info(poll | term(), state()) -> {noreply, state()}.
handle_info(poll, State) ->
    Next = poll(State),
    _ = erlang:send_after(maps:get(interval_ms, Next), self(), poll),
    {noreply, Next};
handle_info(_Message, State) ->
    {noreply, State}.

%% ------------------------------------------------------------------
%% Internal
%% ------------------------------------------------------------------

poll(#{host := Host, basename := Basename} = State) ->
    case inet:getaddrs(Host, inet) of
        {ok, Addresses} ->
            ok = connect_all(peer_nodes(Basename, Addresses, node())),
            State#{last_error => none};
        {error, Reason} ->
            State#{last_error => report_once(Reason, Host, maps:get(last_error, State))}
    end.

connect_all(Peers) ->
    %% Only the ones not already connected. `connect_node/1' on a connected node
    %% is harmless, but skipping them keeps the log line below meaning "a node
    %% joined" rather than "a node exists".
    Connected = nodes(),
    _ = [connect(Peer) || Peer <- Peers, not lists:member(Peer, Connected)],
    ok.

connect(Peer) ->
    case net_kernel:connect_node(Peer) of
        true ->
            ?LOG_INFO(#{event => cluster_node_joined, peer => Peer, size => length(nodes()) + 1});
        false ->
            %% Routine, and logged at debug for that reason: a node whose
            %% address is already published but which has not finished booting
            %% refuses the connection, and the next poll gets it.
            ?LOG_DEBUG(#{event => cluster_node_unreachable, peer => Peer});
        ignored ->
            %% This node has no distribution running, so it cannot connect to
            %% anything. That is a misconfiguration -- discovery was asked for
            %% on a node that was never given a name -- and it will not fix
            %% itself, so it is reported at every poll rather than once.
            ?LOG_WARNING(#{event => cluster_distribution_not_started, peer => Peer})
    end.

report_once(Reason, _Host, Reason) ->
    Reason;
report_once(Reason, Host, _PreviousReason) ->
    ?LOG_WARNING(#{event => cluster_discovery_failed, host => Host, reason => Reason}),
    Reason.
