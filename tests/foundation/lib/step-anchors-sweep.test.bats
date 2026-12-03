#!/usr/bin/env bats
# changed: sweep skills workflows conventions docs templates
# Length is not measured (conventions/task-scale.md): no source tree states a line ceiling for a
# task artifact, and the word limit the lints of prose apply travels as words_per_sentence.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
}

@test "no profile script carries a line ceiling" {
  n=0
  for f in "$ROOT"/workflows/profile-*.js "$ROOT/workflow-src/prelude.js"; do
    n=$((n + 1))
    ! grep -nE "cap\(|BUDGETS|A\.budgets|lines or fewer|capped its length|without the cap" "$f" \
      || { echo "$(basename "$f") still states a line ceiling"; return 1; }
  done
  [ "$n" -eq 9 ] || { echo "scanned $n file(s), expected 9"; return 1; }
}

@test "every profile script reads the word limit from WPS" {
  for f in "$ROOT"/workflows/profile-*.js "$ROOT/workflow-src/prelude.js"; do
    grep -qF 'const WPS = Number.isInteger(A.words_per_sentence) && A.words_per_sentence > 0 ? A.words_per_sentence : 30' "$f" \
      || { echo "$(basename "$f"): no WPS from the contract"; return 1; }
  done
  for f in "$ROOT"/workflows/profile-*.js; do
    ! grep -E "core\('scripts/lint-(artifact-readability|walkthrough)\.sh'\)" "$f" | grep -vF -- '--words-per-sentence ${WPS}' | grep -q . \
      || { echo "$(basename "$f"): a lint of prose runs without the contract's word limit"; return 1; }
  done
}

@test "no skill states a line ceiling for an artifact" {
  ! grep -rnE "lint-artifact-budget|line ceiling|carries the ceilings|line ceilings in|contract's \`budgets\`|A line budget still holds|raise a ceiling" "$ROOT/skills" \
      --exclude-dir=task-walkthrough --exclude-dir=locales \
      | grep -vE "is a line ceiling, no longer read|No artifact has a line|No artifact has a line ceiling" \
    || { echo "a skill still states a line ceiling"; return 1; }
}

@test "the epic and task-documents name the anchor lint" {
  for s in workflow-epic task-documents; do
    grep -qF 'scripts/lint-step-anchors.sh' "$ROOT/skills/$s/SKILL.md" || { echo "$s does not name lint-step-anchors.sh"; return 1; }
  done
  grep -qF 'is split; a requirement is never dropped' "$ROOT/skills/task-documents/SKILL.md" \
    || { echo "task-documents does not say a step that does not fit is split"; return 1; }
}

@test "conventions and docs name no line ceiling" {
  ! grep -rnE "Prose budget|lint-artifact-budget|Budgets are measured|caps how long|carries a line ceiling|artifact names \(lines\)" \
      "$ROOT/conventions" "$ROOT/docs" "$ROOT/templates" || { echo "a convention or doc still states a line ceiling"; return 1; }
  grep -qxF '## Length is not measured' "$ROOT/conventions/task-scale.md" || { echo "task-scale.md has no Length is not measured section"; return 1; }
  grep -qxF '## Two levers, one value' "$ROOT/conventions/task-scale.md" || { echo "task-scale.md still counts three levers"; return 1; }
  grep -qE '^\[BUDGETS\] = \[\] +# .*words-per-sentence' "$ROOT/templates/spine-md/en.md" || { echo "the template's [BUDGETS] comment does not name words-per-sentence"; return 1; }
  grep -qF '**Defined by:** `scripts/resolve-settings.sh`' <<<"$(awk '/^### \[BUDGETS\]$/{f=1;next} f&&/^#/{exit} f' "$ROOT/docs/configuration.md")" \
    || { echo "configuration.md: [BUDGETS] is not defined by the resolver"; return 1; }
}

@test "the Walkthrough table counts only diagrams, the excerpt and glossary lines" {
  S="$ROOT/skills/task-walkthrough/SKILL.md"
  table="$(awk '/^## Structure$/{f=1} f&&/^\| Section \| Content/{t=1} t&&/^\|/{print} t&&!/^\|/{exit}' "$S")"
  [ -n "$table" ] || { echo "no ## Structure table"; return 1; }
  for sec in '## Summary' '## Out of scope' '## Follow-ups'; do
    row="$(grep -F "| \`$sec\` |" <<<"$table")"
    [ -n "$row" ] || { echo "no row for $sec"; return 1; }
    ! grep -qE '≤ *[0-9]|at most [0-9]|up to [0-9]' <<<"$row" || { echo "$sec still carries a count: $row"; return 1; }
  done
  [ "$(grep -F '| `## Follow-ups` |' <<<"$table" | grep -oF '1 bullet per item' | wc -l | tr -d ' ')" -eq 2 ] || { echo "Follow-ups is not 1 bullet per item at both depths"; return 1; }
  grep -F '| `## Out of scope` |' <<<"$table" | grep -qF '| absent | 1 bullet per item |' || { echo "Out of scope is not 1 bullet per item at deep"; return 1; }
  [ "$(grep -F '| `## Summary` |' <<<"$table" | grep -oF 'no count: three leads, not a list of changes, not a retelling of commits' | wc -l | tr -d ' ')" -eq 2 ] \
    || { echo "Summary does not carry the no-count text at both depths"; return 1; }
  grep -F '| `## How it works` |' <<<"$table" | grep -qF '≤ 2 diagrams' || { echo "the diagram limit is gone"; return 1; }
  grep -F '| `## Glossary` |' <<<"$table" | grep -qF '1–4 lines per term' || { echo "the glossary form is gone"; return 1; }
  grep -qF '≤ 12 lines' "$S" || { echo "the code excerpt limit is gone"; return 1; }
  ! grep -nE 'Follow-ups.*(≤|at most|up to) *5' "$S" || { echo "Follow-ups is still capped"; return 1; }
}

@test "task-settings names the run's --set field budgets and the contract field words_per_sentence" {
  row="$(grep -E '^\| `budgets` \|' "$ROOT/conventions/task-settings.md")"
  [ -n "$row" ] || { echo "task-settings.md has no budgets row, so --set budgets.words-per-sentence is not a field a run can set"; return 1; }
  grep -qF '`words_per_sentence`' <<<"$row" || { echo "the budgets row does not name the contract field"; return 1; }
}
