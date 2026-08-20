%%%-------------------------------------------------------------------
%%% @doc Removes values that must never reach a log, whatever produced them.
%%%
%%% "Identity documents are never logged, in any form, at any level" is a
%%% Definition-of-Done rule and a regulatory one, and rules of that kind cannot
%%% be enforced at every call site: there are hundreds of call sites, they are
%%% written by people who are thinking about something else at the time, and one
%%% missed line is a reportable incident. So it is enforced in exactly one
%%% place -- the last step before a log entry is encoded, in
%%% `enrollment_gateway_log_formatter'. Nothing can bypass it, because there is
%%% no other way for a line to become output.
%%%
%%% This is a plain module of pure functions: no process, no state, and it runs
%%% inside whichever process is logging.
%%%
%%% The pass works on *field names*, which is the reason the logging standard
%%% insists that structured data goes in the report or the metadata and never
%%% into an interpolated message string. A passport number pasted into a message
%%% has no field name and cannot be caught here. That is a real limit and it is
%%% why the rule exists upstream, not a gap to be papered over with pattern
%%% matching on values.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_gateway_log_redact).

-export([redact/2, check_config/1, denied_keys/0]).

%% What replaces the value. A marker rather than a removed field, deliberately:
%% a reader has to be able to tell "this Player had no document number" from
%% "this Player's document number was withheld from you".
-define(MARKER, <<"[REDACTED]">>).

%% The deny list, in normalised form -- lower case with separators removed, so
%% one entry covers `id_document', `idDocument' and `ID-DOCUMENT' alike.
%%
%% Two groups, for two different reasons.
%%
%% Identity data is here because logging it is a regulatory breach on its own,
%% independent of any attacker: these fields are the ones the Background Check
%% and the Self-Exclusion Registry lookups will carry.
%%
%% Credentials are here because a log file is the least-protected copy of any
%% secret in the system. It is read by more people than the database, retained
%% longer, and shipped to a collector outside this service's trust boundary.
%%
%% `code' is included knowing it is broad, and the breadth is the point: it is
%% the field name in the OAuth2 authorization-code callback, where its value is
%% a credential that completes a sign-in. A domain field genuinely meaning
%% something else should say so -- `status_code', `error_code' and `promo_code'
%% all normalise to something this list does not match. Deny-by-default is the
%% same posture ADR 0005 takes towards unknown countries, for the same reason:
%% the cost of being wrong is not symmetric.
-define(DENIED, [
    %% Identity
    <<"iddocument">>,
    <<"documentnumber">>,
    <<"documentid">>,
    <<"documentimage">>,
    <<"passport">>,
    <<"passportnumber">>,
    <<"nationalid">>,
    <<"nationalinsurancenumber">>,
    <<"drivinglicence">>,
    <<"driverslicense">>,
    <<"licencenumber">>,
    <<"dateofbirth">>,
    <<"dob">>,
    <<"ssn">>,
    <<"taxid">>,
    <<"selfie">>,
    %% Credentials
    <<"authorization">>,
    <<"cookie">>,
    <<"setcookie">>,
    <<"password">>,
    <<"secret">>,
    <<"clientsecret">>,
    <<"apikey">>,
    <<"privatekey">>,
    <<"token">>,
    <<"idtoken">>,
    <<"accesstoken">>,
    <<"refreshtoken">>,
    <<"bearer">>,
    <<"signature">>,
    <<"hmac">>,
    <<"code">>
]).

%% The keys this pass will refuse to emit. Exported so that the deny list is
%% inspectable by an operator or a compliance reviewer without reading the
%% source.
-spec denied_keys() -> [binary()].
denied_keys() ->
    ?DENIED.

%% Walks the whole entry, at any depth and through any shape. Both matter.
%%
%% Depth, because the query parameters of a request, the attributes of a span
%% and the fields of a provider payload all arrive nested, and a pass that only
%% looked at the top level would miss every one of them.
%%
%% Shape, because this runs on raw Erlang terms rather than on something already
%% flattened for JSON. A `gen_server' that crashes reports its state as a record
%% -- a tuple -- and a proplist of `{Key, Value}' pairs is how half of OTP
%% reports anything. Those carry field names, so they are exactly as redactable
%% as a map, and treating them as opaque would leak a Player's document number
%% at the moment their process crashed.
-spec redact(map(), logger:formatter_config()) -> map().
redact(Entry, Config) when is_map(Entry) ->
    Denied = denied(Config),
    redact_map(Entry, Denied).

