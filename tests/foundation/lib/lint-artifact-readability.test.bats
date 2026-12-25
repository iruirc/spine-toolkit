#!/usr/bin/env bats
# The readability lint of the artifacts a task leaves (Done, Plan, Review, Research, Questions):
# a sentence over words-per-sentence words, identifiers piled into the first section or one table
# cell, a label (M1, u3) without a gloss, and a Questions.md entry without a question. The fixtures are synthetic (a shopping cart); a Russian one is named
# *.ru.md and is copied here under the artifact's real name. Russian words never appear in this
# file: lint-i18n.sh keeps Cyrillic out of it.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  LINT="$ROOT/scripts/lint-artifact-readability.sh"
  FIX="$ROOT/tests/fixtures/artifact-readability"
  PROJ="$BATS_TEST_TMPDIR/proj"
  TASK="$PROJ/Tasks/ACTIVE/001-x"
  mkdir -p "$TASK"
  printf '## Paths\n' >"$PROJ/CLAUDE-spine-toolkit.md"
}

# write <Artifact.md>: stdin becomes that artifact of the task.
write() { cat >"$TASK/$1"; }

# fixture <fixture file> <Artifact.md>: a copy of the fixture under the artifact's real name.
fixture() { cp "$FIX/$1" "$TASK/$2"; }

# words <n>: n filler words separated by single spaces.
words() { local i; for ((i = 1; i <= $1; i++)); do [ "$i" -gt 1 ] && printf ' '; printf 'word'; done; }

# sentence <n>: one sentence of n words under a heading, in Done.md.
sentence() { { printf '# Done\n\n## Summary\n\n'; words "$1"; printf '.\n'; } | write Done.md; }

# expect <status> [<output line>...]: the lint on the task dir ends so and prints exactly these lines.
expect() {
  local want="$1" text=""
  shift
  [ "$#" -eq 0 ] || text="$(printf '%s\n' "$@")"
  run "$LINT" "$TASK"
  [ "$status" -eq "$want" ] || { echo "$status $output"; return 1; }
  [ "$output" = "$text" ] || { echo "got:  $output"; echo "want: $text"; return 1; }
}

