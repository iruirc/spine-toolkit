#!/usr/bin/env bats
# The fix choice after Review takes the findings from Review.md by their ids and reads the owner's
# typed reply against them, so the set of findings a fix round gets is the script's, never a model's
# retelling. These hold scripts/fix-choice.sh list and parse. Russian words never appear in this
# file: lint-i18n.sh keeps Cyrillic out of it.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  FC="$ROOT/scripts/fix-choice.sh"
  R="$BATS_TEST_TMPDIR/Review.md"
}

unescape() { python3 -c 'import sys; print(sys.argv[1].encode("ascii").decode("unicode_escape"))' "$1"; }

# A review with a Major, a Minor and a For Done finding, each opened by a bold id.
grouped() {
  cat >"$R" <<'MD'
[REVIEW_STATUS] = APPROVED

## Summary

The cart total is right again.

## Findings

### Major

**M1. Total goes below zero**

**Impact:** a shopper who removes the last item sees a negative total.

### Minor

- **m1 — Label overlaps the price**

## For Done

**m2: Plan count is off**
MD
}

@test "list reads bold findings under severity groups and For Done" {
  grouped
  run "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=M1 section=Major ways=0 title=Total goes below zero' \
    'finding id=m1 section=Minor ways=0 title=Label overlaps the price' \
    'finding id=m2 section=For Done ways=0 title=Plan count is off')" ] || { echo "$output"; return 1; }
}

@test "list reads findings written as headings" {
  cat >"$R" <<'MD'
## Findings

### Rounding is done twice (M1)

**Impact:** a shopper may see a total one cent off.

### M2. Coupon applies twice
MD
  run "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=M1 section=Findings ways=0 title=Rounding is done twice' \
    'finding id=M2 section=Findings ways=0 title=Coupon applies twice')" ] || { echo "$output"; return 1; }
}

@test "list --only keeps the named findings" {
  grouped
  run "$FC" list "$R" --only m1 m2
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Minor ways=0 title=Label overlaps the price' \
    'finding id=m2 section=For Done ways=0 title=Plan count is off')" ] || { echo "$output"; return 1; }
}

@test "list exits 1 when the review has no finding" {
  printf '## Summary\n\nAll good.\n' >"$R"
  run "$FC" list "$R"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ -z "$output" ]
}

@test "list exits 2 on a finding without an id and on a duplicate, and lists the one without an id as id=?" {
  cat >"$R" <<'MD'
## Findings

**Total goes below zero**

**M1. Coupon applies twice**

**M1. Label overlaps the price**
MD
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 2 ] || { echo "$output $stderr"; return 1; }
  grep -qF 'fix-choice: 3: finding without an id' <<<"$stderr" || { echo "$stderr"; return 1; }
  grep -qF 'fix-choice: 7: duplicate id M1' <<<"$stderr" || { echo "$stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=? section=Findings ways=0 title=Total goes below zero' \
    'finding id=M1 section=Findings ways=0 title=Coupon applies twice')" ] || { echo "$output"; return 1; }
}

@test "a label inside a finding is not a finding" {
  cat >"$R" <<'MD'
## Findings

**M1. Total goes below zero**

**Impact:** a shopper sees a negative total at checkout.
**Files:** cart.swift
MD
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = 'finding id=M1 section=Findings ways=0 title=Total goes below zero' ]
}

@test "a fenced block is not read" {
  printf '## Findings\n\n**M1. Total**\n\n```\n**Total goes below zero**\n**M2. Fake**\n```\n' >"$R"
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = 'finding id=M1 section=Findings ways=0 title=Total' ]
}

@test "list exits 2 on a missing file and on no arguments" {
  run "$FC" list "$BATS_TEST_TMPDIR/none.md"
  [ "$status" -eq 2 ]
  run "$FC"
  [ "$status" -eq 2 ]
}

@test "list finds the Findings section at any heading level and stops at its sibling" {
  cat >"$R" <<'MD'
# Review — 004 cart total

### Findings

#### Minor

**m1. Total goes below zero**

- **Category:** Testing

### Previous findings

**M9. An old one**
MD
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = 'finding id=m1 section=Minor ways=0 title=Total goes below zero' ] || { echo "$output"; return 1; }
}

