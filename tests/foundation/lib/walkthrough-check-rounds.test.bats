#!/usr/bin/env bats
# changed: sweep skills workflows
# The walkthrough check reads, revises, and reads once more only when the first read found more than
# three places — never a third round. Driven through the scripts with stubbed agents, so a loop that
# drifts from task-walkthrough's ## Check fails here. The shared writer block is pinned byte-equal
# across all eight scripts, so a hand edit to one copy goes red.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  WRITERS="bug feature refactor test quick"
  AGENTS='{"architect":"a","developer":"d","tester":"t","reviewer":"r","refactorer":"f","validator":"v","security":"—","diagnostics":"g","init":"—"}'
  BASE='"review": {"review_status": "APPROVED", "artifact_path": "r", "summary": "s"}, "walkthrough": {"ok": true, "artifact_path": "w", "summary": "s", "changed": true}, "walkthrough:revise": {"ok": true, "artifact_path": "w", "summary": "s", "changed": true}'
}

# The shared block of one script: from WALKTHROUGH_ARTIFACT to the brace that closes writeWalkthrough.
block() {
  awk '/^const WALKTHROUGH_ARTIFACT = \{$/ { f = 1 } f { print } f && /^  return w$/ { getline; print; exit }' "$1"
}

# The check value is $1, `on` unless a test says otherwise.
# $1 is the value of the check, `on` unless a test names another.
contract() {
  printf '{"task_id": "001", "task_dir": "/p/Tasks/ACTIVE/001-x", "tasks_root": "/p/Tasks", "plugin_root": "/core", "lang": "en", "agents": %s, "start_stage": "Review", "stage_scope": "forward", "review_since": "base", "walkthrough": "deep", "walkthrough_check": "%s"}' "$AGENTS" "${1:-on}"
}

# $3 is the value of the check, `on` unless a test names another.
run_profile() { node "$ROOT/tests/foundation/helpers/run-profile.js" "$ROOT/workflows/profile-$1.js" "$(contract "${3:-on}")" "$2"; }

pick() { node -e 'const o = JSON.parse(require("fs").readFileSync(0, "utf8")); const v = eval(process.argv[1]); console.log(typeof v === "string" ? v : JSON.stringify(v))' "$1"; }

# A check reply with $1 unclear places.
read_with() {
  node -e 'const n = +process.argv[1]; console.log(JSON.stringify({ retelling: ["r"], unclear: Array.from({ length: n }, (_, i) => ({ quote: "q" + i, missing: "m" + i })) }))' "$1"
}

order() { pick "o.calls.map((c) => c.label).filter((l) => l.startsWith('walkthrough')).join(' ')"; }

@test "the shared writer block is byte-identical in all eight scripts" {
  ref="$(block "$ROOT/workflows/profile-feature.js")"
  [ "$(wc -l <<<"$ref")" -gt 100 ] || { echo "the block was not found in profile-feature.js"; return 1; }
  n=0
  for p in feature bug refactor test quick epic review research; do
    n=$((n + 1))
    [ "$(block "$ROOT/workflows/profile-$p.js")" = "$ref" ] \
      || { echo "profile-$p.js: the shared block drifted"; diff <(block "$ROOT/workflows/profile-$p.js") <(printf '%s\n' "$ref") | head -20; return 1; }
  done
  [ "$n" -eq 8 ]
}

@test "nothing unclear ends the check without a revision" {
  for p in $WRITERS; do
    out="$(run_profile "$p" "{$BASE, \"walkthrough:check\": $(read_with 0)}")"
    [ "$(order <<<"$out")" = 'walkthrough walkthrough:check' ] || { echo "profile-$p: dispatched $(order <<<"$out")"; return 1; }
  done
}

