#!/usr/bin/env bats
# changed: sweep workflows skills
# A Done that starts a range refuses a Review that is not APPROVED, unless the owner closes with the
# open findings named — driven through the scripts with stubbed agents.

load "$(dirname "$BATS_TEST_FILENAME")/../helpers/run-profile-read"

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  PROFILES="bug feature refactor test quick research"
  AGENTS='{"architect":"a","developer":"d","tester":"t","reviewer":"r","refactorer":"f","validator":"v","security":"—","diagnostics":"g","init":"—"}'
  DONE='{"done": {"ok": true, "artifact_path": "d", "summary": "s", "closed_findings": []}}'
  REFUSAL='Done not run: Review is not APPROVED.'
}

# contract_done <status> [<extra members, leading comma>]: Done alone, with the Review verdict the orchestrator read.
contract_done() {
  printf '{"task_id": "001", "task_dir": "/p/Tasks/ACTIVE/001-x", "tasks_root": "/p/Tasks", "plugin_root": "/core", "lang": "en", "agents": %s, "start_stage": "Done", "stage_scope": "single", "done_review_status": "%s"%s}' "$AGENTS" "$1" "$2"
}

# done_run <profile> <contract>: the labels dispatched, the notes, the next action, the review_status, the status, the Done prompt.
done_run() {
  rp "$1" "$2" "$DONE" \
    'o.calls.map((c) => c.label).join(" ")' 'o.result.notes' 'o.result.next_recommended_action' \
    'String(o.result.review_status)' 'o.result.status' '(o.calls.find((c) => c.label === "done") || {prompt: ""}).prompt'
}

@test "Done alone after DISCUSSION or CHANGES_REQUESTED does not run" {
  for p in $PROFILES; do
    for s in DISCUSSION CHANGES_REQUESTED; do
      done_run "$p" "$(contract_done "$s")"
      if grep -qw done <<<"${V[0]}"; then echo "profile-$p $s: Done ran: ${V[0]}"; return 1; fi
      [ "${V[2]}" = ask_user ] || { echo "profile-$p $s: next: ${V[2]}"; return 1; }
      [ "${V[3]}" = "$s" ] || { echo "profile-$p $s: review_status: ${V[3]}"; return 1; }
      grep -qF "$REFUSAL" <<<"${V[1]}" || { echo "profile-$p $s: no refusal note: ${V[1]}"; return 1; }
    done
  done
}

@test "close_unresolved lets Done run and briefs the section" {
  for p in $PROFILES; do
    for s in DISCUSSION CHANGES_REQUESTED; do
      done_run "$p" "$(contract_done "$s" ', "close_unresolved": true, "close_unresolved_ids": ["M2", "D2"]')"
      grep -qw done <<<"${V[0]}" || { echo "profile-$p $s: Done did not run: ${V[0]}"; return 1; }
      for f in '## Open review findings' 'M2, D2' 'done-open-findings.sh' "$s"; do
        grep -qF -- "$f" <<<"${V[5]}" || { echo "profile-$p $s: Done prompt lacks: $f"; return 1; }
      done
      if grep -qF "$REFUSAL" <<<"${V[1]}"; then echo "profile-$p $s: refusal note on a close: ${V[1]}"; return 1; fi
    done
  done
}

@test "APPROVED and none run Done as before" {
  for p in $PROFILES; do
    for s in APPROVED none; do
      done_run "$p" "$(contract_done "$s")"
      grep -qw done <<<"${V[0]}" || { echo "profile-$p $s: Done did not run: ${V[0]}"; return 1; }
      if grep -qF 'done-open-findings.sh' <<<"${V[5]}"; then echo "profile-$p $s: Done briefed the open section"; return 1; fi
      if grep -qF "$REFUSAL" <<<"${V[1]}"; then echo "profile-$p $s: refusal note: ${V[1]}"; return 1; fi
    done
  done
}

@test "close_unresolved with APPROVED is no error" {
  for p in $PROFILES; do
    done_run "$p" "$(contract_done APPROVED ', "close_unresolved": true, "close_unresolved_ids": []')"
    grep -qw done <<<"${V[0]}" || { echo "profile-$p: Done did not run: ${V[0]}"; return 1; }
    [ "${V[4]}" != error ] || { echo "profile-$p: status error"; return 1; }
  done
}

@test "an empty or unknown done_review_status at Done is a contract error" {
  for p in $PROFILES; do
    for c in "$(contract_done '')" "$(contract_done maybe)" "$(contract_done x | sed 's/, "done_review_status": "x"//')"; do
      done_run "$p" "$c"
      if grep -qw done <<<"${V[0]}"; then echo "profile-$p: Done ran on: $c"; return 1; fi
      [ "${V[4]}" = error ] || { echo "profile-$p: status not error: ${V[4]} for $c"; return 1; }
    done
  done
}

