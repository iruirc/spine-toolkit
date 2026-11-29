#!/usr/bin/env bats
# REVIEW runs Review and then Auto-move in one call, in manual mode as in auto: the script cannot
# pause inside a run, and nothing in the orchestrator asks before the move. This suite holds that by
# names: the question key that promised a confirmation is gone from the skill and from both locales.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
}

@test "workflow-review no longer names the auto_move_prompt key" {
  [ -f "$ROOT/skills/workflow-review/SKILL.md" ]
  ! grep -qF 'auto_move_prompt' "$ROOT/skills/workflow-review/SKILL.md" \
    || { echo "workflow-review/SKILL.md still names auto_move_prompt"; return 1; }
}

@test "neither workflow-review locale has an auto_move_prompt key" {
  for l in en ru; do
    [ -f "$ROOT/skills/workflow-review/locales/$l.md" ]
    ! grep -qxF '## auto_move_prompt' "$ROOT/skills/workflow-review/locales/$l.md" \
      || { echo "locales/$l.md still has ## auto_move_prompt"; return 1; }
  done
}

@test "workflow-review locales keep the same keys" {
  diff <(grep '^## ' "$ROOT/skills/workflow-review/locales/en.md" | sort) \
       <(grep '^## ' "$ROOT/skills/workflow-review/locales/ru.md" | sort)
}