@test "exactly three unclear places get one revision and no second read" {
  for p in $WRITERS; do
    out="$(run_profile "$p" "{$BASE, \"walkthrough:check\": $(read_with 3)}")"
    [ "$(order <<<"$out")" = 'walkthrough walkthrough:check walkthrough:revise' ] || { echo "profile-$p: dispatched $(order <<<"$out")"; return 1; }
  done
}

@test "four unclear places get a second read and a second revision" {
  for p in $WRITERS; do
    out="$(run_profile "$p" "{$BASE, \"walkthrough:check\": $(read_with 4)}")"
    [ "$(order <<<"$out")" = 'walkthrough walkthrough:check walkthrough:revise walkthrough:check walkthrough:revise' ] \
      || { echo "profile-$p: dispatched $(order <<<"$out")"; return 1; }
    notes="$(pick 'o.result.notes' <<<"$out")"
    grep -qF 'Walkthrough.md check: 4 unclear place(s), revised.' <<<"$notes" || { echo "profile-$p: no note for the first round: $notes"; return 1; }
    grep -qF 'Walkthrough.md second check: 4 unclear place(s), revised.' <<<"$notes" || { echo "profile-$p: no note for the second round: $notes"; return 1; }
  done
}

@test "a second read that lists more still ends after the second revision" {
  for p in $WRITERS; do
    out="$(run_profile "$p" "{$BASE, \"walkthrough:check#1\": $(read_with 4), \"walkthrough:check\": $(read_with 5)}")"
    [ "$(order <<<"$out")" = 'walkthrough walkthrough:check walkthrough:revise walkthrough:check walkthrough:revise' ] \
      || { echo "profile-$p: dispatched $(order <<<"$out")"; return 1; }
    grep -qF 'Walkthrough.md second check: 5 unclear place(s), revised.' <<<"$(pick 'o.result.notes' <<<"$out")" \
      || { echo "profile-$p: the second round is not noted"; return 1; }
  done
}

@test "a second read that finds nothing ends the check without a second revision" {
  for p in $WRITERS; do
    out="$(run_profile "$p" "{$BASE, \"walkthrough:check#1\": $(read_with 4), \"walkthrough:check#2\": $(read_with 0)}")"
    [ "$(order <<<"$out")" = 'walkthrough walkthrough:check walkthrough:revise walkthrough:check' ] \
      || { echo "profile-$p: dispatched $(order <<<"$out")"; return 1; }
  done
}

@test "a first revision that changed nothing is not read again" {
  for p in $WRITERS; do
    out="$(run_profile "$p" "{$BASE, \"walkthrough:check\": $(read_with 4), \"walkthrough:revise\": {\"ok\": true, \"artifact_path\": \"w\", \"summary\": \"s\", \"changed\": false}}")"
    [ "$(order <<<"$out")" = 'walkthrough walkthrough:check walkthrough:revise' ] || { echo "profile-$p: dispatched $(order <<<"$out")"; return 1; }
  done
}

@test "a first revision that returned nothing is not read again" {
  for p in $WRITERS; do
    out="$(run_profile "$p" "{$BASE, \"walkthrough:check\": $(read_with 4), \"walkthrough:revise\": null}")"
    [ "$(order <<<"$out")" = 'walkthrough walkthrough:check walkthrough:revise' ] || { echo "profile-$p: dispatched $(order <<<"$out")"; return 1; }
  done
}

@test "once: twelve unclear places get one revision and no second read" {
  for p in $WRITERS; do
    out="$(run_profile "$p" "{$BASE, \"walkthrough:check\": $(read_with 12)}" once)"
    [ "$(order <<<"$out")" = 'walkthrough walkthrough:check walkthrough:revise' ] || { echo "profile-$p: dispatched $(order <<<"$out")"; return 1; }
    ! grep -qF 'second check' <<<"$(pick 'o.result.notes' <<<"$out")" || { echo "profile-$p: a second round is noted"; return 1; }
  done
}

