#!/usr/bin/env bats
# A refresh after Done is written by the session that changed the task's records, not by a stage:
# the hook and the fallback check send it to task-walkthrough → ## After Done. These tests hold what
# that section must say for the refresh to keep [COVERS] honest on a branch that took foreign
# commits after Done, and to stop the fallback check from naming the task again.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SKILL="$ROOT/skills/task-walkthrough/SKILL.md"
}

# The body of one H2 section of the skill. $1 its title.
section() { awk -v h="## $1" '$0 == h {f=1; next} f && /^## / {exit} f' "$SKILL"; }

@test "## After Done exists right after ## Patching" {
  run awk '/^## /{print}' "$SKILL"
  grep -A1 -x '## Patching' <<<"$output" | grep -qx '## After Done' || { echo "$output"; return 1; }
}

@test "it names its writer, its inputs and the settings it reads" {
  s="$(section 'After Done')"
  for f in 'the session' 'lint-walkthrough.sh --stale' 'resolve-settings.sh json' 'words_per_sentence'; do
    grep -qF -- "$f" <<<"$s" || { echo "missing: $f"; return 1; }
  done
}

@test "it rewrites, accumulates, appends and leaves alone the right sections" {
  s="$(section 'After Done')"
  for f in '`## What changed`' '`## Summary`' '`## Follow-ups`' '`after Done`' '### Bookkeeping' \
           '`[COVERS]`' 'perimeter' 'never as a range'; do
    grep -qF -- "$f" <<<"$s" || { echo "missing: $f"; return 1; }
  done
}

@test "it closes with [RECORDS_CHECKED], the lint and --stale, and no fresh reader" {
  s="$(section 'After Done')"
  for f in '[RECORDS_CHECKED] = <sha>' 'even when nothing else changed' 'No fresh reader'; do
    grep -qF -- "$f" <<<"$s" || { echo "missing: $f"; return 1; }
  done
}

@test "When to use, Coverage anchor and Refreshing point to it" {
  for t in 'When to use' 'Coverage anchor' 'Refreshing'; do
    section "$t" | grep -qF 'After Done**' || section "$t" | grep -qF '## After Done' || { echo "$t does not point to After Done"; return 1; }
  done
}
