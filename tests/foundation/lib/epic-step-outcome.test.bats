#!/usr/bin/env bats
# changed: sweep workflows
# A pushed step counts as done only when its own run reached the end: a profile hands a verdict it
# cannot act on back as status ok with ask_user, and the walk must not build on it.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  AGENTS='{"architect":"a","developer":"d","tester":"t","reviewer":"r","refactorer":"f","validator":"v","security":"—","diagnostics":"g","init":"—"}'
  CONTRACT='{"task_id": "050", "task_dir": "/p/Tasks/ACTIVE/050-e", "tasks_root": "/p/Tasks", "plugin_root": "/core", "lang": "en", "mode": "auto", "agents": '"$AGENTS"', "start_stage": "Execute", "stage_scope": "single"}'
  STEPS='"execute:read-steps": {"ok": true, "branch": "decomposition", "steps": [{"step_id": "1.step", "task_id": "050.1", "task_type": "BUG", "status": "PENDING"}, {"step_id": "2.step", "task_id": "050.2", "task_type": "REVIEW", "status": "PENDING"}]}'
}

walk() { node "$ROOT/tests/foundation/helpers/run-profile.js" "$ROOT/workflows/profile-epic.js" "$CONTRACT" "{$STEPS, $1}"; }

# The first step failed with the given reason, the second is pending, nothing was ticked.
failed_first() {
  node -e 'const o = JSON.parse(process.argv[1]); const r = o.result
    if (r.completed_steps.length || r.failed_steps.length !== 1 || !r.failed_steps[0].error_reason.includes(process.argv[2]) || r.pending_steps.map((s) => s.step_id).join() !== "2.step" || o.calls.some((c) => /^execute:tick/.test(c.label))) { console.log(JSON.stringify(o)); process.exit(1) }' "$1" "$2"
}

@test "a step whose Validation failed is not done" {
  out="$(walk '"workflow:spine-toolkit:profile-bug": {"status": "ok", "next_recommended_action": "ask_user", "validation_status": "FAILED", "notes": "Validation returned FAILED"}')"
  failed_first "$out" 'Validation returned FAILED'
}

@test "a step whose Review requested changes is not done" {
  out="$(walk '"workflow:spine-toolkit:profile-bug": {"status": "ok", "next_recommended_action": "ask_user", "validation_status": "PASSED", "review_status": "CHANGES_REQUESTED", "notes": "Review requested changes"}')"
  failed_first "$out" 'Review requested changes'
}

@test "a step that stopped on any other question is not done" {
  out="$(walk '"workflow:spine-toolkit:profile-bug": {"status": "ok", "next_recommended_action": "ask_user", "reproducible": "no", "notes": "The bug could not be reproduced"}')"
  failed_first "$out" 'The bug could not be reproduced'
}

@test "a REVIEW step that requested changes stops the walk although its run ended" {
  out="$(walk '"workflow:spine-toolkit:profile-bug": {"status": "ok", "next_recommended_action": "stop", "validation_status": "PASSED", "review_status": "APPROVED"}, "workflow:spine-toolkit:profile-review": {"status": "ok", "next_recommended_action": "stop", "review_status": "CHANGES_REQUESTED", "action_taken": "recorded-awaiting-changes"}')"
  node -e 'const o = JSON.parse(process.argv[1]); const r = o.result
    if (r.completed_steps.map((s) => s.step_id).join() !== "1.step" || r.failed_steps.map((s) => s.step_id).join() !== "2.step" || !/CHANGES_REQUESTED/.test(r.failed_steps[0].error_reason) || o.calls.some((c) => c.label === "execute:tick:2.step")) { console.log(JSON.stringify(o)); process.exit(1) }' "$out"
}

@test "a step that ran to the end is done and ticked" {
  out="$(walk '"workflow:spine-toolkit:profile-bug": {"status": "ok", "next_recommended_action": "stop", "validation_status": "PASSED", "review_status": "APPROVED"}, "workflow:spine-toolkit:profile-review": {"status": "ok", "next_recommended_action": "stop", "review_status": "APPROVED", "action_taken": "moved-to-done"}')"
  node -e 'const o = JSON.parse(process.argv[1]); const r = o.result
    if (r.completed_steps.length !== 2 || r.failed_steps.length || !o.calls.some((c) => c.label === "execute:tick:2.step")) { console.log(JSON.stringify(o)); process.exit(1) }' "$out"
}

@test "Method B stops on a step that did not reach its end" {
  grep -qF 'If the step returned `status=ok` with `next_recommended_action=ask_user`, or with a `validation_status` other than `PASSED` or `PASSED_WITH_FLAKES`, or a `review_status` other than `APPROVED`' "$ROOT/skills/workflow-epic/SKILL.md" \
    || { echo "Method B counts an unfinished step as done"; return 1; }
}