@test "once with nothing unclear ends after the read" {
  for p in $WRITERS; do
    out="$(run_profile "$p" "{$BASE, \"walkthrough:check\": $(read_with 0)}" once)"
    [ "$(order <<<"$out")" = 'walkthrough walkthrough:check' ] || { echo "profile-$p: dispatched $(order <<<"$out")"; return 1; }
  done
}

@test "gist: twelve unclear places get one revision and no second read" {
  for p in $WRITERS; do
    out="$(run_profile "$p" "{$BASE, \"walkthrough:check\": $(read_with 12)}" gist)"
    [ "$(order <<<"$out")" = 'walkthrough walkthrough:check walkthrough:revise' ] || { echo "profile-$p: dispatched $(order <<<"$out")"; return 1; }
  done
}

@test "gist: the reader's brief stops at the first heading after Summary and the read uses GIST_READ" {
  for p in $WRITERS; do
    out="$(run_profile "$p" "{$BASE, \"walkthrough:check\": $(read_with 0)}" gist)"
    c="$(pick "o.calls.find((c) => c.label === 'walkthrough:check').prompt" <<<"$out")"
    for token in 'down to the first ## heading after ## Summary' 'reread' 'unknown word' 'mechanism' 'missing link'; do
      grep -qF "$token" <<<"$c" || { echo "profile-$p: the gist prompt does not name: $token"; return 1; }
    done
    kinds="$(pick "o.calls.find((c) => c.label === 'walkthrough:check').schema.properties.unclear.items.properties.kind.enum.join(',')" <<<"$out")"
    [ "$kinds" = 'reread,unknown word,mechanism,missing link' ] || { echo "profile-$p: the gist schema's kinds are '$kinds'"; return 1; }
  done
}

@test "gist: the revision touches only What changed and Summary" {
  for p in $WRITERS; do
    out="$(run_profile "$p" "{$BASE, \"walkthrough:check\": $(read_with 2)}" gist)"
    r="$(pick "o.calls.find((c) => c.label === 'walkthrough:revise').prompt" <<<"$out")"
    grep -qF 'only ## What changed and ## Summary' <<<"$r" || { echo "profile-$p: the gist revision is not bounded to the top"; return 1; }
    grep -qF '## Commits' <<<"$r" && grep -qF 'stay' <<<"$r" || { echo "profile-$p: the gist revision does not keep ## Commits"; return 1; }
  done
}

@test "gist: the run note names the gist check" {
  for p in $WRITERS; do
    out="$(run_profile "$p" "{$BASE, \"walkthrough:check\": $(read_with 12)}" gist)"
    notes="$(pick 'o.result.notes' <<<"$out")"
    grep -qF 'Walkthrough.md gist check: 12 place(s), revised.' <<<"$notes" || { echo "profile-$p: no gist note: $notes"; return 1; }
    out="$(run_profile "$p" "{$BASE, \"walkthrough:check\": $(read_with 0)}" gist)"
    grep -qF 'Walkthrough.md gist check: nothing unclear.' <<<"$(pick 'o.result.notes' <<<"$out")" || { echo "profile-$p: no empty gist note"; return 1; }
  done
}

@test "off dispatches no check at all" {
  for p in $WRITERS; do
    out="$(run_profile "$p" "{$BASE, \"walkthrough:check\": $(read_with 12)}" off)"
    [ "$(order <<<"$out")" = 'walkthrough' ] || { echo "profile-$p: dispatched $(order <<<"$out")"; return 1; }
  done
}

@test "the skill says a first revision that changed nothing or returned nothing ends the check" {
  S="$ROOT/skills/task-walkthrough/SKILL.md"
  ck="$(awk '/^## Check$/{f=1;next} f&&/^## /{exit} f' "$S" | tr '\n' ' ')"
  grep -qF 'When the first revision changed nothing or returned nothing, there is no second read' <<<"$ck" \
    || { echo "## Check does not say an idle first revision ends the check"; return 1; }
}

