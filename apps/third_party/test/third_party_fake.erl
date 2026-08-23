%%%-------------------------------------------------------------------
%%% @doc The machinery every fake at the seam shares.
%%%
%%% The fakes are not stubs returning fixed values. The interesting behaviour of
%%% a third party is *how it misbehaves* -- the same result twice, a result for
%%% a check nobody started, silence, a transient failure that clears on the
%%% third attempt -- so a fake is a queue of answers a test writes in advance,
%%% and the fake modules themselves are four small translations onto this.
%%%
%%% This is a `gen_server': a process owning state, handling one message at a
%%% time. It has to be a process rather than a table because the queue is
%%% consumed as it is read, and two callers must not be able to take the same
%%% answer.
%%%
%%% A test scripts it and then drives the system with real HTTP. Nothing here
%%% replaces anything we own -- see ADR-0007. It lives in `test/' so that it
%%% cannot be reached from `src/' at all: the compiler, not a review, is what
%%% keeps a fake out of a release.
%%%
%%%     third_party_fake:start(),
%%%     third_party_fake:script(oidc_token_verifier, verify, [
%%%         {ok, <<"google-subject-1">>},
%%%         {error, expired}
%%%     ]),
%%%     ...drive the system...
%%%     [_First, _Second] = third_party_fake:calls(oidc_token_verifier, verify).
%%% @end
%%%-------------------------------------------------------------------
-module(third_party_fake).

-behaviour(gen_server).

-export([start/0, stop/0, script/3, calls/2, reset/0]).
-export([answer/3]).
-export([init/1, handle_call/3, handle_cast/2]).

%% What a fake answers once its script has run out.
%%
%% Running out is a real condition a test should notice, not one to paper over:
%% a system that called the provider more often than the test expected has done
%% something the test did not describe. So the default is an error rather than a
%% plausible success, and it names itself.
-define(EXHAUSTED(Party, Function), {error, {fake_script_exhausted, Party, Function}}).

-type party() :: third_party:party().
-type key() :: {party(), atom()}.

%% ------------------------------------------------------------------
%% Scripting, from the test
%% ------------------------------------------------------------------

%% Starts the fake, or reuses the one already running.
%%
%% Deliberately not linked to the caller: in Common Test the caller is the test
%% case process, and a fake that died with each case would have to be restarted
%% and rescripted in every one. `reset/0' between cases is the cheaper contract.
-spec start() -> ok.
start() ->
    case gen_server:start({local, ?MODULE}, ?MODULE, [], []) of
        {ok, _Pid} -> ok;
        {error, {already_started, _Pid}} -> ok
    end.

-spec stop() -> ok.
stop() ->
    case whereis(?MODULE) of
        undefined -> ok;
        _Pid -> gen_server:stop(?MODULE)
    end.

%% Forgets every script and every recorded call. Call it between test cases.
-spec reset() -> ok.
reset() ->
    gen_server:call(?MODULE, reset).

%% The answers `Party:Function' will give, in order, one per call.
%%
%% Replaces any script already set for that pair rather than appending, so a
%% case that scripts the same call twice gets what it wrote last instead of
%% whatever a previous case left behind.
-spec script(party(), atom(), [term()]) -> ok.
script(Party, Function, Answers) when is_list(Answers) ->
    gen_server:call(?MODULE, {script, {Party, Function}, Answers}).

%% Every call made to `Party:Function', oldest first, each as the argument list
%% it was called with.
%%
%% This observes the boundary of the system, not its inside: what we asked a
%% third party is exactly as visible to an outsider as what we wrote to Postgres.
-spec calls(party(), atom()) -> [[term()]].
calls(Party, Function) ->
    gen_server:call(?MODULE, {calls, {Party, Function}}).

%% ------------------------------------------------------------------
%% Answering, from a fake adapter
%% ------------------------------------------------------------------

%% Records the call and returns the next scripted answer.
%%
%% The four fake modules are one line each on top of this, which is what makes a
%% fifth party a file rather than a rework.
-spec answer(party(), atom(), [term()]) -> term().
answer(Party, Function, Args) ->
    gen_server:call(?MODULE, {answer, {Party, Function}, Args}).

%% ------------------------------------------------------------------
%% gen_server
%% ------------------------------------------------------------------

-type state() :: #{
    scripts := #{key() => [term()]},
    calls := #{key() => [[term()]]}
}.

-spec init([]) -> {ok, state()}.
init([]) ->
    {ok, empty()}.

-spec handle_call(term(), gen_server:from(), state()) -> {reply, term(), state()}.
handle_call(reset, _From, _State) ->
    {reply, ok, empty()};
handle_call({script, Key, Answers}, _From, #{scripts := Scripts} = State) ->
    {reply, ok, State#{scripts => Scripts#{Key => Answers}}};
handle_call({calls, Key}, _From, #{calls := Calls} = State) ->
    {reply, lists:reverse(maps:get(Key, Calls, [])), State};
handle_call({answer, {Party, Function} = Key, Args}, _From, State) ->
    #{scripts := Scripts, calls := Calls} = State,
    %% Recorded before the script is consulted, so a call that runs off the end
    %% of its script still shows up in `calls/2' -- which is usually the call a
    %% failing test needs to see.
    Recorded = Calls#{Key => [Args | maps:get(Key, Calls, [])]},
    case maps:get(Key, Scripts, []) of
        [Answer | Rest] ->
            {reply, Answer, State#{scripts => Scripts#{Key => Rest}, calls => Recorded}};
        [] ->
            {reply, ?EXHAUSTED(Party, Function), State#{calls => Recorded}}
    end.

-spec handle_cast(term(), state()) -> {noreply, state()}.
handle_cast(_Message, State) ->
    {noreply, State}.

%% ------------------------------------------------------------------
%% Internal
%% ------------------------------------------------------------------

empty() ->
    #{scripts => #{}, calls => #{}}.
