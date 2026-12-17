#!/usr/bin/env bats
# A fix round whose own commit fails Validation inside the task gets a stop of its own in manual:
# redo the round with those failures, revert the round and leave its findings, or stop. The round
# backs up Validation.md, so the copy that stood before it is there for the revert to put back.
# These hold the orchestrator to it.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  S="$ROOT/skills/orchestrator/SKILL.md"
  L="$ROOT/skills/orchestrator/locales"
}

# A Russian string as \uXXXX escapes: no Cyrillic outside *.ru.md.
unescape() { python3 -c 'import sys; print(sys.argv[1].encode("ascii").decode("unicode_escape"))' "$1"; }
section() { awk -v h="## $2" '$0==h{f=1;next} f&&/^## /{exit} f' "$1"; }
key() { awk -v h="## $2" '$0==h{f=1;next} f&&/^## /{exit} f' "$L/$1.md"; }
# A bold-titled paragraph of Gating, up to the next line that opens with a bold title.
para() { section "$S" 'Gating' | awk -v h="$1" 'index($0,h)==1{f=1;print;next} f&&/^\*\*/{exit} f'; }

KEYS="round_validation_failed_info round_validation_failed_prompt round_validation_failed_redo
round_validation_failed_revert round_validation_failed_stop round_revert_dirty round_revert_conflict info_round_reverted round_revert_rollback_failed"

@test "the nine keys exist in both locales, non-empty, with the same placeholders" {
  for k in $KEYS; do
    en="$(key en "$k")"; ru="$(key ru "$k")"
    [ -n "$(tr -d '[:space:]' <<<"$en")" ] || { echo "en: $k empty or missing"; return 1; }
    [ -n "$(tr -d '[:space:]' <<<"$ru")" ] || { echo "ru: $k empty or missing"; return 1; }
    pe="$(grep -o '{[a-z_]*}' <<<"$en" | sort -u | tr '\n' ' ')"
    pr="$(grep -o '{[a-z_]*}' <<<"$ru" | sort -u | tr '\n' ' ')"
    [ "$pe" = "$pr" ] || { echo "$k: en has '$pe', ru has '$pr'"; return 1; }
  done
  [ "$(key ru round_validation_failed_stop)" = "$(unescape '\u0421\u0442\u043e\u043f')" ] || { echo "ru stop text"; return 1; }
}

@test "a round's FAILED inside the task goes to its own stop" {
  d="$(section "$S" 'Gating' | grep -F -- '- **A fix round runs as one dispatch.**')"
  grep -qF '**After Validation: a fix round broke it.**' <<<"$d" || { echo "the one-dispatch item does not name the stop"; return 1; }
  p="$(para '**After Validation: a fix round broke it.**')"
  [ -n "$p" ] || { echo "no paragraph"; return 1; }
  for f in round_validation_failed_info round_validation_failed_prompt round_validation_failed_redo \
           round_validation_failed_revert round_validation_failed_stop 'round-revert.sh" check' \
           'round-revert.sh" apply' 'round-revert.sh" green' redo_after_validation '⏭️ left by owner' 'Questions.md' \
           round_revert_dirty round_revert_conflict round_revert_rollback_failed info_round_reverted stage_done_prompt known_failures_outside \
           'status_cancelled_user_no' 'rollback-failed' 'Exit 2 from any of the three `round-revert.sh` calls' \
           'line 1 of `<task dir>/Review.md`'; do
    grep -qF -- "$f" <<<"$p" || { echo "the stop lost: $f"; return 1; }
  done
  # The paragraph sits right after the stop for failures outside the task.
  section "$S" 'Gating' | grep -E '^\*\*After Validation: ' | head -2 | tail -1 | grep -qF 'a fix round broke it.' \
    || { echo "the stop does not follow After Validation: failures outside the task."; return 1; }
}