@test "the check prompt names the four classes of unclear" {
  out="$(run_profile quick "{$BASE, \"walkthrough:check\": $(read_with 0)}")"
  c="$(pick "o.calls.find((c) => c.label === 'walkthrough:check').prompt" <<<"$out")"
  for token in 'a sentence you had to read twice' 'a term used without a definition' \
               'an identifier as the subject of a sentence outside #### In the code' 'a commit without its reason or its verification'; do
    grep -qF "$token" <<<"$c" || { echo "the check prompt does not name: $token"; return 1; }
  done
}

@test "the orchestrator, the configuration reference and the walkthrough skill describe two bounded rounds, not one; the workflow skills name the setting and its once and gist values" {
  for s in orchestrator; do
    S="$ROOT/skills/$s/SKILL.md"
    grep -qF 'that first read named more than three places, once more from a second fresh read, never a third' "$S" \
      || { echo "$s: the second round is not stated"; return 1; }
    ! grep -qF 'the writer revises once from what that reader could not follow' "$S" || { echo "$s: still one round"; return 1; }
  done
  C="$ROOT/docs/configuration.md"
  ck="$(awk '/^### \[WALKTHROUGH_CHECK\]$/{f=1;next} /^### /{f=0} f' "$C")"
  grep -qF 'when the first read named more than three places' <<<"$ck" || { echo "configuration.md: the second round is not stated"; return 1; }
  ! grep -qF 'One round,' <<<"$ck" || { echo "configuration.md: still one round"; return 1; }
  grep -qF 'at `on`' <<<"$ck" || { echo "configuration.md: the second round is not tied to on"; return 1; }
  grep -qF '`once`' <<<"$ck" || { echo "configuration.md: once is not named"; return 1; }
  ck="$(awk '/^## Check$/{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/task-walkthrough/SKILL.md" | tr '\n' ' ')"
  grep -qF '**At `on`, at most two rounds.**' <<<"$ck" || { echo "task-walkthrough: the second round is not tied to on"; return 1; }
  grep -qF '**At `once`, one read and one revision.**' <<<"$ck" || { echo "task-walkthrough: once is not described"; return 1; }
  grep -qF 'when `walkthrough_check` is `on`' "$ROOT/skills/orchestrator/SKILL.md" || { echo "orchestrator: the second round is not tied to on"; return 1; }
  grep -qF '`once`' "$ROOT/skills/orchestrator/SKILL.md" || { echo "orchestrator: once is not named"; return 1; }
  for s in workflow-bug workflow-feature workflow-epic workflow-refactor workflow-test; do
    grep -qF '`walkthrough_check`' "$ROOT/skills/$s/SKILL.md" || { echo "$s: walkthrough_check is not named"; return 1; }
    grep -qF '`once`' "$ROOT/skills/$s/SKILL.md" || { echo "$s: once is not named"; return 1; }
    grep -qF '`gist`' "$ROOT/skills/$s/SKILL.md" || { echo "$s: gist is not named"; return 1; }
  done
  grep -qF '`gist`' <<<"$(awk '/^### \[WALKTHROUGH_CHECK\]$/{f=1;next} /^### /{f=0} f' "$C")" || { echo "configuration.md: gist is not named"; return 1; }
  grep -qF '**At `gist`' <<<"$(awk '/^## Check$/{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/task-walkthrough/SKILL.md")" \
    || { echo "task-walkthrough: gist is not described"; return 1; }
  grep -qF '`gist`' "$ROOT/skills/orchestrator/SKILL.md" || { echo "orchestrator: gist is not named"; return 1; }
}

