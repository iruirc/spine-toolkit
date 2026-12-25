#!/usr/bin/env bats
# changed: sweep skills workflows
# The stop after an unattended Plan: a phase that still waits for the owner's answer ends the run
# before the code stage. The Plan returns what waits in waiting_questions, which the schema asks for
# only in auto; the return hands it on with a note readable on its own.

load "$(dirname "$BATS_TEST_FILENAME")/../helpers/run-profile-read"

setup() {
  PROFILES='feature:Execute bug:Fix refactor:Refactor test:Write epic:Execute'
  Q2='[{"id": "Q2", "phase": "Phase 2", "line": 9, "state": "open"}]'
  FORECAST='"run_forecast": {"best": "1h", "worst": "2h", "gates": "1", "confidence": "medium"}'
}

# contract <code stage> <members, leading comma>: a run from Plan to the code stage.
contract() {
  printf '{"task_id": "001", "task_dir": "/p/Tasks/ACTIVE/001-x", "tasks_root": "/p/Tasks", "plugin_root": "/core", "lang": "en", "agents": {"architect":"a","developer":"d","tester":"t","reviewer":"r","refactorer":"f","validator":"v","security":"—","diagnostics":"g","init":"—"}, "scale": "full", "estimation": "off", "plan_check": "off", "start_stage": "Plan", "end_stage": "%s"%s}' "$1" "$2"
}

# plan_reply <profile> [members, leading comma]
plan_reply() {
  local own='"phases": [{"id": "1", "title": "t", "kind": "code"}]'
  [ "$1" != epic ] || own='"branch": "decomposition", "steps": [{"step_id": "1.step", "task_id": "001/1", "task_type": "BUG", "status": "PENDING"}]'
  printf '{"ok": true, "artifact_path": "p", "summary": "s", %s%s}' "$own" "${2:-}"
}

# plan_to_code <profile>:<code stage> <contract members> <plan members> [more replies, leading comma]
# V: next action, waiting_questions, notes, calls of the code stage, the Plan's required fields, labels.
plan_to_code() {
  rp "${1%%:*}" "$(contract "${1##*:}" "$2")" "{\"plan\": $(plan_reply "${1%%:*}" "$3")${4:-}}" \
    'o.result.next_recommended_action' 'JSON.stringify(o.result.waiting_questions || null)' 'o.result.notes' \
    "o.calls.filter((c) => c.phase === '${1##*:}').length" \
    "o.calls.find((c) => c.label === 'plan').schema.required.join(' ')" 'o.calls.map((c) => c.label).join(" ")'
}

@test "auto: a phase that waits for an answer stops the run before the code stage" {
  for p in $PROFILES; do
    plan_to_code "$p" ', "mode": "auto"' ", \"waiting_questions\": $Q2"
    [ "${V[0]}" = ask_user ] || { echo "$p: next is ${V[0]}"; return 1; }
    [ "${V[1]}" = '[{"id":"Q2","phase":"Phase 2","line":9,"state":"open"}]' ] || { echo "$p: waiting_questions is ${V[1]}"; return 1; }
    grep -qF 'Phase 2 waits for the answer to Q2' <<<"${V[2]}" || { echo "$p: the note is ${V[2]}"; return 1; }
    [ "${V[3]}" = 0 ] || { echo "$p: the code stage ran: ${V[5]}"; return 1; }
    grep -qw waiting_questions <<<"${V[4]}" || { echo "$p: the Plan schema does not require the field: ${V[4]}"; return 1; }
  done
}

@test "auto: with nothing waiting the code stage runs" {
  for p in $PROFILES; do
    plan_to_code "$p" ', "mode": "auto"' ', "waiting_questions": []'
    [ "${V[3]}" -gt 0 ] || { echo "$p: the code stage did not run: ${V[5]}"; return 1; }
    [ "${V[1]}" = null ] || { echo "$p: waiting_questions is ${V[1]}"; return 1; }
  done
}

@test "manual: the Plan schema has no such field and the code stage runs" {
  for p in $PROFILES; do
    plan_to_code "$p" ', "mode": "manual"' ''
    [ "${V[3]}" -gt 0 ] || { echo "$p: the code stage did not run: ${V[5]}"; return 1; }
    [ "${V[1]}" = null ] || { echo "$p: waiting_questions is ${V[1]}"; return 1; }
    rp "${p%%:*}" "$(contract "${p##*:}" ', "mode": "manual"')" "{\"plan\": $(plan_reply "${p%%:*}")}" \
      "JSON.stringify(o.calls.find((c) => c.label === 'plan').schema)"
    if grep -qF waiting_questions <<<"${V[0]}"; then echo "$p: the manual Plan schema names waiting_questions"; return 1; fi
  done
}

@test "the note names every phase, and the line of the plan that cannot be read" {
  plan_to_code feature:Execute ', "mode": "auto"' ', "waiting_questions": [
    {"id": "Q3", "phase": "Phase 3", "line": 12, "state": "deferred"},
    {"id": "Q4-Q6", "phase": "Phase 4", "line": 20, "state": "unknown"},
    {"id": null, "phase": null, "line": 31, "state": "unknown"}]'
  for w in 'Phase 3 waits for the answer to Q3, which was deferred' 'Phase 4, line 20 of Plan.md: "Q4-Q6"' 'line 31 of Plan.md names no question'; do
    grep -qF -- "$w" <<<"${V[2]}" || { echo "the note has no '$w': ${V[2]}"; return 1; }
  done
  if grep -qE 'null|undefined' <<<"${V[2]}"; then echo "the note holds an empty value: ${V[2]}"; return 1; fi
}

@test "auto: an answer Plan did not take in stops the run before the code stage" {
  for p in $PROFILES; do
    plan_to_code "$p" ', "mode": "auto"' ', "waiting_questions": [
      {"id": "Q1", "phase": null, "line": 7, "state": "replan"}, {"id": null, "phase": null, "line": 31, "state": "replan"}]'
    [ "${V[0]}" = ask_user ] || { echo "$p: next is ${V[0]}"; return 1; }
    [ "${V[3]}" = 0 ] || { echo "$p: the code stage ran: ${V[5]}"; return 1; }
    for w in "line 7 of Plan.md: the owner's answer to Q1 is not in the plan yet" "line 31 of Plan.md: an owner's answer is not in the plan yet"; do
      grep -qF -- "$w" <<<"${V[2]}" || { echo "$p: the note has no '$w': ${V[2]}"; return 1; }
    done
    rp "${p%%:*}" "$(contract "${p##*:}" ', "mode": "auto"')" "{\"plan\": $(plan_reply "${p%%:*}" ', "waiting_questions": []')}" \
      "o.calls.find((c) => c.label === 'plan').schema.properties.waiting_questions.items.properties.state.enum.join(' ')" \
      "o.calls.find((c) => c.label === 'plan').prompt"
    [ "${V[0]}" = 'open deferred unknown replan' ] || { echo "$p: the states are ${V[0]}"; return 1; }
    grep -qF 'Return every record it still prints, a replan included, in waiting_questions' <<<"${V[1]}" || { echo "$p: the brief leaves replan out"; return 1; }
  done
  for n in feature bug refactor test epic; do
    f="$RP_ROOT/skills/workflow-$n/SKILL.md"
    grep -qF 'state: open | deferred | unknown | replan}' "$f" && ! grep -qF 'without `replan`' "$f" || { echo "workflow-$n leaves replan out"; return 1; }
  done
  grep -qF 'returns every record it still prints, a `replan` included, in `waiting_questions`' "$RP_ROOT/skills/task-documents/SKILL.md"
}

@test "FEATURE: a blocked estimation gate and a waiting question come back in one return" {
  for gate in ", \"estimation_gate\": {\"status\": \"blocked\", \"reason\": \"a pending_user row\"}" ''; do
    rp feature "$(contract Execute ', "mode": "auto", "estimation": "on", "estimation_unit": "agent-run"')" \
      "{\"plan\": $(plan_reply feature "$gate, $FORECAST, \"waiting_questions\": $Q2")}" \
      'o.result.estimation_gate' '(o.result.waiting_questions || [{}])[0].id' 'o.result.notes' 'o.result.next_recommended_action'
    [ "${V[0]}" = blocked ] || { echo "estimation_gate is ${V[0]}"; return 1; }
    [ "${V[1]}" = Q2 ] || { echo "the return lost the question: ${V[1]}"; return 1; }
    grep -qF 'Phase 2 waits for the answer to Q2' <<<"${V[2]}" || { echo "the note is ${V[2]}"; return 1; }
    grep -qF 'estimation gate' <<<"${V[2]}" || { echo "the note lost the gate: ${V[2]}"; return 1; }
    [ "${V[3]}" = ask_user ] || { echo "next is ${V[3]}"; return 1; }
  done
}

