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
    %% A blanket catch, which the Definition of Done bans -- with a stated
    %% reason, because the rule and this code are both about the same thing.
    %%
    %% The banned pattern is swallowing an error and carrying on with a wrong
    %% answer. That is not what happens here. If formatting fails, this line is
    %% replaced by a loud error line naming the failure, and nothing continues.
    %%
    %% What it prevents is far worse than what it hides. When a formatter
    %% raises, logger falls back to printing the *raw* log event as plain text
    %% -- past this module, and therefore past redaction. One unformattable term
    %% would publish every identity document and credential in the same event.
    %% So the choice is not "crash loudly or continue quietly"; it is "lose one
    %% line and say so" against "leak the payload the redaction pass exists to
    %% withhold".
    try
        format_entry(Level, Msg, Meta, Config)
    catch
        Class:Reason ->
            formatting_failed_entry(Level, Meta, Class, Reason)
    end.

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

format_entry(Level, Msg, Meta, Config) ->
    %% Order matters, and it is the opposite of the obvious one. Redaction runs
    %% on the *raw* terms, before anything is rendered for JSON: redaction
    %% matches on field names, and rendering a tuple or a proplist to text
    %% destroys the names it would have matched. Redacting afterwards would
    %% leave `{code, <<"secret">>}' as the harmless-looking string
    %% "{code,<<\"secret\">>}" -- which is precisely the shape every OTP crash
    %% report carries process state in.
    Fields = maps:merge(message_fields(Msg), metadata_fields(Meta)),
    Redacted = enrollment_gateway_log_redact:redact(Fields, Config),
    Base = #{
        <<"timestamp">> => timestamp(Meta),
        <<"level">> => atom_to_binary(Level, utf8)
    },
    %% The entry's own fields are merged last and therefore win, so that a
    %% report can correct a timestamp. `level' and `timestamp' are always
    %% present either way, which is what the failure entry below relies on.
    Entry = maps:merge(Base, normalise_map(Redacted)),
    [json:encode(Entry), $\n].

%% Carries no payload from the event that failed -- deliberately. The whole
%% point of this path is that something in that event could not be processed
%% safely, so quoting it back would reintroduce the risk the catch exists to
%% remove. What survives is enough to find the bug: what kind of failure it was,
%% and where in the code the line was logged from.
formatting_failed_entry(Level, Meta, Class, Reason) ->
    Entry = maps:merge(
        #{
            <<"timestamp">> => timestamp(Meta),
            <<"level">> => <<"error">>,
            <<"event">> => <<"log_formatting_failed">>,
            <<"original_level">> => atom_to_binary(Level, utf8),
            <<"error_class">> => atom_to_binary(Class, utf8),
            <<"error_kind">> => error_kind(Reason)
        },
        source_field(Meta)
    ),
    [json:encode(Entry), $\n].

%% The shape of the failure, never its contents. `badarg' and `invalid_byte'
%% identify the bug; the term they were raised with may hold a document number.
error_kind(Reason) when is_atom(Reason) ->
    atom_to_binary(Reason, utf8);
error_kind(Reason) when is_tuple(Reason), tuple_size(Reason) > 0, is_atom(element(1, Reason)) ->
    atom_to_binary(element(1, Reason), utf8);
error_kind(_Reason) ->
    <<"unknown">>.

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
    Report;
message_fields({report, Report}) when is_list(Report) ->
    maps:from_list([{K, V} || {K, V} <- Report, is_tuple({K, V})]);
message_fields({string, String}) ->
    #{<<"message">> => String};
message_fields({Format, Args}) when is_list(Format) ->
    %% Format strings from OTP and third-party libraries. Rendered here rather
    %% than dropped: a supervisor report we cannot read is a supervisor report
    %% we cannot act on. Rendered *before* redaction sees it, unavoidably --
    %% which is the documented limit of a name-based pass, and the reason the
    %% logging standard forbids putting structured data in a message string.
    #{<<"message">> => safe_format(Format, Args)};
