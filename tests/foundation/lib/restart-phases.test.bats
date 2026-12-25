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

# The rule for a phase already done, as every brief that offers it says it.
offers_already_done() { # $1 what is checked; the brief on stdin
  local b t; b="$(cat)"
  for t in 'return ok true, committed false and already_done true' 'shows no uncommitted change in the files of this phase' \
           'When git status shows such a change, finish the phase as usual' 'It gets no ran: line'; do
    grep -qF -- "$t" <<<"$b" || { echo "$1: the brief does not say: $t"; return 1; }
  done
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

@test "redo finds the phase whether or not an id carries the word Phase" {
  for pair in $PAIRS; do
    s="${pair##*:}"; l="$(tr 'A-Z' 'a-z' <<<"$s")"
    named="\"$l:read-plan\": {\"ok\": true, \"artifact_path\": \"p\", \"summary\": \"s\", \"phases\": [{\"id\": \"Phase 1\", \"title\": \"a\", \"kind\": \"code\"}, {\"id\": \"Phase 2.3\", \"title\": \"b\", \"kind\": \"code\"}]}, \"$l:Phase 2.3\": {\"phase_id\": \"2.3\", \"ok\": true, \"committed\": true, \"summary\": \"s\"}"
    out="$(run_stage "${pair%%:*}" "$s" ', "action": "redo", "start_phase": "2.3"' ", $named")"
    is "$pair" "$LABELS" "$l:read-plan $l:Phase 2.3" <<<"$out" || return 1
    is "$pair" 'o.result.status' ok <<<"$out" || return 1
    out="$(run_stage "${pair%%:*}" "$s" ', "action": "redo", "start_phase": "phase 2.3"' '')"
    is "$pair, start_phase" "$LABELS" "$l:read-plan $l:2.3" <<<"$out" || return 1
  done
  is schema 'o.calls[0].schema.properties.phases.items.properties.id.description.includes("without a word such as Phase")' true <<<"$out" || return 1
  is schema 'o.calls[0].schema.properties.phases.description.includes("whatever its mark")' true <<<"$out" || return 1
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

@test "a skipped phase does not run unless a redo names it" {
  for pair in $PAIRS; do
    s="${pair##*:}"
    for action in run restart continue redo; do
      out="$(run_stage "${pair%%:*}" "$s" ", \"action\": \"$action\"" '')"
      pick 'o.calls[0].prompt' <<<"$out" | grep -qF 'Skip every phase already marked ✅ or ⏭️ in the top-level table' \
        || { echo "$pair, $action: the plan reader is not told to skip ⏭️"; return 1; }
      is "$pair, $action" 'o.calls[0].schema.properties.phases.description.includes("excluding any already marked done or skipped")' true <<<"$out" || return 1
    done
    out="$(run_stage "${pair%%:*}" "$s" ', "action": "redo", "start_phase": "2.3"' '')"
    ! pick 'o.calls[0].prompt' <<<"$out" | grep -qF 'Skip every phase' || { echo "$pair: a redo by name may lose a skipped phase"; return 1; }
    f="$ROOT/skills/workflow-${pair%%:*}/SKILL.md"
    grep -qF 'A phase marked `✅` or `⏭️` in `Plan.md` is skipped' "$f" || { echo "$f does not skip ⏭️"; return 1; }
  done
}

# What a round's phase run by the ordinary brief is told about a finding already decided.
leaves_decided() { # $1 what is checked; the text on stdin
  local b t; b="$(tr -d '`')"
  for t in 'In a phase R<n>' 'a line that starts with → or ⏭️ under it' 'already decided' 'do not work on it' 'do not tick it' \
           'does not keep the phase from being done'; do
    grep -qiF -- "$t" <<<"$b" || { echo "$1 does not say: $t"; return 1; }
  done
}

@test "a paused fix round runs only when it is named" {
  local rule='and every phase R<n> marked ⏸️'
  for pair in $PAIRS; do
    s="${pair##*:}"
    for action in run continue redo; do
      out="$(run_stage "${pair%%:*}" "$s" ", \"action\": \"$action\"" '')"
      pick 'o.calls[0].prompt' <<<"$out" | grep -qF "$rule: its findings wait" || { echo "$pair, $action: a paused round runs"; return 1; }
    done
    out="$(run_stage "${pair%%:*}" "$s" ', "action": "continue", "start_phase": "2.3"' '')"
    pick 'o.calls[0].prompt' <<<"$out" | grep -qF "$rule: its findings wait for the owner's decision, and start from phase 2.3" || { echo "$pair: start_phase 2.3"; return 1; }
    out="$(run_stage "${pair%%:*}" "$s" ', "action": "continue", "start_phase": "R2"' '')"
    pick 'o.calls[0].prompt' <<<"$out" | grep -qF "$rule but R2:" || { echo "$pair: the named round is skipped"; return 1; }
    grep -qF 'So is a phase `R<n>` marked `⏸️`' "$ROOT/skills/workflow-${pair%%:*}/SKILL.md" || { echo "workflow-${pair%%:*}"; return 1; }
  done
  out="$(run_stage quick Edit ', "action": "redo"' ', "edit": {"phase_id": "1", "summary": "s", "ok": true, "committed": true}')"
  pick 'o.calls[0].prompt' <<<"$out" | grep -qF 'a phase R<n> marked ⏸️ is left as it is' || { echo quick; return 1; }
  out="$(run_stage quick Edit ', "action": "redo", "start_phase": "R2"' ', "edit": {"phase_id": "R2", "summary": "s", "ok": true, "committed": true}')"
  ! pick 'o.calls[0].prompt' <<<"$out" | grep -qF 'marked ⏸️ is left as it is' || { echo "quick, named"; return 1; }
  grep -qF 'a phase `R<n>` marked `⏸️`' "$ROOT/skills/workflow-quick/SKILL.md"
}

