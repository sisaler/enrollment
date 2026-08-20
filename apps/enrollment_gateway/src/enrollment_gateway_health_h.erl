%%%-------------------------------------------------------------------
%%% @doc Answers the health request that tells an orchestrator, a load balancer
%%% and an on-call engineer that this node is alive and which release it runs.
%%%
%%% This is a cowboy handler. In plain language: cowboy spawns one process per
%%% connection, and calls `init/2' in that process with the parsed request. The
%%% handler runs entirely inside that short-lived process, so a crash here takes
%%% down one request and nothing else -- no shared handler process exists to
%%% corrupt.
%%%
%%% Deliberately shallow: it reports that the VM is running and answering, and
%%% claims nothing about Postgres or Kafka. Dependency health belongs to a
%%% readiness endpoint, and conflating the two makes a broker blip look like a
%%% dead node and get it restarted.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_gateway_health_h).

-behaviour(cowboy_handler).

-export([init/2]).

-spec init(cowboy_req:req(), State) -> {ok, cowboy_req:req(), State}.
init(Req0, State) ->
    Body = json:encode(#{
        <<"status">> => <<"ok">>,
        <<"version">> => enrollment_gateway:release_version()
    }),
    Req = cowboy_req:reply(
        200,
        #{<<"content-type">> => <<"application/json">>},
        Body,
        Req0
    ),
    {ok, Req, State}.
