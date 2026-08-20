%%%-------------------------------------------------------------------
%%% @doc Turns a log event into one line of JSON.
%%%
%%% This is a `logger' formatter. In plain language: Erlang's logger splits
%%% logging into two halves -- handlers decide *where* a line goes (a file,
%%% standard output), formatters decide *what it looks like*. This module is the
%%% second half, and it is configured once for the whole node in
%%% config/sys.config, so every application in the umbrella emits the same shape
%%% without knowing this module exists.
%%%
%%% One line, one JSON object, no exceptions. The logs are read by a collector
%%% and queried by field, so a human-friendly multi-line format would be
%%% unparseable exactly when it matters -- during an incident.
%%%
%%% Two rules drive the design:
%%%
%%% 1. Structured data belongs in the report or in metadata, never interpolated
%%%    into a message string. Only structured fields can be searched, and -- see
%%%    the redaction pass in `enrollment_gateway_log_redact' -- only structured
%%%    fields can be reliably kept out of the log in the first place.
%%%
%%% 2. Formatting must never crash. A formatter that throws takes its handler
%%%    down with it, and losing the logs is how a small incident becomes an
%%%    unexplainable one. Unknown terms are rendered rather than rejected.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_gateway_log_formatter).

-export([format/2, check_config/1]).

%% Metadata the logger adds for its own bookkeeping, which carries no
%% information for a reader. `time' becomes the timestamp field, `mfa' and
%% `line' are collapsed into `source', and the rest is noise.
-define(DROPPED_META, [time, gl, report_cb, mfa, line, file, error_logger, logger_formatter]).

-spec format(logger:log_event(), logger:formatter_config()) -> unicode:chardata().
format(#{level := Level, msg := Msg, meta := Meta}, Config) ->
    Base = #{
        <<"timestamp">> => timestamp(Meta),
        <<"level">> => atom_to_binary(Level, utf8)
    },
    %% Metadata is merged last and therefore wins. That ordering is deliberate:
    %% the correlation id lives in metadata, and a report field that happened to
    %% share a name must not be able to shadow the one field that ties this line
    %% to a Player's Enrollment.
    Entry = maps:merge(maps:merge(Base, message_fields(Msg)), metadata_fields(Meta)),
    %% Redaction is the last thing that happens before encoding, and it is the
    %% only place it happens. Anything added to a log entry anywhere in the
    %% codebase passes through here on its way out.
    [json:encode(enrollment_gateway_log_redact:redact(Entry, Config)), $\n].

%% Called by logger when the handler is installed, so a broken configuration
%% fails at boot rather than on the first log line during an incident.
-spec check_config(logger:formatter_config()) -> ok | {error, term()}.
check_config(Config) when is_map(Config) ->
    enrollment_gateway_log_redact:check_config(Config);
check_config(Config) ->
    {error, {invalid_formatter_config, ?MODULE, Config}}.

%%% ------------------------------------------------------------------
%%% Internal
%%% ------------------------------------------------------------------

%% `time' is microseconds since the epoch. RFC3339 in UTC, because every log
%% collector understands it and comparing timestamps across nodes in different
%% regions must not require knowing where each node was.
timestamp(#{time := Time}) ->
    list_to_binary(calendar:system_time_to_rfc3339(Time, [{unit, microsecond}, {offset, "Z"}]));
timestamp(_Meta) ->
    list_to_binary(
        calendar:system_time_to_rfc3339(
            erlang:system_time(microsecond),
            [{unit, microsecond}, {offset, "Z"}]
        )
    ).

%% A log event carries its payload in one of three shapes, and all three reach
%% this node: our own code logs reports, while OTP's crash reports and any
%% library we depend on log format strings.
message_fields({report, Report}) when is_map(Report) ->
    %% The preferred shape. Report fields become top-level JSON fields, so
    %% `event' and `status' are queryable rather than buried in prose.
    normalise_map(Report);
message_fields({report, Report}) when is_list(Report) ->
    normalise_map(maps:from_list([{K, V} || {K, V} <- Report]));
message_fields({string, String}) ->
    #{<<"message">> => to_text(String)};
message_fields({Format, Args}) when is_list(Format) ->
    %% Format strings from OTP and third-party libraries. Rendered here rather
    %% than dropped: a supervisor report we cannot read is a supervisor report
    %% we cannot act on.
    #{<<"message">> => to_text(safe_format(Format, Args))};
message_fields(Other) ->
    #{<<"message">> => render(Other)}.

metadata_fields(Meta) ->
    Kept = maps:without(?DROPPED_META, Meta),
    maps:merge(normalise_map(Kept), source_field(Meta)).

%% Where in the code this line came from, as one short field. The full file path
%% is deliberately dropped: it differs between a developer's machine and the
%% release, and module:function/arity already identifies the site.
source_field(#{mfa := {Module, Function, Arity}, line := Line}) ->
    Source = io_lib:format("~s:~s/~b:~b", [Module, Function, Arity, Line]),
    #{<<"source">> => iolist_to_binary(Source)};
source_field(_Meta) ->
    #{}.

normalise_map(Map) ->
    maps:fold(fun(Key, Value, Acc) -> Acc#{to_key(Key) => to_value(Value)} end, #{}, Map).

to_key(Key) when is_atom(Key) -> atom_to_binary(Key, utf8);
to_key(Key) when is_binary(Key) -> Key;
to_key(Key) -> render(Key).

%% Atoms, numbers and binaries map onto JSON directly. Everything else is a
%% judgement call, and the judgement is always "render it rather than lose it".
to_value(Value) when is_binary(Value) ->
    case unicode:characters_to_binary(Value) of
        Value -> Value;
        %% Not valid UTF-8 -- a raw byte string, which json:encode would reject.
        %% Rendering keeps the line and loses only the exact bytes.
        _ -> render(Value)
    end;
to_value(Value) when is_atom(Value) -> atom_value(Value);
to_value(Value) when is_integer(Value); is_float(Value) -> Value;
to_value(Value) when is_map(Value) -> normalise_map(Value);
to_value(Value) when is_list(Value) -> list_value(Value);
to_value(Value) when is_pid(Value) -> list_to_binary(pid_to_list(Value));
to_value(Value) when is_port(Value) -> list_to_binary(erlang:port_to_list(Value));
to_value(Value) when is_reference(Value) -> list_to_binary(erlang:ref_to_list(Value));
to_value(Value) ->
    render(Value).

atom_value(undefined) -> null;
atom_value(null) -> null;
atom_value(true) -> true;
atom_value(false) -> false;
atom_value(Value) -> atom_to_binary(Value, utf8).

%% Erlang cannot tell a string from a list of small integers, so guessing is
%% unavoidable. Preferring the string reading keeps human-written text readable;
%% anything that is not printable text falls back to an array of values.
list_value(List) ->
    case io_lib:printable_unicode_list(List) of
        true -> unicode:characters_to_binary(List);
        false -> [to_value(Element) || Element <- List]
    end.

to_text(Chardata) ->
    case unicode:characters_to_binary(Chardata) of
        Binary when is_binary(Binary) -> Binary;
        _ -> render(Chardata)
    end.

%% A format string and its arguments come from code we do not control, and they
%% do not always agree with each other. `io_lib:format' would throw on a
%% mismatch, taking down the handler; a rendered term keeps the line.
safe_format(Format, Args) ->
    try
        io_lib:format(Format, Args)
    catch
        _Class:_Reason -> io_lib:format("~tp ~tp", [Format, Args])
    end.

render(Term) ->
    iolist_to_binary(io_lib:format("~0tp", [Term])).
