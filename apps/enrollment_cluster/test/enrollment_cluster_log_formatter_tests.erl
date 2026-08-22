%%%-------------------------------------------------------------------
%%% @doc Unit tests for the log formatter's failure paths.
%%%
%%% The seam for this slice is the HTTP edge, and it stays that way for
%%% behaviour. These tests exist for a narrower reason, taken from the
%%% Definition of Done: "a newly discovered failure path arrives with a test
%%% that reproduces it". Each case below is a path that was found to crash the
%%% formatter, and a crashing formatter is not a cosmetic problem -- logger
%%% responds by printing the raw log event through its own fallback, which
%%% bypasses redaction entirely and emits identity data and credentials that the
%%% formatter exists to withhold.
%%%
%%% Only two of these can be reached through a real request today (see the
%%% suite's non-UTF-8 query key case). The rest arrive from crash reports and
%%% from iodata built elsewhere in the system, neither of which slice 01 has
%%% anything to produce yet.
%%% @end
%%%-------------------------------------------------------------------
-module(enrollment_cluster_log_formatter_tests).

-include_lib("eunit/include/eunit.hrl").

%% A query key that is not valid UTF-8. `cowboy_req:parse_qs/1'
%% percent-decodes into raw bytes, so a caller chooses these freely.
a_key_that_is_not_valid_utf8_does_not_crash_the_formatter_test() ->
    Entry = format(#{query => #{<<255, 254>> => <<"x">>, code => <<"SECRET">>}}),
    ?assertEqual(nomatch, binary:match(Entry, <<"SECRET">>)),
    %% Not merely "some JSON came out". The formatter has a last-resort entry
    %% for a line it cannot format, and asserting only that the output parses
    %% would be satisfied by that entry -- passing while every field in the line
    %% was silently dropped. The malformed key must cost the key, not the line.
    ?assertNotEqual(log_formatting_failed, event(Entry)),
    ?assertMatch(#{<<"query">> := #{<<"code">> := <<"[REDACTED]">>}}, decode(Entry)).

%% `[Prefix|Suffix]' is ordinary iodata and is what string building produces.
an_improper_list_does_not_crash_the_formatter_test() ->
    Entry = format(#{io => [<<"a">> | <<"b">>], code => <<"SECRET">>}),
    ?assertEqual(nomatch, binary:match(Entry, <<"SECRET">>)),
    ?assertNotEqual(log_formatting_failed, event(Entry)),
    ?assertMatch(#{<<"io">> := <<"ab">>}, decode(Entry)).

%% Redaction has to see field names, and a tuple rendered to text no longer has
%% any. Crash reports carry process state as tuples and proplists, so a process
%% holding a Player's document number leaks it at the moment it crashes --
%% which is exactly when the logs are being read.
a_credential_inside_a_proplist_is_redacted_test() ->
    Entry = format(#{state => [{code, <<"SECRET">>}, {country, <<"GB">>}]}),
    ?assertEqual(nomatch, binary:match(Entry, <<"SECRET">>)),
    ?assertNotEqual(log_formatting_failed, event(Entry)),
    %% The rest of the line survives: redaction that took the whole report with
    %% it would pass the assertion above and leave nothing to investigate with.
    ?assertNotEqual(nomatch, binary:match(Entry, <<"GB">>)).

a_credential_inside_a_nested_tuple_is_redacted_test() ->
    Entry = format(#{state => {player_state, #{id_document => <<"SECRET">>}}}),
    ?assertEqual(nomatch, binary:match(Entry, <<"SECRET">>)),
    ?assertNotEqual(log_formatting_failed, event(Entry)).

%% The guarantee that makes the rest of them safe: whatever a log event
%% contains, one line of JSON comes out and no payload escapes unredacted.
%% A raw byte string prints as text under `~tp', so a renderer that used it
%% would re-emit the very bytes that made the term unencodable.
a_binary_of_raw_bytes_renders_without_reintroducing_them_test() ->
    Entry = format(#{query => #{<<255>> => <<"x">>}, code => <<"SECRET">>}),
    ?assertNotEqual(log_formatting_failed, event(Entry)),
    ?assertEqual(nomatch, binary:match(Entry, <<255>>)),
    ?assertEqual(nomatch, binary:match(Entry, <<"SECRET">>)).

a_term_the_formatter_cannot_encode_still_produces_one_json_line_test() ->
    Entry = format(#{unencodable => fun() -> <<"SECRET">> end, code => <<"SECRET">>}),
    ?assertEqual(nomatch, binary:match(Entry, <<"SECRET">>)),
    Decoded = decode(Entry),
    ?assertEqual(1, length(binary:split(Entry, <<"\n">>, [global, trim_all]))),
    ?assertMatch(#{<<"level">> := _, <<"timestamp">> := _}, Decoded).

%%% ------------------------------------------------------------------
%%% Helpers
%%% ------------------------------------------------------------------

event(Entry) ->
    case decode(Entry) of
        #{<<"event">> := Event} -> binary_to_atom(Event, utf8);
        #{} -> undefined
    end.

format(Report) ->
    Event = #{level => info, msg => {report, Report}, meta => #{time => 0}},
    iolist_to_binary(enrollment_cluster_log_formatter:format(Event, #{})).

decode(Entry) ->
    json:decode(Entry).