@test "the stop offers no numbered options and no line to copy" {
  grep -qF 'no numbers and no line to copy' <<<"$(para '**After Validation: a fix round broke it.**')" \
    || { echo "the paragraph does not say it"; return 1; }
  for l in en ru; do
    t="$(key "$l" round_validation_failed_info)"
    ! grep -qF '`' <<<"$t" || { echo "$l: a backtick in the info text"; return 1; }
    ! grep -qE '[0-9][.)]' <<<"$t" || { echo "$l: a numbered option in the info text"; return 1; }
  done
}

@test "a stopped round shows the stop again" {
  i="$(section "$S" 'State Detection' | grep -F '**A round whose Validation failed.**')"
  [ -n "$i" ] || { echo "no State Detection item"; return 1; }
  for f in '[VALIDATION_STATUS] = FAILED' 'is ticked or already carries a line that starts with `→` or `⏭️`' '⏸️' \
           '**After Validation: a fix round broke it.**' 'verification checkboxes' 'does not show it again'; do
    grep -qF -- "$f" <<<"$i" || { echo "State Detection item lost: $f"; return 1; }
  done
  # Item 6 takes only a finding the owner has not decided on: one a go-on marked is not its.
  six="$(section "$S" 'State Detection' | grep -F '**A paused fix round.**')"
  for f in 'unticked finding item' 'no line that starts with `→` or `⏭️`' 'verification checkboxes'; do
    grep -qF -- "$f" <<<"$six" || { echo "item 6 lost: $f"; return 1; }
  done
}

@test "the revert leaves alone the findings an earlier stop already decided" {
  p="$(para '**After Validation: a fix round broke it.**')"
  for f in 'every finding item the round ticked is unticked' \
           'An item that already carries a line starting with `→` or `⏭️` stays as it is' \
           'apply` repeats the check' 'go the way of step 1' \
           'the ids of the ticked finding items' 'verbatim from `Review.md`, as step 6 of **The fix choice.** requires' \
           'committed as the orchestrator'"'"'s other records are' \
           'the owner asks for the redo or the revert in words'; do
    grep -qF -- "$f" <<<"$p" || { echo "the stop lost: $f"; return 1; }
  done
  grep -qF '`[VALIDATED_COMMIT]` sha, in every repository of the round' <<<"$p" || { echo "step 4 does not say which copy green takes"; return 1; }
  grep -F '**Invariant:** workflow-* never receives empty fields' "$S" | grep -qF 'redo_after_validation' \
    || { echo "the invariant does not let redo_after_validation be empty"; return 1; }
  for l in en ru; do
    grep -qF 'REVIEWED_COMMIT' <<<"$(key "$l" round_revert_dirty)" || { echo "$l: round_revert_dirty does not cover unknown"; return 1; }
  done
}

@test "the round backs up Validation.md" {
  grep -E '^\| `fix-review` \|' "$ROOT/skills/orchestrator/references/restart.md" | grep -qF '`Validation.md`' \
    || { echo "the fix-review row does not archive Validation.md"; return 1; }
  d="$(section "$S" 'Gating' | grep -F 'A `fix-review` carries `fix_findings`')"
  grep -qF 'when they exist, `Validation.md` and `Done.md` into `_archive/`' <<<"$d" \
    || { echo "the step before a fix-review dispatch does not back up Validation.md"; return 1; }
  grep -qF 'put all their paths in `archive_paths`' <<<"$d" || { echo "the backup paths are not all in archive_paths"; return 1; }
}

@test "a typed redo of the round phase carries the failure only while the stop holds" {
  m="$(section "$S" 'Stage Management')"
  r="$(grep -F 'redo phase R2' <<<"$m")"
  [ -n "$r" ] || { echo "no trigger row for redo phase R2"; return 1; }
  for f in '`fix-review`' 'redo_after_validation' 'otherwise as `redo` of a phase' 'otherwise `<stage>:phase=R2`' \
           'otherwise `single` (at the phase level)'; do
    grep -qF -- "$f" <<<"$r" || { echo "trigger row lost: $f"; return 1; }
  done
}
