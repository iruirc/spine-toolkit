#!/usr/bin/env bats
# A task past Done whose records changed outside a session — the owner committed the pass of the
# manual checks from a terminal — has no hook to speak for it. /task-status is where it shows: a
# line under the card of a finished task whose Walkthrough.md is older than its records.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SKILL="$ROOT/skills/task-status/SKILL.md"
}

@test "step 1.c runs --stale for a finished task and announces warn_walkthrough_stale" {
  c="$(awk '/^   c\. If Done\.md exists/{f=1} f&&/^   d\. /{exit} f' "$SKILL")"
  [ -n "$c" ] || { echo "no step 1.c"; return 1; }
  for f in 'lint-walkthrough.sh" --stale' 'warn_walkthrough_stale' '{path}' '{files}'; do
    grep -qF -- "$f" <<<"$c" || { echo "1.c lacks: $f"; return 1; }
  done
  grep -qF 'run steps 1.b–1.f' "$SKILL" || { echo "step 2.b no longer reaches 1.c"; return 1; }
}

@test "warn_walkthrough_stale is in both locales, with its placeholders, and the locales stay in parity" {
  for l in en ru; do
    k="$(awk '$0 == "## warn_walkthrough_stale" {f=1; next} f && /^## /{exit} f' "$ROOT/skills/task-status/locales/$l.md")"
    grep -qF '{path}' <<<"$k" && grep -qF '{files}' <<<"$k" && grep -qF 'After Done' <<<"$k" || { echo "$l: $k"; return 1; }
  done
  diff <(grep '^## ' "$ROOT/skills/task-status/locales/en.md" | sort) <(grep '^## ' "$ROOT/skills/task-status/locales/ru.md" | sort) || { echo "task-status: parity"; return 1; }
  diff <(grep '^## ' "$ROOT/skills/orchestrator/locales/en.md" | sort) <(grep '^## ' "$ROOT/skills/orchestrator/locales/ru.md" | sort) || { echo "orchestrator: parity"; return 1; }
}
