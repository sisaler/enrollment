%%%-------------------------------------------------------------------
%%% @doc Unit tests for the part of node discovery that has no side effects.
%%%
%%% Discovery is a loop of three steps: ask the resolver which addresses answer
%%% to a name, turn those addresses into node names, and connect to the ones we
%%% are not already talking to. Only the middle step is pure, and it is also the
%%% step that silently breaks a cluster when it is wrong -- a node name that
%%% differs from the one the remote node actually booted under fails the
%%% distribution handshake, and the symptom is a cluster that never forms rather
%%% than an error anyone sees.
%%%
%%% So it is a separate, exported function, tested here without a network.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_cluster_discovery_tests).

-include_lib("eunit/include/eunit.hrl").

%% The address the local node booted under, in both the forms this test needs.
-define(SELF_IP, {172, 18, 0, 2}).
-define(SELF_NODE, 'enrollment@172.18.0.2').

an_address_becomes_a_node_name_under_the_configured_basename_test() ->
    ?assertEqual(
        ['enrollment@172.18.0.3'],
        enrollment_cluster_discovery:peer_nodes("enrollment", [{172, 18, 0, 3}], ?SELF_NODE)
    ).

our_own_address_is_never_returned_as_a_peer_test() ->
    %% The name resolves to every member of the cluster including this node.
    %% Connecting to ourselves is not an error the runtime reports -- it simply
    %% succeeds and means nothing -- so the filter has to be here.
    Addresses = [?SELF_IP, {172, 18, 0, 3}],
    ?assertEqual(
        ['enrollment@172.18.0.3'],
        enrollment_cluster_discovery:peer_nodes("enrollment", Addresses, ?SELF_NODE)
    ),
    ?assertEqual(
        [],
        enrollment_cluster_discovery:peer_nodes("enrollment", [?SELF_IP], ?SELF_NODE)
    ).

a_duplicated_address_yields_one_peer_test() ->
    %% A resolver is entitled to repeat itself across records, and every extra
    %% copy would otherwise become another connect attempt every poll.
    Addresses = [{172, 18, 0, 3}, {172, 18, 0, 3}],
    ?assertEqual(
        ['enrollment@172.18.0.3'],
        enrollment_cluster_discovery:peer_nodes("enrollment", Addresses, ?SELF_NODE)
    ).

peers_are_returned_in_a_stable_order_test() ->
    %% Resolvers rotate the records they return, on purpose, to spread load.
    %% Discovery must not treat that rotation as a change in the cluster.
    Rotated = [{172, 18, 0, 4}, {172, 18, 0, 3}],
    ?assertEqual(
        enrollment_cluster_discovery:peer_nodes("enrollment", lists:reverse(Rotated), ?SELF_NODE),
        enrollment_cluster_discovery:peer_nodes("enrollment", Rotated, ?SELF_NODE)
    ).

ipv6_addresses_are_rendered_the_way_a_node_name_carries_them_test() ->
    %% Not reachable in the compose stack, which is IPv4, but a Kubernetes
    %% cluster can be dual-stack and `inet:ntoa/1' is the only renderer that
    %% agrees with what a node booted with `-name' under that address reports.
    Address = {8193, 3512, 0, 0, 0, 0, 0, 3},
    ?assertEqual(
        [list_to_atom("enrollment@" ++ inet:ntoa(Address))],
        enrollment_cluster_discovery:peer_nodes("enrollment", [Address], ?SELF_NODE)
    ).
