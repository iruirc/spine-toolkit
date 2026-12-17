#!/usr/bin/env bats
# changed: sweep workflows
# A Done that runs again meets the report an earlier Done left. That report is claims to check
# against the task, never a draft to confirm, and the calibration row it wrote is corrected in place.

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
