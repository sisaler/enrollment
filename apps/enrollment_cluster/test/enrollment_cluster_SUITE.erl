%%%-------------------------------------------------------------------
%%% @doc Proves the two claims the local stack makes about the cluster: that
%%% nodes find each other through the discovery path, and that once they have,
%%% any node can locate a process registered on another.
%%%
%%% Real nodes, started with the `peer' module, connected over real Erlang
%%% distribution. Nothing here is mocked, and nothing reaches inside a process:
%%% the assertions are the ones an operator would make from a remote console.
%%%
%%% This suite makes the same claims `deploy/compose/verify.sh' makes against
%%% the running stack. It exists here as well because a broken cluster should
%%% fail the commit that broke it, not the next time somebody starts Docker.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_cluster_SUITE).

-include_lib("stdlib/include/assert.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([a_process_registered_on_one_node_is_found_from_another/1]).
-export([an_unregistered_player_is_reported_as_absent_from_every_node/1]).
-export([a_node_that_leaves_takes_its_registrations_with_it/1]).
-export([discovery_connects_the_nodes_a_name_resolves_to/1]).

%% Long enough to cover the gossip syn does after a node joins, short enough
%% that a genuinely broken cluster fails the build promptly.
-define(SYNC_TIMEOUT_MS, 5_000).

all() ->
    [
        a_process_registered_on_one_node_is_found_from_another,
        an_unregistered_player_is_reported_as_absent_from_every_node,
        a_node_that_leaves_takes_its_registrations_with_it,
        discovery_connects_the_nodes_a_name_resolves_to
    ].

init_per_suite(Config) ->
    %% Distribution has to be running before the peers can be joined to each
    %% other: under `rebar3 ct' the test node starts as `nonode@nohost', and a
    %% node with no name is a node nothing can connect to.
    case net_kernel:start(ct_origin, #{name_domain => longnames}) of
        {ok, _} -> ok;
        {error, {already_started, _}} -> ok
    end,
    Config.

end_per_suite(_Config) ->
    ok.

init_per_testcase(discovery_connects_the_nodes_a_name_resolves_to, Config) ->
    Config;
init_per_testcase(_Case, Config) ->
    NodeA = start_node(),
    NodeB = start_node(),
    ok = join(NodeA, NodeB),
    [{nodes, [NodeA, NodeB]}, {node_a, NodeA}, {node_b, NodeB} | Config].

end_per_testcase(_Case, Config) ->
    _ = [stop_quietly(Node) || Node <- proplists:get_value(nodes, Config, [])],
    ok.

%% ------------------------------------------------------------------
%% Cases
%% ------------------------------------------------------------------

%% The claim the whole distributed design rests on: a Player's process runs on
%% exactly one node, and the node handling the next request for that Player is
%% not necessarily that node.
a_process_registered_on_one_node_is_found_from_another(Config) ->
    NodeA = proplists:get_value(node_a, Config),
    NodeB = proplists:get_value(node_b, Config),
    Key = <<"player-1">>,

    Pid = register_probe(NodeA, Key),

    ?assertEqual(Pid, await_registration(NodeB, Key)),
    %% The pid found from B really is the one living on A. Without this the
    %% case would also pass against a registry that was merely node-local.
    ?assertEqual(name_of(NodeA), node(Pid)).

an_unregistered_player_is_reported_as_absent_from_every_node(Config) ->
    NodeA = proplists:get_value(node_a, Config),
    NodeB = proplists:get_value(node_b, Config),

    ?assertEqual(undefined, whereis_player(NodeA, <<"never-registered">>)),
    ?assertEqual(undefined, whereis_player(NodeB, <<"never-registered">>)).

%% A registration is a claim about a live process, not a durable record. When
%% the node holding the process goes, the claim must go with it -- otherwise the
%% next lookup hands back a pid nobody can send to, and the caller finds out by
%% timing out rather than by rebuilding the process from the event log.
a_node_that_leaves_takes_its_registrations_with_it(Config) ->
    NodeA = proplists:get_value(node_a, Config),
    NodeB = proplists:get_value(node_b, Config),
    Key = <<"player-2">>,

    _Pid = register_probe(NodeA, Key),
    _ = await_registration(NodeB, Key),

    stop_quietly(NodeA),

    ?assertEqual(undefined, await(fun() -> whereis_player(NodeB, Key) end, undefined)).

%% The discovery path itself, resolver included. `localhost' stands in for the
%% network alias every container shares in the compose stack, and for the
%% headless service in Kubernetes: one name, answering with the address of every
%% node that belongs in the cluster.
discovery_connects_the_nodes_a_name_resolves_to(_Config) ->
    Basename = "enrollment_discovery_target",
    %% Named after the basename discovery is about to look for, and -- like
    %% every peer in this suite -- not connected to this node when it starts.
    %% That unconnected state is what the case is about.
    Node = start_unconnected_node(Basename),
    Name = name_of(Node),
    try
        ?assertNot(lists:member(Name, nodes())),

        {ok, _} = enrollment_cluster_discovery:start_link(#{
            host => "localhost",
            basename => Basename,
            interval_ms => 100
        }),

        ?assertEqual(true, await(fun() -> lists:member(Name, nodes()) end, true))
    after
        stop_discovery(),
        stop_quietly(Node),
        %% Leave no connection behind for whatever runs next.
        _ = erlang:disconnect_node(Name)
    end.

%% ------------------------------------------------------------------
%% Nodes
%%
%% A node is carried as `{ControlProcess, Name}'.
%%
%% Every peer is driven over standard input rather than over Erlang
%% distribution, and that is deliberate twice over. `peer:call/4' only works
%% over the alternative connection at all. More importantly it leaves the test
%% node outside the cluster it is observing: the only nodes connected to each
%% other are the ones a case connected on purpose, so an assertion about who can
%% see whom is an assertion about this system rather than about Common Test.
%% ------------------------------------------------------------------

start_node() ->
    start_node(#{name => peer:random_name(?MODULE), host => "127.0.0.1"}).

start_unconnected_node(Basename) ->
    start_node(#{name => list_to_atom(Basename), host => "127.0.0.1"}).

start_node(Options) ->
    %% The peer inherits this node's code path so that it can load the
    %% application under test, and the cookie so that it can be reached at all.
    Args = ["-setcookie", atom_to_list(erlang:get_cookie()), "-pa" | code:get_path()],
    Started = Options#{longnames => true, connection => standard_io, args => Args},
    {ok, Peer, Name} = peer:start_link(Started),
    %% Loaded before it is configured, and that order is load-bearing: loading an
    %% application reads the environment out of its `.app' file and overwrites
    %% anything set beforehand, so configuring first would silently have no
    %% effect.
    ok = peer:call(Peer, application, load, [enrollment_cluster]),
    %% Discovery is switched off on these nodes: this suite decides who is
    %% connected to whom, and a poller reaching for a name that does not resolve
    %% would only add noise.
    ok = peer:call(Peer, application, set_env, [enrollment_cluster, discovery_host, ""]),
    %% Port 0, because a peer does not read config/test.sys.config and two peers
    %% both binding the configured default would leave the second unable to
    %% start the application at all.
    ok = peer:call(Peer, application, set_env, [enrollment_cluster, admin_port, 0]),
    {ok, _} = peer:call(Peer, application, ensure_all_started, [enrollment_cluster]),
    {Peer, Name}.

name_of({_Peer, Name}) -> Name.

%% Connecting once is enough: distribution is transitive, and the registry
%% notices the new node itself.
join({PeerA, _NameA}, {_PeerB, NameB}) ->
    true = peer:call(PeerA, net_kernel, connect_node, [NameB]),
    ok.

%% Stopping a node the case has already stopped, or one that died on its own, is
%% not a failure of the cleanup that follows it.
stop_quietly({Peer, _Name}) ->
    try
        _ = peer:stop(Peer),
        ok
    catch
        _Class:_Reason -> ok
    end.

stop_discovery() ->
    try
        gen_server:stop(enrollment_cluster_discovery)
    catch
        _Class:_Reason -> ok
    end.

%% ------------------------------------------------------------------
%% The registry, exercised the way any caller would
%% ------------------------------------------------------------------

%% A process standing in for a Player's process. The registry does not care what
%% the process does -- only that it is alive on the node that registered it --
%% so the probe does nothing but stay alive until its node stops.
register_probe({Peer, _Name}, Key) ->
    Pid = peer:call(Peer, erlang, spawn, [fun() -> timer:sleep(infinity) end]),
    ok = peer:call(Peer, enrollment_cluster_registry, register_player, [Key, Pid]),
    Pid.

whereis_player({Peer, _Name}, Key) ->
    peer:call(Peer, enrollment_cluster_registry, whereis_player, [Key]).

await_registration(Node, Key) ->
    _ = await(fun() -> is_pid(whereis_player(Node, Key)) end, true),
    whereis_player(Node, Key).

%% Polls until the observation equals `Expected' or the deadline passes, then
%% returns whatever it last saw. Returning the observation rather than raising
%% means a failure is reported by the assertion that asked for it, carrying the
%% value actually seen, instead of by a bare timeout.
await(Observe, Expected) ->
    await(Observe, Expected, erlang:monotonic_time(millisecond) + ?SYNC_TIMEOUT_MS).

await(Observe, Expected, Deadline) ->
    case {Observe(), erlang:monotonic_time(millisecond) < Deadline} of
        {Expected, _} ->
            Expected;
        {Seen, false} ->
            Seen;
        {_Seen, true} ->
            timer:sleep(50),
            await(Observe, Expected, Deadline)
    end.
