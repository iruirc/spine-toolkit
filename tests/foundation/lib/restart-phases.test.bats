#!/usr/bin/env bats
# changed: sweep skills workflows
# A code stage run again: `redo` with a start_phase runs that phase alone, `redo` without one runs the
# whole stage and stops, and a phase whose code already matches the plan counts without a commit.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  AGENTS='{"architect":"a","developer":"d","tester":"t","reviewer":"r","refactorer":"f","validator":"v","security":"—","diagnostics":"g","init":"—"}'
}

# profile:stage pairs — the stage that runs the phases in each profile.
PAIRS="feature:Execute bug:Fix refactor:Refactor test:Write"
DONE='"ok": true, "committed": false, "already_done": true'

# $1 profile, $2 stage, $3 extra contract members, $4 extra replies (both with a leading comma)
run_stage() {
  local l; l="$(tr 'A-Z' 'a-z' <<<"$2")"
  local green='"ok": true, "committed": true, "summary": "s"'
  node "$ROOT/tests/foundation/helpers/run-profile.js" "$ROOT/workflows/profile-$1.js" \
    "{\"task_id\": \"001\", \"task_dir\": \"/p/t\", \"tasks_root\": \"/p/Tasks\", \"plugin_root\": \"/core\", \"lang\": \"en\", \"agents\": $AGENTS, \"start_stage\": \"$2\", \"stage_scope\": \"single\", \"walkthrough\": \"off\", \"report\": \"off\", \"need_test\": true$3}" \
    "{\"$l:read-plan\": {\"ok\": true, \"artifact_path\": \"p\", \"summary\": \"s\", \"phases\": [{\"id\": \"1\", \"title\": \"a\", \"kind\": \"code\"}, {\"id\": \"2.3\", \"title\": \"b\", \"kind\": \"code\"}, {\"id\": \"3\", \"title\": \"c\", \"kind\": \"test\"}]},
      \"$l:1\": {\"phase_id\": \"1\", $green}, \"$l:2.3\": {\"phase_id\": \"2.3\", $green}, \"$l:3\": {\"phase_id\": \"3\", $green}$4}"
}

pick() { node -e 'const o = JSON.parse(require("fs").readFileSync(0, "utf8")); const v = eval(process.argv[1]); console.log(typeof v === "string" ? v : JSON.stringify(v))' "$1"; }

# $1 what is checked, $2 expression, $3 expected; the run's output on stdin.
is() {
  local got; got="$(pick "$2")"
  [ "$got" = "$3" ] || { echo "$1: $2 is '$got', expected '$3'"; return 1; }
}

LABELS='o.calls.map((c) => c.label).join(" ")'

@test "redo of a phase runs that phase alone" {
  for pair in $PAIRS; do
    s="${pair##*:}"; l="$(tr 'A-Z' 'a-z' <<<"$s")"
    out="$(run_stage "${pair%%:*}" "$s" ', "action": "redo", "start_phase": "2.3"' '')"
    is "$pair" "$LABELS" "$l:read-plan $l:2.3" <<<"$out" || return 1
    is "$pair" 'o.result.status' ok <<<"$out" || return 1
    is "$pair" 'o.result.stages[0].summary' '1 phase(s) committed' <<<"$out" || return 1
    # The reader is asked for that phase, whatever its mark, and not for a range.
    pick 'o.calls[0].prompt' <<<"$out" | grep -qF 'Return phase 2.3 alone' || { echo "$pair: the plan reader is asked for more"; return 1; }
  done
}

@test "redo of the code stage runs every phase and stops there" {
  for pair in $PAIRS; do
    s="${pair##*:}"; l="$(tr 'A-Z' 'a-z' <<<"$s")"
    out="$(run_stage "${pair%%:*}" "$s" ', "action": "redo"' '')"
    is "$pair" "$LABELS" "$l:read-plan $l:1 $l:2.3 $l:3" <<<"$out" || return 1
    is "$pair" 'o.result.last_completed_stage' "$s" <<<"$out" || return 1
  done
}

@test "run from a phase still runs what follows" {
  for pair in $PAIRS; do
    s="${pair##*:}"; l="$(tr 'A-Z' 'a-z' <<<"$s")"
    out="$(run_stage "${pair%%:*}" "$s" ', "action": "run", "start_phase": "2.3"' '')"
    is "$pair" "$LABELS" "$l:read-plan $l:2.3 $l:3" <<<"$out" || return 1
  done
}

