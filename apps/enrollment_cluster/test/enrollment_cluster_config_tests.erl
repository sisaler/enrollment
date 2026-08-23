%%%-------------------------------------------------------------------
%%% @doc Guards the boot-time contract every release in this umbrella shares.
%%%
%%% `config/sys.config.src' is not a parseable file until the release start
%%% script has substituted the environment into it, so nothing in the ordinary
%%% build reads it -- not the compiler, not `rebar3 release', not the formatter.
%%% A missing bracket or a variable nobody supplies is therefore invisible until
%%% a container fails to boot, which is a slow and confusing way to find out.
%%%
%%% These tests do what the start script does, in the same order, and then read
%%% the result. They live in `enrollment_cluster' because that is the one
%%% application every release contains.
%%%
%%% The interesting assertion is the second one. It reads the defaults out of
%%% `deploy/compose/entrypoint.sh' rather than restating them, so adding a
%%% variable to the configuration without supplying it in the entrypoint fails
%%% here instead of at boot.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_cluster_config_tests).

-include_lib("eunit/include/eunit.hrl").

-define(SYS_CONFIG, "config/sys.config.src").
-define(VM_ARGS, "config/vm.args.src").
-define(ENTRYPOINT, "deploy/compose/entrypoint.sh").

%% The variables that must never be given a default, anywhere. Both are
%% credentials: one authorises a node to run code on every other node, the other
%% reaches the event log that is this system's source of truth.
-define(SECRETS, ["ERLANG_COOKIE", "DATABASE_PASSWORD"]).

the_configuration_parses_once_the_environment_is_substituted_test() ->
    Substituted = substitute(read(?SYS_CONFIG), defaults()),
    {ok, Tokens, _} = erl_scan:string(Substituted),
    {ok, Terms} = erl_parse:parse_term(Tokens),

    %% Not merely parseable: it has to configure the things the system reads out
    %% of it. A file that parsed to `[]' would satisfy the line above.
    ?assertMatch({kernel, _}, lists:keyfind(kernel, 1, Terms)),
    ?assertMatch({enrollment_gateway, _}, lists:keyfind(enrollment_gateway, 1, Terms)),
    ?assertMatch({enrollment_cluster, _}, lists:keyfind(enrollment_cluster, 1, Terms)).

every_variable_the_configuration_names_is_supplied_by_the_entrypoint_test() ->
    Named = variables(read(?SYS_CONFIG)) ++ variables(read(?VM_ARGS)),
    Supplied = maps:keys(defaults()) ++ ?SECRETS ++ ["NODE_ADDRESS"],
    ?assertEqual([], lists:usort(Named) -- lists:usort(Supplied)).

credentials_are_never_given_a_default_test() ->
    %% A defaulted credential is one shipped in an image, inherited by every
    %% deployment built from it, and noticed by nobody. The entrypoint refuses
    %% to boot without them instead -- this is the test that keeps it refusing.
    Entrypoint = read(?ENTRYPOINT),
    lists:foreach(
        fun(Secret) ->
            ?assertNot(maps:is_key(Secret, defaults()), {defaulted_credential, Secret}),
            ?assert(
                string:find(Entrypoint, Secret ++ " is not set") =/= nomatch,
                {credential_not_refused, Secret}
            )
        end,
        ?SECRETS
    ).

the_node_basename_agrees_between_the_two_generated_files_test() ->
    %% Discovery learns the addresses of other nodes and rebuilds their names
    %% from them, so a node whose basename differs from its cluster's is a node
    %% nobody can connect to -- and nothing at boot would say so.
    Configured = substitute(read(?SYS_CONFIG), defaults()),
    {ok, Tokens, _} = erl_scan:string(Configured),
    {ok, Terms} = erl_parse:parse_term(Tokens),
    {enrollment_cluster, Cluster} = lists:keyfind(enrollment_cluster, 1, Terms),
    Basename = proplists:get_value(node_basename, Cluster),

    VmArgs = substitute(read(?VM_ARGS), maps:merge(defaults(), #{"ERLANG_COOKIE" => "cookie"})),
    ?assert(string:find(VmArgs, "-name " ++ Basename ++ "@") =/= nomatch).

%% ------------------------------------------------------------------
%% Reading what the start script and the entrypoint would read
%% ------------------------------------------------------------------

%% Paths are relative to the project root, which is where rebar3 runs tests
%% from. Failing loudly here beats a test that silently passes on an empty file.
read(RelativePath) ->
    case file:read_file(RelativePath) of
        {ok, Contents} ->
            binary_to_list(Contents);
        {error, Reason} ->
            erlang:error({cannot_read, RelativePath, Reason, {cwd, element(2, file:get_cwd())}})
    end.

%% Every `${NAME}' the given file substitutes.
%%
%% Comment lines are dropped first. Both files explain this very mechanism in
%% their own comments, and a prose example of a variable is not a variable the
%% entrypoint has to supply.
variables(Contents) ->
    Code = [Line || Line <- string:split(Contents, "\n", all), not is_comment(Line)],
    Pattern = "\\$\\{([A-Z_][A-Z0-9_]*)\\}",
    case re:run(lists:join("\n", Code), Pattern, [global, {capture, [1], list}]) of
        {match, Matches} -> [Name || [Name] <- Matches];
        nomatch -> []
    end.

%% `%' in the Erlang configuration, `#' in the VM arguments.
is_comment(Line) ->
    case string:trim(Line, leading) of
        [$% | _] -> true;
        [$# | _] -> true;
        _ -> false
    end.

%% The defaults `deploy/compose/entrypoint.sh' assigns, read out of the script
%% itself so the two cannot drift. The shape matched is the one shell uses to
%% assign only when unset:  : "${NAME:=value}"
defaults() ->
    Pattern = "^: \"\\$\\{([A-Z_][A-Z0-9_]*):=([^}]*)\\}\"",
    Options = [global, multiline, {capture, [1, 2], list}],
    case re:run(read(?ENTRYPOINT), Pattern, Options) of
        {match, Matches} -> maps:from_list([{Name, Value} || [Name, Value] <- Matches]);
        nomatch -> #{}
    end.

%% What the release start script does to a `.src' file: replace `${NAME}' with
%% the value of NAME. An unset variable becomes nothing, which is precisely how
%% a missing default produces a file that does not parse.
substitute(Contents, Values) ->
    maps:fold(
        fun(Name, Value, Acc) ->
            unicode:characters_to_list(string:replace(Acc, "${" ++ Name ++ "}", Value, all))
        end,
        Contents,
        Values
    ).
