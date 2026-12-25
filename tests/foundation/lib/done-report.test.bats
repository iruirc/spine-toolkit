#!/usr/bin/env bats
# changed: sweep skills workflows
# A Done that runs again meets the report an earlier Done left. That report is claims to check
# against the task, never a draft to confirm, and the calibration row it wrote is corrected in place.

load "$(dirname "$BATS_TEST_FILENAME")/../helpers/run-profile-read"

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
}

@test "every profile's Done brief says a prior report is claims to check, naming its archived copy" {
  n=0
  for p in bug epic feature quick refactor research test; do
    f="$ROOT/workflows/profile-$p.js"
    awk '/const done = await agent\(/ { getline next_line; if (next_line ~ /^    doneBrief\($/) ok = 1 } END { exit !ok }' "$f" \
      || { echo "profile-$p.js: the done call does not go through doneBrief"; return 1; }
    n=$((n + 1))
  done
  [ "$n" -eq 7 ] || { echo "checked $n profile(s), expected 7"; return 1; }
  for f in "$ROOT"/workflows/profile-*.js; do
    for token in "const PRIOR_DONE = (Array.isArray(A.archive_paths) ? A.archive_paths : []).find((p) => /(^|\/)_archive\/Done-[^/]*\.md\$/.test(p))" \
                 'const doneBrief = (body, handed) => brief(' \
                 'may already hold the report of an earlier Done of this task' \
                 'every claim in it is unverified' \
                 'say how many claims you corrected and name the weightiest' \
                 'Never confirm a claim you did not check.'; do
      grep -qF -- "$token" "$f" || { echo "$(basename "$f"): the prelude lacks: $token"; return 1; }
    done
  done
}

@test "the calibration row of a task is corrected in place, in the skill and in both briefs" {
  est="$ROOT/skills/feature-estimation/SKILL.md"
  grep -qF 'A Done that runs again corrects its own task'"'"'s row instead of appending a second' "$est" \
    || { echo "feature-estimation still appends on every Done"; return 1; }
  grep -qF '`task_id` names the task by its number' "$est" \
    || { echo "feature-estimation does not define task_id"; return 1; }
  grep -qF "Record this feature's data point in the calibration log, \${TASKS}/_calibration/estimation-log.md: correct this task's row — the one whose task_id names this task, as feature-estimation's Column semantics defines it — if the log already has one, otherwise append it." "$ROOT/workflows/profile-feature.js" \
    || { echo "the FEATURE Done brief still appends"; return 1; }
  grep -qF "Record this epic's data point in the calibration log, \${TASKS}/_calibration/estimation-log.md: correct its row — the one whose task_id names this epic, as feature-estimation's Column semantics defines it — if the log already has one, otherwise append it." "$ROOT/workflows/profile-epic.js" \
    || { echo "the EPIC Done brief does not say how to correct its row"; return 1; }
  ! grep -qF "Append this feature's data point to the calibration log." "$ROOT/workflows/profile-feature.js" \
    || { echo "the FEATURE Done brief still carries the append-only line"; return 1; }
}

@test "the orchestrator sends Done.md back on the done kind" {
  tr '\n' ' ' <"$ROOT/skills/orchestrator/SKILL.md" | grep -qF 'kind `walkthrough` for `Walkthrough.md`, `done` for `Done.md`, `mechanical` for what REVIEW'"'"'s' \
    || { echo "the Artifact language paragraph still sends Done.md back as mechanical"; return 1; }
}

@test "the Done writer is told to run the lint after the claims check and the closing block, not before" {
  for f in "$ROOT"/workflows/profile-*.js; do
    b="$(awk '/^const doneBrief = /{p=1} p{print} p&&/^\)$/{exit}' "$f")"
    claims="$(grep -n 'Never confirm a claim you did not check' <<<"$b" | head -n 1 | cut -d: -f1)"
    lint="$(grep -n 'lint-artifact-readability.sh' <<<"$b" | head -n 1 | cut -d: -f1)"
    [ -n "$claims" ] && [ -n "$lint" ] && [ "$lint" -gt "$claims" ] || { echo "$(basename "$f"): the lint sentence does not come after the claims check"; return 1; }
  done
}

@test "Done restores what a re-review lost and records a dropped item" {
  for f in "$ROOT"/workflows/profile-*.js; do
    grep -qF 'const doneRecord = (handed) =>' "$f" || continue
    for token in 'carry-check ${PRIOR_REVIEW || '"'"'<that copy>'"'"'} ${DIR}/Review.md' '--restore' 'Close the items it prints as restored like the other ## For Done items' \
                 'opens with the item'"'"'s id' 'An item with a **Dropped:** line is recorded as dropped by the review'; do
      grep -qF -- "$token" "$f" || { echo "$(basename "$f"): the Done brief lacks: $token"; return 1; }
    done
  done
}

@test "Done finds the reviewer's own copy, and keeps restored items out of the count" {
  for f in "$ROOT"/workflows/profile-*.js; do
    grep -qF 'const doneRecord = (handed) =>' "$f" || continue
    for token in 'When ### Scope of ${DIR}/Review.md names a copy of the previous review under ${DIR}/_archive/, first run' \
                 'keep the restored items out of closed_findings' 'return each restored item you did not close in left_open'; do
      grep -qF -- "$token" "$f" || { echo "$(basename "$f"): the Done brief lacks: $token"; return 1; }
    done
  done
}