# A run from the implementing stage to Done; $2 is extra contract members, with a leading comma, and
# $3 whether Done committed outside the Tasks folder, false unless a test says otherwise.
from_stage() {
  local code
  case "$1" in bug) code=Fix ;; feature) code=Execute ;; refactor) code=Refactor ;; test) code=Write ;; quick) code=Edit ;; esac
  local c rest
  c="$(printf '{"task_id": "001", "task_dir": "/p/Tasks/ACTIVE/001-x", "tasks_root": "/p/Tasks", "plugin_root": "/core", "lang": "en", "agents": %s, "start_stage": "%s", "stage_scope": "forward", "review_since": "base", "walkthrough": "deep"%s}' "$AGENTS" "$code" "$2")"
  rest='"edit": {"ok": true, "artifact_path": "e", "summary": "s", "committed": true}, "review": {"review_status": "APPROVED", "artifact_path": "r", "summary": "s"}, "validation": {"validation_status": "PASSED", "reproduction_status": "fixed", "artifact_path": "v", "summary": "s", "driver_status": "ok"}, "done": {"ok": true, "artifact_path": "d", "summary": "s", "closed_findings": [], "committed_outside_tasks": '"${3:-false}"'}'
  node "$ROOT/tests/foundation/helpers/run-profile.js" "$ROOT/workflows/profile-$1.js" "$c" "{$rest}"
}

# The dispatches that write Walkthrough.md, with review and done around them.
landmarks() { pick "o.calls.map((c) => c.label).filter((l) => ['walkthrough', 'review', 'done'].includes(l)).join(' ')"; }

@test "by default the implementing stage leaves Walkthrough.md to Done, which writes it once" {
  for p in $WRITERS; do
    out="$(from_stage "$p" '')"
    [ "$(landmarks <<<"$out")" = 'review done walkthrough' ] || { echo "profile-$p: dispatched $(landmarks <<<"$out")"; return 1; }
    grep -qF 'Walkthrough.md is written at Done ([WALKTHROUGH_WHEN] = done).' <<<"$(pick 'o.result.notes' <<<"$out")" \
      || { echo "profile-$p: the deferral is not noted"; return 1; }
  done
}

@test "walkthrough_when stage writes the file at the implementing stage and again at Done" {
  for p in $WRITERS; do
    out="$(from_stage "$p" ', "walkthrough_when": "stage"' true)"
    [ "$(landmarks <<<"$out")" = 'walkthrough review done walkthrough' ] || { echo "profile-$p: dispatched $(landmarks <<<"$out")"; return 1; }
    ! grep -qF 'is written at Done' <<<"$(pick 'o.result.notes' <<<"$out")" || { echo "profile-$p: a deferral is noted"; return 1; }
  done
}

@test "a file current before the run is still written at Done when the implementing stage was skipped" {
  # The implementing stage commits after the orchestrator measured the file; Done must not trust that measure.
  for p in $WRITERS; do
    out="$(from_stage "$p" ', "walkthrough_current": true')"
    [ "$(landmarks <<<"$out")" = 'review done walkthrough' ] || { echo "profile-$p: dispatched $(landmarks <<<"$out")"; return 1; }
  done
}

@test "a run from Review over a stale file writes it once, at Done" {
  for p in $WRITERS; do
    out="$(run_profile "$p" '{"review": {"review_status": "APPROVED", "artifact_path": "r", "summary": "s"}, "done": {"ok": true, "artifact_path": "d", "summary": "s", "closed_findings": [], "committed_outside_tasks": false}}' off)"
    [ "$(landmarks <<<"$out")" = 'review done walkthrough' ] || { echo "profile-$p: dispatched $(landmarks <<<"$out")"; return 1; }
  done
}

# A stage's own bullet in a Method B skill, up to the next bullet or heading.
bullet() { # $1 = profile, $2 = stage
  awk -v s="- **$2**" 'index($0,s)==1{p=1;print;next} p&&(/^- \*\*/||/^## /){exit} p' "$ROOT/skills/workflow-$1/SKILL.md"
}

