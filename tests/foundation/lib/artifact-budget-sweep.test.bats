#!/usr/bin/env bats
# changed: sweep skills workflows
# Split from artifact-budget.test.bats: the tests that walk the source trees.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
}

@test "every profile script reads the ceilings from the contract's budgets" {
  n=0
  for f in "$ROOT"/workflows/profile-*.js; do
    n=$((n + 1))
    grep -qF 'A.budgets' "$f" || { echo "$(basename "$f"): the prelude ignores budgets"; return 1; }
    grep -qF '${BUDGETS[file]}' "$f" || { echo "$(basename "$f"): cap() still names the default"; return 1; }
  done
  [ "$n" -eq 8 ] || { echo "scanned $n script(s), expected 8"; return 1; }
}

@test "the four phased Method B skills name the contract's budgets in their Scale section" {
  for p in feature bug refactor test; do
    sec="$(awk '/^## 2a\. Scale$/{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/workflow-$p/SKILL.md")"
    grep -qF '`budgets`' <<<"$sec" || { echo "workflow-$p/SKILL.md: the Scale section does not name the budgets field"; return 1; }
    grep -qF 'scripts/lint-artifact-budget.sh' <<<"$sec" || { echo "workflow-$p/SKILL.md: the Scale section does not name the budget lint"; return 1; }
  done
}
