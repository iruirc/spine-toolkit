#!/usr/bin/env bats
# changed: sweep skills workflows workflow-src conventions docs templates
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
