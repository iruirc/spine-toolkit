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
  for f in '/p/Tasks/ACTIVE/001-x/_archive/Review-x.md' 'Questions.md' '[Review Review-x.md]' '/p/Tasks/ACTIVE/001-x/Research.md'; do
    grep -qF -- "$f" <<<"${V[0]}" || { echo "Research prompt lacks: $f"; return 1; }
  done
}

@test "the rework binds only the entries tagged with its own archived Review" {
  rp research "$(contract_rework /p/Tasks/ACTIVE/001-x/_archive/Review-2026-04-25T143022.md)" "$RESEARCH_REPLY" \
    '(o.calls.find((c) => c.label === "research:architect") || {prompt: ""}).prompt'
  grep -qF 'tagged exactly [Review Review-2026-04-25T143022.md]' <<<"${V[0]}" || { echo "the brief does not scope the tag: ${V[0]}"; return 1; }
  grep -qF 'with no [Review Review-2026-04-25T143022.md] entry' <<<"${V[0]}" || { echo "the skipped finding is not scoped to the tag"; return 1; }
  grep -qF 'do not bind this rework' <<<"${V[0]}" || { echo "the brief does not say other tags do not bind"; return 1; }
  grep -qF '`[Review <name>]`' "$ROOT/skills/workflow-research/SKILL.md" || { echo "workflow-research does not name the tag"; return 1; }
}

@test "no review_rework, no paragraph" {
  for c in "$(contract_rework)" "$(contract_rework '')"; do
    rp research "$c" "$RESEARCH_REPLY" '(o.calls.find((c) => c.label === "research:architect") || {prompt: ""}).prompt' 'o.result.status'
    [ -n "${V[0]}" ] || { echo "no Research dispatch"; return 1; }
    if grep -qF '[Review ' <<<"${V[0]}"; then echo "Research prompt carries [Review without a rework: $c"; return 1; fi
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

# ── the orchestrator's windows: the fix choice, RESEARCH, the close path ──────────────────────

gating() { awk '/^## Gating/{p=1; next} /^## /{p=0} p' "$ROOT/skills/orchestrator/SKILL.md"; }

@test "DISCUSSION no longer goes to the ordinary stage_done_prompt" {
  f="$ROOT/skills/orchestrator/SKILL.md"
  if grep -qF 'and for `DISCUSSION` — it is the ordinary `stage_done_prompt`' "$f"; then
    echo "the old DISCUSSION sentence is still there"; return 1
  fi
  grep -qF 'fix_choice_auq_action_close_unresolved' "$f"
  grep -qF '| Review `DISCUSSION`, or a Done refused |' "$f" || { echo "no table row for DISCUSSION"; return 1; }
}

@test "RESEARCH has its own window" {
  g="$(gating)"
  for s in '**After Review: RESEARCH not approved.**' review_not_approved_prompt review_not_approved_resolve \
           review_not_approved_close review_rework '[Review]'; do
    grep -qF -- "$s" <<<"$g" || { echo "Gating lacks: $s"; return 1; }
  done
}

@test "the RESEARCH resolve backs up at the dialog's start and tags each entry" {
  g="$(gating)"
  b="$(grep -F '1. The backup. Before the first window' <<<"$g")"
  [ -n "$b" ] || { echo "no backup step before the dialog"; return 1; }
  grep -qF '`<tag>` below is `Review <name>`' <<<"$b" || { echo "the backup step does not define the tag"; return 1; }
  d="$(grep -F '2. The dialog. Each finding of the stop' <<<"$g")"
  grep -qF -- '- [<tag>] <id> — **Question:**' <<<"$d" || { echo "the dialog entry is not tagged"; return 1; }
  grep -qF 'and so does the backup of step 1' <<<"$d" || { echo "cancel does not say the backup stays"; return 1; }
  if grep -qF -- '- [Review] <id> — **Question:** <the finding' <<<"$g"; then echo "the untagged entry form is still there"; return 1; fi
  x="$(grep -F '3. The dispatch. Put the two paths of step 1' <<<"$g")"
  for s in 'review_rework' 'stage_done_prompt' 'shows this window again' '`auto` goes on to Done'; do
    grep -qF -- "$s" <<<"$x" || { echo "the dispatch step lacks: $s"; return 1; }
  done
}

@test "an unreadable Review still shows the RESEARCH window" {
  g="$(gating)"
  p="$(grep -F '**After Review: RESEARCH not approved.**' <<<"$g")"
  if grep -qF 'stops the run with nothing dispatched' <<<"$p"; then echo "exit 2 still stops the run"; return 1; fi
  for s in 'Exit 2 does not stop the run' warn_research_review_unreadable review_not_approved_close_unreadable_desc; do
    grep -qF -- "$s" <<<"$p" || { echo "the RESEARCH stop lacks: $s"; return 1; }
  done
  for l in en ru; do
    grep -qxF '## review_not_approved_close_unreadable_desc' "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l.md lacks the key"; return 1; }
  done
}