@test "parse names the findings the reply names" {
  grouped
  run "$FC" parse "$R" <<<'fix m1 and m2: test first'
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'named id=m1' 'named id=m2')" ] || { echo "$output"; return 1; }
}

@test "parse matches a case-folded id when no exact one exists" {
  printf '## Findings\n\n**M1. Total**\n\n**m2. Label**\n' >"$R"
  run "$FC" parse "$R" <<<'m1 M2'
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'named id=M1' 'named id=m2')" ] || { echo "$output"; return 1; }
}

@test "parse keeps M1 and m1 apart" {
  grouped
  run "$FC" parse "$R" <<<'fix M1'
  [ "$status" -eq 0 ] && [ "$output" = 'named id=M1' ] || { echo "$output"; return 1; }
  run "$FC" parse "$R" <<<'fix m1'
  [ "$status" -eq 0 ] && [ "$output" = 'named id=m1' ] || { echo "$output"; return 1; }
}

@test "parse reports an id the review does not hold" {
  grouped
  run "$FC" parse "$R" <<<'fix m7'
  [ "$status" -eq 3 ] || { echo "$output"; return 1; }
  [ "$output" = 'unknown token=m7' ] || { echo "$output"; return 1; }
}

@test "parse ignores tokens of other letters" {
  grouped
  run "$FC" parse "$R" <<<'fix m1 in R2, phase 2'
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = 'named id=m1' ] || { echo "$output"; return 1; }
}

@test "parse exits 1 when nothing is named" {
  grouped
  run "$FC" parse "$R" <<<'go on'
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ -z "$output" ]
}

@test "parse keeps Cyrillic around ids apart and names each finding once" {
  grouped
  fix="$(unescape '\u0438\u0441\u043f\u0440\u0430\u0432\u044c')"
  run "$FC" parse "$R" <<<"$fix m1,m2 \`m1\` ${fix}m2"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'named id=m1' 'named id=m2')" ] || { echo "$output"; return 1; }
}

@test "parse --only turns a finding outside the stop into unknown" {
  grouped
  run "$FC" parse "$R" --only m1 <<<'m1 m2'
  [ "$status" -eq 3 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'named id=m1' 'unknown token=m2')" ] || { echo "$output"; return 1; }
}

@test "a finding heading at the level of its Findings heading is read" {
  cat >"$R" <<'MD'
[REVIEW_STATUS] = CHANGES_REQUESTED

### Findings

### M1. Total goes negative

**Impact:** a shopper sees a negative total.

### Previous findings

**M9. An old one**
MD
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = 'finding id=M1 section=Findings ways=0 title=Total goes negative' ] || { echo "$output"; return 1; }
}

@test "a short bold check label is not a finding without an id" {
  cat >"$R" <<'MD'
## Findings

#### Checked, no remarks

- **Regression.** the set matches the diff.
- **Impact**: none.
- **Verdict: ok**

**Total goes below zero in the cart view.**
MD
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 2 ] || { echo "$output $stderr"; return 1; }
  [ "$(grep -c 'finding without an id' <<<"$stderr")" -eq 1 ] || { echo "$stderr"; return 1; }
  grep -qF 'fix-choice: 9: finding without an id' <<<"$stderr" || { echo "$stderr"; return 1; }
}

@test "parse never names a finding without an id" {
  printf '## Findings\n\n**Total goes below zero**\n\n**m1. Label**\n' >"$R"
  run --separate-stderr "$FC" parse "$R" <<<'fix m1 and ?'
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = 'named id=m1' ] || { echo "$output"; return 1; }
}

@test "parse names every finding of a range" {
  printf '## Findings\n\n**m1. A**\n\n**m2. B**\n\n**m3. C**\n\n**s1. D**\n' >"$R"
  for reply in 'fix m1-m3' 'fix m1 - m3' "fix m1$(unescape '\u2013')m3" "fix m1$(unescape '\u2026')m3" 'fix m1..m3'; do
    run "$FC" parse "$R" <<<"$reply"
    [ "$status" -eq 0 ] || { echo "$reply: $output"; return 1; }
    [ "$output" = "$(printf '%s\n' 'named id=m1' 'named id=m2' 'named id=m3')" ] || { echo "$reply: $output"; return 1; }
  done
  run "$FC" parse "$R" <<<'fix m2-m5'
  [ "$status" -eq 3 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'named id=m2' 'named id=m3' 'unknown token=m5')" ] || { echo "$output"; return 1; }
}