@test "the stop comes after the plan's check" {
  for p in $PROFILES; do
    plan_to_code "$p" ', "mode": "auto", "plan_check": "on"' ", \"waiting_questions\": $Q2" ', "artifact:check": {"retelling": [], "unclear": []}'
    [ "${V[5]}" = 'plan artifact:check' ] || { echo "$p: the calls are ${V[5]}"; return 1; }
    [ "${V[0]}" = ask_user ] || { echo "$p: next is ${V[0]}"; return 1; }
  done
}

@test "EPIC: the stop holds after a retype, and a pure-research Plan has nothing to hold" {
  rp epic "$(contract Execute ', "mode": "auto"')" \
    "{\"plan\": {\"ok\": true, \"artifact_path\": \"p\", \"summary\": \"s\", \"branch\": \"decomposition\", \"steps\": [{\"step_id\": \"1.step\", \"task_id\": \"001/1\", \"task_type\": \"QUICK\", \"status\": \"PENDING\"}], \"waiting_questions\": $Q2},
      \"plan:retype\": {\"ok\": true, \"branch\": \"decomposition\", \"steps\": [{\"step_id\": \"1.step\", \"task_id\": \"001/1\", \"task_type\": \"BUG\", \"status\": \"PENDING\"}]}}" \
    'o.calls.map((c) => c.label).join(" ")' '(o.result.waiting_questions || [{}])[0].id' 'o.result.branch' \
    'JSON.stringify(["completed_steps", "skipped_steps", "failed_steps", "pending_steps"].map((k) => o.result[k] ?? null))'
  [ "${V[0]}" = 'plan plan:retype' ] || { echo "the calls are ${V[0]}"; return 1; }
  [ "${V[1]}" = Q2 ] || { echo "waiting: ${V[1]}"; return 1; }
  [ "${V[2]}" = decomposition ] || { echo "branch is ${V[2]}"; return 1; }
  [ "${V[3]}" = '[[],[],[],[]]' ] || { echo "the step lists are ${V[3]}"; return 1; }
  rp epic "$(contract Execute ', "mode": "auto"')" \
    "{\"plan\": {\"ok\": true, \"artifact_path\": \"p\", \"summary\": \"s\", \"branch\": \"pure_research\", \"steps\": [], \"waiting_questions\": $Q2}}" \
    'JSON.stringify(o.result.waiting_questions || null)' 'o.result.next_recommended_action'
  [ "${V[0]}" = null ] || { echo "pure research: waiting_questions is ${V[0]}"; return 1; }
  [ "${V[1]}" = continue ] || { echo "pure research: next is ${V[1]}"; return 1; }
}