@test "the contract error names the value and the four verdicts" {
  rp bug "$(contract_done maybe)" "$DONE" 'o.result.reason'
  [ "${V[0]}" = 'done_review_status "maybe" is not APPROVED, CHANGES_REQUESTED, DISCUSSION or none' ] || { echo "${V[0]}"; return 1; }
}

@test "stage_scope all does not trip the guard" {
  for p in $PROFILES; do
    rp "$p" "$(printf '{"task_id": "001", "task_dir": "/p/Tasks/ACTIVE/001-x", "tasks_root": "/p/Tasks", "plugin_root": "/core", "lang": "en", "agents": %s, "start_stage": "Done", "stage_scope": "all", "done_review_status": ""}' "$AGENTS")" "$DONE" \
      'o.calls.length ? o.calls[0].label : ""' 'o.result.status' 'String(o.result.reason)'
    [ "${V[1]}" != error ] || { echo "profile-$p: error: ${V[2]}"; return 1; }
    [ -n "${V[0]}" ] || { echo "profile-$p: no stage dispatched"; return 1; }
    [ "${V[0]}" != done ] || { echo "profile-$p: started at Done"; return 1; }
  done
}

@test "Review and Done in one range keep the old gate" {
  for p in $PROFILES; do
    rp "$p" "$(printf '{"task_id": "001", "task_dir": "/p/Tasks/ACTIVE/001-x", "tasks_root": "/p/Tasks", "plugin_root": "/core", "lang": "en", "agents": %s, "start_stage": "Review", "stage_scope": "forward", "done_review_status": ""}' "$AGENTS")" \
      '{"review": {"review_status": "DISCUSSION", "artifact_path": "r", "summary": "s"}}' \
      'o.result.notes' 'o.calls.map((c) => c.label).join(" ")'
    grep -qF 'Review returned DISCUSSION; Done was not run.' <<<"${V[0]}" || { echo "profile-$p: no old gate note: ${V[0]}"; return 1; }
    if grep -qF 'Done not run: Review is not APPROVED' <<<"${V[0]}"; then echo "profile-$p: refusal note: ${V[0]}"; return 1; fi
  done
}

@test "epic and review carry the guard but never trip it" {
  for f in "$ROOT"/workflows/profile-*.js; do
    [ "$(grep -c 'Done not run: Review is not APPROVED' "$f")" = 1 ] || { echo "$f: the refusal note is not there once"; return 1; }
  done
  grep -qF "ORDER.includes('Review') && ORDER.includes('Done')" "$ROOT/workflow-src/prelude.js"
}

# contract_rework [<review_rework value>]: Research through Review; the value is left out when none is given.
contract_rework() {
  local extra=""
  [ $# -eq 0 ] || extra="$(printf ', "review_rework": "%s"' "$1")"
  printf '{"task_id": "001", "task_dir": "/p/Tasks/ACTIVE/001-x", "tasks_root": "/p/Tasks", "plugin_root": "/core", "lang": "en", "agents": %s, "start_stage": "Research", "end_stage": "Review", "stage_scope": "forward"%s}' "$AGENTS" "$extra"
}

RESEARCH_REPLY='{"research": {"ok": true, "artifact_path": "r", "summary": "s", "follow_up_count": 0}}'

@test "review_rework briefs Research with the archived Review" {
  rp research "$(contract_rework /p/Tasks/ACTIVE/001-x/_archive/Review-x.md)" "$RESEARCH_REPLY" \
    '(o.calls.find((c) => c.label === "research:architect") || {prompt: ""}).prompt' 'o.result.status'
  [ "${V[1]}" != error ] || { echo "status error"; return 1; }
  for f in '/p/Tasks/ACTIVE/001-x/_archive/Review-x.md' 'Questions.md' '[Review]' '/p/Tasks/ACTIVE/001-x/Research.md'; do
    grep -qF -- "$f" <<<"${V[0]}" || { echo "Research prompt lacks: $f"; return 1; }
  done
}

@test "no review_rework, no paragraph" {
  for c in "$(contract_rework)" "$(contract_rework '')"; do
    rp research "$c" "$RESEARCH_REPLY" '(o.calls.find((c) => c.label === "research:architect") || {prompt: ""}).prompt' 'o.result.status'
    [ -n "${V[0]}" ] || { echo "no Research dispatch"; return 1; }
    if grep -qF '[Review]' <<<"${V[0]}"; then echo "Research prompt carries [Review] without a rework: $c"; return 1; fi
  done
}

@test "review_rework is read by the research script alone" {
  [ "$(grep -c 'review_rework' "$ROOT/workflows/profile-research.js")" -ge 1 ]
  for f in "$ROOT"/workflows/profile-*.js "$ROOT/workflow-src/prelude.js"; do
    case "$f" in */profile-research.js) continue ;; esac
    if grep -qF 'review_rework' "$f"; then echo "$f reads review_rework"; return 1; fi
  done
}