%% Called when the handler is installed. An operator can extend the deny list
%% through formatter configuration but cannot shorten it -- see `denied/1'.
-spec check_config(logger:formatter_config()) -> ok | {error, term()}.
check_config(Config) ->
    case maps:get(redact_keys, Config, []) of
        Keys when is_list(Keys) ->
            case lists:all(fun is_key/1, Keys) of
                true -> ok;
                false -> {error, {invalid_redact_keys, Keys}}
            end;
        Other ->
            {error, {invalid_redact_keys, Other}}
    end.

%%% ------------------------------------------------------------------
%%% Internal
%%% ------------------------------------------------------------------

%% Configuration adds to the deny list; it cannot replace it. Making this
%% additive-only is deliberate: a configuration change is not a code review, and
%% removing `passport_number' from this list should not be something a
%% deployment can do quietly.
denied(Config) ->
    Extra = [normalise(Key) || Key <- maps:get(redact_keys, Config, [])],
    Extra ++ ?DENIED.

redact_map(Map, Denied) ->
    maps:map(
        fun(Key, Value) ->
            case lists:member(normalise(Key), Denied) of
                true -> ?MARKER;
                false -> redact_value(Value, Denied)
            end
        end,
        Map
    ).

redact_value(Value, Denied) when is_map(Value) ->
    redact_map(Value, Denied);
redact_value(Value, Denied) when is_list(Value) ->
    redact_list(Value, Denied);
%% A `{Key, Value}' pair, the shape a proplist is made of. Redacted on its key
%% like a map entry, because that is what it is.
redact_value({Key, Value}, Denied) when is_atom(Key); is_binary(Key); is_list(Key) ->
    case lists:member(normalise(Key), Denied) of
        true -> {Key, ?MARKER};
        false -> {Key, redact_value(Value, Denied)}
    end;
redact_value(Value, Denied) when is_tuple(Value) ->
    %% Any other tuple: a record, or a nested structure. Walked element by
    %% element so that a map or a proplist buried inside a crashed process's
    %% state is still reached.
    list_to_tuple([redact_value(Element, Denied) || Element <- tuple_to_list(Value)]);
redact_value(Value, _Denied) ->
    Value.

%% Written out rather than as a comprehension so that an improper list --
%% `[Prefix|Suffix]', ordinary iodata -- is walked instead of raising.
redact_list([], _Denied) ->
    [];
redact_list([Head | Tail], Denied) ->
    [redact_value(Head, Denied) | redact_list(Tail, Denied)];
redact_list(ImproperTail, Denied) ->
    redact_value(ImproperTail, Denied).

%% Lower case, separators removed. Field names arrive from HTTP headers, query
%% strings, provider payloads and our own code, and every one of those uses a
%% different convention for the same concept.
normalise(Key) when is_atom(Key) ->
    normalise(atom_to_binary(Key, utf8));
normalise(Key) when is_list(Key) ->
    case unicode:characters_to_binary(Key) of
        Binary when is_binary(Binary) -> normalise(Binary);
        %% Not a string. It cannot match a deny-list entry, and must not raise:
        %% see the binary clause below for why raising here is a security bug
        %% rather than a crash.
        _NotText -> <<>>
    end;
normalise(Key) when is_binary(Key) ->
    %% The validity check is load-bearing, not defensive tidiness.
    %% `string:lowercase/1' raises `badarg' on bytes that are not valid UTF-8,
    %% and query string keys are percent-decoded into raw bytes -- so `%FF' as a
    %% parameter name is a caller-supplied crash. A crash here propagates out of
    %% the formatter, and logger answers a formatter crash by printing the raw
    %% event itself, redaction skipped. One malformed parameter name would
    %% publish the authorization code next to it.
    case unicode:characters_to_binary(Key) of
        Key ->
            Lowered = string:lowercase(Key),
            binary:replace(Lowered, [<<"_">>, <<"-">>, <<".">>, <<" ">>], <<>>, [global]);
        _NotUtf8 ->
            Key
    end;
normalise(_Key) ->
    %% A pid, a reference, a tuple used as a map key. No deny-list entry can
    %% match one, and the deny list is the only question being asked.
    <<>>.

is_key(Key) -> is_atom(Key) orelse is_binary(Key) orelse is_list(Key).
