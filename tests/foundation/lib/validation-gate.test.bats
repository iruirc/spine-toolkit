#!/usr/bin/env bats
# changed: sweep workflows
# What the Validation gate lets through: PASSED and PASSED_WITH_FLAKES go on to Review in every
# ranged profile and in the epic, FAILED and FLAKY still stop — driven through the scripts with
# stubbed agents.

load "$(dirname "$BATS_TEST_FILENAME")/../helpers/run-profile-read"

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  RANGED="bug feature refactor test quick"
  AGENTS='{"architect":"a","developer":"d","tester":"t","reviewer":"r","refactorer":"f","validator":"v","security":"—","diagnostics":"g","init":"—"}'
  FLAKE='{"repository": ".", "module": "Core", "test": "CoreTests.testClock", "outcome": "flaky", "entry": "—"}'
  KNOWN='{"repository": ".", "module": "Core", "test": "CoreTests.testOld", "outcome": "known", "entry": "KF-1"}'
  FLAKES1='"outside_failures": ['"$FLAKE"']'
  FLAKES2='"outside_failures": ['"$FLAKE"', '"$FLAKE"', '"$KNOWN"']'
  APPROVED='{"review_status": "APPROVED", "artifact_path": "r", "summary": "s"}'
}

contract() { # $1 start stage
  printf '{"task_id": "001", "task_dir": "/p/Tasks/ACTIVE/001-x", "tasks_root": "/p/Tasks", "plugin_root": "/core", "lang": "en", "agents": %s, "start_stage": "%s", "stage_scope": "forward"}' "$AGENTS" "$1"
}

# validation_reply <status> <extra members, leading comma>
validation_reply() {
  printf '{"validation_status": "%s", "artifact_path": "v", "summary": "s", "reproduction_status": "fixed"%s}' "$1" "$2"
}

# gate <profile> <status> <extra members>: the labels dispatched and the notes of the run.
gate() {
  rp "$1" "$(contract Validation)" "{\"validation\": $(validation_reply "$2" "$3"), \"review\": $APPROVED}" \
    'o.calls.map((c) => c.label).join(" ")' 'o.result.notes' 'o.result.next_recommended_action'
}

@test "PASSED_WITH_FLAKES goes on to Review in every ranged profile" {
  for p in $RANGED; do
    gate "$p" PASSED_WITH_FLAKES ", $FLAKES1"
    grep -qw review <<<"${V[0]}" || { echo "profile-$p: Review did not run: ${V[0]}"; return 1; }
    grep -qF 'Validation passed with 1 flake(s) outside the task.' <<<"${V[1]}" || { echo "profile-$p: no flake note: ${V[1]}"; return 1; }
    if grep -qF 'Review and Done were not run' <<<"${V[1]}"; then echo "profile-$p: stopped: ${V[1]}"; return 1; fi
  done
}

@test "the flake note counts only the flaky rows of outside_failures" {
  for p in $RANGED; do
    gate "$p" PASSED_WITH_FLAKES ", $FLAKES2"
    grep -qF 'Validation passed with 2 flake(s) outside the task.' <<<"${V[1]}" || { echo "profile-$p: ${V[1]}"; return 1; }
  done
}

@test "a plain PASSED goes on to Review and carries no flake note" {
  for p in $RANGED; do
    gate "$p" PASSED ''
    grep -qw review <<<"${V[0]}" || { echo "profile-$p: Review did not run"; return 1; }
    if grep -qF 'flake(s)' <<<"${V[1]}"; then echo "profile-$p: a flake note on PASSED: ${V[1]}"; return 1; fi
  done
}

@test "FAILED and FLAKY still stop before Review" {
  for p in $RANGED; do
    for s in FAILED FLAKY; do
      gate "$p" "$s" ", $FLAKES1"
      if grep -qwE 'review|done' <<<"${V[0]}"; then echo "profile-$p: $s went on: ${V[0]}"; return 1; fi
      grep -qF "Validation returned $s" <<<"${V[1]}" || { echo "profile-$p: $s left no stop note: ${V[1]}"; return 1; }
      [ "${V[2]}" = ask_user ] || { echo "profile-$p: $s did not ask the user: ${V[2]}"; return 1; }
    done
  done
}

