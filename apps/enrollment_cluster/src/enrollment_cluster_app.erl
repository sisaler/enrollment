%%%-------------------------------------------------------------------
%%% @doc Application callback for cluster membership.
%%%
%%% This module implements the OTP `application' behaviour: the runtime calls
%%% `start/2' once when the node boots this application, and expects the pid of
%%% the root of its supervision tree back.
%%%
%%% Two things are done here rather than in the tree. The first is joining the
%%% registry's scope. A scope is syn's unit of isolation -- a separate replicated namespace
%%% -- and a node has to declare that it belongs to one before anything on it
%%% can register or look up a name there. It is a property of the node, not a
%%% process to be supervised, so it happens once, at start, and a failure to do
%%% it aborts the boot rather than leaving a node that is in the cluster but
%%% invisible to it.
%%%
%%% The second is registering the collector that reports this node's BEAM
%%% internals, for the same reason: it is a property of the node, not a process.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_cluster_app).

-behaviour(application).

-export([start/2, stop/1]).

-spec start(application:start_type(), term()) -> {ok, pid()} | {error, term()}.
start(_StartType, _StartArgs) ->
    ok = enrollment_cluster_registry:join_scope(),
    %% Registered before the tree comes up so that the very first scrape after
    %% boot already reports mailbox lengths. Registration is idempotent, which
    %% matters because an application can be stopped and started again within
    %% one running node.
    ok = prometheus_registry:register_collector(enrollment_cluster_mailbox_collector),
    enrollment_cluster_sup:start_link().

-spec stop(term()) -> ok.
stop(_State) ->
    ok.