@test "a finding already decided is left alone when its round runs again" {
  for pair in $PAIRS; do
    s="${pair##*:}"; l="$(tr 'A-Z' 'a-z' <<<"$s")"
    r2="\"$l:read-plan\": {\"ok\": true, \"artifact_path\": \"p\", \"summary\": \"s\", \"phases\": [{\"id\": \"R2\", \"title\": \"Review fixes 2\", \"kind\": \"code\"}]}, \"$l:R2\": {\"phase_id\": \"R2\", \"ok\": true, \"committed\": true, \"summary\": \"s\"}"
    for action in redo continue; do
      out="$(run_stage "${pair%%:*}" "$s" ", \"action\": \"$action\", \"start_phase\": \"R2\"" ", $r2")"
      is "$pair, $action" "$LABELS" "$l:read-plan $l:R2" <<<"$out" || return 1
      pick 'o.calls[1].prompt' <<<"$out" | leaves_decided "$pair, $action" || return 1
    done
    out="$(run_stage "${pair%%:*}" "$s" ', "action": "fix-review", "fix_round": 2, "fix_findings": ["M1. x"]' ", \"$l:R2\": {\"phase_id\": \"R2\", \"ok\": true, \"committed\": true, \"summary\": \"s\"}")"
    ! pick 'o.calls[0].prompt' <<<"$out" | grep -qF 'already decided' || { echo "$pair: the fix round has rules of its own"; return 1; }
  done
  out="$(run_stage quick Edit ', "action": "redo"' ', "edit": {"phase_id": "R2", "summary": "s", "ok": true, "committed": true}')"
  pick 'o.calls[0].prompt' <<<"$out" | leaves_decided quick || return 1
  pick 'o.calls[0].prompt' <<<"$out" | grep -qF 'a phase marked ✅ or ⏭️ has none' || { echo "quick: Edit may take up a skipped phase"; return 1; }
  for p in feature bug refactor test quick; do
    leaves_decided "workflow-$p" <"$ROOT/skills/workflow-$p/SKILL.md" || return 1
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
    pick 'o.calls[1].prompt' <<<"$out" | offers_already_done "$pair" || return 1
    is "$pair" 'o.calls[1].schema.properties.already_done.description.includes("is committed")' true <<<"$out" || return 1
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
  is quick 'o.result.stages[0].summary' 'already done: s' <<<"$out" || return 1
  pick 'o.calls[0].prompt' <<<"$out" | offers_already_done quick || return 1
  out="$(run_stage quick Edit '' ', "edit": {"phase_id": "1", "summary": "s", "ok": true, "committed": true}')"
  is "quick, committed" 'o.result.stages[0].summary' s <<<"$out" || return 1
  out="$(run_stage quick Edit '' ', "edit": {"phase_id": "1", "summary": "s", "ok": false, "committed": false, "already_done": true}')"
  is "quick, red" 'o.result.status' interrupted <<<"$out" || return 1
}

@test "every code stage's skill says the same for Method B" {
  for pair in $PAIRS; do
    f="$ROOT/skills/workflow-${pair%%:*}/SKILL.md"
    for t in 'Under `action=redo` that phase is the only one that runs' 'the plan does not list'; do
      grep -qF -- "$t" "$f" || { echo "workflow-${pair%%:*} does not carry: $t"; return 1; }
    done
  done
  for p in feature bug refactor test quick; do
    for t in '`already_done: true`' 'make no commit' 'shows no uncommitted change in the files of this phase' \
             'When `git status` shows such a change, the phase is finished as usual' 'It gets no `ran:` line' \
             'Under `fix-review` the exception does not hold'; do
      grep -qF -- "$t" "$ROOT/skills/workflow-$p/SKILL.md" || { echo "workflow-$p does not carry: $t"; return 1; }
    done
  done
}