@test "the workflow result carries outside_failures and known_failures_cleared after Validation" {
  CLEARED='"known_failures_cleared": ["KF-2"]'
  for p in $RANGED; do
    for s in PASSED_WITH_FLAKES FAILED; do
      rp "$p" "$(contract Validation)" "{\"validation\": $(validation_reply "$s" ", $FLAKES2, $CLEARED"), \"review\": $APPROVED}" \
        'o.result.outside_failures.map((f) => f.outcome).join(" ")' 'o.result.known_failures_cleared.join(" ")' 'o.result.validation_status'
      [ "${V[0]}" = 'flaky flaky known' ] || { echo "profile-$p $s: outside_failures: ${V[0]}"; return 1; }
      [ "${V[1]}" = KF-2 ] || { echo "profile-$p $s: known_failures_cleared: ${V[1]}"; return 1; }
      [ "${V[2]}" = "$s" ] || { echo "profile-$p $s: validation_status: ${V[2]}"; return 1; }
    done
  done
}

@test "a TEST run passes with flakes and stops on FLAKY, though both are unstable" {
  gate test PASSED_WITH_FLAKES ", $FLAKES1"
  grep -qw review <<<"${V[0]}" || { echo "PASSED_WITH_FLAKES stopped TEST: ${V[0]}"; return 1; }
  gate test FLAKY ''
  if grep -qw review <<<"${V[0]}"; then echo "FLAKY went on to Review"; return 1; fi
  grep -qF 'Validation returned FLAKY' <<<"${V[1]}" || { echo "${V[1]}"; return 1; }
}

@test "a BUG Validation with flakes still stops on a replay that did not pass" {
  rp bug "$(contract Validation)" "{\"validation\": $(validation_reply PASSED_WITH_FLAKES ", $FLAKES1" | sed 's/"fixed"/"still-reproduces"/'), \"review\": $APPROVED}" \
    'o.calls.map((c) => c.label).join(" ")' 'o.result.notes' 'o.result.next_recommended_action'
  if grep -qw review <<<"${V[0]}"; then echo "a replay that still reproduces went on: ${V[0]}"; return 1; fi
  grep -qF 'reproduction_status still-reproduces' <<<"${V[1]}" || { echo "${V[1]}"; return 1; }
  [ "${V[2]}" = ask_user ] || { echo "${V[2]}"; return 1; }
}

@test "a BUG Validation with flakes and a deferred replay goes on" {
  gate bug PASSED_WITH_FLAKES ", $FLAKES1, \"reproduction_status\": \"deferred-manual\""
  grep -qw review <<<"${V[0]}" || { echo "${V[0]}"; return 1; }
}

# ── what the owner can agree to ─────────────────────────────────────────────

@test "a FAILED that carries known_inside, rerun_with and repeatable stops before Review and returns them" {
  EXTRA='"known_inside": [{"repository": ".", "module": "Core", "test": "CoreTests.testClock", "entry": "KF-1", "outcome": "ask", "message": "timed out"}], "rerun_with": {"repository": ".", "module": "Core", "how": "one at a time", "why": "the load"}, "repeatable": true'
  for p in $RANGED; do
    rp "$p" "$(contract Validation)" "{\"validation\": $(validation_reply FAILED ", $EXTRA"), \"review\": $APPROVED}" \
      'o.calls.map((c) => c.label).join(" ")' 'JSON.stringify([o.result.known_inside, o.result.rerun_with, o.result.repeatable])'
    if grep -qwE 'review|done' <<<"${V[0]}"; then echo "profile-$p went on: ${V[0]}"; return 1; fi
    [ "${V[1]}" = '[[{"repository":".","module":"Core","test":"CoreTests.testClock","entry":"KF-1","outcome":"ask","message":"timed out"}],{"repository":".","module":"Core","how":"one at a time","why":"the load"},true]' ] \
      || { echo "profile-$p: ${V[1]}"; return 1; }
  done
}

@test "a Validation reply without the three fields gives an empty list, null and false" {
  for p in $RANGED; do
    for s in PASSED FAILED; do
      rp "$p" "$(contract Validation)" "{\"validation\": $(validation_reply "$s" ''), \"review\": $APPROVED}" \
        'JSON.stringify([o.result.known_inside, o.result.rerun_with, o.result.repeatable])'
      [ "${V[0]}" = '[[],null,false]' ] || { echo "profile-$p $s: ${V[0]}"; return 1; }
    done
  done
}

