#!/usr/bin/env bash
# The orchestrator's whole text: skills/orchestrator/SKILL.md, then each of its
# skills/orchestrator/references/*.md in name order. A branch only some runs take lives in a
# reference file, so a test that holds a literal of that branch reads it here rather than in
# SKILL.md alone. Source from a .bats file via:
#   load "$(dirname "$BATS_TEST_FILENAME")/../helpers/orchestrator-text"

orchestrator_text() {
  local root f
  root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"
  cat "$root/skills/orchestrator/SKILL.md"
  for f in "$root"/skills/orchestrator/references/*.md; do
    [ -f "$f" ] && cat "$f"
  done
  return 0
}
