#!/usr/bin/env bats
# changed: sweep workflows
# An epic's walk goes by a list made before its first step. A repeated Plan can add a step after that,
# so the list is made anew after such a Plan, and the step folders are read once more before the epic
# goes to Acceptance or Done (skills/orchestrator/references/epic.md, Dispatch).

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  OPEN="$ROOT/scripts/epic-open-steps.sh"
  EPIC="$BATS_TEST_TMPDIR/050-epic"
  mkdir -p "$EPIC"
  printf '# Epic\n' >"$EPIC/Task.md"
}

# step <path under the epic> [<Task.md line>...]
step() {
  local rel="$1"; shift
  mkdir -p "$EPIC/$rel"
  printf '%s\n' '# Step' "$@" >"$EPIC/$rel/Task.md"
}

has() {
  local text="$1" t; shift
  for t in "$@"; do grep -qF -- "$t" <<<"$text" || { echo "not there: $t"; return 1; }; done
}

@test "an epic whose steps are closed or put off prints nothing" {
  step 1.step '[STATUS] = [DONE]             # PENDING | IN_PROGRESS'
  step 2.step '[STATUS] = [SKIPPED]'
  step 3.step '[STATUS] = [DEFERRED]'
  step 4.step '[STATUS] = [BLOCKED]'
  run --separate-stderr "$OPEN" "$EPIC"
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "steps still to run are printed with their status, numbers by value and names after" {
  step address-form.step '[STATUS] = [PENDING]'
  step 10.step '[STATUS] = [IN_PROGRESS]'
  step 9.step '[STATUS] = [PENDING]'
  step 1.step '[STATUS] = [DONE]'
  run --separate-stderr "$OPEN" "$EPIC"
  [ "$status" -eq 1 ]
  [ "$output" = "$(printf '9.step\tPENDING\n10.step\tIN_PROGRESS\naddress-form.step\tPENDING')" ]
}

@test "a step with no status of its own, or no Task.md, is open" {
  step 1.step '# [STATUS] = [DONE]'
  mkdir -p "$EPIC/2.step"
  run --separate-stderr "$OPEN" "$EPIC"
  [ "$status" -eq 1 ]
  [ "$output" = "$(printf '1.step\tunset\n2.step\tunset')" ]
}

@test "the older spellings of an open status are printed as the current ones" {
  step 1.step '[STATUS] = [TODO]'
  step 2.step '[STATUS] = [ACTIVE]'
  run --separate-stderr "$OPEN" "$EPIC"
  [ "$status" -eq 1 ]
  [ "$output" = "$(printf '1.step\tPENDING\n2.step\tIN_PROGRESS')" ]
}

@test "a nested epic's own steps are not this epic's" {
  step 1.step '[STATUS] = [DONE]'
  step 1.step/1.step '[STATUS] = [PENDING]'
  run --separate-stderr "$OPEN" "$EPIC"
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "a wrong call is exit 2 with a reason, never an empty list" {
  run --separate-stderr "$OPEN"
  [ "$status" -eq 2 ] && [ -z "$output" ] && has "$stderr" 'usage'
  run --separate-stderr "$OPEN" "$BATS_TEST_TMPDIR/none"
  [ "$status" -eq 2 ] && [ -z "$output" ] && has "$stderr" 'no Task.md'
}

@test "Execute dispatched again in manual hands back the added step and no closed one" {
  agents='{"architect":"a","developer":"d","tester":"t","reviewer":"r","refactorer":"f","validator":"v","security":"—","diagnostics":"g","init":"—"}'
  contract='{"task_id": "050", "task_dir": "/p/Tasks/ACTIVE/050-e", "tasks_root": "/p/Tasks", "plugin_root": "/core", "lang": "en", "mode": "manual", "agents": '"$agents"', "start_stage": "Execute", "stage_scope": "single"}'
  steps='{"execute:read-steps": {"ok": true, "branch": "decomposition", "steps": [
    {"step_id": "1.step", "task_id": "050.1", "task_type": "BUG", "status": "DONE"},
    {"step_id": "2.step", "task_id": "050.2", "task_type": "BUG", "status": "SKIPPED"},
    {"step_id": "3.step", "task_id": "050.3", "task_type": "BUG", "status": "PENDING"},
    {"step_id": "4.step", "task_id": "050.4", "task_type": "BUG", "status": "PENDING"}]}}'
  out="$(node "$ROOT/tests/foundation/helpers/run-profile.js" "$ROOT/workflows/profile-epic.js" "$contract" "$steps")"
  node -e 'const r = JSON.parse(process.argv[1]).result
    if (r.pending_steps.map((s) => s.step_id).join() !== "3.step,4.step") { console.log(JSON.stringify(r)); process.exit(1) }' "$out"
}

@test "after a repeated epic Plan the walk starts from a new list, not from the held step" {
  rule="$(grep -F -- '- **When everything is answered.**' "$ROOT/skills/orchestrator/SKILL.md")"
  has "$rule" 'pending step' "**The epic's plan ran again.**"
  para="$(grep -F "**The epic's plan ran again.**" "$ROOT/skills/orchestrator/references/epic.md")"
  has "$para" '`Execute`' '`stage_scope=single`' '`pending_steps`' 'dropped' 'asked the step question again'
}

@test "the step folders are read before Acceptance and Done, and the walk cannot go in circles" {
  epic="$ROOT/skills/orchestrator/references/epic.md"
  has "$(grep '^EPIC returns more:' "$epic")" '**Before the epic closes.**'
  para="$(awk '/^\*\*Before the epic closes\.\*\*/{on=1} on&&/^## /{exit} on' "$epic")"
  has "$para" 'scripts/epic-open-steps.sh' 'exit 0' 'exit 1' 'exit 2' '`Execute`' '`epic_steps_open`' 'already dispatched in this walk'
  has "$(grep -F 'An EPIC always returns its steps as `pending_steps`' "$ROOT/runtimes/codex-cli.md")" '**Before the epic closes.**'
  for lang in en ru; do
    has "$(sed -n '/^## epic_steps_open$/,/^## /p' "$ROOT/skills/orchestrator/locales/$lang.md")" '{epic_id}' '{steps}'
  done
}