@test "rerun_with and repeatable come out of a FAILED only" {
  EXTRA='"rerun_with": {"repository": ".", "module": "Core", "how": "one at a time", "why": "the load"}, "repeatable": true'
  for p in $RANGED; do
    for s in PASSED PASSED_WITH_FLAKES FLAKY; do
      rp "$p" "$(contract Validation)" "{\"validation\": $(validation_reply "$s" ", $EXTRA"), \"review\": $APPROVED}" \
        'JSON.stringify([o.result.rerun_with, o.result.repeatable])'
      [ "${V[0]}" = '[null,false]' ] || { echo "profile-$p $s: ${V[0]}"; return 1; }
    done
  done
}

@test "the Validation schema types what the owner can agree to" {
  for p in $RANGED; do
    rp "$p" "$(contract Validation)" '{}' 'const s = o.calls[0].schema; const k = s.properties.known_inside.items, r = s.properties.rerun_with; JSON.stringify([k.properties.outcome.enum, k.required, r.required, s.properties.repeatable.type, s.required.some((f) => ["known_inside", "rerun_with", "repeatable"].includes(f))])'
    [ "${V[0]}" = '[["known","ask","accepted"],["repository","module","test","entry","outcome","message"],["repository","module","how","why"],"boolean",false]' ] \
      || { echo "profile-$p: ${V[0]}"; return 1; }
  done
}

# The n-th fenced block of the convention's ## Validation the owner agreed to, its placeholders
# filled from "name=value" arguments. A missing block prints a line no brief carries.
consent_block() { # $1 index, then name=value
  awk '/^## Validation the owner agreed to$/{f=1;next} f&&/^## /{exit} f' "$ROOT/conventions/stage-dispatch.md" \
    | awk -v n="$1" '/^```/{i++;next} i==2*n-1' \
    | python3 -c '
import sys
s = sys.stdin.read().rstrip("\n")
for a in sys.argv[1:]:
    k, v = a.split("=", 1)
    s = s.replace("{" + k + "}", v)
print(s or "(the convention has no such block)")' "${@:2}"
}

# stage_contract <profile> <stage> <extra members, leading comma>: one stage alone.
stage_contract() {
  printf '{"task_id": "001", "task_dir": "/p/Tasks/ACTIVE/001-x", "tasks_root": "/p/Tasks", "plugin_root": "/core", "lang": "en", "agents": %s, "start_stage": "%s", "stage_scope": "single", "done_review_status": "APPROVED", "manual_checks_pass": "end"%s}' "$AGENTS" "$1" "$2"
}

CONSENT=', "validation_accepted": {"failures": [{"repository": ".", "module": "Core", "test": "CoreTests.testClock", "entry": "KF-1", "message": "timed\n out"}, {"repository": ".", "module": "Net", "test": "NetTests.testPing", "entry": "KF-2", "message": "no reply"}, {"module": "Bad"}, null], "rerun": [{"repository": "Packages/UI", "module": "UI", "how": "one test at a time", "why": "the load"}, {"module": "Bad"}]}'