@test "the good fixtures pass in both languages" {
  for a in Done Plan Review Research Questions; do fixture "$a.en.md" "$a.md"; done
  expect 0
  rm -f "${TASK:?}"/*.md
  for a in Done Plan; do fixture "$a.ru.md" "$a.md"; done
  expect 0
}

@test "a directory without artifacts exits 0 and says nothing" {
  printf 'x\n' >"$TASK/Task.md"
  expect 0
}

@test "a sentence of exactly the threshold passes and one word more is a finding" {
  sentence 30
  expect 0
  sentence 31
  expect 1 'Done.md: sentence: sentence of 31 words: "word word word word word …" (Summary)'
}

@test "words-per-sentence in a Task.md moves the threshold" {
  printf '[TASK_TYPE] = [BUG]\n[BUDGETS] = [words-per-sentence: 12]\n' >"$TASK/Task.md"
  sentence 12
  expect 0
  sentence 13
  expect 1 'Done.md: sentence: sentence of 13 words: "word word word word word …" (Summary)'
}

@test "the sentence class reads Plan.md, Review.md, Research.md and Questions.md too" {
  for a in Plan Review Research; do
    { printf '# T\n\n## Summary\n\n'; words 31; printf '.\n'; } | write "$a.md"
  done
  { printf '# T\n\n## Questions Log\n\n- [plan] q1 — **Question:** Is this fine for us all?\n  **Decision:** '; words 31; printf '.\n'; } | write Questions.md
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$(grep -c 'sentence of 31 words' <<<"$output")" -eq 4 ] || { echo "$output"; return 1; }
}

@test "a twelve-item checkbox list without final dots is no sentence finding" {
  {
    printf '# Plan\n\n## Steps\n\n'
    for i in 1 2 3 4 5 6 7 8 9 10 11 12; do printf -- '- [x] step number %s of the plan with a few more words\n' "$i"; done
  } | write Plan.md
  expect 0
}

@test "a numbered list without final dots is no sentence finding" {
  {
    printf '# Plan\n\n## Steps\n\n'
    for i in 1 2 3 4 5 6 7 8 9 10 11 12; do printf '%s. run the check number %s of the plan\n' "$i" "$i"; done
  } | write Plan.md
  expect 0
}

@test "a table row, a fence, a heading, a quote and the closing block are not prose" {
  {
    printf '# %s\n\n## %s\n\n' "$(words 40)" "$(words 40)"
    printf '| What | Evidence |\n|---|---|\n| %s | ok |\n\n' "$(words 40)"
    printf '```\n%s\n```\n\n' "$(words 40)"
    printf '> %s\n\n' "$(words 40)"
    printf 'Short and clean.\n\n'
    printf '[DONE_COMMIT] = %s\n[REVIEW_FIXES] = %s\n**Run:** %s\n**Device:** %s\n' "$(words 40)" "$(words 40)" "$(words 40)" "$(words 40)"
  } | write Done.md
  expect 0
}

@test "a list item is its own unit and a long item is found alone" {
  { printf '# Done\n\n## Summary\n\n- short item\n- '; words 31; printf '.\n- another short item\n'; } | write Done.md
  expect 1 'Done.md: sentence: sentence of 31 words: "word word word word word …" (Summary)'
}

@test "identifiers: at least 3 spans and more than 10 percent of the first section" {
  write Done.md <<'MD'
# Done

## Summary

The totals moved from `CartTotals` to `CartPricing` and `CartRules` today.

## Verification

The `CartA` and `CartB` and `CartC` names here do not count, this is not the first section at all.
MD
  expect 1 'Done.md: identifiers: 3 of 10 words are identifiers in the first section (Summary)'
}

@test "identifiers: two spans, or a small share, pass" {
  write Done.md <<'MD'
# Done

## Summary

The totals moved from `CartTotals` to `CartPricing` today.

## Verification

Nothing here.
MD
  expect 0
  write Done.md <<'MD'
# Done

## Summary

The discount now applies to the goods only, so a free-delivery order can no longer go below zero. The change touches `CartTotals`, `CartRules` and `CartPricing`, while every other part of the cart stays exactly as it was before the change was made at all.

## Verification

Nothing here.
MD
  expect 0
}

@test "identifiers: the first section runs to the next section, sub-headings included" {
  write Done.md <<'MD'
# Done

## Summary

### Part

Moved `CartTotals`, `CartPricing`, `CartRules` today.

## Verification

Nothing here.
MD
  expect 1 'Done.md: identifiers: 3 of 5 words are identifiers in the first section (Summary)'
}

@test "identifiers: more than 2 spans in a What, Note or Evidence cell" {
  write Done.md <<'MD'
# Done

## Verification

| What | Evidence |
|---|---|
| Totals | The tests `a_test`, `b_test` and `c_test` pass |
| Cart | The test `d_test` and `e_test` pass |
MD
  expect 1 'Done.md: identifiers: 3 identifiers in one cell (Verification)'
}

@test "identifiers: the column header is English and case-insensitive, other columns are free" {
  write Done.md <<'MD'
# Done

## Verification

| Name | NOTE |
|---|---|
| `a` `b` `c` `d` | one `a`, two `b` and three `c` |
MD
  expect 1 'Done.md: identifiers: 3 identifiers in one cell (Verification)'
}

@test "label: a label at the start of a sentence is a finding" {
  write Done.md <<'MD'
# Done

## Summary

M1 fixed the rounding in the totals.
MD
  expect 1 'Done.md: label: label without a gloss: M1 in "M1 fixed the rounding in …" (Summary)'
}

@test "label: a label in brackets or parentheses passes" {
  write Done.md <<'MD'
# Done

## Summary

The rounding in the totals is fixed (M1). The cart screen follows [u3] later on.

- Totals rounded once at the end (P5)
MD
  expect 0
}

@test "label: a backticked label at the start is a finding, one in a short sentence too" {
  write Done.md <<'MD'
# Done

## Summary

`u3` is done. See M1.
MD
  expect 1 'Done.md: label: label without a gloss: u3 in "`u3` is done." (Summary)' 'Done.md: label: label without a gloss: M1 in "See M1." (Summary)'
}

@test "label: a label in a sentence of four words or more once it is removed passes" {
  write Done.md <<'MD'
# Done

## Summary

The totals now round once at the end, as M1 asked.
MD
  expect 0
}

@test "label: tokens that are not labels pass" {
  write Done.md <<'MD'
# Done

## Summary

The a1b2c3d commit and the UTF8 text and the abc123 name stay as they are.
MD
  expect 0
}

@test "label: a key before a title is not a label to gloss, in any artifact" {
  write Done.md <<'MD'
# Done

## Summary

- M1. The total drops below zero when a code is worth more than the goods.
- **M2. Rounding twice** on the cart screen and in the totals.
- M3: the delivery fee is added after the discount.
- M4 — the empty cart still costs nothing at all.
MD
  write Review.md <<'MD'
[REVIEW_STATUS] = APPROVED

# Review

## Findings

**M1. Rounding twice**

**Impact:** a shopper may see a total one cent off.
MD
  expect 0
}

@test "label: a key passes only with a title after it, form by form" {
  write Done.md <<'MD'
# Done

## Summary

- M1: the delivery fee is added after the discount.
- M1 — the empty cart still costs nothing at all.
- M1. The total drops below zero when the cart is empty
- **M1. Rounding twice**
MD
  expect 0
  write Done.md <<'MD'
# Done

## Summary

- M1: fixed.
MD
  expect 1 'Done.md: label: label without a gloss: M1 in "M1: fixed." (Summary)'
  write Done.md <<'MD'
# Done

## Summary

- M1 — fixed now.
MD
  expect 1 'Done.md: label: label without a gloss: M1 in "M1 — fixed now." (Summary)'
  write Done.md <<'MD'
# Done

## Summary

- M1. Fixed now.
MD
  expect 1 'Done.md: label: label without a gloss: M1 in "M1. Fixed now." (Summary)'
  write Done.md <<'MD'
# Done

## Summary

- **M1. Fixed**
MD
  expect 1 'Done.md: label: label without a gloss: M1 in "**M1. Fixed**" (Summary)'
  write Done.md <<'MD'
# Done

## Summary

**M1.** fixed.
MD
  expect 1 'Done.md: label: label without a gloss: M1 in "**M1.** fixed." (Summary)'
}

@test "label: a key with no title is judged as the same text in mid-paragraph is" {
  write Done.md <<'MD'
# Done

## Summary

The fix is in place for every cart. M1: fixed.
MD
  expect 1 'Done.md: label: label without a gloss: M1 in "M1: fixed." (Summary)'
}

@test "label: a label that leads with its gloss in parentheses or after a dash passes" {
  write Done.md <<'MD'
# Done

## Summary

M3 (the double rounding) is closed by the new totals. The cart is green again. M4: the delivery fee comes last now. The fix is small. M5 — an empty cart is free.
MD
  expect 0
}

@test "label: a dash or colon gloss of fewer than three words is a finding" {
  write Done.md <<'MD'
# Done

## Summary

The fix is in place for every cart. M4: fixed now.
MD
  expect 1 'Done.md: label: label without a gloss: M4 in "M4: fixed now." (Summary)'
}

@test "label: a sentence never ends after a lone label inside a paragraph" {
  write Done.md <<'MD'
# Done

## Summary

The fix is in place for every cart. M1. The total is rounded once at the end.
MD
  expect 1 'Done.md: label: label without a gloss: M1 in "M1. The total is rounded …" (Summary)'
}

@test "label: versions, hyphenated names and three-digit codes are not labels" {
  write Done.md <<'MD'
# Done

## Summary

v2.0 ships the new totals to every shopper. S3-compatible storage keeps the receipts for a year. H264 streams play in the product video. The H1-style heading stays.
MD
  expect 0
}

@test "label: the known limit, a short code shaped like a label is read as one" {
  write Done.md <<'MD'
# Done

## Summary

EC2 hosts run the cart service today. Q3 opens the new campaign for shoppers. The MP3 file, the V8 engine and the H1 heading stay as they are.
MD
  expect 1 'Done.md: label: label without a gloss: EC2 in "EC2 hosts run the cart …" (Summary)' \
    'Done.md: label: label without a gloss: Q3 in "Q3 opens the new campaign …" (Summary)'
}

@test "label: the spec's own labels stay labels" {
  write Done.md <<'MD'
# Done

## Summary

u3 is done. M1 is done. P5 is done. Q1 is done. R1 is done.
MD
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  for t in u3 M1 P5 Q1 R1; do grep -qF "label without a gloss: $t in \"$t is done.\"" <<<"$output" || { echo "$t: $output"; return 1; }; done
}

@test "sentence: a finding quotes the first five words of the sentence, a short one whole" {
  { printf '# Done\n\n## Summary\n\nThe total drops below zero when '; words 26; printf '.\n'; } | write Done.md
  expect 1 'Done.md: sentence: sentence of 32 words: "The total drops below zero …" (Summary)'
  { printf '# Done\n\n## Summary\n\nThe `CartTotals` rounding '; words 29; printf '.\n'; } | write Done.md
  expect 1 'Done.md: sentence: sentence of 32 words: "The `CartTotals` rounding word word …" (Summary)'
}

@test "sentence: a sentence opening on a quote mark is quoted once" {
  { printf '# Done\n\n## Summary\n\n"The list is rebuilt when '; words 30; printf '".\n'; } | write Done.md
  expect 1 'Done.md: sentence: sentence of 35 words: "The list is rebuilt when …" (Summary)'
  { printf '# Done\n\n## Summary\n\n\xe2\x80\x9cThe list is rebuilt when '; words 30; printf '\xe2\x80\x9d.\n'; } | write Done.md
  expect 1 'Done.md: sentence: sentence of 35 words: "The list is rebuilt when …" (Summary)'
  printf '# Done\n\n## Summary\n\n"M1 fixed."\n' | write Done.md
  expect 1 'Done.md: label: label without a gloss: M1 in "M1 fixed." (Summary)'
}

@test "--words-per-sentence replaces the resolved threshold" {
  printf '[TASK_TYPE] = [BUG]\n[BUDGETS] = [words-per-sentence: 12]\n' >"$TASK/Task.md"
  sentence 31
  run "$LINT" --words-per-sentence 40 "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  sentence 13
  run "$LINT" --words-per-sentence 13 "$TASK/Done.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  run "$LINT" --words-per-sentence 10 "$TASK/Done.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'Done.md: sentence: sentence of 13 words: "word word word word word …" (Summary)' ] || { echo "$output"; return 1; }
}

@test "--words-per-sentence takes a positive integer, anything else is usage" {
  sentence 3
  for bad in 0 -3 abc 1.5 ''; do
    run "$LINT" --words-per-sentence "$bad" "$TASK"
    [ "$status" -eq 2 ] || { echo "'$bad': $status $output"; return 1; }
    [[ "$output" == *usage* ]] || { echo "'$bad': $output"; return 1; }
  done
  run "$LINT" "$TASK" --words-per-sentence
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
}

@test "question: an entry in the log without a question is a finding" {
  write Questions.md <<'MD'
# Questions

## Questions Log

- [plan] q1 — **Question:** Should rounding happen once at the end?
  **Decision:** once.
- [plan] q2 — RESOLVED: once at the end
- [plan] q3 — **Question:** too short
- [plan] q4 — **Decision:** once at the end
MD
  expect 1 'Questions.md: question: entry without a question (Questions Log)' \
    'Questions.md: question: entry without a question (Questions Log)'
}

@test "question: an entry already written in the old form stays as it is" {
  write Questions.md <<'MD'
# Questions

## Questions Log

- [plan] q1 — RESOLVED: once at the end
- [review] q2 — DEFERRED to the next release
- [plan] q3 — **Question:** short — DEFERRED
MD
  expect 1 'Questions.md: question: entry without a question (Questions Log)'
}

@test "question: entries under other headings are free text" {
  write Questions.md <<'MD'
# Questions

## Notes

- anything goes here
- [plan] q2 — RESOLVED: once at the end

## Questions Log

- [plan] q1 — **Question:** Should rounding happen once at the end?
MD
  expect 0
}

@test "question: the class belongs to Questions.md" {
  write Done.md <<'MD'
# Done

## Questions Log

- [plan] rounding — RESOLVED: once at the end
MD
  expect 0
}

@test "an OpsChecklist.md is not an artifact the lint reads" {
  write OpsChecklist.md <<'MD'
# Ops checklist

## Applicable

| Item | State |
|---|---|
| Analytics | done |
MD
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  ! grep -qF 'OpsChecklist.md' <<<"$output" || { echo "$output"; return 1; }
}

@test "the Done fixtures follow the section order and the Plan fixtures keep the progress table for the owner" {
  for f in Done.en.md Done.ru.md; do
    [ "$(grep '^## ' "$FIX/$f" | head -4 | tr '\n' '|')" = '## Summary|## Why|## What is left and risks|## Objections|' ] || { echo "$f"; return 1; }
    [ "$(tail -n 4 "$FIX/$f" | cut -c1-13 | tr '\n' '|')" = '[DONE_COMMIT]|[REVIEW_FIXES|**Run:** 2026|**Device:** n|' ] || { echo "$f closing"; return 1; }
    ! sed -n '/^## Summary/,/^## Why/p' "$FIX/$f" | grep -q '`' || { echo "$f: identifier in Summary"; return 1; }
  done
  for f in Plan.en.md Plan.ru.md; do
    sed -n '/^## For the owner/,/^## For the implementer/p' "$FIX/$f" | grep -q '^| Phase | What | Status |$' || { echo "$f"; return 1; }
    ! sed -n '/^## For the implementer/,$p' "$FIX/$f" | grep -q '^| Phase ' || { echo "$f: table below"; return 1; }
  done
}

@test "an old-layout Done.md passes and a defect in it is still found" {
  fixture Done.old-layout.en.md Done.md
  expect 0
  { cat "$FIX/Done.old-layout.en.md"; printf '\nM1 fixed the rounding.\n'; } | write Done.md
  expect 1 'Done.md: label: label without a gloss: M1 in "M1 fixed the rounding." (Follow-ups)'
}

@test "a file argument is checked by its basename and read against its own directory" {
  printf '[BUDGETS] = [words-per-sentence: 12]\n' >"$TASK/Task.md"
  sentence 13
  run "$LINT" "$TASK/Done.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'Done.md: sentence: sentence of 13 words: "word word word word word …" (Summary)' ] || { echo "$output"; return 1; }
}

@test "a directory checks only the artifacts that exist, in a fixed order" {
  { printf '# T\n\n## Summary\n\n'; words 31; printf '.\n'; } | write Plan.md
  sentence 31
  expect 1 'Done.md: sentence: sentence of 31 words: "word word word word word …" (Summary)' 'Plan.md: sentence: sentence of 31 words: "word word word word word …" (Summary)'
}

@test "usage: no argument, two arguments, a missing path and a foreign basename exit 2" {
  run "$LINT"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  run "$LINT" "$TASK" "$TASK"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  run "$LINT" "$TASK/missing"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  printf 'x\n' >"$TASK/Walkthrough.md"
  run "$LINT" "$TASK/Walkthrough.md"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  [[ "$output" == *"Walkthrough.md"* ]] || { echo "$output"; return 1; }
}

@test "a Review.md finding without an id is a finding-id finding" {
  write Review.md <<'MD'
[REVIEW_STATUS] = APPROVED

## Findings

**Total goes below zero**

**Impact:** a shopper who removes the last item sees a negative total at checkout.
MD
  run "$LINT" "$TASK/Review.md"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  grep -qxF 'Review.md: finding-id: finding without an id (Findings)' <<<"$output" || { echo "$output"; return 1; }
}

@test "a duplicate finding id is a finding-id finding" {
  write Review.md <<'MD'
[REVIEW_STATUS] = APPROVED

## Findings

### Minor

**M1. Total goes below zero**

**M1. Label overlaps the price**
MD
  run "$LINT" "$TASK/Review.md"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  grep -qxF 'Review.md: finding-id: duplicate id M1 (Minor)' <<<"$output" || { echo "$output"; return 1; }
}

@test "a label line inside a finding is no finding-id finding" {
  write Review.md <<'MD'
[REVIEW_STATUS] = APPROVED

## Findings

**M1. Total goes below zero**

**Impact:** a shopper sees a negative total at checkout.
**Files:** the cart view and its tests
MD
  run "$LINT" "$TASK/Review.md"
  ! grep -qF 'finding-id' <<<"$output" || { echo "$output"; return 1; }
}

@test "finding-id reads Review.md only" {
  write Plan.md <<'MD'
## Findings

**Total goes below zero in the cart view**
MD
  run "$LINT" "$TASK/Plan.md"
  ! grep -qF 'finding-id' <<<"$output" || { echo "$output"; return 1; }
}

@test "a short bold check label is no finding-id finding" {
  write Review.md <<'MD'
[REVIEW_STATUS] = APPROVED

## Findings

#### Checked, no remarks

- **Regression.** the set of modules matches the diff of the task.
- **Impact**: none for a shopper at checkout.
MD
  run "$LINT" "$TASK/Review.md"
  ! grep -qF 'finding-id' <<<"$output" || { echo "$output"; return 1; }
}

# A finding whose recommendation leaves a choice lists at least two ways, exactly one (recommended):
# the orchestrator offers that one as the ready line.
ways_review() {
  write Review.md <<MD
[REVIEW_STATUS] = APPROVED

## Findings

**m2 — Percent divides by zero**

**Impact:** the share column crashes on an empty total.

**Ways:**
$1
MD
}

@test "a Ways label with one option is a finding-ways finding" {
  ways_review '- return 0.0 (recommended)'
  run "$LINT" "$TASK/Review.md"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  grep -qxF 'Review.md: finding-ways: ways with fewer than two options (m2)' <<<"$output" || { echo "$output"; return 1; }
}

@test "Ways with no or two recommended options is a finding-ways finding" {
  ways_review "$(printf '%s\n' '- return 0.0' '- raise ValueError')"
  run "$LINT" "$TASK/Review.md"
  grep -qxF 'Review.md: finding-ways: ways without exactly one (recommended) (m2)' <<<"$output" || { echo "none: $output"; return 1; }
  ways_review "$(printf '%s\n' '- return 0.0 (recommended)' '- raise ValueError (recommended)')"
  run "$LINT" "$TASK/Review.md"
  grep -qxF 'Review.md: finding-ways: ways without exactly one (recommended) (m2)' <<<"$output" || { echo "two: $output"; return 1; }
}

@test "a correct Ways label and a finding without one are silent" {
  ways_review "$(printf '%s\n' '- return 0.0 (recommended)' '- raise ValueError' '' '**m3 — Label overlaps the price**' '' '**Impact:** the price is hidden on a narrow screen.')"
  run "$LINT" "$TASK/Review.md"
  ! grep -qF 'finding-ways' <<<"$output" || { echo "$output"; return 1; }
}

@test "a calque in Done.md is a finding" {
  python3 -c "print('# Done\n\n## Summary\n\n\u041f\u043e\u0432\u0435\u0434\u0435\u043d\u0438\u0435 \u043e\u043d \u0437\u0430\u043a\u0440\u0435\u043f\u043b\u044f\u0435\u0442 \u0442\u0435\u0441\u0442\u043e\u043c.')" | write Done.md
  label="$(python3 -c "print('\u0437\u0430\u043a\u0440\u0435\u043f\u043b\u044f\u0435\u0442 \u0442\u0435\u0441\u0442\u043e\u043c')")"
  expect 1 "Done.md: calque: $label (Summary)"
}

# question-options: the open-questions gate offers a question's options as buttons, and a question
# whose options carry no recommendation, or two, reached the owner with no answer to accept.
oq() { # $1 = the marks of A and B, as "  " / "R " / "RR"
  printf '# R\n\n## Open Questions\n\n- Q1. Which store keeps the cart for the session?\n'
  printf '  - A. The server copy%s\n' "$([ "${1:0:1}" = R ] && printf ' (recommended)')"
  printf '  - B. The local copy%s\n' "$([ "${1:1:1}" = R ] && printf ' (recommended)')"
}

@test "a question with options and no recommendation is a question-options finding, in Research and Reproduce" {
  oq '  ' | write Research.md
  cp "$TASK/Research.md" "$TASK/Reproduce.md"
  expect 1 'Research.md: question-options: options without (recommended) (Q1)' \
           'Reproduce.md: question-options: options without (recommended) (Q1)'
}

@test "a question with two recommended options is a question-options finding" {
  oq RR | write Research.md
  expect 1 'Research.md: question-options: options with more than one (recommended) (Q1)'
}

@test "a question without options is a question-options finding" {
  write Research.md <<'MD'
## Open questions

- **Q1.** Should checkout refuse an expired promo code?
MD
  expect 1 'Research.md: question-options: options absent (Q1)'
}

@test "a proposal in a question line is a question-options finding" {
  write Research.md <<'MD'
## Open questions

- **Q1.** Should checkout refuse an expired promo code? Recommendation: refuse.
MD
  expect 1 'Research.md: question-options: options in the question line (Q1)'
}

@test "a question with exactly one recommended option passes" {
  oq 'R ' | write Reproduce.md
  expect 0
}

@test "a resolved question keeps its unmarked options without a finding" {
  write Research.md <<'MD'
# R

## Open Questions

- [RESOLVED] [q1] Which store keeps the cart for the session?
  - A. The server copy
  - B. The local copy
  - The server copy, since the cart follows the account.
MD
  expect 0
}

@test "the decision log of Questions.md gets no question-options finding" {
  write Questions.md <<'MD'
# Questions

## Open Questions Log

- [Research] Q1 — **Question:** which store keeps the cart for the session?
  **Decision:** the server copy, since the cart follows the account.
  **Rejected:** the local copy, because a second device would not see it.
  **Decided by:** owner, 2026-12-15
  - A. The server copy
  - B. The local copy
MD
  run "$LINT" "$TASK"
  ! grep -qF 'question-options' <<<"$output" || { echo "$output"; return 1; }
}

@test "a key after the gate's closing mark names its title" {
  write Research.md <<'MD'
# R

## Open Questions

- [RESOLVED] Q1. Which store keeps the cart for the session?
  - The server copy, since the cart follows the account.
- [DEFERRED] Q2. Which cache keeps the prices between visits?
- [ASSUMED] Q3. Which key names the cart of a guest?
  - The device id, since a guest has no account.
MD
  expect 0
}

@test "an entry decided by an agent gets no finding" {
  write Questions.md <<'MD'
## Open Questions Log

- [Plan] Q1 — **Question:** which store keeps the cart?
  **Decision:** the server copy
  **Rejected:** the local copy
  **Decided by:** agent (Plan, auto), 2026-12-25
MD
  expect 0
}

# A finding whose advice asks no change now carries one **Not now:** with text, never beside **Ways:**.
not_now_lint_review() {
  write Review.md <<MD
[REVIEW_STATUS] = APPROVED

## Findings

**m2 — Percent divides by zero**

**Impact:** the share column crashes on an empty total.
$1
MD
}

@test "an empty Not now is a finding-not-now finding" {
  not_now_lint_review '**Not now:**'
  run "$LINT" "$TASK/Review.md"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  grep -qxF 'Review.md: finding-not-now: Not now without text (m2)' <<<"$output" || { echo "$output"; return 1; }
}

@test "two Not now labels in one finding are a finding-not-now finding" {
  not_now_lint_review "$(printf '%s\n' '**Not now:** as is' '**Not now:** later')"
  run "$LINT" "$TASK/Review.md"
  grep -qxF 'Review.md: finding-not-now: more than one Not now (m2)' <<<"$output" || { echo "$output"; return 1; }
}

@test "Not now together with Ways is a finding-not-now finding" {
  not_now_lint_review "$(printf '%s\n' '**Not now:** as is' '' '**Ways:**' '- return 0.0 (recommended)' '- raise ValueError')"
  run "$LINT" "$TASK/Review.md"
  grep -qxF 'Review.md: finding-not-now: Not now with Ways (m2)' <<<"$output" || { echo "$output"; return 1; }
}

@test "one Not now with text is silent" {
  not_now_lint_review '**Not now:** narrow it when the device numbers come'
  run "$LINT" "$TASK/Review.md"
  ! grep -qF 'finding-not-now' <<<"$output" || { echo "$output"; return 1; }
}

# A finding whose advice names no change carries one **Leave as is:** with text, only under Minor,
# never beside **Ways:** or **Not now:**.
as_is_lint_review() { # $1 = what stands under the finding, $2 = the section heading's word, $3 = the id
  write Review.md <<MD
[REVIEW_STATUS] = APPROVED

## Findings

### ${2:-Minor}

**${3:-m2} — Coverage threshold has no test**

**Impact:** a lowered threshold goes unnoticed.
$1
MD
}

as_is_expect() { # $1 = the message after the class
  run "$LINT" "$TASK/Review.md"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  grep -qxF "Review.md: finding-leave-as-is: $1" <<<"$output" || { echo "$output"; return 1; }
}

@test "an empty Leave as is is a finding-leave-as-is finding" {
  as_is_lint_review '**Leave as is:**'
  as_is_expect 'Leave as is without text (m2)'
}

@test "two Leave as is labels in one finding are a finding-leave-as-is finding" {
  as_is_lint_review "$(printf '%s\n' '**Leave as is:** harmless' '**Leave as is:** cheap')"
  as_is_expect 'more than one Leave as is (m2)'
}

@test "Leave as is together with Ways is a finding-leave-as-is finding" {
  as_is_lint_review "$(printf '%s\n' '**Leave as is:** harmless' '' '**Ways:**' '- add the test (recommended)' '- drop the threshold')"
  as_is_expect 'Leave as is with Ways (m2)'
}

@test "Leave as is together with Not now is a finding-leave-as-is finding" {
  as_is_lint_review "$(printf '%s\n' '**Leave as is:** harmless' '**Not now:** add the test with the next gate')"
  as_is_expect 'Leave as is with Not now (m2)'
}

@test "Leave as is under Critical or Major is a finding-leave-as-is finding" {
  for s in Critical major 'Critical (Must Fix)' 'Major issues' 'MAJOR:'; do
    as_is_lint_review '**Leave as is:** harmless' "$s" M2
    as_is_expect 'Leave as is on a blocking finding (M2)' || { echo "section $s"; return 1; }
  done
}

@test "Leave as is is silent under a heading that only mentions Critical or Major" {
  for s in 'Minor (nothing Critical)' 'Non-critical' 'Majority of notes'; do
    as_is_lint_review '**Leave as is:** harmless' "$s"
    run "$LINT" "$TASK/Review.md"
    [ "$status" -eq 0 ] || { echo "section $s: $output"; return 1; }
  done
}

# $1 = the lines between ## Findings and the finding M2, which carries Leave as is.
as_is_grouped() {
  write Review.md <<MD
[REVIEW_STATUS] = CHANGES_REQUESTED

## Findings

$1

**M2 — The threshold has no test**

**Impact:** a lowered threshold goes unnoticed.
**Leave as is:** the test takes a minute
MD
}

@test "Leave as is under a severity written as a bold line is on a blocking finding" {
  for g in '**Critical**' '**Major:**' '- **Major**:' '**Critical (Must Fix)**' "$(printf '%s\n' '**Minor**' '' '**Major**')"; do
    as_is_grouped "$g"
    as_is_expect 'Leave as is on a blocking finding (M2)' || { echo "group: $g"; return 1; }
  done
}

@test "a sub-heading inside Major keeps its findings blocking" {
  for g in "$(printf '%s\n' '### Major' '' '#### Checkout')" "$(printf '%s\n' '### Major' '' '#### Checkout' '' '#### Cart')" \
           "$(printf '%s\n' '### Major' '' '**Checkout screen**')"; do
    as_is_grouped "$g"
    as_is_expect 'Leave as is on a blocking finding (M2)' || { echo "group: $g"; return 1; }
  done
}

@test "a later group ends a blocking one" {
  for g in "$(printf '%s\n' '### Major' '' '### Discussion')" "$(printf '%s\n' '**Major**' '' '**Minor**')" \
           "$(printf '%s\n' '**Major**' '' '### Notes')" "$(printf '%s\n' '**Major**' '' '**Style notes**')" \
           "$(printf '%s\n' '### Major' '' '**Minor**')" "$(printf '%s\n' '### Major' '' '#### Low')" \
           "$(printf '%s\n' '### Major' '' '#### Checkout' '' '### Discussion')"; do
    as_is_grouped "$g"
    run "$LINT" "$TASK/Review.md"
    ! grep -qF 'on a blocking finding' <<<"$output" || { echo "group: $g: $output"; return 1; }
  done
}

@test "a bold label with text after it inside a finding is no severity group" {
  as_is_grouped "$(printf '%s\n' '### Minor' '' '**m1 — Label overlaps**' '' '**Major:** only on the smallest screen')"
  run "$LINT" "$TASK/Review.md"
  ! grep -qF 'on a blocking finding' <<<"$output" || { echo "$output"; return 1; }
}

@test "one Leave as is with text under Minor is silent" {
  as_is_lint_review '**Leave as is:** the threshold cannot be checked without these tests'
  run "$LINT" "$TASK/Review.md"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  ! grep -qF 'finding-leave-as-is' <<<"$output" || { echo "$output"; return 1; }
}

# A repeated id names no single finding, so a message about one of them carries its title too.
repeated_id_review() { # $1 = what stands under the first M1, $2 = what stands under the second
  write Review.md <<MD
[REVIEW_STATUS] = APPROVED

## Findings

**M1. Label overlaps**

**Impact:** the label covers the price.

$1

**M1. Price is clipped**

**Impact:** the price is cut off.

$2
MD
}

@test "two findings with one id and bad Ways get two different finding-ways lines" {
  one_way="$(printf '%s\n' '**Ways:**' '- return 0.0 (recommended)')"
  repeated_id_review "$one_way" "$one_way"
  run "$LINT" "$TASK/Review.md"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  grep -qxF 'Review.md: finding-ways: ways with fewer than two options (M1 «Label overlaps»)' <<<"$output" || { echo "$output"; return 1; }
  grep -qxF 'Review.md: finding-ways: ways with fewer than two options (M1 «Price is clipped»)' <<<"$output" || { echo "$output"; return 1; }
}

@test "only the finding of a repeated id with bad Ways is named" {
  one_way="$(printf '%s\n' '**Ways:**' '- return 0.0 (recommended)')"
  two_ways="$(printf '%s\n' '**Ways:**' '- return 0.0 (recommended)' '- raise ValueError')"
  repeated_id_review "$one_way" "$two_ways"
  run "$LINT" "$TASK/Review.md"
  grep -qxF 'Review.md: finding-ways: ways with fewer than two options (M1 «Label overlaps»)' <<<"$output" || { echo "$output"; return 1; }
  ! grep -qF 'Price is clipped' <<<"$output" || { echo "$output"; return 1; }
}

@test "two findings with one id and an empty Not now get two different finding-not-now lines" {
  repeated_id_review '**Not now:**' '**Not now:**'
  run "$LINT" "$TASK/Review.md"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  grep -qxF 'Review.md: finding-not-now: Not now without text (M1 «Label overlaps»)' <<<"$output" || { echo "$output"; return 1; }
  grep -qxF 'Review.md: finding-not-now: Not now without text (M1 «Price is clipped»)' <<<"$output" || { echo "$output"; return 1; }
}

# finding-ways: ways in prose. A finding that lists ways of fixing in prose, with no Ways and no
# Not now, is reported once. The Russian text is written as \u escapes and decoded by ru_text.
ru_text() { python3 -c 'import sys; sys.stdout.write(sys.argv[1].encode("ascii").decode("unicode_escape"))' "$1"; }

# prose_ways_review <text>: a Review.md with the one finding m2 whose body is the text, with its own line.
prose_ways_review() {
  { printf '[REVIEW_STATUS] = APPROVED\n\n## Findings\n\n- **m2. Discounts unchecked.** Recommendation: not blocking. '; printf '%s\n' "$1"; } | write Review.md
}

@test "a finding with two ways in prose is finding-ways: ways in prose" {
  # Reads: Either add a check of the discount keys, or leave it until the discount config.
  prose_ways_review "$(ru_text '\u041b\u0438\u0431\u043e \u0434\u043e\u0431\u0430\u0432\u0438\u0442\u044c \u043f\u0440\u043e\u0432\u0435\u0440\u043a\u0443 \u043a\u043b\u044e\u0447\u0435\u0439 \u0441\u043a\u0438\u0434\u043e\u043a, \u043b\u0438\u0431\u043e \u043e\u0441\u0442\u0430\u0432\u0438\u0442\u044c \u0434\u043e \u043a\u043e\u043d\u0444\u0438\u0433\u0430 \u0441\u043a\u0438\u0434\u043e\u043a.')"
  expect 1 'Review.md: finding-ways: ways in prose (m2)'
}

@test "the same finding with Not now passes" {
  # The prose carries a choice pair, so only the Not now line keeps it silent.
  # Reads: Either add a check of the discount keys, or leave it until the discount config.
  prose_ways_review "$(ru_text '\u041b\u0438\u0431\u043e \u0434\u043e\u0431\u0430\u0432\u0438\u0442\u044c \u043f\u0440\u043e\u0432\u0435\u0440\u043a\u0443 \u043a\u043b\u044e\u0447\u0435\u0439 \u0441\u043a\u0438\u0434\u043e\u043a, \u043b\u0438\u0431\u043e \u043e\u0441\u0442\u0430\u0432\u0438\u0442\u044c \u0434\u043e \u043a\u043e\u043d\u0444\u0438\u0433\u0430 \u0441\u043a\u0438\u0434\u043e\u043a.')"
  printf '%s\n' "- **Not now:** $(ru_text '\u043e\u0441\u0442\u0430\u0432\u0438\u0442\u044c \u0434\u043e \u043a\u043e\u043d\u0444\u0438\u0433\u0430 \u0441\u043a\u0438\u0434\u043e\u043a; \u0442\u043e\u0433\u0434\u0430 \u0434\u043e\u0431\u0430\u0432\u0438\u0442\u044c \u043f\u0440\u043e\u0432\u0435\u0440\u043a\u0443 \u043a\u043b\u044e\u0447\u0435\u0439.')" >>"$TASK/Review.md"
  expect 0
}

@test "the same finding with Leave as is passes" {
  # The prose carries a choice pair, so only the Leave as is line keeps it silent.
  # Reads: Either add a check of the discount keys, or leave it until the discount config.
  prose_ways_review "$(ru_text '\u041b\u0438\u0431\u043e \u0434\u043e\u0431\u0430\u0432\u0438\u0442\u044c \u043f\u0440\u043e\u0432\u0435\u0440\u043a\u0443 \u043a\u043b\u044e\u0447\u0435\u0439 \u0441\u043a\u0438\u0434\u043e\u043a, \u043b\u0438\u0431\u043e \u043e\u0441\u0442\u0430\u0432\u0438\u0442\u044c \u0434\u043e \u043a\u043e\u043d\u0444\u0438\u0433\u0430 \u0441\u043a\u0438\u0434\u043e\u043a.')"
  printf '%s\n' "- **Leave as is:** $(ru_text '\u043e\u0441\u0442\u0430\u0432\u0438\u0442\u044c \u0434\u043e \u043a\u043e\u043d\u0444\u0438\u0433\u0430 \u0441\u043a\u0438\u0434\u043e\u043a; \u0442\u043e\u0433\u0434\u0430 \u0434\u043e\u0431\u0430\u0432\u0438\u0442\u044c \u043f\u0440\u043e\u0432\u0435\u0440\u043a\u0443 \u043a\u043b\u044e\u0447\u0435\u0439.')" >>"$TASK/Review.md"
  expect 0
}

@test "a Russian or pair with a comma between the parts is found too" {
  # Reads: Either remove the discount code, or keep it for the cart.
  prose_ways_review "$(ru_text '\u0418\u043b\u0438 \u0443\u0431\u0440\u0430\u0442\u044c \u043f\u0440\u043e\u043c\u043e\u043a\u043e\u0434, \u0438\u043b\u0438 \u043e\u0441\u0442\u0430\u0432\u0438\u0442\u044c \u0435\u0433\u043e \u0432 \u043a\u043e\u0440\u0437\u0438\u043d\u0435.')"
  expect 1 'Review.md: finding-ways: ways in prose (m2)'
}

@test "a lone Russian or, and a pair inside backticks, pass" {
  # Reads: Check the cart or the promo code.
  prose_ways_review "$(ru_text '\u041f\u0440\u043e\u0432\u0435\u0440\u0438\u0442\u044c \u043a\u043e\u0440\u0437\u0438\u043d\u0443 \u0438\u043b\u0438 \u043f\u0440\u043e\u043c\u043e\u043a\u043e\u0434.') The form \`either a or b\` is shown."
  expect 0
}

@test "an English either … or in prose is found" {
  { printf '[REVIEW_STATUS] = APPROVED\n\n## Findings\n\n'
    printf '%s\n\n' '- **m2. Discounts unchecked.** Recommendation: not blocking.'
    printf '%s\n' '- **m3. Cart total drifts.** Recommendation: either round each line or round the total.'; } | write Review.md
  expect 1 'Review.md: finding-ways: ways in prose (m3)'
}

@test "an English Either right after a bold title is found" {
  { printf '[REVIEW_STATUS] = APPROVED\n\n## Findings\n\n'
    printf '%s\n' '- **m3. Cart total drifts.** Either round each line or round the total.'; } | write Review.md
  expect 1 'Review.md: finding-ways: ways in prose (m3)'
}

@test "an English Either right after a bold Recommendation label is found" {
  { printf '[REVIEW_STATUS] = APPROVED\n\n## Findings\n\n'
    printf '%s\n' '- **m3. Cart total drifts.** **Recommendation:** Either round each line or round the total.'; } | write Review.md
  expect 1 'Review.md: finding-ways: ways in prose (m3)'
}

@test "an English either on a continuation line after a bold label is found" {
  { printf '[REVIEW_STATUS] = APPROVED\n\n## Findings\n\n'
    printf '%s\n' '- **m3. Cart total drifts.** The total is off by a cent.' '  **Recommendation:** either round each line or round the total.'; } | write Review.md
  expect 1 'Review.md: finding-ways: ways in prose (m3)'
}

@test "an English either inside a descriptive sentence is not a choice" {
  prose_ways_review "The view crashes when either the cart or the total is empty. Recommendation: guard the empty cart."
  expect 0
}

@test "an English either that opens a sentence is found" {
  prose_ways_review "The view crashes on an empty cart. Either guard the cart or hide the view."
  expect 1 'Review.md: finding-ways: ways in prose (m2)'
}

@test "a finding with Ways that also says either … or in prose passes" {
  { printf '[REVIEW_STATUS] = APPROVED\n\n## Findings\n\n'
    printf '%s\n\n' '- **m2. Cart total drifts.** Either round each line or round the total.'
    printf '%s\n' '  **Ways:**' '  - round each line (recommended)' '  - round the total'; } | write Review.md
  run "$LINT" "$TASK"
  ! grep -qF 'ways in prose' <<<"$output" || { echo "$output"; return 1; }
}

# plan-waits: a phase of Plan.md that waits for an answer names a question the task holds.
waiting() { printf '# Plan\n\n### Phase 1\n\n**Waits for answer:** %s\n' "$1" | write "${2:-Plan.md}"; }

@test "a wait line naming no question of the task is a plan-waits finding" {
  waiting Q9
  expect 1 'Plan.md: plan-waits: no such question (Q9)'
}

@test "a wait line with no question id is a plan-waits finding" {
  waiting 'the owner'
  expect 1 'Plan.md: plan-waits: no question id (Phase 1)'
}

@test "a question the log beside the plan holds is no plan-waits finding" {
  waiting Q9
  printf '%s\n' '## Open Questions Log' '' '- [Plan] Q9 — **Question:** which store keeps the cart?' \
    '  **Decision:** the server copy' | write Questions.md
  expect 0
}

@test "a wait line outside Plan.md is not read" {
  waiting Q9 Research.md
  expect 0
}

@test "what a wait line holds and cannot be read is named by plan-waits" {
  waiting 'Q2-bis'
  expect 1 'Plan.md: plan-waits: not a question id (Q2-bis)'
  waiting 'the owner,'
  expect 1 'Plan.md: plan-waits: the line ends in a comma (Phase 1)'
}

@test "a Plan again line is a machine line, a list item, a checkbox or a colon outside the bold too" {
  printf '%s\n' '# Plan' '' '## Open Questions' '' '- [RESOLVED] Q2. Should the cart keep its items?' '  - No' \
    '  **Plan again:** Q2: No' '' '**Plan again:** C1' '' '## Notes' '' '- [ ] **Plan again**: C1' | write Plan.md
  expect 0
}

@test "a wait line after a checkbox or with the colon outside the bold is read, and is no prose" {
  printf '# Plan\n\n### Phase 1\n\n- [ ] **Waits for answer**: Q9\n' | write Plan.md
  expect 1 'Plan.md: plan-waits: no such question (Q9)'
}

@test "label: a numbered question is its own title, however short" {
  write Done.md <<'MD'
# Done

## Summary

The cart keeps its goods between visits.

## Decided without the owner

- Q1. Which store? → the server copy
- Q2. Keep it? → yes, until the next release
- **Q3.** Why? → the shoppers asked for it
- [ASSUMED] Q4. `CartStore`? → the server copy
- **Q5. Why?** → the shoppers asked for it
MD
  expect 0
}

@test "label: only a period and a question let a short title pass" {
  write Done.md <<'MD'
# Done

## Summary

The cart keeps its goods between visits.

- Q1 server copy
- Q2: server copy
- Q3: Which store?
- Q4. Server copy.
- Q5. ?
- The choice Q6? stands.
MD
  expect 1 'Done.md: label: label without a gloss: Q1 in "Q1 server copy" (Summary)' \
    'Done.md: label: label without a gloss: Q2 in "Q2: server copy" (Summary)' \
    'Done.md: label: label without a gloss: Q3 in "Q3: Which store?" (Summary)' \
    'Done.md: label: label without a gloss: Q4 in "Q4. Server copy." (Summary)' \
    'Done.md: label: label without a gloss: Q5 in "Q5. ?" (Summary)' \
    'Done.md: label: label without a gloss: Q6 in "The choice Q6?" (Summary)'
}