@test "the skills name walkthrough_when and where an existing file is refreshed" {
  S="$ROOT/skills/task-walkthrough/SKILL.md"
  for sec in 'When to use' 'The switch' 'EPIC'; do
    body="$(awk -v h="## $sec" '$0 == h {f=1;next} f&&/^## /{exit} f' "$S")"
    grep -qF '[WALKTHROUGH_WHEN]' <<<"$body" || { echo "task-walkthrough ## $sec does not name [WALKTHROUGH_WHEN]"; return 1; }
  done
  for pair in bug:Fix feature:Execute refactor:Refactor test:Write quick:Edit; do
    p="${pair%%:*}"; st="${pair#*:}"
    b="$(bullet "$p" "$st")"
    grep -qF '`walkthrough_when`' <<<"$b" && grep -qF 'task-walkthrough' <<<"$b" \
      || { echo "workflow-$p: the $st bullet does not name walkthrough_when and task-walkthrough"; return 1; }
    grep -qF '`task-walkthrough` → `## Refreshing`' <<<"$(bullet "$p" Done)" \
      || { echo "workflow-$p: the Done bullet does not send an existing file to ## Refreshing"; return 1; }
  done
}

@test "a patch for Review findings runs no fresh reader at any walkthrough_check" {
  # A patch is the same version of the file: a reader of the whole file would reopen checked sections.
  item='name the third commit in ## Commits'
  replies="{\"review\": {\"review_status\": \"APPROVED\", \"artifact_path\": \"r\", \"summary\": \"s\", \"done_findings\": [\"$item\"]}, \"done\": {\"ok\": true, \"artifact_path\": \"d\", \"summary\": \"s\", \"closed_findings\": [], \"committed_outside_tasks\": false, \"walkthrough_findings\": [\"$item\"]}, \"walkthrough:patch\": {\"ok\": true, \"artifact_path\": \"w\", \"summary\": \"s\", \"changed\": true, \"closed_findings\": [\"$item\"]}, \"walkthrough:check\": $(read_with 12)}"
  for check in on once; do
    c="$(contract "$check" | sed 's/}$/, "walkthrough_current": true, "models": {"walkthrough": "m-walkthrough", "light": "m-light"}}/')"
    for p in $WRITERS; do
      out="$(node "$ROOT/tests/foundation/helpers/run-profile.js" "$ROOT/workflows/profile-$p.js" "$c" "$replies")"
      after="$(pick "(l => l.slice(l.indexOf('done') + 1).join(' '))(o.calls.map((c) => c.label))" <<<"$out")"
      [ "$after" = 'walkthrough:patch' ] || { echo "profile-$p at $check: after done dispatched '$after'"; return 1; }
      ! grep -qF 'Walkthrough.md check' <<<"$(pick 'o.result.notes' <<<"$out")" || { echo "profile-$p at $check: a check is noted"; return 1; }
      [ "$(pick "o.calls.find((c) => c.label === 'walkthrough:patch').model" <<<"$out")" = m-walkthrough ] \
        || { echo "profile-$p at $check: the patch does not take the walkthrough model"; return 1; }
      prompt="$(pick "o.calls.find((c) => c.label === 'walkthrough:patch').prompt" <<<"$out")"
      for f in '## Patching' "$item" '[COVERS]' 'lint-walkthrough.sh'; do
        grep -qF -- "$f" <<<"$prompt" || { echo "profile-$p at $check: the patch prompt lost: $f"; return 1; }
      done
    done
  done
}

@test "a failed dispatch of the check stops nothing at once, at on and at gist" {
  S="$ROOT/skills/task-walkthrough/SKILL.md"
  on="$(awk '/^\*\*At `on`, at most two rounds\.\*\*/{f=1} f&&/^$/{exit} f' "$S")"
  ! grep -qF 'stops nothing' <<<"$on" || { echo "the failure rule still sits inside the on paragraph"; return 1; }
  tr '\n' ' ' <"$S" | tr -s ' ' | grep -qF 'At `once`, at `on` and at `gist` alike, a failure of any read or revision dispatch of the check is noted and stops nothing' \
    || { echo "no failure rule covers every value"; return 1; }
}
