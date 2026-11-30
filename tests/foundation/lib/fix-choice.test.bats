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
  [ "$output" = "$(printf '%s\n' 'finding id=M1 section=Major title=Total goes below zero' \
    'finding id=m1 section=Minor title=Label overlaps the price' \
    'finding id=m2 section=For Done title=Plan count is off')" ] || { echo "$output"; return 1; }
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
  [ "$output" = "$(printf '%s\n' 'finding id=M1 section=Findings title=Rounding is done twice' \
    'finding id=M2 section=Findings title=Coupon applies twice')" ] || { echo "$output"; return 1; }
}

@test "list --only keeps the named findings" {
  grouped
  run "$FC" list "$R" --only m1 m2
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Minor title=Label overlaps the price' \
    'finding id=m2 section=For Done title=Plan count is off')" ] || { echo "$output"; return 1; }
}

@test "list exits 1 when the review has no finding" {
  printf '## Summary\n\nAll good.\n' >"$R"
  run "$FC" list "$R"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ -z "$output" ]
}

@test "list exits 2 on a finding without an id and on a duplicate, and still lists the rest" {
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
  [ "$output" = 'finding id=M1 section=Findings title=Coupon applies twice' ] || { echo "$output"; return 1; }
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
  [ "$output" = 'finding id=M1 section=Findings title=Total goes below zero' ]
}

@test "a fenced block is not read" {
  printf '## Findings\n\n**M1. Total**\n\n```\n**Total goes below zero**\n**M2. Fake**\n```\n' >"$R"
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = 'finding id=M1 section=Findings title=Total' ]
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
  [ "$output" = 'finding id=m1 section=Minor title=Total goes below zero' ] || { echo "$output"; return 1; }
}
