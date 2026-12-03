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