unescape() { python3 -c 'import sys; print(sys.argv[1].encode("ascii").decode("unicode_escape"))' "$1"; }
locale_key() { awk -v h="## $2" '$0==h{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/orchestrator/locales/$1.md"; }

@test "the RESEARCH stop warns of an unreadable Review without the code profiles' \"all\"" {
  p="$(grep -F '**After Review: RESEARCH not approved.**' <<<"$(gating)")"
  if grep -qF 'warn_fix_choice_unreadable' <<<"$p"; then echo "the RESEARCH stop still prints the code profiles' warning"; return 1; fi
  if grep -qF 'only the first' <<<"$p"; then echo "the RESEARCH stop still says list keeps only the first of a repeated id"; return 1; fi
  grep -qF 'each on its own line' <<<"$p" || { echo "the RESEARCH stop does not say a repeat stands on its own line"; return 1; }
  en="$(locale_key en warn_research_review_unreadable)"; ru="$(locale_key ru warn_research_review_unreadable)"
  [ -n "$en" ] && [ -n "$ru" ] || { echo "a locale lacks warn_research_review_unreadable"; return 1; }
  if grep -qF '"all"' <<<"$en" || grep -qF "$(unescape '\u00ab\u0432\u0441\u0435\u00bb')" <<<"$ru"; then echo "the RESEARCH warning names the answer all"; return 1; fi
  grep -qF '{warnings}' <<<"$en" && grep -qF '{warnings}' <<<"$ru" || { echo "the RESEARCH warning lacks {warnings}"; return 1; }
}

@test "the close description no longer speaks of repeats; the RESEARCH warning does" {
  if grep -qF 'repeat' <<<"$(locale_key en review_not_approved_close_unreadable_desc)"; then echo "en close description still speaks of a repeated id"; return 1; fi
  if grep -qF "$(unescape '\u043f\u043e\u0432\u0442\u043e\u0440')" <<<"$(locale_key ru review_not_approved_close_unreadable_desc)"; then echo "ru close description still speaks of a repeated id"; return 1; fi
  grep -qF 'share an id' <<<"$(locale_key en warn_research_review_unreadable)" || { echo "en RESEARCH warning is silent on a repeated id"; return 1; }
  grep -qF "$(unescape '\u043e\u0434\u043d\u0438\u043c id')" <<<"$(locale_key ru warn_research_review_unreadable)" || { echo "ru RESEARCH warning is silent on a repeated id"; return 1; }
  if grep -qF 'have no id, so' <<<"$(locale_key en warn_fix_choice_unreadable)"; then echo "en warning still blames a missing id"; return 1; fi
  if grep -qF "$(unescape '\u043d\u0435\u0442 id, \u043f\u043e\u044d\u0442\u043e\u043c\u0443')" <<<"$(locale_key ru warn_fix_choice_unreadable)"; then echo "ru warning still blames a missing id"; return 1; fi
}

@test "the single-choice question before the typed line names findings, not checked ones" {
  g="$(gating)"
  p="$(grep -F '**The close option.**' <<<"$g")"
  grep -qF 'its options are `fix_choice_auq_action_name_findings`' <<<"$p" || { echo "the question still offers fix_choice_auq_action_fix"; return 1; }
  grep -qF 'the single-choice question below again' <<<"$p" || { echo "a stop with no window does not show the question again"; return 1; }
  for l in en ru; do
    grep -qxF '## fix_choice_auq_action_name_findings' "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l.md lacks the key"; return 1; }
  done
}

@test "the review-status error covers an unknown value and the contract names review_done_only" {
  for l in en ru; do
    t="$(awk '$0=="## error_review_status_missing"{getline; print}' "$ROOT/skills/orchestrator/locales/$l.md")"
    grep -qF 'APPROVED, CHANGES_REQUESTED' <<<"$t" || { echo "$l error does not name the known values"; return 1; }
  done
  grep -E '^`done_review_status` — ' "$ROOT/skills/orchestrator/SKILL.md" | grep -qF '`CHANGES_REQUESTED` with `review_done_only` aside' \
    || { echo "the contract paragraph lacks the review_done_only exception"; return 1; }
}

