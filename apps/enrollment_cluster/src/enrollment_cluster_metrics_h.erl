%%%-------------------------------------------------------------------
%%% @doc Exports the node's metrics in the format Prometheus scrapes.
%%%
%%% A cowboy handler: cowboy runs it in the process it spawned for this request,
%%% so a scrape that is slow or crashes affects nothing but itself.
%%%
%%% The endpoint is served by the same listener as `/health' rather than a
%%% separate admin port. That is a deliberate simplification with a condition
%%% attached: metrics reveal traffic shape, error rates and internal process
%%% names, so the ingress in front of this service must not route `/metrics'
%%% from outside the cluster. If that ever becomes hard to guarantee, the right
%%% fix is a second listener on its own port, not authentication on this one.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_cluster_metrics_h).

-behaviour(cowboy_handler).

-export([init/2]).

-spec init(cowboy_req:req(), State) -> {ok, cowboy_req:req(), State}.
init(Req0, State) ->
    %% Collectors are called here, at scrape time, rather than on a timer. The
    %% numbers are therefore always as fresh as the scrape and there is no
    %% background process to supervise or to fall behind.
    Body = prometheus_text_format:format(),
    Req = cowboy_req:reply(
        200,
        #{<<"content-type">> => prometheus_text_format:content_type()},
        Body,
        Req0
    ),
    {ok, Req, State}.
