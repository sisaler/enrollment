%%%-------------------------------------------------------------------
%%% @doc The cluster-wide registry that answers "which process is this Player,
%%% and where does it live?".
%%%
%%% There is one `gen_statem' per enrolling Player, on exactly one node, and the
%%% node that receives the next request for that Player is not necessarily that
%%% node. A node-local `register/2' would give every node its own private and
%%% mutually contradictory answer. This is the seam that makes the answer one
%%% answer.
%%%
%%% It is a plain module, not a process: `syn' already runs the processes that
%%% replicate registrations between nodes, and this wraps them so that the rest
%%% of the system names a Player rather than a scope and a term.
%%%
%%% The wrapper is thin on purpose but it is not pointless. It fixes the scope
%%% in one place, it gives the key a type, and it is where a future change --
%%% metadata on a registration, a different registry entirely -- happens once
%%% instead of at every call site.
%%%
%%% Registrations are not durable and are not meant to be. A registration is a
%%% claim that a live process exists; when the process or its node dies the
%%% claim is withdrawn, and the caller's response is to rebuild the process by
%%% replaying the event log, which is the source of truth. See ADR-0002.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_cluster_registry).

-export([join_scope/0, register_player/2, whereis_player/1]).

%% syn's unit of isolation: a separate replicated namespace with its own
%% processes. One scope, named for what it holds, so that a later scope for
%% something else cannot collide with a Player key.
-define(SCOPE, players).

%% What a Player is called in the registry. The Google Subject is the external
%% identity key (see CONTEXT.md), and this is the type that carries it, so a
%% caller cannot register a Player under something that merely looks like one.
-type player_key() :: binary().

-export_type([player_key/0]).

%% Declares that this node belongs to the scope. Until it does, every call below
%% raises on this node -- syn has no processes here to ask.
%%
%% Called once, from the application callback, and idempotent: an application
%% can legitimately be stopped and started again inside one running node.
-spec join_scope() -> ok.
join_scope() ->
    syn:add_node_to_scopes([?SCOPE]).

%% Claims `Key' for `Pid' across the whole cluster.
%%
%% `{error, taken}' is a real outcome, not a defensive branch: two nodes can
%% receive requests for the same Player at the same instant and both try to
%% start its process. The loser is expected to discard the process it started
%% and use `whereis_player/1' instead.
%%
%% `{error, not_alive}' is the other outcome the registry really produces: the
%% process died between being spawned and being registered. It is returned
%% rather than raised, because the caller's answer to it -- start the Player's
%% process again from the event log -- is the same answer it has to `taken', and
%% crashing whoever was starting the process instead is strictly worse.
-spec register_player(player_key(), pid()) -> ok | {error, taken | term()}.
register_player(Key, Pid) when is_binary(Key), is_pid(Pid) ->
    syn:register(?SCOPE, Key, Pid).

%% The process for `Key', wherever in the cluster it is running, or `undefined'
%% if no live process currently claims it.
%%
%% `undefined' does not mean the Player does not exist -- it means no process is
%% currently representing them, which is the normal state for every Player who
%% is not mid-Enrollment.
-spec whereis_player(player_key()) -> pid() | undefined.
whereis_player(Key) when is_binary(Key) ->
    case syn:lookup(?SCOPE, Key) of
        {Pid, _Meta} -> Pid;
        undefined -> undefined
    end.