@test "redo of a phase the plan does not list stops" {
  for pair in $PAIRS; do
    s="${pair##*:}"; l="$(tr 'A-Z' 'a-z' <<<"$s")"
    # need_test false: the plan's test phase would stop the stage at its own gate, and must not come first.
    for need in true false; do
      out="$(run_stage "${pair%%:*}" "$s" ", \"action\": \"redo\", \"start_phase\": \"9\", \"need_test\": $need" '')"
      is "$pair, need_test $need" "$LABELS" "$l:read-plan" <<<"$out" || return 1
      is "$pair, need_test $need" 'o.result.status' error <<<"$out" || return 1
      is "$pair, need_test $need" 'String(o.result.reason).includes("9")' true <<<"$out" || return 1
    done
    out="$(run_stage "${pair%%:*}" "$s" ', "action": "run", "start_phase": "9"' '')"
    is "$pair, run" "$LABELS" "$l:read-plan $l:1 $l:2.3 $l:3" <<<"$out" || return 1
  done
}

@test "a phase already done counts" {
  for pair in $PAIRS; do
    s="${pair##*:}"; l="$(tr 'A-Z' 'a-z' <<<"$s")"
    out="$(run_stage "${pair%%:*}" "$s" '' ", \"$l:1\": {\"phase_id\": \"1\", \"summary\": \"s\", $DONE}")"
    is "$pair" "$LABELS" "$l:read-plan $l:1 $l:2.3 $l:3" <<<"$out" || return 1
    is "$pair" 'o.result.status' ok <<<"$out" || return 1
    is "$pair" 'o.result.stages[0].summary' '2 phase(s) committed, 1 already done: 1' <<<"$out" || return 1
    is "$pair" 'o.calls[1].schema.properties.already_done.type' boolean <<<"$out" || return 1
    pick 'o.calls[1].prompt' <<<"$out" | grep -qF 'return ok true, committed false and already_done true' || { echo "$pair: the phase brief does not name already_done"; return 1; }
    out="$(run_stage "${pair%%:*}" "$s" '' '')"
    is "$pair, none" 'o.result.stages[0].summary' '3 phase(s) committed' <<<"$out" || return 1
  done
}

@test "already_done does not pass a red phase or a fix round" {
  for pair in $PAIRS; do
    s="${pair##*:}"; l="$(tr 'A-Z' 'a-z' <<<"$s")"
    out="$(run_stage "${pair%%:*}" "$s" '' ", \"$l:1\": {\"phase_id\": \"1\", \"summary\": \"s\", \"ok\": false, \"committed\": false, \"already_done\": true}")"
    is "$pair" 'o.result.status' interrupted <<<"$out" || return 1
    is "$pair" "$LABELS" "$l:read-plan $l:1" <<<"$out" || return 1
    out="$(run_stage "${pair%%:*}" "$s" ', "action": "fix-review", "fix_round": 1, "fix_findings": ["M1. x"]' ", \"$l:R1\": {\"phase_id\": \"R1\", \"summary\": \"s\", $DONE}")"
    is "$pair, fix-review" 'o.result.status' interrupted <<<"$out" || return 1
    is "$pair, fix-review" "$LABELS" "$l:R1" <<<"$out" || return 1
    ! pick 'o.calls[0].prompt' <<<"$out" | grep -qF already_done || { echo "$pair: the fix round's brief offers already_done"; return 1; }
  done
}

@test "QUICK takes an Edit already done" {
  out="$(run_stage quick Edit ', "stage_scope": "forward"' ", \"edit\": {\"phase_id\": \"1\", \"summary\": \"s\", $DONE}, \"validation\": {\"validation_status\": \"PASSED\", \"artifact_path\": \"v\", \"summary\": \"s\", \"driver_status\": \"ok\"}")"
  is quick 'o.result.stages[0].stage' Edit <<<"$out" || return 1
  is quick 'o.calls.some((c) => c.label === "validation")' true <<<"$out" || return 1
  pick 'o.calls[0].prompt' <<<"$out" | grep -qF 'return ok true, committed false and already_done true' || { echo "the Edit brief does not name already_done"; return 1; }
  out="$(run_stage quick Edit '' ', "edit": {"phase_id": "1", "summary": "s", "ok": false, "committed": false, "already_done": true}')"
  is "quick, red" 'o.result.status' interrupted <<<"$out" || return 1
}

@test "every code stage's skill says the same for Method B" {
  for pair in $PAIRS; do
    f="$ROOT/skills/workflow-${pair%%:*}/SKILL.md"
    for t in 'Under `action=redo` that phase is the only one that runs' 'the plan does not list' '`already_done: true`' 'make no commit'; do
      grep -qF -- "$t" "$f" || { echo "workflow-${pair%%:*} does not carry: $t"; return 1; }
    done
  done
  for t in '`already_done: true`' 'make no commit'; do
    grep -qF -- "$t" "$ROOT/skills/workflow-quick/SKILL.md" || { echo "workflow-quick does not carry: $t"; return 1; }
  done
}