@test "review_done_only lets Done run after CHANGES_REQUESTED" {
  for p in $PROFILES; do
    done_run "$p" "$(contract_done CHANGES_REQUESTED ', "review_done_only": true')"
    grep -qw done <<<"${V[0]}" || { echo "profile-$p: Done did not run: ${V[0]}"; return 1; }
    if grep -qF '## Open review findings' <<<"${V[5]}"; then echo "profile-$p: Done briefed the open section"; return 1; fi
    if grep -qF "$REFUSAL" <<<"${V[1]}"; then echo "profile-$p: refusal note: ${V[1]}"; return 1; fi
  done
}

@test "review_done_only does not open DISCUSSION" {
  for p in $PROFILES; do
    done_run "$p" "$(contract_done DISCUSSION ', "review_done_only": true')"
    if grep -qw done <<<"${V[0]}"; then echo "profile-$p: Done ran: ${V[0]}"; return 1; fi
    grep -qF "$REFUSAL" <<<"${V[1]}" || { echo "profile-$p: no refusal note: ${V[1]}"; return 1; }
  done
}

# ── the text: Method B, the Done.md rule, the orchestrator contract and Resolution ────────────

@test "every profile skill names the Done guard" {
  for p in $PROFILES; do
    f="$ROOT/skills/workflow-$p/SKILL.md"
    for s in done_review_status close_unresolved review_done_only 'Done not run: Review is not APPROVED'; do
      grep -qF -- "$s" "$f" || { echo "workflow-$p lacks: $s"; return 1; }
    done
  done
}

@test "the research skill names review_rework in its Research bullet" {
  f="$ROOT/skills/workflow-research/SKILL.md"
  grep -qF 'review_rework' "$f"
  r="$(awk '/^- \*\*Research\*\*/{p=1; print; next} /^- \*\*Review\*\*/{p=0} p' "$f")"
  grep -qF 'review_rework' <<<"$r" || { echo "the Research bullet does not name review_rework"; return 1; }
}

@test "task-documents places the open findings section" {
  s="$(awk '/^## Done\.md/{p=1; next} /^## /{p=0} p' "$ROOT/skills/task-documents/SKILL.md")"
  grep -qF '## Open review findings' <<<"$s"
  grep -qF 'before `## What is left and risks`' <<<"$s"
  grep -qF 'done-open-findings.sh' <<<"$s"
}

@test "the orchestrator contract describes the four fields" {
  f="$ROOT/skills/orchestrator/SKILL.md"
  for k in done_review_status close_unresolved close_unresolved_ids review_rework review_done_only; do
    grep -qE "^\`$k\`.* — " "$f" || { echo "no description line for $k"; return 1; }
  done
  for s in 'done_review_status=""' 'close_unresolved=false' 'close_unresolved_ids=[]' 'review_rework=""' 'review_done_only=false'; do
    grep -qxF -- "$s" "$f" || { echo "the example block lacks $s"; return 1; }
  done
  inv="$(grep -F '**Invariant:** workflow-* never receives empty fields' "$f")"
  for k in close_unresolved_ids review_rework done_review_status review_done_only; do
    grep -qF "$k" <<<"$inv" || { echo "the Invariant paragraph lacks $k"; return 1; }
  done
}

@test "Resolution step 5.7 reads the verdict for Done, and the agents step moved to 5.8" {
  f="$ROOT/skills/orchestrator/SKILL.md"
  step="$(awk '/^5\.7\. /{p=1; print; next} /^[0-9]+\.[0-9]*\. |^6\. /{p=0} p' "$f")"
  grep -qF 'done_review_status' <<<"$step" || { echo "5.7 does not name done_review_status"; return 1; }
  grep -qF 'Review.md' <<<"$step"
  grep -qF 'RESEARCH' <<<"$step" || { echo "5.7 does not cover RESEARCH"; return 1; }
  [ "$(grep -c '^5\.7\. ' "$f")" = 1 ] || { echo "5.7 is not unique"; return 1; }
  grep -q '^5\.8\. Resolve agents' "$f"
}