@test "the Validation brief holds each consent in the convention's words, on one line, and no malformed one" {
  one="$(consent_block 1 'test=CoreTests.testClock' module=Core entry=KF-1 'message=timed out')"
  two="$(consent_block 1 'test=NetTests.testPing' module=Net entry=KF-2 'message=no reply')"
  way="$(consent_block 2 module=UI repository=Packages/UI 'how=one test at a time')"
  [[ "$way" == *'## Verdict'*'**Could not run:** Packages/UI UI — one test at a time — <why>'* ]] \
    || { echo "the convention does not say what a way that cannot be run leaves: $way"; return 1; }
  for p in $RANGED; do
    rp "$p" "$(stage_contract Validation "$CONSENT")" '{}' 'o.calls[0].prompt'
    for w in "$one" "$two" "$way"; do
      grep -qxF -- "$w" <<<"${V[0]}" || { echo "profile-$p: the brief lost: $w"; return 1; }
    done
    [ "$(grep -c "^Owner's consent" <<<"${V[0]}")" -eq 3 ] || { echo "profile-$p: a malformed consent reached the brief"; return 1; }
  done
}

@test "a consent changes only the Validation brief, and an empty one changes none" {
  EMPTY=', "validation_accepted": {"failures": [], "rerun": []}'
  BAD=', "validation_accepted": {"failures": [null, {"test": "x"}], "rerun": "x"}'
  for p in $RANGED research review epic; do
    stages="$(sed -n "s/^const ORDER = \[\(.*\)\].*/\1/p" "$ROOT/workflows/profile-$p.js" | tr -d "',")"
    [ -n "$stages" ] || { echo "profile-$p: no ORDER"; return 1; }
    for st in $stages; do
      js='JSON.stringify(o.calls.map((c) => c.prompt || JSON.stringify(c.args)))'
      rp "$p" "$(stage_contract "$st" '')" '{}' "$js"; plain="${V[0]}"
      [ "$plain" != '[]' ] || { echo "profile-$p $st dispatched nothing"; return 1; }
      rp "$p" "$(stage_contract "$st" "$EMPTY")" '{}' "$js"
      [ "${V[0]}" = "$plain" ] || { echo "profile-$p $st: an empty consent changed the brief"; return 1; }
      if [ "$st" = Validation ]; then
        rp "$p" "$(stage_contract "$st" "$BAD")" '{}' "$js"
      else
        rp "$p" "$(stage_contract "$st" "$CONSENT")" '{}' "$js"
      fi
      [ "${V[0]}" = "$plain" ] || { echo "profile-$p $st: the brief changed"; return 1; }
    done
  done
}

@test "the Validation brief points at the inside rule and ties the failed tips to repeatable" {
  for p in $RANGED; do
    rp "$p" "$(stage_contract Validation '')" '{}' 'o.calls[0].prompt'
    for t in '### Known failures inside the task' '## Known inside the task' 'known_inside' 'rerun_with' \
      'on FAILED with repeatable true, run "/core/scripts/task-ranges.sh" tips /p/Tasks/ACTIVE/001-x --kind failed' \
      'on any other FAILED and on FLAKY write none'; do
      grep -qF -- "$t" <<<"${V[0]}" || { echo "profile-$p: the brief does not say: $t"; return 1; }
    done
  done
}

@test "the Review brief checks the accepted and the known rows, and a failed check blocks" {
  for p in $RANGED; do
    rp "$p" "$(stage_contract Review '')" '{}' 'o.calls[0].prompt'
    row="$(grep -oE 'Check each row of ## Known inside the task.*Re-running a test' <<<"${V[0]}")"
    for t in '### Known failures inside the task' 'an accepted row' 'the cause of the instability' 'a known row' \
      'is there and green' 'a Major finding and goes into blocking_findings' \
      'a module ran in a way the owner agreed to' '/p/Tasks/ACTIVE/001-x/_archive/' 'one it explains is a Major finding'; do
      grep -qF -- "$t" <<<"$row" || { echo "profile-$p: the Review brief does not say: $t"; return 1; }
    done
  done
}

# ── the epic ────────────────────────────────────────────────────────────────

epic_contract() { # $1 start stage
  printf '{"task_id": "050", "task_dir": "/p/Tasks/ACTIVE/050-e", "tasks_root": "/p/Tasks", "plugin_root": "/core", "lang": "en", "mode": "auto", "agents": %s, "start_stage": "%s", "stage_scope": "forward", "manual_checks_pass": "end"}' "$AGENTS" "$1"
}

epic() { node "$ROOT/tests/foundation/helpers/run-profile.js" "$ROOT/workflows/profile-epic.js" "$1" "$2"; }

@test "an epic step that passed with flakes is not a failed step" {
  steps='"execute:read-steps": {"ok": true, "branch": "decomposition", "steps": [{"step_id": "1.step", "task_id": "050.1", "task_type": "FEATURE", "status": "PENDING"}]}'
  out="$(epic "$(epic_contract Execute)" "{$steps, \"workflow:spine-toolkit:profile-feature\": {\"status\": \"ok\", \"next_recommended_action\": \"stop\", \"validation_status\": \"PASSED_WITH_FLAKES\", $FLAKES2, \"review_status\": \"APPROVED\"}}")"
  node -e 'const o = JSON.parse(process.argv[1]); const r = o.result
    if (r.failed_steps.length || r.completed_steps.map((s) => s.step_id).join() !== "1.step" || !o.calls.some((c) => c.label === "execute:tick:1.step")) { console.log(JSON.stringify(r)); process.exit(1) }
    if (!r.notes.includes("step 1.step: Validation passed with 2 flake(s) outside the task.")) { console.log("no step flake note: " + r.notes); process.exit(1) }' "$out"
}

@test "an epic step that ended FLAKY is still a failed step" {
  steps='"execute:read-steps": {"ok": true, "branch": "decomposition", "steps": [{"step_id": "1.step", "task_id": "050.1", "task_type": "FEATURE", "status": "PENDING"}]}'
  out="$(epic "$(epic_contract Execute)" "{$steps, \"workflow:spine-toolkit:profile-feature\": {\"status\": \"ok\", \"next_recommended_action\": \"ask_user\", \"validation_status\": \"FLAKY\"}}")"
  node -e 'const o = JSON.parse(process.argv[1]); const r = o.result
    if (r.completed_steps.length || r.failed_steps.length !== 1 || !r.failed_steps[0].error_reason.startsWith("FLAKY")) { console.log(JSON.stringify(r)); process.exit(1) }' "$out"
}

@test "Acceptance passes with flakes and goes on to Done" {
  steps='"execute:read-steps": {"ok": true, "branch": "decomposition", "steps": [{"step_id": "1.step", "task_id": "050.1", "task_type": "FEATURE", "status": "DONE"}]}'
  acc='"acceptance": {"validation_status": "PASSED_WITH_FLAKES", "artifact_path": "v", "manual_checks": [], "agent_verdicts": 0, "summary": "s"}'
  out="$(epic "$(epic_contract Execute)" "{$steps, $acc, \"done:read-branch\": {\"branch\": \"decomposition\"}}")"
  node -e 'const o = JSON.parse(process.argv[1]); const r = o.result
    if (!o.calls.some((c) => c.label === "done") || r.notes.includes("Done was not run")) { console.log(JSON.stringify(r)); process.exit(1) }' "$out"
  acc='"acceptance": {"validation_status": "FLAKY", "artifact_path": "v", "manual_checks": [], "agent_verdicts": 0, "summary": "s"}'
  out="$(epic "$(epic_contract Execute)" "{$steps, $acc}")"
  node -e 'const o = JSON.parse(process.argv[1]); const r = o.result
    if (o.calls.some((c) => c.label === "done") || !r.notes.includes("Acceptance returned FLAKY")) { console.log(JSON.stringify(r)); process.exit(1) }' "$out"
}

@test "the Acceptance schema and brief take PASSED_WITH_FLAKES as passed" {
  rp epic "$(epic_contract Acceptance)" '{}' \
    'o.calls[0].schema.properties.validation_status.enum.join(" ")' \
    '(o.calls[0].prompt.match(/already carries the line [^,]*/) || [""])[0]' \
    'o.calls[0].prompt'
  [ "${V[0]}" = 'PASSED PASSED_WITH_FLAKES FAILED FLAKY' ] || { echo "enum: ${V[0]}"; return 1; }
  for f in 'already carries the line [VALIDATION_STATUS] = PASSED or [VALIDATION_STATUS] = PASSED_WITH_FLAKES' \
           'return already_passed true, validation_status as that line says' \
           'A status FAILED or FLAKY there means the earlier pass did not complete' \
           '[VALIDATION_STATUS] = PASSED | PASSED_WITH_FLAKES | FAILED | FLAKY' \
           'This pass runs no regression, so it never writes PASSED_WITH_FLAKES itself'; do
    grep -qF -- "$f" <<<"${V[2]}" || { echo "the Acceptance brief lost: $f"; return 1; }
  done
}

# ── the schema ──────────────────────────────────────────────────────────────

@test "the Validation schema carries the new status and fields" {
  for p in $RANGED research review epic; do
    f="$ROOT/workflows/profile-$p.js"
    grep -qF "enum: ['PASSED', 'PASSED_WITH_FLAKES', 'FAILED', 'FLAKY']" "$f" || { echo "profile-$p: the status enum"; return 1; }
    for k in 'outside_failures' "enum: ['known', 'flaky', 'red']" 'known_failures_cleared'; do
      grep -qF -- "$k" "$f" || { echo "profile-$p: lost $k"; return 1; }
    done
  done
}

@test "the gate is one function in the prelude, and no profile still compares with PASSED" {
  grep -qF "const passed = (status) => status === 'PASSED' || status === 'PASSED_WITH_FLAKES'" "$ROOT/workflow-src/prelude.js" || { echo "no passed() in the prelude"; return 1; }
  for p in $RANGED; do
    if grep -qF "validation_status !== 'PASSED'" "$ROOT/workflows/profile-$p.js"; then echo "profile-$p: the gate still compares with PASSED"; return 1; fi
  done
  if grep -qF "acceptance.validation_status !== 'PASSED'" "$ROOT/workflows/profile-epic.js"; then echo "epic: Acceptance still compares with PASSED"; return 1; fi
}