# The steps of one test, each as [step_id, task_type, extra fields].
steps_of() {
  node -e 'const rows = JSON.parse(process.argv[1]); console.log("\"execute:read-steps\": " + JSON.stringify({ ok: true, branch: "decomposition", steps: rows.map(([id, type, extra], i) => ({ step_id: id, task_id: "050." + (i + 1), task_type: type, status: "PENDING", ...(extra || {}) })) }))' "$1"
}

BUG_OK='"workflow:spine-toolkit:profile-bug": {"status": "ok", "next_recommended_action": "stop", "validation_status": "PASSED", "review_status": "APPROVED"}'

@test "a step that declares manual is handed back with the steps after it" {
  STEPS="$(steps_of '[["1.step","BUG"],["2.step","BUG",{"mode":"manual"}],["3.step","REVIEW"]]')"
  out="$(walk "$BUG_OK")"
  node -e 'const o = JSON.parse(process.argv[1]); const r = o.result
    const bug = o.calls.filter((c) => c.label.startsWith("workflow:spine-toolkit:profile-bug")).length
    if (r.completed_steps.map((s) => s.step_id).join() !== "1.step" || r.pending_steps.map((s) => s.step_id).join() !== "2.step,3.step" || bug !== 1 || o.calls.some((c) => c.label === "done") || !/2\.step declares its own \[WORKFLOW_MODE\] = manual/.test(r.notes)) { console.log(JSON.stringify(o)); process.exit(1) }' "$out"
}

@test "a step that declares auto under a manual epic still goes by pull" {
  CONTRACT="${CONTRACT/\"mode\": \"auto\"/\"mode\": \"manual\"}"
  STEPS="$(steps_of '[["1.step","BUG",{"mode":"auto"}],["2.step","REVIEW"]]')"
  out="$(walk "$BUG_OK")"
  node -e 'const o = JSON.parse(process.argv[1]); const r = o.result
    if (r.completed_steps.length || r.pending_steps.map((s) => s.step_id).join() !== "1.step,2.step" || o.calls.some((c) => c.label.startsWith("workflow:"))) { console.log(JSON.stringify(o)); process.exit(1) }' "$out"
}

@test "an unfinished walk says how far it got" {
  CONTRACT="${CONTRACT/\"stage_scope\": \"single\"/\"stage_scope\": \"all\"}"
  STEPS="$(steps_of '[["1.step","BUG"],["2.step","BUG"],["3.step","BUG",{"mode":"manual"}],["4.step","BUG"],["5.step","BUG"]]')"
  out="$(walk "$BUG_OK")"
  node -e 'const o = JSON.parse(process.argv[1]); const notes = o.result.notes
    if (!notes.includes("2 of 5 steps complete") || !notes.includes("3.step, 4.step, 5.step") || o.calls.some((c) => c.label === "done")) { console.log(JSON.stringify(o)); process.exit(1) }' "$out"
}

@test "a collective pass that makes a bug step says the bug step waits, not that Done waits for the walk" {
  contract='{"task_id": "050", "task_dir": "/p/Tasks/ACTIVE/050-e", "tasks_root": "/p/Tasks", "plugin_root": "/core", "lang": "en", "mode": "auto", "agents": '"$AGENTS"', "start_stage": "Done", "stage_scope": "forward", "manual_checks_pass": "end"}'
  replies='"done:read-branch": {"branch": "decomposition"}, "done:acceptance-marks": {"pass_file": true, "unmarked": [], "fails": [{"case": "02/MC-1", "reason": "the list stays empty", "bug_step": null}], "counts": {"PASS": 3, "FAIL": 1}, "writeback": "writeback: 4 mark(s) in 2 file(s)"}, "done:bug-steps": {"ok": true, "branch": "decomposition", "steps": [{"step_id": "3.step", "task_id": "050.3", "task_type": "BUG", "status": "PENDING"}]}'
  out="$(node "$ROOT/tests/foundation/helpers/run-profile.js" "$ROOT/workflows/profile-epic.js" "$contract" "{$replies}")"
  node -e 'const r = JSON.parse(process.argv[1]).result
    if (/Done waits/.test(r.notes) || !/bug step\(s\) 3\.step wait to run/.test(r.notes) || r.pending_steps.map((s) => s.step_id).join() !== "3.step") { console.log(JSON.stringify(r)); process.exit(1) }' "$out"
}

@test "a pushed step's contract carries the epic's tasks_root" {
  contract="${CONTRACT/\/p\/Tasks\"/\/p\/Work\/tasks\"}"
  out="$(node "$ROOT/tests/foundation/helpers/run-profile.js" "$ROOT/workflows/profile-epic.js" "$contract" \
    "{$STEPS, \"workflow:spine-toolkit:profile-bug\": {\"status\": \"ok\", \"next_recommended_action\": \"stop\"}}")"
  node -e 'const o = JSON.parse(process.argv[1]); const c = o.calls.filter((x) => /^workflow:/.test(x.label))
    if (!c.length || c.some((x) => x.args.tasks_root !== "/p/Work/tasks")) { console.log(JSON.stringify(c.map((x) => x.args.tasks_root))); process.exit(1) }' "$out"
}