@test "a middle dot separates an id from its title" {
  printf '## Findings\n\n**M1 \302\267 Total goes below zero**\n' >"$R"
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = 'finding id=M1 section=Findings ways=0 title=Total goes below zero' ] || { echo "$output"; return 1; }
}

@test "a short bold line standing alone is a heading, not a finding" {
  printf '## Findings\n\n**Minor**\n\n**m1. Label overlaps the price**\n\n## For Done\n\n**Approve**\n' >"$R"
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = 'finding id=m1 section=Findings ways=0 title=Label overlaps the price' ] || { echo "$output"; return 1; }
}

# A finding whose recommendation leaves a choice lists its ways under **Ways:**, one (recommended).
ways_review() {
  cat >"$R" <<'MD'
## Findings

### Minor

**m1 — Average divides by zero**

**Impact:** a report on an empty sample crashes.

**Ways:**
- return 0.0 (recommended)
- raise ValueError with a message

**m2 — Percent divides by zero**

**Impact:** the share column crashes on an empty total.

**Ways:**
- clamp the total to one
- return 0.0 (recommended)
MD
}

@test "list prints the ways of a finding and which one is recommended" {
  ways_review
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Minor ways=2 title=Average divides by zero' \
    'way id=m1 recommended=1 text=return 0.0' \
    'way id=m1 recommended=0 text=raise ValueError with a message' \
    'finding id=m2 section=Minor ways=2 title=Percent divides by zero' \
    'way id=m2 recommended=0 text=clamp the total to one' \
    'way id=m2 recommended=1 text=return 0.0')" ] || { echo "$output"; return 1; }
}

@test "list --only keeps the ways of the findings it keeps" {
  ways_review
  run --separate-stderr "$FC" list "$R" --only m2
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m2 section=Minor ways=2 title=Percent divides by zero' \
    'way id=m2 recommended=0 text=clamp the total to one' \
    'way id=m2 recommended=1 text=return 0.0')" ] || { echo "$output"; return 1; }
}

@test "ways in a fenced block or outside a finding are not read" {
  cat >"$R" <<'MD'
## Summary

**Ways:**
- one (recommended)
- two

## Findings

**M1. Total goes below zero**

```
**Ways:**
- one (recommended)
- two
```
MD
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = 'finding id=M1 section=Findings ways=0 title=Total goes below zero' ] || { echo "$output"; return 1; }
}

@test "the ways of a list-form finding are read from its indented sub-items" {
  cat >"$R" <<'MD'
## Findings

- **m2 — Percent divides by zero**
  **Ways:**
  - return 0.0 (recommended)
  - raise ValueError
- **m3 — Label overlaps the price**
MD
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m2 section=Findings ways=2 title=Percent divides by zero' \
    'way id=m2 recommended=1 text=return 0.0' \
    'way id=m2 recommended=0 text=raise ValueError' \
    'finding id=m3 section=Findings ways=0 title=Label overlaps the price')" ] || { echo "$output"; return 1; }
}

@test "recommended counts only at the end of a way" {
  printf '## Findings\n\n**m1. Old API stays**\n\n**Ways:**\n- keep the (recommended) API as is\n- drop it (recommended)\n' >"$R"
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Findings ways=2 title=Old API stays' \
    'way id=m1 recommended=0 text=keep the (recommended) API as is' \
    'way id=m1 recommended=1 text=drop it')" ] || { echo "$output"; return 1; }
}

@test "a blank line ends the ways of a finding" {
  printf '## Findings\n\n**m1. Average divides by zero**\n\n**Ways:**\n- return 0.0 (recommended)\n- raise ValueError\n\n- the empty sample comes from the import job\n' >"$R"
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Findings ways=2 title=Average divides by zero' \
    'way id=m1 recommended=1 text=return 0.0' \
    'way id=m1 recommended=0 text=raise ValueError')" ] || { echo "$output"; return 1; }
}