# done_brief <profile> <mode>: V[0] is the prompt of the Done stage, a run that starts and ends there.
done_brief() {
  rp "$1" "$(printf '{"task_id": "001", "task_dir": "/p/Tasks/ACTIVE/001-x", "tasks_root": "/p/Tasks", "plugin_root": "/core", "lang": "en", "agents": {"architect":"a","developer":"d","tester":"t","reviewer":"r","refactorer":"f","validator":"v","security":"—","diagnostics":"g","init":"—"}, "scale": "full", "estimation": "off", "done_check": "off", "walkthrough": "off", "report": "off", "start_stage": "Done", "end_stage": "Done", "done_review_status": "APPROVED", "mode": "%s"}' "$2")" \
    '{}' '(o.calls.find((c) => c.label === "done") || {prompt: ""}).prompt' 'JSON.stringify(o.result)'
  [ -n "${V[0]}" ] || { echo "$1 $2: Done did not run: ${V[1]}"; return 1; }
}

@test "Done names the decisions taken without the owner, in either mode, and QUICK does not" {
  for mode in auto manual; do
    for p in feature bug refactor test epic; do
      done_brief "$p" "$mode"
      for t in '"/core/scripts/open-questions.sh" assumed /p/Tasks/ACTIVE/001-x' '## Decided without the owner' 'right after ## What is left and risks' \
        'only when assumed is not empty' 'open goes into ## What is left and risks'; do
        grep -qF -- "$t" <<<"${V[0]}" || { echo "$p $mode: the Done brief lacks: $t"; return 1; }
      done
      # The lint reads the file with the section in it.
      [ "$(grep -n 'Decided without the owner' <<<"${V[0]}" | head -1 | cut -d: -f1)" -lt "$(grep -n 'lint-artifact-readability.sh' <<<"${V[0]}" | head -1 | cut -d: -f1)" ] \
        || { echo "$p $mode: the lint comes before the section"; return 1; }
      if [ "$p" = epic ]; then
        grep -qF '/p/Tasks/ACTIVE/001-x/<name>.step' <<<"${V[0]}" || { echo "epic $mode: no step folders"; return 1; }
      elif grep -qF '<name>.step' <<<"${V[0]}"; then echo "$p $mode: names step folders"; return 1; fi
    done
    done_brief quick "$mode"
    if grep -qF -e 'open-questions.sh' -e 'Decided without the owner' <<<"${V[0]}"; then echo "quick $mode: names the decisions"; return 1; fi
  done
}

@test "Done.md in the prescribed form of a decision and of an open question passes the lint" {
  s="$(awk '/^## Done\.md/{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/task-documents/SKILL.md")"
  decided="$(grep -E '^4\. ' <<<"$s")" open="$(grep -E '^3\. ' <<<"$s")"
  for t in '`- <id>. <question> → <decision>`' '`- <step id> (<id>). <question> → <decision>`'; do
    grep -qF -- "$t" <<<"$decided" || { echo "a decision has another form than $t"; return 1; }
  done
  for t in 'the id with a period' '`<step id> (<id>).`'; do
    grep -qF -- "$t" <<<"$open" || { echo "an open question lacks: $t"; return 1; }
  done
  cat >"$BATS_TEST_TMPDIR/Done.md" <<'MD'
# Done

## What is left and risks

- Q2. How long is an abandoned cart kept? Until this is decided a shopper may lose the cart.
- 1.step (Q3). How long is an abandoned cart kept? Until this is decided a shopper may lose the cart.

## Decided without the owner

- Q1. Which store keeps the cart after sign-out? → the server copy ([Questions.md](Questions.md))
- address-form.step (Q4). Which store keeps the address? → the server copy ([Questions.md](address-form.step/Questions.md))
MD
  run "$ROOT/scripts/lint-artifact-readability.sh" "$BATS_TEST_TMPDIR/Done.md"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "task-documents: where the decisions taken without the owner stand in Done.md" {
  s="$(awk '/^## Done\.md/{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/task-documents/SKILL.md")"
  got="$(grep -E '^[0-9]+\. `## ' <<<"$s" | grep -A1 '`## What is left and risks`' | tail -n 1)"
  [[ "$got" == *'`## Decided without the owner`'* ]] || { echo "after the risks comes: $got"; return 1; }
  for t in 'scripts/open-questions.sh assumed <task dir>' 'Only when `assumed` is not empty' 'one line per decision' '`<name>.step`' 'FEATURE, BUG, REFACTOR, TEST and EPIC'; do
    grep -qF -- "$t" <<<"$got" || { echo "the section lacks: $t"; return 1; }
  done
  grep -E '^3\. ' <<<"$s" | grep -F 'FEATURE, BUG, REFACTOR, TEST and EPIC' | grep -F '`scripts/open-questions.sh assumed <task dir>`' | grep -F 'step folders' | grep -qF 'questions left without an answer' || { echo "the open ones are not among what is left"; return 1; }
  for p in feature bug refactor test epic; do
    grep -F '**Done** — final report `Done.md`' "$ROOT/skills/workflow-$p/SKILL.md" | grep -qF '`## Decided without the owner`' || { echo "workflow-$p: Done does not name the section"; return 1; }
  done
  if grep -qF 'Decided without the owner' "$ROOT/skills/workflow-quick/SKILL.md"; then echo "workflow-quick names it"; return 1; fi
}