message_fields(Other) ->
    #{<<"message">> => render(Other)}.

metadata_fields(Meta) ->
    maps:merge(maps:without(?DROPPED_META, Meta), source_field(Meta)).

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
%% Same UTF-8 check `to_value/1' performs, and for a sharper reason: a key that
%% is not valid UTF-8 makes `json:encode/1' raise, and a raising formatter means
%% logger prints the whole event unredacted. Query string keys are
%% percent-decoded into raw bytes, so a caller picks these.
to_key(Key) when is_binary(Key) -> valid_utf8_or_rendered(Key);
to_key(Key) -> render(Key).

%% Atoms, numbers and binaries map onto JSON directly. Everything else is a
%% judgement call, and the judgement is always "render it rather than lose it".
to_value(Value) when is_binary(Value) -> valid_utf8_or_rendered(Value);
to_value(Value) when is_atom(Value) -> atom_value(Value);
to_value(Value) when is_integer(Value); is_float(Value) -> Value;
to_value(Value) when is_map(Value) -> normalise_map(Value);
to_value(Value) when is_list(Value) -> list_value(Value);
to_value(Value) when is_pid(Value) -> list_to_binary(pid_to_list(Value));
to_value(Value) when is_port(Value) -> list_to_binary(erlang:port_to_list(Value));
to_value(Value) when is_reference(Value) -> list_to_binary(erlang:ref_to_list(Value));
to_value(Value) -> render(Value).

atom_value(undefined) -> null;
atom_value(null) -> null;
atom_value(true) -> true;
atom_value(false) -> false;
atom_value(Value) -> atom_to_binary(Value, utf8).

%% Erlang cannot tell a string from a list of small integers, so guessing is
%% unavoidable. Preferring the string reading keeps human-written text readable;
%% anything that is not printable text falls back to an array of values.
%%
%% Properness is checked first because an improper list -- `[Prefix|Suffix]',
%% which is ordinary iodata and what string building produces -- cannot be a
%% JSON array and cannot be walked by a list comprehension without raising.
list_value(List) ->
    case is_proper_list(List) of
        false ->
            to_text(List);
        true ->
            case io_lib:printable_unicode_list(List) of
                true -> unicode:characters_to_binary(List);
                false -> [to_value(Element) || Element <- List]
            end
    end.

is_proper_list([]) -> true;
is_proper_list([_ | Tail]) -> is_proper_list(Tail);
is_proper_list(_NotAList) -> false.

valid_utf8_or_rendered(Binary) ->
    case unicode:characters_to_binary(Binary) of
        Binary -> Binary;
        %% Not valid UTF-8 -- raw bytes, which json:encode would reject.
        %% Rendering keeps the line and loses only the exact bytes.
        _ -> render(Binary)
    end.

to_text(Chardata) ->
    try unicode:characters_to_binary(Chardata) of
        Binary when is_binary(Binary) -> Binary;
        _ -> render(Chardata)
    catch
        %% `characters_to_binary/1' raises on a term that is not chardata at
        %% all, rather than returning an error tuple.
        _Class:_Reason -> render(Chardata)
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

%% `~0p' without the `t' modifier, deliberately. With it, a binary holding raw
%% bytes is printed *as text* -- so rendering `<<255>>' emits byte 255 again,
%% and the rendering meant to make an unencodable term safe reproduces exactly
%% the problem it was called to solve. Without `t', the same binary prints
%% numerically and the output is ASCII.
%%
%% The validity check after it is the backstop for terms that print as text by
%% other routes, such as an atom created from invalid bytes. Nothing that
%% reaches here is allowed to raise later in `json:encode/1'.
render(Term) ->
    Rendered = iolist_to_binary(io_lib:format("~0p", [Term])),
    case unicode:characters_to_binary(Rendered) of
        Rendered -> Rendered;
        _NotUtf8 -> <<"[UNPRINTABLE]">>
    end.
