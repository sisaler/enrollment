%%%-------------------------------------------------------------------
%%% @doc The contract for consulting a jurisdiction's Self-Exclusion Registry.
%%%
%%% This module declares an OTP `behaviour': the functions an implementation
%%% must export, checked by the compiler, with no code of its own.
%%%
%%% One callback, and one adapter per registry is not the design: which register
%%% applies is Country Rule Set data (ADR-0005), so the registry is an argument
%%% rather than a choice of module. A jurisdiction is added by adding data, not
%%% by binding another adapter.
%%%
%%% There is no `unknown' answer. A registry that cannot be reached is an error,
%%% and an error is not a permission to proceed -- a match ends the Enrollment,
%%% and so does a failure to find out.
%%% @end
%%%-------------------------------------------------------------------
-module(third_party_self_exclusion_registry).

%% Which register to consult, named by the Country Rule Set.
-type registry() :: atom().

%% The register's answer about one person.
-type standing() :: excluded | not_excluded.

-export_type([registry/0, standing/0]).

%% Consults `Registry' about a person. `Subject' carries whatever that register
%% identifies people by; its shape is the adapter's business.
-callback check(registry(), Subject :: map()) -> {ok, standing()} | {error, term()}.