@test "closing records and checks" {
  g="$(gating)"
  for s in '**Closing with open findings.**' review-close done-open-findings.sh warn_done_open_findings_missing \
           'close_unresolved_ids'; do
    grep -qF -- "$s" <<<"$g" || { echo "Gating lacks: $s"; return 1; }
  done
}

@test "the new keys exist in both locales" {
  for k in fix_choice_auq_action_close_unresolved fix_choice_auq_action_close_unresolved_desc \
           review_not_approved_prompt review_not_approved_resolve review_not_approved_resolve_desc \
           review_not_approved_close review_not_approved_close_desc warn_done_open_findings_missing; do
    for l in en ru; do
      grep -qxF "## $k" "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l.md lacks $k"; return 1; }
    done
  done
}

@test "codex no longer sends DISCUSSION to stage_done_prompt" {
  f="$ROOT/runtimes/codex-cli.md"
  if grep -qF 'a `DISCUSSION` review still asks' "$f"; then echo "the old Codex sentence is still there"; return 1; fi
}

@test "Gating sets review_done_only on the done-only go-ons" {
  g="$(gating)"
  grep -F 'info_fix_done_only' <<<"$g" | grep -qF 'review_done_only' \
    || { echo "review_done_only is not beside info_fix_done_only"; return 1; }
  r="$(grep -F 'is shown as the `manual` `APPROVED` stop' <<<"$g")"
  grep -qF 'review_done_only' <<<"$r" || { echo "the shown-as-APPROVED rule does not set review_done_only"; return 1; }
  if grep -qF 'A `manual` `CHANGES_REQUESTED` stop whose every' <<<"$r"; then
    echo "the shown-as-APPROVED rule is still worded for manual only"; return 1
  fi
  l="$(grep -o 'The places that set it are exactly these:.*' <<<"$r")"
  for x in 'in either mode' "a refused Done's window included" '`info_fix_done_only`'; do
    grep -qF -- "$x" <<<"$l" || { echo "the list of places that set review_done_only lacks: $x"; return 1; }
  done
  step="$(awk '/^5\.7\. /{p=1; print; next} /^5\.8\. /{p=0} p' "$ROOT/skills/orchestrator/SKILL.md")"
  grep -qF "a refused Done's window in either mode" <<<"$step" || { echo "5.7 does not name the refused-Done window"; return 1; }
}

@test "a refused Done shows the window in both modes and keeps the done-only path" {
  g="$(gating)"
  p="$(grep -F 'Done not run: Review is not APPROVED.' <<<"$g" | grep -F 'A refused Done shows')"
  [ -n "$p" ] || { echo "no rule for a refused Done"; return 1; }
  for s in 'in both modes' 'does not start again on its own' 'shown as the `APPROVED` stop' 'review_done_only'; do
    grep -qF -- "$s" <<<"$p" || { echo "the refused-Done rule lacks: $s"; return 1; }
  done
}

@test "a not-approved stop with no finding still offers the close" {
  f="$ROOT/skills/orchestrator/SKILL.md"
  grep -qF 'with no finding at all, no line from `list` and no `blocking_findings`, the stop is still shown' "$f"
}

@test "the orchestrator checks the open section even with no id" {
  g="$(gating)"
  if grep -qF 'there is no id to check, and the script is not run' <<<"$g"; then echo "the check is still skipped"; return 1; fi
  grep -qF 'the script runs with the file alone' <<<"$g"
}

@test "the blocking texts hold for DISCUSSION and name the close" {
  for k in fix_choice_outcomes_blocking fix_choice_blocking_needs_fix; do
    t="$(awk -v k="## $k" '$0==k{getline; print}' "$ROOT/skills/orchestrator/locales/en.md")"
    grep -qF 'Close with findings open' <<<"$t" || { echo "en $k does not name the close"; return 1; }
    if grep -qiE 'blocking findings are fixed|asks for changes' <<<"$t"; then echo "en $k still speaks of CHANGES_REQUESTED only"; return 1; fi
    t="$(awk -v k="## $k" '$0==k{getline; print}' "$ROOT/skills/orchestrator/locales/ru.md")"
    c="$(awk '$0=="## fix_choice_auq_action_close_unresolved"{getline; print}' "$ROOT/skills/orchestrator/locales/ru.md")"
    [ -n "$c" ] && grep -qF -- "$c" <<<"$t" || { echo "ru $k does not name the close"; return 1; }
  done
}

@test "the Done brief runs the open-findings check with an empty id list too" {
  for p in $PROFILES; do
    done_run "$p" "$(contract_done DISCUSSION ', "close_unresolved": true, "close_unresolved_ids": []')"
    grep -qF 'done-open-findings.sh' <<<"${V[5]}" || { echo "profile-$p: no check with an empty list"; return 1; }
  done
}
