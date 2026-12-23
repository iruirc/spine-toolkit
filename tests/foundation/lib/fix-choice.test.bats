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

# A review of four findings, m1 to m3 and s1, one line each.
fixture4() {
  printf '## Findings\n\n**m1. A**\n\n**m2. B**\n\n**m3. C**\n\n**s1. D**\n' >"$R"
}

@test "list reads bold findings under severity groups and For Done" {
  grouped
  run "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=M1 section=Major ways=0 deferred=0 as_is=0 title=Total goes below zero' \
    'finding id=m1 section=Minor ways=0 deferred=0 as_is=0 title=Label overlaps the price' \
    'finding id=m2 section=For Done ways=0 deferred=0 as_is=0 title=Plan count is off')" ] || { echo "$output"; return 1; }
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
  [ "$output" = "$(printf '%s\n' 'finding id=M1 section=Findings ways=0 deferred=0 as_is=0 title=Rounding is done twice' \
    'finding id=M2 section=Findings ways=0 deferred=0 as_is=0 title=Coupon applies twice')" ] || { echo "$output"; return 1; }
}

@test "list --only keeps the named findings" {
  grouped
  run "$FC" list "$R" --only m1 m2
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Minor ways=0 deferred=0 as_is=0 title=Label overlaps the price' \
    'finding id=m2 section=For Done ways=0 deferred=0 as_is=0 title=Plan count is off')" ] || { echo "$output"; return 1; }
}

@test "list exits 1 when the review has no finding" {
  printf '## Summary\n\nAll good.\n' >"$R"
  run "$FC" list "$R"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ -z "$output" ]
}

@test "list exits 2 on a finding without an id and on a duplicate, and lists both" {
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
  [ "$output" = "$(printf '%s\n' 'finding id=? section=Findings ways=0 deferred=0 as_is=0 title=Total goes below zero' \
    'finding id=M1 section=Findings ways=0 deferred=0 as_is=0 title=Coupon applies twice' \
    'finding id=M1 section=Findings ways=0 deferred=0 as_is=0 title=Label overlaps the price')" ] || { echo "$output"; return 1; }
}

# Two findings share M1; only the second carries ways and a Not now mark.
repeated() {
  cat >"$R" <<'MD'
## Findings

**M1. First**

**M1. Second**

**Ways:**
- rename
- drop it (recommended)

**Not now:** after the config lands

**M2. Third**
MD
}

@test "list prints a repeated id's ways and not_now under the finding that carries them" {
  repeated
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 2 ] || { echo "$status $output $stderr"; return 1; }
  grep -qF 'duplicate id M1' <<<"$stderr" || { echo "$stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=M1 section=Findings ways=0 deferred=0 as_is=0 title=First' \
    'finding id=M1 section=Findings ways=2 deferred=1 as_is=0 title=Second' \
    'not_now text=after the config lands' \
    'way id=M1 recommended=0 text=rename' \
    'way id=M1 recommended=1 text=drop it' \
    'finding id=M2 section=Findings ways=0 deferred=0 as_is=0 title=Third')" ] || { echo "$output"; return 1; }
}

@test "list --only keeps every finding of a repeated id" {
  repeated
  run --separate-stderr "$FC" list "$R" --only M1
  [ "$status" -eq 2 ] || { echo "$status $output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=M1 section=Findings ways=0 deferred=0 as_is=0 title=First' \
    'finding id=M1 section=Findings ways=2 deferred=1 as_is=0 title=Second' \
    'not_now text=after the config lands' \
    'way id=M1 recommended=0 text=rename' \
    'way id=M1 recommended=1 text=drop it')" ] || { echo "$output"; return 1; }
}

@test "parse names an id two findings share once" {
  repeated
  run --separate-stderr "$FC" parse "$R" <<<'m1: rename'
  [ "$status" -eq 0 ] || { echo "$status $output $stderr"; return 1; }
  [ "$output" = 'named id=M1 bare=0' ] || { echo "$output"; return 1; }
  grep -qF 'duplicate id M1' <<<"$stderr" || { echo "$stderr"; return 1; }
}

@test "check-line defers an id two findings share when its second finding is deferred" {
  repeated
  run --separate-stderr "$FC" check-line "$R" <<<'M1'
  [ "$status" -eq 4 ] || { echo "$status $output $stderr"; return 1; }
  [ "$output" = 'deferred id=M1 text=after the config lands' ] || { echo "$output"; return 1; }
  run --separate-stderr "$FC" check-line "$R" --checked M1 <<<'M1'
  [ "$status" -eq 0 ] || { echo "$status $output $stderr"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "check-line defers an id two findings share when its first finding is deferred" {
  printf '%s\n' '## Findings' '' '**M1. First**' '' '**Not now:** after the device numbers' '' '**M1. Second**' >"$R"
  run --separate-stderr "$FC" check-line "$R" <<<'M1'
  [ "$status" -eq 4 ] || { echo "$status $output $stderr"; return 1; }
  [ "$output" = 'deferred id=M1 text=after the device numbers' ] || { echo "$output"; return 1; }
}

@test "check-line defers an id two findings share named with a way" {
  repeated
  run --separate-stderr "$FC" check-line "$R" <<<'M1: rename'
  [ "$status" -eq 4 ] || { echo "$status $output $stderr"; return 1; }
  [ "$output" = 'deferred id=M1 text=after the config lands' ] || { echo "$output"; return 1; }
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
  [ "$output" = 'finding id=M1 section=Findings ways=0 deferred=0 as_is=0 title=Total goes below zero' ]
}

@test "a fenced block is not read" {
  printf '## Findings\n\n**M1. Total**\n\n```\n**Total goes below zero**\n**M2. Fake**\n```\n' >"$R"
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = 'finding id=M1 section=Findings ways=0 deferred=0 as_is=0 title=Total' ]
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
  [ "$output" = 'finding id=m1 section=Minor ways=0 deferred=0 as_is=0 title=Total goes below zero' ] || { echo "$output"; return 1; }
}

@test "parse names the findings the reply names" {
  grouped
  run "$FC" parse "$R" <<<'fix m1 and m2: test first'
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'named id=m1 bare=0' 'named id=m2 bare=0')" ] || { echo "$output"; return 1; }
}

@test "parse matches a case-folded id when no exact one exists" {
  printf '## Findings\n\n**M1. Total**\n\n**m2. Label**\n' >"$R"
  run "$FC" parse "$R" <<<'m1 M2'
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'named id=M1 bare=1' 'named id=m2 bare=1')" ] || { echo "$output"; return 1; }
}

@test "parse keeps M1 and m1 apart" {
  grouped
  run "$FC" parse "$R" <<<'fix M1'
  [ "$status" -eq 0 ] && [ "$output" = 'named id=M1 bare=0' ] || { echo "$output"; return 1; }
  run "$FC" parse "$R" <<<'fix m1'
  [ "$status" -eq 0 ] && [ "$output" = 'named id=m1 bare=0' ] || { echo "$output"; return 1; }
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
  [ "$output" = 'named id=m1 bare=0' ] || { echo "$output"; return 1; }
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
  [ "$output" = "$(printf '%s\n' 'named id=m1 bare=0' 'named id=m2 bare=0')" ] || { echo "$output"; return 1; }
}

@test "parse --only turns a finding outside the stop into unknown" {
  grouped
  run "$FC" parse "$R" --only m1 <<<'m1 m2'
  [ "$status" -eq 3 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'named id=m1 bare=1' 'unknown token=m2')" ] || { echo "$output"; return 1; }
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
  [ "$output" = 'finding id=M1 section=Findings ways=0 deferred=0 as_is=0 title=Total goes negative' ] || { echo "$output"; return 1; }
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
  [ "$output" = 'named id=m1 bare=0' ] || { echo "$output"; return 1; }
}

@test "parse names every finding of a range" {
  printf '## Findings\n\n**m1. A**\n\n**m2. B**\n\n**m3. C**\n\n**s1. D**\n' >"$R"
  for reply in 'fix m1-m3' 'fix m1 - m3' "fix m1$(unescape '\u2013')m3" "fix m1$(unescape '\u2026')m3" 'fix m1..m3'; do
    run "$FC" parse "$R" <<<"$reply"
    [ "$status" -eq 0 ] || { echo "$reply: $output"; return 1; }
    [ "$output" = "$(printf '%s\n' 'named id=m1 bare=0' 'named id=m2 bare=0' 'named id=m3 bare=0')" ] || { echo "$reply: $output"; return 1; }
  done
  run "$FC" parse "$R" <<<'fix m2-m5'
  [ "$status" -eq 3 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'named id=m2 bare=0' 'named id=m3 bare=0' 'unknown token=m5')" ] || { echo "$output"; return 1; }
}

# Each case: the reply, then the lines parse prints.
expect_parse() {
  local reply="$1"; shift
  run "$FC" parse "$R" <<<"$reply"
  [ "$status" -eq 0 ] || { echo "$reply: $status $output"; return 1; }
  [ "$output" = "$(printf '%s\n' "$@")" ] || { echo "$reply: $output"; return 1; }
}

@test "parse marks an id with no words of its own as bare" {
  grouped
  expect_parse 'm1 m2' 'named id=m1 bare=1' 'named id=m2 bare=1'
}

@test "parse does not count fillers, punctuation or backticks as words" {
  grouped
  for reply in 'm2 ok' 'm2 okay' 'm2 _' 'm2 too' 'm2 OK' '`m2`, also' "m2 $(unescape '\u0442\u043e\u0436\u0435')" "m2 $(unescape '\u0414\u0430')"; do
    expect_parse "$reply" 'named id=m2 bare=1' || return 1
  done
}

@test "parse gives the words after a list to every id of it" {
  grouped
  expect_parse 'm1 m2: record it in Done.md' 'named id=m1 bare=0' 'named id=m2 bare=0'
  expect_parse "m2, m1 $(unescape '\u2014') fix the test" 'named id=m2 bare=0' 'named id=m1 bare=0'
}

@test "parse keeps the words after an id from the ids before a semicolon" {
  grouped
  expect_parse 'm1; m2: rename' 'named id=m1 bare=1' 'named id=m2 bare=0'
}

@test "parse gives the words before the first id to every id" {
  grouped
  expect_parse 'fix m1 m2' 'named id=m1 bare=0' 'named id=m2 bare=0'
  expect_parse "$(unescape '\u0438\u0441\u043f\u0440\u0430\u0432\u044c') m1 m2" 'named id=m1 bare=0' 'named id=m2 bare=0'
}

@test "parse counts another id's letters and a number as words" {
  grouped
  expect_parse 'm2 R2' 'named id=m2 bare=0'
  expect_parse 'm2 phase 2' 'named id=m2 bare=0'
}

@test "parse gives a range's words to every id in it" {
  printf '## Findings\n\n**m1. A**\n\n**m2. B**\n\n**m3. C**\n' >"$R"
  expect_parse 'm1-m3 record in Done.md' 'named id=m1 bare=0' 'named id=m2 bare=0' 'named id=m3 bare=0'
  expect_parse 'm1-m3' 'named id=m1 bare=1' 'named id=m2 bare=1' 'named id=m3 bare=1'
  expect_parse '`m1`-`m3` ok' 'named id=m1 bare=1' 'named id=m2 bare=1' 'named id=m3 bare=1'
}

@test "parse marks a repeated id bare only when no mention has words" {
  grouped
  expect_parse "m2 m1; m2 record it in Done.md" 'named id=m2 bare=0' 'named id=m1 bare=1'
}

@test "the bare flag leaves exit codes and unknown lines as they were" {
  grouped
  run "$FC" parse "$R" <<<'m1; m7 fix'
  [ "$status" -eq 3 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'named id=m1 bare=1' 'unknown token=m7')" ] || { echo "$output"; return 1; }
}

@test "a middle dot separates an id from its title" {
  printf '## Findings\n\n**M1 \302\267 Total goes below zero**\n' >"$R"
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = 'finding id=M1 section=Findings ways=0 deferred=0 as_is=0 title=Total goes below zero' ] || { echo "$output"; return 1; }
}

@test "a short bold line standing alone is a heading, not a finding" {
  printf '## Findings\n\n**Minor**\n\n**m1. Label overlaps the price**\n\n## For Done\n\n**Approve**\n' >"$R"
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = 'finding id=m1 section=Findings ways=0 deferred=0 as_is=0 title=Label overlaps the price' ] || { echo "$output"; return 1; }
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
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Minor ways=2 deferred=0 as_is=0 title=Average divides by zero' \
    'way id=m1 recommended=1 text=return 0.0' \
    'way id=m1 recommended=0 text=raise ValueError with a message' \
    'finding id=m2 section=Minor ways=2 deferred=0 as_is=0 title=Percent divides by zero' \
    'way id=m2 recommended=0 text=clamp the total to one' \
    'way id=m2 recommended=1 text=return 0.0')" ] || { echo "$output"; return 1; }
}

@test "list --only keeps the ways of the findings it keeps" {
  ways_review
  run --separate-stderr "$FC" list "$R" --only m2
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m2 section=Minor ways=2 deferred=0 as_is=0 title=Percent divides by zero' \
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
  [ "$output" = 'finding id=M1 section=Findings ways=0 deferred=0 as_is=0 title=Total goes below zero' ] || { echo "$output"; return 1; }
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
  [ "$output" = "$(printf '%s\n' 'finding id=m2 section=Findings ways=2 deferred=0 as_is=0 title=Percent divides by zero' \
    'way id=m2 recommended=1 text=return 0.0' \
    'way id=m2 recommended=0 text=raise ValueError' \
    'finding id=m3 section=Findings ways=0 deferred=0 as_is=0 title=Label overlaps the price')" ] || { echo "$output"; return 1; }
}

@test "recommended counts only at the end of a way" {
  printf '## Findings\n\n**m1. Old API stays**\n\n**Ways:**\n- keep the (recommended) API as is\n- drop it (recommended)\n' >"$R"
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Findings ways=2 deferred=0 as_is=0 title=Old API stays' \
    'way id=m1 recommended=0 text=keep the (recommended) API as is' \
    'way id=m1 recommended=1 text=drop it')" ] || { echo "$output"; return 1; }
}

@test "a blank line ends the ways of a finding" {
  printf '## Findings\n\n**m1. Average divides by zero**\n\n**Ways:**\n- return 0.0 (recommended)\n- raise ValueError\n\n- the empty sample comes from the import job\n' >"$R"
  run --separate-stderr "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Findings ways=2 deferred=0 as_is=0 title=Average divides by zero' \
    'way id=m1 recommended=1 text=return 0.0' \
    'way id=m1 recommended=0 text=raise ValueError')" ] || { echo "$output"; return 1; }
}

# prompt <text>: the printed prompt the owner answered, as the file parse --prompt reads.
prompt() { printf '%s\n' "$1" >"$BATS_TEST_TMPDIR/prompt"; }

@test "parse --prompt drops a reply line that repeats a prompt line" {
  grouped
  prompt "$(printf '%s\n' 'Pick the findings:' '- m1 — Label overlaps the price')"
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' 'm1 — Label overlaps the price' 'M1: clamp the total at zero')"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'dropped text=m1 — Label overlaps the price' 'named id=M1 bare=0')" ] || { echo "$output"; return 1; }
}

@test "an echoed line matches through markers, quotes and spaces" {
  grouped
  prompt 'Send the line as it is'
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' '> "Send  the line as it is"' '1. Send the line as it is' 'M1: clamp the total at zero')"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'dropped text=> "Send  the line as it is"' 'dropped text=1. Send the line as it is' 'named id=M1 bare=0')" ] || { echo "$output"; return 1; }
}

@test "a reply that is only echo names nothing" {
  grouped
  body="$(printf '%s\n' 'Pick the findings:' '- m1 — Label overlaps the price')"
  prompt "$body"
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$body"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'dropped text=Pick the findings:' 'dropped text=- m1 — Label overlaps the price')" ] || { echo "$output"; return 1; }
}

@test "the offered line is kept because the prompt file leaves it out" {
  grouped
  prompt "$(printf '%s\n' 'Pick the findings:' '- m1 — Label overlaps the price')"
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<'M1: clamp the total at zero'
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = 'named id=M1 bare=0' ] || { echo "$output"; return 1; }
}

@test "--prompt and --only parse in either order" {
  grouped
  prompt "$(printf '%s\n' 'Pick the findings:' '- m1 — Label overlaps the price')"
  reply="$(printf '%s\n' 'm1 — Label overlaps the price' 'M1: clamp the total at zero')"
  run "$FC" parse "$R" --only M1 m1 --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$reply"
  first="$output"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" --only M1 m1 <<<"$reply"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$first" ] || { echo "$first / $output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'dropped text=m1 — Label overlaps the price' 'named id=M1 bare=0')" ] || { echo "$output"; return 1; }
}

@test "--prompt with a missing file is usage" {
  grouped
  run --separate-stderr "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/nope" <<<'M1'
  [ "$status" -eq 2 ]
  run --separate-stderr "$FC" parse "$R" --prompt <<<'M1'
  [ "$status" -eq 2 ]
}

@test "--prompt belongs to parse only" {
  grouped
  prompt 'anything'
  run --separate-stderr "$FC" list "$R" --prompt "$BATS_TEST_TMPDIR/prompt"
  [ "$status" -eq 2 ]
}

@test "without --prompt parse prints no dropped line" {
  grouped
  run "$FC" parse "$R" <<<"$(printf '%s\n' '- m1 — Label overlaps the price' 'M1: clamp the total at zero')"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [[ "$output" != *dropped* ]] || { echo "$output"; return 1; }
}

@test "a rendered paste matches a prompt line printed with bold and code marks" {
  grouped
  prompt "$(printf '%s\n' 'Pick the findings:' '- `m1` — **`Label` overlaps the price**')"
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' '• m1 — Label overlaps the price' 'M1: clamp the total at zero')"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'dropped text=• m1 — Label overlaps the price' 'named id=M1 bare=0')" ] || { echo "$output"; return 1; }
}

@test "a prompt line the terminal wrapped onto two reply lines is echo on both" {
  grouped
  prompt "$(printf '%s\n' 'Pick the findings:' '- m1 — Label overlaps the price on a narrow screen when a coupon is applied')"
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' '- m1 — Label overlaps the price on a' '  narrow screen when a coupon is applied' 'M1: clamp the total at zero')"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'dropped text=- m1 — Label overlaps the price on a' 'dropped text=  narrow screen when a coupon is applied' 'named id=M1 bare=0')" ] || { echo "$output"; return 1; }
}

@test "a reply line of fewer than four words is not echo for being part of a prompt line" {
  grouped
  prompt '- m1 — Label overlaps the price on a narrow screen'
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<'m1 narrow screen'
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = 'named id=m1 bare=0' ] || { echo "$output"; return 1; }
}

@test "a quote around a list marker goes with the marker" {
  grouped
  prompt "$(printf '%s\n' 'Pick the findings:' '- m1 — Label overlaps the price')"
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' '"- m1 — Label overlaps the price"' 'M1: clamp the total at zero')"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'dropped text="- m1 — Label overlaps the price"' 'named id=M1 bare=0')" ] || { echo "$output"; return 1; }
}

@test "a prompt line of one word does not drop the same word in the reply" {
  grouped
  prompt "$(printf '%s\n' 'Pick the findings:' 'm2')"
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<'m2'
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = 'named id=m2 bare=1' ] || { echo "$output"; return 1; }
}

# A review whose finding m2 lists two ways, and the two prompts that print them: P1 one way to a
# line, P2 the ways inside one longer line.
echo_review() {
  cat >"$R" <<'MD'
## Findings

**m2. Average divides by zero**

**Ways:**
- raise ValueError with a message for the caller
- return None and log it (recommended)
MD
  FINDING='m2 — Average divides by zero'
  WAY='raise ValueError with a message for the caller'
}

prompt_p1() { prompt "$(printf '%s\n' 'Pick the findings:' "$FINDING" "- $WAY" '- return None and log it')"; }
prompt_p2() { prompt "$(printf '%s\n' 'Pick the findings:' "$FINDING" 'Ways: raise ValueError with a message for the caller; return None and log it')"; }

@test "a way copied from a one-way-per-line prompt under the owner's id is the owner's" {
  echo_review
  prompt_p1
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' 'm2:' "$WAY")"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = 'named id=m2 bare=0' ] || { echo "$output"; return 1; }
}

@test "a way copied from inside a longer prompt line under the owner's id is the owner's" {
  echo_review
  prompt_p2
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' 'm2:' "$WAY")"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = 'named id=m2 bare=0' ] || { echo "$output"; return 1; }
}

@test "a one-line reply that names a way is unchanged under either prompt" {
  echo_review
  for p in prompt_p1 prompt_p2; do
    "$p"
    run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"m2: $WAY"
    [ "$status" -eq 0 ] || { echo "$p: $output"; return 1; }
    [ "$output" = 'named id=m2 bare=0' ] || { echo "$p: $output"; return 1; }
  done
}

@test "a finding line and its way line pasted together name nothing" {
  echo_review
  prompt_p1
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' "$FINDING" "- $WAY")"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' "dropped text=$FINDING" "dropped text=- $WAY")" ] || { echo "$output"; return 1; }
  prompt_p2
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' "$FINDING" 'Ways: raise ValueError with a message for the caller; return None and log it')"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
}

@test "a way line next to a pasted line is echo even when it names no finding" {
  echo_review
  prompt_p1
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' "$FINDING" '' "- $WAY" 'm2: take the first way')"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' "dropped text=$FINDING" "dropped text=- $WAY" 'named id=m2 bare=0')" ] || { echo "$output"; return 1; }
}

@test "a reply line that is a piece of a longer prompt line is the owner's" {
  echo_review
  prompt_p2
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' 'm2: take it as written:' 'return None and log it')"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = 'named id=m2 bare=0' ] || { echo "$output"; return 1; }
}

@test "a prompt line wrapped at a quote is echo on both halves, so it names no finding" {
  cat >"$R" <<'MD'
## Findings

**m2. Average divides by zero**

**m3. Label is clipped**
MD
  prompt 'm2: the reviewer advised «return None and log it»; I suggest «raise ValueError with a message for the caller» instead, because the caller must know.'
  first='m2: the reviewer advised «return None and log it»; I suggest'
  second='«raise ValueError with a message for the caller» instead, because the caller must know.'
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' "$first" "$second" 'm3')"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' "dropped text=$first" "dropped text=$second" 'named id=m3 bare=1')" ] || { echo "$output"; return 1; }
}

@test "a pasted outcomes line with no finding before it is echo" {
  echo_review
  line='Send the line as it is or your own; "all" fixes everything; "stop" stops here:'
  prompt "$(printf '%s\n' "$FINDING" "$line")"
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' "$line" 'm2')"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' "dropped text=$line" 'named id=m2 bare=1')" ] || { echo "$output"; return 1; }
}

# The review of m2 and m3 with a prompt that prints a way per line, and a line of m3 after the ways.
two_findings_p1() {
  cat >"$R" <<'MD'
## Findings

**m2. Average divides by zero**

**m3. Icon is a pixel off**
MD
  prompt "$(printf '%s\n' 'Pick the findings:' 'm2 — Average divides by zero' \
    '- raise ValueError with a message for the caller' '- return None and log it' 'm3 — Icon is a pixel off')"
}

@test "a way line and a bare id after it are not the two halves of a wrapped line" {
  two_findings_p1
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' 'm2:' '- return None and log it' 'm3')"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'named id=m2 bare=0' 'named id=m3 bare=1')" ] || { echo "$output"; return 1; }
}

@test "a bare id after a pasted line is not half of a wrapped line" {
  two_findings_p1
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' 'Pick the findings:' 'm2')"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'dropped text=Pick the findings:' 'named id=m2 bare=1')" ] || { echo "$output"; return 1; }
}

@test "a wrap that leaves one word on its own line is echo on both lines" {
  cat >"$R" <<'MD'
## Findings

**m2. Average divides by zero**

**m3. Label is clipped**
MD
  notice='m2: the reviewer advised «return None and log it»; I suggest «raise ValueError with a message for the caller» instead, because the caller must know.'
  prompt "$notice"
  first='m2: the reviewer advised «return None and log it»; I suggest «raise ValueError with a message for the caller» instead, because the caller must'
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' "$first" 'know.' 'm3')"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' "dropped text=$first" 'dropped text=know.' 'named id=m3 bare=1')" ] || { echo "$output"; return 1; }
}

@test "a wrap with a one-word tail and no finding in it is echo, and the id after it is bare" {
  echo_review
  head='Send the line as it is or your own; "all" fixes everything; "stop" stops here'
  prompt "$(printf '%s\n' "$FINDING" "$head now")"
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' "$head" 'now' 'm2')"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' "dropped text=$head" 'dropped text=now' 'named id=m2 bare=1')" ] || { echo "$output"; return 1; }
}

@test "a reply line that starts with a number or a dash is not echo of the line without it" {
  grouped
  prompt '5 cm is too wide for the label on a narrow screen'
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' 'm1: 1.5 cm is too wide for the label on a narrow screen' '1.5 cm is too wide for the label on a narrow screen' '-5 cm is too wide for the label on a narrow screen')"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = 'named id=m1 bare=0' ] || { echo "$output"; return 1; }
  prompt '5 cm is too wide'
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' 'm1' '1.5 cm is too wide')"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = 'named id=m1 bare=0' ] || { echo "$output"; return 1; }
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<'1. 5 cm is too wide'
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ "$output" = 'dropped text=1. 5 cm is too wide' ] || { echo "$output"; return 1; }
}

@test "a reply line that is only a review id is never half of a wrap" {
  cat >"$R" <<'MD'
## Findings

**m2. Average divides by zero**

**m3. Icon is a pixel off**
MD
  prompt "$(printf '%s\n' 'Pick the findings:' 'm2: raise ValueError with a message for the caller')"
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<"$(printf '%s\n' 'm3' 'm2:' 'raise ValueError with a message for the caller')"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'named id=m3 bare=1' 'named id=m2 bare=0')" ] || { echo "$output"; return 1; }
}

# scripts/lib/prompt_echo.py is read by two scripts and named by no other test, so it is called here.
@test "strip_echo of scripts/lib/prompt_echo.py keeps a lone candidate only under an id" {
  run python3 -c '
import sys
sys.path.insert(0, sys.argv[1] + "/scripts/lib")
from prompt_echo import strip_echo
prompt = "m2 - Average divides by zero\n- raise ValueError with a message for the caller\n"
way = "raise ValueError with a message for the caller"
two = "alpha beta gamma delta\nepsilon zeta eta theta\n"
assert strip_echo("gamma delta\nepsilon zeta", two, ["m2"]) == ("gamma delta\nepsilon zeta", []), "halves of two prompt lines are not a wrap"
assert strip_echo("gamma delta\neta theta", two, ["m2"]) == ("gamma delta\neta theta", []), "nor are pieces of two lines"
assert strip_echo("alpha beta gamma\ndelta alpha", "alpha beta gamma delta alpha\n", ["m2"]) == ("", ["alpha beta gamma", "delta alpha"]), "halves of one line are"
assert strip_echo("alpha beta gamma delta\nepsilon", "alpha beta gamma delta epsilon\n", ["m2"]) == ("", ["alpha beta gamma delta", "epsilon"]), "a one-word tail is half of a wrap"
assert strip_echo("epsilon", "alpha beta gamma delta epsilon\n", ["m2"]) == ("epsilon", []), "a one-word line alone stays"
assert strip_echo("m2:\n" + way, prompt, ["m2"]) == ("m2:\n" + way, []), "lone way kept"
assert strip_echo("m2 - Average divides by zero\n- " + way, prompt, ["m2"]) == ("", ["m2 - Average divides by zero", "- " + way]), "block dropped"
assert strip_echo(way, prompt, ["m2"]) == ("", [way]), "a lone candidate with no id before it is echo"
assert strip_echo("m2:\n\n" + way, prompt, ["m2"]) == ("m2:\n\n" + way, []), "a blank line is not a candidate"
assert strip_echo("m2 - Average divides by zero\n\n- " + way, prompt, ["m2"]) == ("", ["m2 - Average divides by zero", "- " + way]), "a blank line is skipped to find the neighbour"
' "$ROOT"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

# A review with four Minor/Major findings and a Plan.md whose section "Review fixes <heading>" holds
# the lines given on stdin; the round marks are what `list --plan` reads under each item left open.
round_review() {
  cat >"$R" <<'MD'
## Findings

### Major

**M1. Total goes below zero**

### Minor

- **m1 — Renderer drops the raw path**
- **m2 — Label overlaps the price**
- **m3 — Icon is a pixel off**
MD
}

round_plan() {
  { printf '%s\n' '# Plan' '' '## Phases' '' '- [x] 1.1 Build the cart' ''; cat; } >"$BATS_TEST_TMPDIR/Plan.md"
  P="$BATS_TEST_TMPDIR/Plan.md"
}

@test "list --plan reads the left mark and the decisions of each finding a round left" {
  round_review
  round_plan <<'MD'
### Review fixes 1

- [x] M1 — Total goes below zero
- [ ] m1 — Renderer drops the raw path
  The shared renderer cannot show the path.
  Widening it touches three screens.
  **Left:** owner
  **Decisions:**
  - widen the shared renderer in this task (recommended)
  - keep the renderer and log the raw path
  → R2
- [ ] m2. Label overlaps the price
  **Left:** validation
- [ ] m3 — Icon is a pixel off
  **Left:** done
MD
  run --separate-stderr "$FC" list "$R" --only m1 m2 m3 --plan "$P" --round 1
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Minor ways=0 left=owner deferred=0 as_is=0 title=Renderer drops the raw path' \
    'decision id=m1 recommended=1 text=widen the shared renderer in this task' \
    'decision id=m1 recommended=0 text=keep the renderer and log the raw path' \
    'finding id=m2 section=Minor ways=0 left=validation deferred=0 as_is=0 title=Label overlaps the price' \
    'finding id=m3 section=Minor ways=0 left=done deferred=0 as_is=0 title=Icon is a pixel off')" ] || { echo "$output"; return 1; }
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}

@test "list --plan reads only the round it is given" {
  round_review
  round_plan <<'MD'
### Review fixes 1

- [ ] m1 — Renderer drops the raw path
  **Left:** validation

### Review fixes 2

- [ ] m1 — Renderer drops the raw path
  **Left:** done
MD
  run "$FC" list "$R" --only m1 --plan "$P" --round 2
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = 'finding id=m1 section=Minor ways=0 left=done deferred=0 as_is=0 title=Renderer drops the raw path' ] || { echo "$output"; return 1; }
  run "$FC" list "$R" --only m1 --plan "$P" --round 1
  [ "$output" = 'finding id=m1 section=Minor ways=0 left=validation deferred=0 as_is=0 title=Renderer drops the raw path' ] || { echo "$output"; return 1; }
}

@test "list --plan skips a ticked item and marks a finding outside the round with a dash" {
  round_review
  round_plan <<'MD'
### Review fixes 1

- [x] m2 — Label overlaps the price
  **Left:** validation
- [ ] m1 — Renderer drops the raw path
  **Left:** done
MD
  run "$FC" list "$R" --only M1 m1 m2 --plan "$P" --round 1
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=M1 section=Major ways=0 left=- deferred=0 as_is=0 title=Total goes below zero' \
    'finding id=m1 section=Minor ways=0 left=done deferred=0 as_is=0 title=Renderer drops the raw path' \
    'finding id=m2 section=Minor ways=0 left=- deferred=0 as_is=0 title=Label overlaps the price')" ] || { echo "$output"; return 1; }
}

@test "an unticked item without a mark is left to the owner" {
  round_review
  round_plan <<'MD'
### Review fixes 1

- [ ] m1 — Renderer drops the raw path
  The fix needs a decision.
MD
  run --separate-stderr "$FC" list "$R" --only m1 --plan "$P" --round 1
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = 'finding id=m1 section=Minor ways=0 left=owner deferred=0 as_is=0 title=Renderer drops the raw path' ] || { echo "$output"; return 1; }
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}

@test "an unknown mark, decisions outside owner, and a missing section exit 2 with the findings printed" {
  round_review
  round_plan <<'MD'
### Review fixes 1

- [ ] m1 — Renderer drops the raw path
  **Left:** later
MD
  run --separate-stderr "$FC" list "$R" --only m1 --plan "$P" --round 1
  [ "$status" -eq 2 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = 'finding id=m1 section=Minor ways=0 left=owner deferred=0 as_is=0 title=Renderer drops the raw path' ] || { echo "$output"; return 1; }
  [[ "$stderr" =~ ^fix-choice:\ 10:\ unknown\ \*\*Left:\*\*\ value:\ later$ ]] || { echo "$stderr"; return 1; }

  round_plan <<'MD'
### Review fixes 1

- [ ] m1 — Renderer drops the raw path
  **Left:** done
  **Decisions:**
  - widen it (recommended)
  - keep it
MD
  run --separate-stderr "$FC" list "$R" --only m1 --plan "$P" --round 1
  [ "$status" -eq 2 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = 'finding id=m1 section=Minor ways=0 left=done deferred=0 as_is=0 title=Renderer drops the raw path' ] || { echo "$output"; return 1; }
  [[ "$stderr" =~ ^fix-choice:\ 11:\ \*\*Decisions:\*\*\ without\ \*\*Left:\*\*\ owner$ ]] || { echo "$stderr"; return 1; }

  round_plan <<'MD'
### Review fixes 1

- [ ] m1 — Renderer drops the raw path
  **Left:** done
MD
  run --separate-stderr "$FC" list "$R" --only m1 --plan "$P" --round 2
  [ "$status" -eq 2 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = 'finding id=m1 section=Minor ways=0 left=- deferred=0 as_is=0 title=Renderer drops the raw path' ] || { echo "$output"; return 1; }
  [[ "$stderr" =~ ^fix-choice:\ 0:\ no\ section\ Review\ fixes\ 2$ ]] || { echo "$stderr"; return 1; }
}

@test "list without --plan prints no left field" {
  grouped
  run "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  ! grep -q 'left=' <<<"$output" || { echo "$output"; return 1; }
  ! grep -q '^decision ' <<<"$output" || { echo "$output"; return 1; }
}

@test "--plan without --round, --round without --plan, --round 0, and --plan with parse are usage errors" {
  round_review
  round_plan <<'MD'
### Review fixes 1

- [ ] m1 — Renderer drops the raw path
MD
  run "$FC" list "$R" --plan "$P"
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
  run "$FC" list "$R" --round 1
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
  run "$FC" list "$R" --plan "$P" --round 0
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
  run "$FC" list "$R" --plan "$P" --round one
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
  run "$FC" list "$R" --plan "$BATS_TEST_TMPDIR/none.md" --round 1
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
  run "$FC" parse "$R" --plan "$P" --round 1 <<<"m1"
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
}

@test "a single decision carries no recommended mark" {
  round_review
  round_plan <<'MD'
### Review fixes 1

- [ ] m1 — Renderer drops the raw path
  **Left:** owner
  **Decisions:**
  - keep the renderer and log the raw path
MD
  run "$FC" list "$R" --only m1 --plan "$P" --round 1
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Minor ways=0 left=owner deferred=0 as_is=0 title=Renderer drops the raw path' \
    'decision id=m1 recommended=0 text=keep the renderer and log the raw path')" ] || { echo "$output"; return 1; }
}

# A review whose two findings share the id M1, and the round's items under it.
repeated_review() {
  cat >"$R" <<'MD'
## Findings

**M1. Label overlaps**
**M1. Price is clipped**
MD
}

@test "list --plan gives each finding of a repeated id its own marks by title" {
  repeated_review
  round_plan <<'MD'
### Review fixes 1

- [ ] M1. Price is clipped
  **Left:** owner
  **Decisions:**
  - widen it (recommended)
  - leave it
- [ ] M1. Label overlaps
  **Left:** done
MD
  run --separate-stderr "$FC" list "$R" --plan "$P" --round 1
  [ "$status" -eq 2 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=M1 section=Findings ways=0 left=done deferred=0 as_is=0 title=Label overlaps' \
    'finding id=M1 section=Findings ways=0 left=owner deferred=0 as_is=0 title=Price is clipped' \
    'decision id=M1 recommended=1 text=widen it' \
    'decision id=M1 recommended=0 text=leave it')" ] || { echo "$output"; return 1; }
  [ "$stderr" = 'fix-choice: 4: duplicate id M1' ] || { echo "$stderr"; return 1; }
}

@test "list --plan pairs round items of a repeated id by order when no title matches" {
  repeated_review
  round_plan <<'MD'
### Review fixes 1

- [ ] M1. First
  **Left:** validation
- [ ] M1. Second
  **Left:** done
MD
  run --separate-stderr "$FC" list "$R" --plan "$P" --round 1
  [ "$status" -eq 2 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=M1 section=Findings ways=0 left=validation deferred=0 as_is=0 title=Label overlaps' \
    'finding id=M1 section=Findings ways=0 left=done deferred=0 as_is=0 title=Price is clipped')" ] || { echo "$output"; return 1; }
  [ "$stderr" = 'fix-choice: 4: duplicate id M1' ] || { echo "$stderr"; return 1; }
}

@test "list --plan leaves a dash for a finding of a repeated id the round has no item for" {
  repeated_review
  round_plan <<'MD'
### Review fixes 1

- [ ] M1. Price is clipped
  **Left:** done
MD
  run --separate-stderr "$FC" list "$R" --plan "$P" --round 1
  [ "$status" -eq 2 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=M1 section=Findings ways=0 left=- deferred=0 as_is=0 title=Label overlaps' \
    'finding id=M1 section=Findings ways=0 left=done deferred=0 as_is=0 title=Price is clipped')" ] || { echo "$output"; return 1; }
  [ "$stderr" = 'fix-choice: 4: duplicate id M1' ] || { echo "$stderr"; return 1; }
}

@test "a heading section at level two reads the same" {
  round_review
  round_plan <<'MD'
## Review fixes 1

- [ ] m1 — Renderer drops the raw path
  **Left:** validation

## Notes

- [ ] m2 — Label overlaps the price
  **Left:** done
MD
  run "$FC" list "$R" --only m1 m2 --plan "$P" --round 1
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Minor ways=0 left=validation deferred=0 as_is=0 title=Renderer drops the raw path' \
    'finding id=m2 section=Minor ways=0 left=- deferred=0 as_is=0 title=Label overlaps the price')" ] || { echo "$output"; return 1; }
}

@test "a section heading that holds Review fixes <n> among other words is the round's section" {
  round_review
  round_plan <<'MD'
## Phase R1 — Review fixes 1

- [ ] m1 — Renderer drops the raw path
  **Left:** validation

## Phase 2 — Polish

- [ ] m2 — Label overlaps the price
  **Left:** done
MD
  run --separate-stderr "$FC" list "$R" --only m1 m2 --plan "$P" --round 1
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Minor ways=0 left=validation deferred=0 as_is=0 title=Renderer drops the raw path' \
    'finding id=m2 section=Minor ways=0 left=- deferred=0 as_is=0 title=Label overlaps the price')" ] || { echo "$output"; return 1; }

  for heading in '### Phase R1 — Review fixes 1' '### R1. Review fixes 1' '## Review fixes 1 (P0)' \
    '## Phase R1 - Review fixes 1:' '## R1 — **Review fixes 1**' \
    "### $(unescape '\u0424\u0430\u0437\u0430') R1 — Review fixes 1"; do
    round_plan <<MD
$heading

- [ ] m1 — Renderer drops the raw path
  **Left:** done
MD
    run --separate-stderr "$FC" list "$R" --only m1 --plan "$P" --round 1
    [ "$status" -eq 0 ] || { echo "$heading: $output $stderr"; return 1; }
    [ "$output" = 'finding id=m1 section=Minor ways=0 left=done deferred=0 as_is=0 title=Renderer drops the raw path' ] || { echo "$heading: $output"; return 1; }
  done
}

@test "a prose heading that mentions Review fixes 1 before the real section is not the section" {
  round_review
  round_plan <<'MD'
## Notes: we deferred Review fixes 1 work

- [ ] m2 — Label overlaps the price
  **Left:** done

## Phase R1 — Review fixes 1

- [ ] m1 — Renderer drops the raw path
  **Left:** validation
MD
  run --separate-stderr "$FC" list "$R" --only m1 --plan "$P" --round 1
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = 'finding id=m1 section=Minor ways=0 left=validation deferred=0 as_is=0 title=Renderer drops the raw path' ] || { echo "$output"; return 1; }
}

@test "round 1 does not read the section of Review fixes 1.2" {
  round_review
  round_plan <<'MD'
### Review fixes 1.2

- [ ] m1 — Renderer drops the raw path
  **Left:** done
MD
  run --separate-stderr "$FC" list "$R" --only m1 --plan "$P" --round 1
  [ "$status" -eq 2 ] || { echo "$output $stderr"; return 1; }
  [[ "$stderr" =~ ^fix-choice:\ 0:\ no\ section\ Review\ fixes\ 1$ ]] || { echo "$stderr"; return 1; }
}

@test "round 1 does not read the section of Review fixes 10" {
  round_review
  round_plan <<'MD'
### Phase R10 — Review fixes 10

- [ ] m1 — Renderer drops the raw path
  **Left:** done
MD
  run --separate-stderr "$FC" list "$R" --only m1 --plan "$P" --round 1
  [ "$status" -eq 2 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = 'finding id=m1 section=Minor ways=0 left=- deferred=0 as_is=0 title=Renderer drops the raw path' ] || { echo "$output"; return 1; }
  [[ "$stderr" =~ ^fix-choice:\ 0:\ no\ section\ Review\ fixes\ 1$ ]] || { echo "$stderr"; return 1; }
  run "$FC" list "$R" --only m1 --plan "$P" --round 10
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = 'finding id=m1 section=Minor ways=0 left=done deferred=0 as_is=0 title=Renderer drops the raw path' ] || { echo "$output"; return 1; }
}

@test "an item whose id is bold or in backticks carries its mark" {
  round_review
  round_plan <<'MD'
### Review fixes 1

- [ ] **m1. Renderer drops the raw path**
  **Left:** validation
- [ ] **m2** — Label overlaps the price
  **Left:** done
- [ ] `m3` — Icon is a pixel off
  **Left:** validation
- [ ] - **M1 — Total goes below zero**
  **Left:** done
MD
  run --separate-stderr "$FC" list "$R" --only M1 m1 m2 m3 --plan "$P" --round 1
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=M1 section=Major ways=0 left=done deferred=0 as_is=0 title=Total goes below zero' \
    'finding id=m1 section=Minor ways=0 left=validation deferred=0 as_is=0 title=Renderer drops the raw path' \
    'finding id=m2 section=Minor ways=0 left=done deferred=0 as_is=0 title=Label overlaps the price' \
    'finding id=m3 section=Minor ways=0 left=validation deferred=0 as_is=0 title=Icon is a pixel off')" ] || { echo "$output"; return 1; }
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}

# A round agent copies a finding's heading from Review.md, its #### included; the item still names it.
@test "an item that keeps the heading marks of its finding carries its mark and decisions" {
  round_review
  round_plan <<'MD'
### Review fixes 1

- [ ] #### m1. Renderer drops the raw path
  The shared renderer cannot show the path.

**Left:** validation

- [ ] #### m2. Label overlaps the price
  **Left:** owner
  **Decisions:**
  - move the label above the price
- [ ] ### **m3 — Icon is a pixel off**
  **Left:** done
MD
  run --separate-stderr "$FC" list "$R" --only m1 m2 m3 --plan "$P" --round 1
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Minor ways=0 left=validation deferred=0 as_is=0 title=Renderer drops the raw path' \
    'finding id=m2 section=Minor ways=0 left=owner deferred=0 as_is=0 title=Label overlaps the price' \
    'decision id=m2 recommended=0 text=move the label above the price' \
    'finding id=m3 section=Minor ways=0 left=done deferred=0 as_is=0 title=Icon is a pixel off')" ] || { echo "$output"; return 1; }
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}

@test "a mark written as a list item is read" {
  round_review
  round_plan <<'MD'
### Review fixes 1

- [ ] m1. Renderer drops the raw path
  - The shared renderer cannot show the path.
  - **Left:** owner
  - **Decisions:**
    - widen the shared renderer in this task (recommended)
    - keep the renderer and log the raw path
- [ ] m2. Label overlaps the price
  * **Left:** validation
MD
  run --separate-stderr "$FC" list "$R" --only m1 m2 --plan "$P" --round 1
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Minor ways=0 left=owner deferred=0 as_is=0 title=Renderer drops the raw path' \
    'decision id=m1 recommended=1 text=widen the shared renderer in this task' \
    'decision id=m1 recommended=0 text=keep the renderer and log the raw path' \
    'finding id=m2 section=Minor ways=0 left=validation deferred=0 as_is=0 title=Label overlaps the price')" ] || { echo "$output"; return 1; }
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}

# An item that opens with a finding's id in a shape the reader does not know is a problem, not a
# silent left=-: the owner would be asked about a finding the round meant to hand on.
@test "an unticked item that opens with a finding id it cannot read exits 2 and names the line" {
  round_review
  round_plan <<'MD'
### Review fixes 1

- [ ] [m1] Renderer drops the raw path
  **Left:** validation
- [ ] m2) Label overlaps the price
  **Left:** validation
- [ ] m3 — Icon is a pixel off
  **Left:** done
MD
  run --separate-stderr "$FC" list "$R" --only m1 m2 m3 --plan "$P" --round 1
  [ "$status" -eq 2 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Minor ways=0 left=- deferred=0 as_is=0 title=Renderer drops the raw path' \
    'finding id=m2 section=Minor ways=0 left=- deferred=0 as_is=0 title=Label overlaps the price' \
    'finding id=m3 section=Minor ways=0 left=done deferred=0 as_is=0 title=Icon is a pixel off')" ] || { echo "$output"; return 1; }
  [ "$stderr" = "$(printf '%s\n' 'fix-choice: 9: finding item m1 not read: write it as "- [ ] m1. <title>"' \
    'fix-choice: 11: finding item m2 not read: write it as "- [ ] m2. <title>"')" ] || { echo "$stderr"; return 1; }
}

@test "an unticked check that names a finding after its first word is no problem" {
  round_review
  round_plan <<'MD'
### Review fixes 1

- [ ] m1 — Renderer drops the raw path
  **Left:** validation

**Verification:**
- [ ] run the module tests that cover m1
- [ ] Fix for m2 holds on a narrow screen
- [ ] boot the app once
MD
  run --separate-stderr "$FC" list "$R" --only m1 --plan "$P" --round 1
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = 'finding id=m1 section=Minor ways=0 left=validation deferred=0 as_is=0 title=Renderer drops the raw path' ] || { echo "$output"; return 1; }
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}

@test "a list item with an arrow or a skip mark after the decisions ends them" {
  round_review
  round_plan <<'MD'
### Review fixes 1

- [ ] m1 — Renderer drops the raw path
  **Left:** owner
  **Decisions:**
  - widen the shared renderer in this task (recommended)
  - keep the renderer and log the raw path
  - → R2
- [ ] m2 — Label overlaps the price
  **Left:** owner
  **Decisions:**
  - move the label above the price
  - ⏭️ left by owner, 2026-01-05
  - → Validation
MD
  run --separate-stderr "$FC" list "$R" --only m1 m2 --plan "$P" --round 1
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Minor ways=0 left=owner deferred=0 as_is=0 title=Renderer drops the raw path' \
    'decision id=m1 recommended=1 text=widen the shared renderer in this task' \
    'decision id=m1 recommended=0 text=keep the renderer and log the raw path' \
    'finding id=m2 section=Minor ways=0 left=owner deferred=0 as_is=0 title=Label overlaps the price' \
    'decision id=m2 recommended=0 text=move the label above the price')" ] || { echo "$output"; return 1; }
}

# The case scenarios of the round marks: each is a Review.md and a Plan.md read through `list --plan`.
@test "a preview the driver did not run is left to Validation" {
  cat >"$R" <<'MD'
## Findings

### Minor

- **m1 — Preview of the badge never ran in the driver**
MD
  round_plan <<'MD'
### Review fixes 1

- [ ] m1 — Preview of the badge never ran in the driver
  The preview needs a running app, and Validation did not drive one.
  Only a driver run at Validation shows whether the badge draws.
  **Left:** validation
MD
  run --separate-stderr "$FC" list "$R" --only m1 --plan "$P" --round 1
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = 'finding id=m1 section=Minor ways=0 left=validation deferred=0 as_is=0 title=Preview of the badge never ran in the driver' ] || { echo "$output"; return 1; }
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}

@test "a shared renderer the round may not change needs the owner's decision" {
  cat >"$R" <<'MD'
## Findings

### Major

**m1 — Notification text loses its line breaks**

**Impact:** a multi-line message reads as one line.

**Ways:**
- change the shared notification renderer to keep line breaks (recommended)
- wrap the text in the caller before it reaches the renderer
MD
  round_plan <<'MD'
### Review fixes 1

- [ ] m1 — Notification text loses its line breaks
  Other commands render through the same notification renderer.
  This task may not change it without the owner.
  **Left:** owner
  **Decisions:**
  - allow changing the shared renderer in this task
MD
  run --separate-stderr "$FC" list "$R" --only m1 --plan "$P" --round 1
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Major ways=2 left=owner deferred=0 as_is=0 title=Notification text loses its line breaks' \
    'way id=m1 recommended=1 text=change the shared notification renderer to keep line breaks' \
    'way id=m1 recommended=0 text=wrap the text in the caller before it reaches the renderer' \
    'decision id=m1 recommended=0 text=allow changing the shared renderer in this task')" ] || { echo "$output"; return 1; }
  [ "$(grep -c '^decision ' <<<"$output")" -eq 1 ] || { echo "$output"; return 1; }
  ! grep -q '^decision .*change the shared notification renderer' <<<"$output" || { echo "$output"; return 1; }
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}

@test "a lesson for later tasks sits under For Done" {
  cat >"$R" <<'MD'
## Findings

### Minor

- **m1 — Badge count drifts by one**

## For Done

**m2 — Keep the driver run in the Validation plan**

**Impact:** a preview checked only by reading the code was missed twice; later tasks plan the driver run first.
MD
  run --separate-stderr "$FC" list "$R" --only m2
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = 'finding id=m2 section=For Done ways=0 deferred=0 as_is=0 title=Keep the driver run in the Validation plan' ] || { echo "$output"; return 1; }
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}

# pending: whether any Review fixes section of Plan.md holds an unticked item that waits for Validation.
@test "pending reads an unticked item left to Validation in an earlier round" {
  round_plan <<'MD'
### Review fixes 1

- [ ] m2 — Label overlaps the price
  **Left:** validation
  → Validation

### Review fixes 2

- [x] m1 — Renderer drops the raw path
MD
  run --separate-stderr "$FC" pending "$P"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = true ] || { echo "$output"; return 1; }
}

@test "pending reads the arrow as a list item too" {
  round_plan <<'MD'
## Phase R1 — Review fixes 1

- [ ] **m2** — Label overlaps the price
  - → Validation
MD
  run "$FC" pending "$P"
  [ "$status" -eq 0 ] && [ "$output" = true ] || { echo "$status $output"; return 1; }
}

@test "pending is false once Validation ticked the item" {
  round_plan <<'MD'
### Review fixes 1

- [x] m2 — Label overlaps the price
  **Left:** validation
  → Validation
  Closed by Validation, section Driver run.
MD
  run --separate-stderr "$FC" pending "$P"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = false ] || { echo "$output"; return 1; }
}

@test "pending ignores other arrows, a Validation arrow outside a Review fixes section, and a missing plan" {
  round_plan <<'MD'
### Phase 2 — Checks

- [ ] 2.1 Run the driver
  → Validation

### Review fixes 1

- [ ] m1 — Renderer drops the raw path
  **Left:** done
  → Done
- [ ] m3 — Icon is a pixel off
  → R2
MD
  run "$FC" pending "$P"
  [ "$status" -eq 0 ] && [ "$output" = false ] || { echo "$status $output"; return 1; }
  run "$FC" pending "$BATS_TEST_TMPDIR/none/Plan.md"
  [ "$status" -eq 0 ] && [ "$output" = false ] || { echo "$status $output"; return 1; }
  run "$FC" pending
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
}

# The way out of the ways prompt: an id whose words are only a leave phrase is left, not named.
RU_LEAVE='\u043e\u0441\u0442\u0430\u0432\u0438\u0442\u044c
\u043e\u0441\u0442\u0430\u0432\u044c
\u043e\u0441\u0442\u0430\u0432\u0438\u0442\u044c \u043a\u0430\u043a \u0435\u0441\u0442\u044c
\u043e\u0441\u0442\u0430\u0432\u044c \u043a\u0430\u043a \u0435\u0441\u0442\u044c
\u043d\u0435 \u0442\u0440\u043e\u0433\u0430\u0442\u044c
\u043d\u0435 \u0442\u0440\u043e\u0433\u0430\u0439
\u043f\u0440\u043e\u043f\u0443\u0441\u0442\u0438\u0442\u044c'

@test "parse leaves a finding whose words are only a leave phrase" {
  grouped
  for p in 'leave' 'leave as is' 'leave it' 'skip'; do
    expect_parse "m2: $p" 'leave id=m2' || return 1
  done
  while IFS= read -r p; do
    expect_parse "m2: $(unescape "$p")" 'leave id=m2' || return 1
  done <<<"$RU_LEAVE"
}

@test "parse leaves an id however the phrase is dressed" {
  grouped
  for reply in "m2 $(unescape '\u2014') Leave." '`m2`: "skip"' 'm2: ok, skip' 'm2 LEAVE AS IS'; do
    expect_parse "$reply" 'leave id=m2' || return 1
  done
}

@test "parse reads a leave phrase before the ids as theirs" {
  grouped
  expect_parse 'leave m2' 'leave id=m2'
  expect_parse "$(unescape '\u043e\u0441\u0442\u0430\u0432\u044c') m2" 'leave id=m2'
}

@test "parse leaves both ids of a list said with leave" {
  grouped
  expect_parse 'm1 m2: leave' 'leave id=m1' 'leave id=m2'
}

@test "parse reads more than a leave phrase as a way" {
  grouped
  expect_parse 'm2: leave as is, but rename the test' 'named id=m2 bare=0'
  expect_parse 'leave m1; m2: move the check' 'leave id=m1' 'named id=m2 bare=0'
}

@test "parse reads an id said with a way and with leave as a way" {
  grouped
  expect_parse 'm2: leave. m2: move the check' 'named id=m2 bare=0'
}

@test "parse leaves every finding of a range" {
  printf '## Findings\n\n**m1. A**\n\n**m2. B**\n\n**m3. C**\n' >"$R"
  expect_parse 'm1-m3: leave' 'leave id=m1' 'leave id=m2' 'leave id=m3'
}

@test "parse with leave and an unknown id exits 3" {
  printf '## Findings\n\n**m1. A**\n\n**m2. B**\n\n**m3. C**\n' >"$R"
  run "$FC" parse "$R" <<<'m1-m5: leave'
  [ "$status" -eq 3 ] || { echo "$status $output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'leave id=m1' 'leave id=m2' 'leave id=m3' 'unknown token=m5')" ] || { echo "$output"; return 1; }
}

@test "parse exits 0 on leave lines alone and 1 on nothing" {
  grouped
  run "$FC" parse "$R" <<<'m2: leave'
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  run "$FC" parse "$R" <<<'leave'
  [ "$status" -eq 1 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

@test "parse keeps a pasted offered line with leave" {
  grouped
  prompt "$(printf '%s\n' 'Your decision is needed for m1, m2: send the line below as it is, your own, or «<id>: leave» to leave a finding as it is:' '- m2 — Plan count is off')"
  run "$FC" parse "$R" --prompt "$BATS_TEST_TMPDIR/prompt" <<<'m1; m2: leave'
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'named id=m1 bare=1' 'leave id=m2')" ] || { echo "$output"; return 1; }
}

@test "parse gives a list's words to every id in it" {
  fixture4
  expect_parse 'm1 m2 m3: fix now' 'named id=m1 bare=0' 'named id=m2 bare=0' 'named id=m3 bare=0'
  expect_parse "m1 m2 m3: $(unescape '\u0438\u0441\u043f\u0440\u0430\u0432\u0438\u0442\u044c \u0441\u0435\u0439\u0447\u0430\u0441')" \
    'named id=m1 bare=0' 'named id=m2 bare=0' 'named id=m3 bare=0'
  expect_parse 'm1 m2: move it 1.5 cm' 'named id=m1 bare=0' 'named id=m2 bare=0'
}

@test "parse leaves every id of a list said with leave, in every form" {
  fixture4
  expect_parse 'm1 m2 s1: leave' 'leave id=m1' 'leave id=m2' 'leave id=s1'
  expect_parse 'm1, m2 and s1 - leave' 'leave id=m1' 'leave id=m2' 'leave id=s1'
  expect_parse '`m1`, `m2`: leave' 'leave id=m1' 'leave id=m2'
  expect_parse 'leave m1 m2 s1' 'leave id=m1' 'leave id=m2' 'leave id=s1'
  ru_leave="$(unescape '\u043e\u0441\u0442\u0430\u0432\u0438\u0442\u044c')"
  ru_and="$(unescape '\u0438')"
  expect_parse "m1 m2 s1: $ru_leave" 'leave id=m1' 'leave id=m2' 'leave id=s1'
  expect_parse "m1, m2 $ru_and s1 $(unescape '\u2014') $ru_leave" 'leave id=m1' 'leave id=m2' 'leave id=s1'
  expect_parse "$ru_leave m1 m2 s1" 'leave id=m1' 'leave id=m2' 'leave id=s1'
}

@test "a semicolon, a sentence end or a line break ends a list" {
  fixture4
  for reply in 'm1; m2; s1: leave' 'm1. m2. s1: leave' "$(printf 'm1\nm2\ns1: leave')"; do
    expect_parse "$reply" 'named id=m1 bare=1' 'named id=m2 bare=1' 'leave id=s1' || return 1
  done
  expect_parse "$(printf 'm1\nm2: rename')" 'named id=m1 bare=1' 'named id=m2 bare=0'
  expect_parse 'leave m1 m2; m3: rename' 'leave id=m1' 'leave id=m2' 'named id=m3 bare=0'
}

@test "a leave phrase before the first id is not words of the ids after a breaker" {
  fixture4
  expect_parse 'leave m1; m2' 'leave id=m1' 'named id=m2 bare=1'
  expect_parse 'please leave m1; m2' 'leave id=m1' 'named id=m2 bare=0'
  expect_parse "$(unescape '\u043e\u0441\u0442\u0430\u0432\u044c') m1; m2" 'leave id=m1' 'named id=m2 bare=1'
}

@test "a colon is not a breaker and a list holds an unknown token" {
  fixture4
  expect_parse 'm1: m2: rename' 'named id=m1 bare=0' 'named id=m2 bare=0'
  expect_parse 'leave m1, m2: move the check' 'named id=m1 bare=0' 'named id=m2 bare=0'
  run "$FC" parse "$R" <<<'m1 m7 fix'
  [ "$status" -eq 3 ] || { echo "$status $output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'named id=m1 bare=0' 'unknown token=m7')" ] || { echo "$output"; return 1; }
}

@test "a range and an id beside it are one list" {
  fixture4
  expect_parse 'm1-m2 m3: leave' 'leave id=m1' 'leave id=m2' 'leave id=m3'
}

# A leave phrase is read where it stands: before an id with no words of its own it is that id's, and it
# never leaves an id that the reply gives a way.
@test "parse gives a leave phrase before an id to that id, never to another" {
  printf '## Findings\n\n**m1. A**\n\n**m2. B**\n\n**s1. C**\n\n**s2. D**\n' >"$R"
  expect_parse 'leave s1, fix m1' 'leave id=s1' 'named id=m1 bare=0'
  expect_parse 'fix m1, leave s1' 'named id=m1 bare=0' 'leave id=s1'
  expect_parse 'm1: accept the risk, leave s1' 'named id=m1 bare=0' 'leave id=s1'
  expect_parse 'm1: rename. Leave s1 and s2.' 'named id=m1 bare=0' 'leave id=s1' 'leave id=s2'
  expect_parse 'm1: leave s1' 'leave id=m1' 'named id=s1 bare=1'
}

# The text after a gap's last breaker opens the next id's clause, as the reply's opening text opens the
# first one's: a leave phrase in front of an id never hands that id the words meant for the next one.
@test "words after a left id and before the next id are the next id's" {
  printf '## Findings\n\n**m1. A**\n\n**m2. B**\n\n**s1. C**\n' >"$R"
  for reply in 'skip s1; fix m1' 'leave s1. fix m1' 'leave s1, fix m1' \
               "$(unescape '\u043e\u0441\u0442\u0430\u0432\u0438\u0442\u044c') s1; $(unescape '\u0438\u0441\u043f\u0440\u0430\u0432\u044c') m1"; do
    expect_parse "$reply" 'leave id=s1' 'named id=m1 bare=0' || return 1
  done
  expect_parse 'leave m1, m2: move the check' 'named id=m1 bare=0' 'named id=m2 bare=0'
  expect_parse 'leave m1, m2: move the check; s1' 'named id=m1 bare=0' 'named id=m2 bare=0' 'named id=s1 bare=1'
}

@test "a leave phrase before a breaker is the earlier id's own words" {
  fixture4
  expect_parse 'm2: rename the helper, the test can stay, leave it; m3' 'named id=m2 bare=0' 'named id=m3 bare=1'
}

# An id written inside another finding's way, words on both sides, is a reference: it is named, with
# only the reply's opening words as its own, but it does not cut the way in two and never takes a leave.
@test "an id inside another finding's way is a reference: named, but it splits no way" {
  printf '## Findings\n\n**M1. A**\n\n**m2. B**\n\n**m3. C**\n\n**s1. D**\n' >"$R"
  expect_parse 'm2: apply the same guard as M1 in the parser; m3' 'named id=m2 bare=0' 'named id=M1 bare=1 ref=1' 'named id=m3 bare=1'
  expect_parse 'm2: reuse the helper m3 adds, then drop the copy' 'named id=m2 bare=0' 'named id=m3 bare=1 ref=1'
  expect_parse 'm2: rename, m3 fix the test' 'named id=m2 bare=0' 'named id=m3 bare=0'
  expect_parse 'm2: rename, m3 leave' 'named id=m2 bare=0' 'leave id=m3'
  run "$FC" parse "$R" <<<'m2: apply the guard m7 has here'
  [ "$status" -eq 3 ] || { echo "$status $output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'named id=m2 bare=0' 'unknown token=m7')" ] || { echo "$output"; return 1; }
}

@test "an id named mid-sentence is never dropped, and a reference never takes a leave" {
  fixture4
  expect_parse 'fix m1 and then also m2 please' 'named id=m1 bare=0' 'named id=m2 bare=0 ref=1'
  expect_parse 'm1: rename, and m2 fix the test' 'named id=m1 bare=0' 'named id=m2 bare=0'
  expect_parse 'm1: rename, then m2 fix' 'named id=m1 bare=0' 'named id=m2 bare=1 ref=1'
  expect_parse 'm1 fix the parser m2 add a test' 'named id=m1 bare=0' 'named id=m2 bare=1 ref=1'
  expect_parse 'm1 rename then m2 test' 'named id=m1 bare=0' 'named id=m2 bare=1 ref=1'
  expect_parse 'm1: do x and s1 leave' 'named id=m1 bare=0' 'named id=s1 bare=1 ref=1'
}

@test "a connector alone in a lead or after a leave phrase is no word of the id" {
  fixture4
  expect_parse 'fix m1 but leave s1' 'named id=m1 bare=0' 'leave id=s1'
  expect_parse 'leave s1 but m1' 'leave id=s1' 'named id=m1 bare=1'
  expect_parse 'm1; but m2' 'named id=m1 bare=1' 'named id=m2 bare=1'
  expect_parse 'm1: rename. But m2: rename' 'named id=m1 bare=0' 'named id=m2 bare=0'
  expect_parse 'm1: but' 'named id=m1 bare=0'
}

@test "a comma and fillers or connectors before an id end a way" {
  fixture4
  expect_parse 'm1: rename, also m2 fix the test' 'named id=m1 bare=0' 'named id=m2 bare=0'
}

@test "parse leaves on the phrasing the prompts use" {
  grouped
  for p in 'leave as it is' 'leave it as it is' 'leave it as is' 'skip it' 'leave alone' 'leave it alone' "don't touch" 'do not touch'; do
    expect_parse "m2: $p" 'leave id=m2' || return 1
  done
  for p in '\u043f\u0440\u043e\u043f\u0443\u0441\u0442\u0438' '\u043e\u0441\u0442\u0430\u0432\u044c \u044d\u0442\u043e' '\u043e\u0441\u0442\u0430\u0432\u0438\u0442\u044c \u044d\u0442\u043e'; do
    expect_parse "m2: $(unescape "$p")" 'leave id=m2' || return 1
  done
}

# A review whose s1 and m1 carry the reviewer's not-now advice and whose m2 does not.
not_now_review() {
  cat >"$R" <<'MD'
## Findings

**s1 — Changelog promises export**

**Impact:** a reader expects the export to work where links are blocked.
**Not now:** narrow the wording at the next edit of this section

- **m1 — Label overlaps the price**
  **Not now:** as is

**m2 — Total is off**

**Impact:** the total is a cent too high.
MD
}

@test "list prints deferred=0 and no not_now line without the mark" {
  not_now_review
  run "$FC" list "$R" --only m2
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = 'finding id=m2 section=Findings ways=0 deferred=0 as_is=0 title=Total is off' ] || { echo "$output"; return 1; }
}

@test "parse marks an id named only as a reference with ref=1" {
  not_now_review
  expect_parse 'm2: the same guard as s1 in the parser' 'named id=m2 bare=0' 'named id=s1 bare=1 ref=1'
  expect_parse 's1; m2: the same guard as s1 in the parser' 'named id=s1 bare=1' 'named id=m2 bare=0'
}

@test "check-line passes a deferred finding named only as a reference" {
  not_now_review
  run "$FC" check-line "$R" <<<'m2: the same guard as s1 in the parser'
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
  run "$FC" check-line "$R" <<<'m2: fix; s1'
  [ "$status" -eq 4 ] || { echo "$status $output"; return 1; }
  run "$FC" check-line "$R" <<<'s1; m2: the same guard as s1 in the parser'
  [ "$status" -eq 4 ] || { echo "$status $output"; return 1; }
  run "$FC" check-line "$R" --only m2 <<<'m2: the same guard as s1 in the parser'
  [ "$status" -eq 3 ] || { echo "$status $output"; return 1; }
}

@test "list prints deferred=1 and the not_now text right after the finding" {
  not_now_review
  run "$FC" list "$R" --only s1
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=s1 section=Findings ways=0 deferred=1 as_is=0 title=Changelog promises export' \
    'not_now text=narrow the wording at the next edit of this section')" ] || { echo "$output"; return 1; }
}

@test "an indented Not now under a list-form finding is read" {
  not_now_review
  run "$FC" list "$R" --only m1
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Findings ways=0 deferred=1 as_is=0 title=Label overlaps the price' \
    'not_now text=as is')" ] || { echo "$output"; return 1; }
}

@test "not_now keeps emphasis and backticks of its text" {
  printf '%s\n' '## Findings' '' '**m1 — Limit is low**' '**Not now:** keep `limit` *as is*  ' >"$R"
  run "$FC" list "$R"
  grep -qxF 'not_now text=keep `limit` *as is*' <<<"$output" || { echo "$output"; return 1; }
}

@test "a Not now before any finding is not read" {
  printf '%s\n' '## Findings' '' '**Not now:** x' '' '**m1 — Limit is low**' >"$R"
  run "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = 'finding id=m1 section=Findings ways=0 deferred=0 as_is=0 title=Limit is low' ] || { echo "$output"; return 1; }
}

@test "with --plan, deferred stands after left" {
  not_now_review
  round_plan <<'MD'
### Review fixes 1

- [ ] s1 — Changelog promises export
  **Left:** owner
MD
  run --separate-stderr "$FC" list "$R" --only s1 --plan "$P" --round 1
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=s1 section=Findings ways=0 left=owner deferred=1 as_is=0 title=Changelog promises export' \
    'not_now text=narrow the wording at the next edit of this section')" ] || { echo "$output"; return 1; }
}

@test "check-line rejects a line that names a deferred finding bare or with a way" {
  not_now_review
  run "$FC" check-line "$R" <<<'s1'
  [ "$status" -eq 4 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'deferred id=s1 text=narrow the wording at the next edit of this section' ] || { echo "$output"; return 1; }
  run "$FC" check-line "$R" <<<'s1: fix the wording now'
  [ "$status" -eq 4 ] || { echo "$status $output"; return 1; }
}

@test "check-line accepts leave for a deferred finding" {
  not_now_review
  run "$FC" check-line "$R" <<<'s1: leave'
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
  run "$FC" check-line "$R" <<<"$(unescape 's1: \u043e\u0441\u0442\u0430\u0432\u0438\u0442\u044c')"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

@test "check-line accepts a line without the deferred finding and a way for a finding not deferred" {
  not_now_review
  run "$FC" check-line "$R" <<<'m2: return 0'
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

@test "check-line treats leave with words after it as a way" {
  not_now_review
  run "$FC" check-line "$R" <<<'s1: leave, but rename the test'
  [ "$status" -eq 4 ] || { echo "$status $output"; return 1; }
}

@test "check-line sees a deferred finding through a range and a case-folded id" {
  not_now_review
  run "$FC" check-line "$R" <<<'m1-m2: fix'
  [ "$status" -eq 4 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'deferred id=m1 text=as is' ] || { echo "$output"; return 1; }
  run "$FC" check-line "$R" <<<'S1'
  [ "$status" -eq 4 ] || { echo "$status $output"; return 1; }
  grep -qxF 'deferred id=s1 text=narrow the wording at the next edit of this section' <<<"$output" || { echo "$output"; return 1; }
}

@test "check-line reports an unknown id, and deferred wins over unknown" {
  not_now_review
  run "$FC" check-line "$R" <<<'m7: fix'
  [ "$status" -eq 3 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'unknown token=m7' ] || { echo "$output"; return 1; }
  run "$FC" check-line "$R" <<<'s1 m7'
  [ "$status" -eq 4 ] || { echo "$status $output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'deferred id=s1 text=narrow the wording at the next edit of this section' 'unknown token=m7')" ] || { echo "$output"; return 1; }
}

@test "check-line --only turns a deferred finding outside the stop into unknown" {
  not_now_review
  run "$FC" check-line "$R" --only m2 <<<'s1: fix'
  [ "$status" -eq 3 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'unknown token=s1' ] || { echo "$output"; return 1; }
}

@test "check-line --checked accepts a checked deferred finding bare or with a way" {
  not_now_review
  for line in 'm1' 'm1: narrow the wording now' "$(printf 'm1: narrow it; m2')"; do
    run "$FC" check-line "$R" --checked m1 m2 <<<"$line"
    [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$line: $status $output"; return 1; }
  done
}

@test "check-line --checked still rejects a deferred finding it does not name" {
  not_now_review
  run "$FC" check-line "$R" --checked m2 <<<'m1: narrow it; m2'
  [ "$status" -eq 4 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'deferred id=m1 text=as is' ] || { echo "$output"; return 1; }
  run "$FC" check-line "$R" --checked s1 <<<'m1 s1'
  [ "$status" -eq 4 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'deferred id=m1 text=as is' ] || { echo "$output"; return 1; }
  run "$FC" check-line "$R" --checked <<<'m2'
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
}

@test "check-line --checked with an unknown token beside a checked deferred finding is unknown" {
  not_now_review
  run "$FC" check-line "$R" --checked m1 <<<'m1: narrow it; m7'
  [ "$status" -eq 3 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'unknown token=m7' ] || { echo "$output"; return 1; }
}

@test "check-line --checked passes a deferred finding that is only a reference and is checked too" {
  not_now_review
  run "$FC" check-line "$R" --checked s1 <<<'m2: the same guard as s1 in the parser'
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

@test "check-line --checked and --only come in any order, and --checked belongs to check-line" {
  not_now_review
  run "$FC" check-line "$R" --checked m1 --only m1 m2 <<<'m1: fix'
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
  run "$FC" check-line "$R" --only m1 m2 --checked m1 <<<'m1: fix'
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
  run "$FC" parse "$R" --checked m1 <<<'m1'
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
}

@test "check-line exits 2 on a missing file and on a parse-only flag" {
  run "$FC" check-line "$BATS_TEST_TMPDIR/none.md" <<<'s1'
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  not_now_review
  run "$FC" check-line "$R" --prompt "$R" <<<'s1'
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
}

@test "list reads Not now under a heading-form finding" {
  printf '%s\n' '## Findings' '' '### s1. Changelog promises export' '' '**Not now:** later' >"$R"
  run "$FC" list "$R"
  [ "$output" = "$(printf '%s\n' 'finding id=s1 section=Findings ways=0 deferred=1 as_is=0 title=Changelog promises export' 'not_now text=later')" ] \
    || { echo "$output"; return 1; }
}

# A review whose m1 carries the not-now mark, whose m2 carries the leave-as-is mark and whose m3 carries neither.
as_is_review() {
  cat >"$R" <<'MD'
## Findings

### Minor

**m1 — Label overlaps the price**
**Not now:** move the label at the next edit of the card

- **m2 — The rounding test is slow**
  **Leave as is:** it takes two seconds and guards the total

**m3 — Total is off**
MD
}

AS_IS_M2='as_is id=m2 text=it takes two seconds and guards the total'

@test "list prints as_is=1 and the as_is text right after the finding" {
  as_is_review
  run "$FC" list "$R" --only m2
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m2 section=Minor ways=0 deferred=0 as_is=1 title=The rounding test is slow' \
    'as_is text=it takes two seconds and guards the total')" ] || { echo "$output"; return 1; }
}

@test "list prints as_is=0 and no as_is line without the mark" {
  as_is_review
  run "$FC" list "$R" --only m1 m3
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Minor ways=0 deferred=1 as_is=0 title=Label overlaps the price' \
    'not_now text=move the label at the next edit of the card' \
    'finding id=m3 section=Minor ways=0 deferred=0 as_is=0 title=Total is off')" ] || { echo "$output"; return 1; }
}

@test "with --plan, as_is stands after deferred" {
  as_is_review
  round_plan <<'MD'
### Review fixes 1

- [ ] m2 — The rounding test is slow
  **Left:** owner
MD
  run --separate-stderr "$FC" list "$R" --only m2 --plan "$P" --round 1
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m2 section=Minor ways=0 left=owner deferred=0 as_is=1 title=The rounding test is slow' \
    'as_is text=it takes two seconds and guards the total')" ] || { echo "$output"; return 1; }
}

@test "Leave as is is read under a heading-form finding, and not before a finding or in a fence" {
  printf '%s\n' '## Findings' '' '### s1. Changelog promises export' '' '**Leave as is:** it is true' >"$R"
  run "$FC" list "$R"
  [ "$output" = "$(printf '%s\n' 'finding id=s1 section=Findings ways=0 deferred=0 as_is=1 title=Changelog promises export' 'as_is text=it is true')" ] \
    || { echo "$output"; return 1; }
  printf '%s\n' '## Findings' '' '**Leave as is:** x' '' '**m1 — Limit is low**' '' '```' '**Leave as is:** y' '```' >"$R"
  run "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = 'finding id=m1 section=Findings ways=0 deferred=0 as_is=0 title=Limit is low' ] || { echo "$output"; return 1; }
}

@test "a finding with both marks prints both lines, not_now first" {
  printf '%s\n' '## Findings' '' '**m1 — Limit is low**' '**Leave as is:** nobody reaches it' '**Not now:** raise it later' >"$R"
  run "$FC" list "$R"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'finding id=m1 section=Findings ways=0 deferred=1 as_is=1 title=Limit is low' \
    'not_now text=raise it later' 'as_is text=nobody reaches it')" ] || { echo "$output"; return 1; }
}

@test "check-line rejects a line that names a leave-as-is finding bare or with a way" {
  as_is_review
  for line in 'm3; m2' 'm2: drop the test'; do
    run "$FC" check-line "$R" <<<"$line"
    [ "$status" -eq 4 ] || { echo "$line: $status $output"; return 1; }
    [ "$output" = "$AS_IS_M2" ] || { echo "$line: $output"; return 1; }
  done
}

@test "check-line accepts leave, a reference and a checked leave-as-is finding" {
  as_is_review
  for line in 'm2: leave' 'm3: the same guard as m2 in the parser'; do
    run "$FC" check-line "$R" <<<"$line"
    [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$line: $status $output"; return 1; }
  done
  run "$FC" check-line "$R" --checked m2 <<<'m2: drop the test'
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

@test "check-line prints an id with both marks once, as deferred" {
  printf '%s\n' '## Findings' '' '**M1. First**' '**Leave as is:** why' '**Not now:** later' >"$R"
  run "$FC" check-line "$R" <<<'M1'
  [ "$status" -eq 4 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'deferred id=M1 text=later' ] || { echo "$output"; return 1; }
  printf '%s\n' '## Findings' '' '**M1. First**' '' '**Leave as is:** why' '' '**M1. Second**' '' '**Not now:** later' >"$R"
  run --separate-stderr "$FC" check-line "$R" <<<'M1'
  [ "$status" -eq 4 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'deferred id=M1 text=later' ] || { echo "$output"; return 1; }
}

@test "check-line lists deferred and as_is ids in the order of the line, then unknown" {
  as_is_review
  run "$FC" check-line "$R" <<<'m2 m1 m7'
  [ "$status" -eq 4 ] || { echo "$status $output"; return 1; }
  [ "$output" = "$(printf '%s\n' "$AS_IS_M2" 'deferred id=m1 text=move the label at the next edit of the card' 'unknown token=m7')" ] \
    || { echo "$output"; return 1; }
}

# carry-check: the For Done items of a previous review against the review that replaced it.
carry_old() {
  O="$BATS_TEST_TMPDIR/Old.md"
  N="$BATS_TEST_TMPDIR/New.md"
  cat >"$O" <<'MD'
[REVIEW_STATUS] = APPROVED

## Summary

Approved with two items for Done.

## For Done

**F1. Move the Q6 decision**

Move the decision on Q6 into Questions.md.

**F2. Record the adverb limit**

Record that the command reads the file past the shared reader.

[REVIEWED_COMMIT] . = abc1234
MD
}

@test "carry-check names a For Done item the new review lost" {
  carry_old
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' '' '## Summary' '' 'Fine.' >"$N"
  run "$FC" carry-check "$O" "$N"
  [ "$status" -eq 5 ] || { echo "$status $output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'lost id=F1 title=Move the Q6 decision' 'lost id=F2 title=Record the adverb limit')" ] || { echo "$output"; return 1; }
}

@test "carry-check accepts an item carried word for word or dropped" {
  carry_old
  python3 - "$O" <<'PY'
import sys
p = sys.argv[1]
t = open(p).read().replace('[REVIEWED_COMMIT]', '- **F3 — Name the follow-up**\n  Open a case for the channel.\n\n[REVIEWED_COMMIT]')
open(p, 'w').write(t)
PY
  cat >"$N" <<'MD'
[REVIEW_STATUS] = APPROVED

## For Done

**F1. Move the Q6 decision**

Move the decision on Q6 into Questions.md.

**F2. Record the adverb limit**

Record that the command reads the file past the shared reader.

**Dropped:** the fix round moved the command onto the shared reader.

- **F3 — Name the follow-up**
  Open a case for the channel.
  **Dropped:** the case already exists.
MD
  run "$FC" carry-check "$O" "$N"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "carry-check names an item reworded" {
  carry_old
  sed 's/into Questions.md/into the log/' "$O" >"$N"
  run "$FC" carry-check "$O" "$N"
  [ "$status" -eq 5 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'changed id=F1 title=Move the Q6 decision' ] || { echo "$output"; return 1; }
  sed 's/Questions.md\.$/Questions.md.   /' "$O" >"$N"
  run "$FC" carry-check "$O" "$N"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "an item Done closed is not open" {
  carry_old
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' >"$N"
  D="$BATS_TEST_TMPDIR/Done.md"
  printf '%s\n' '# Done' '' '## Review findings closed' '' '- `F1` — moved into Questions.md' '- **F2** — recorded under Limits' >"$D"
  run "$FC" carry-check "$O" "$N" --done "$D"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "restore writes a missing section before the closing block" {
  carry_old
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' '' '## Summary' '' 'Fine.' '' '[REVIEWED_COMMIT] . = def5678' >"$N"
  run "$FC" carry-check "$O" "$N" --restore
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ "$output" = "$(printf '%s\n' 'restored id=F1 title=Move the Q6 decision' 'restored id=F2 title=Record the adverb limit')" ] || { echo "$output"; return 1; }
  [ "$(head -1 "$N")" = '[REVIEW_STATUS] = APPROVED' ] || { cat "$N"; return 1; }
  sec=$(grep -n '^## For Done$' "$N" | cut -d: -f1)
  rc=$(grep -n '^\[REVIEWED_COMMIT\]' "$N" | cut -d: -f1)
  [ -n "$sec" ] && [ "$sec" -lt "$rc" ] || { cat "$N"; return 1; }
  run "$FC" list "$N"
  grep -qF 'id=F1' <<<"$output" && grep -qF 'id=F2' <<<"$output" || { echo "$output"; return 1; }
  run "$FC" carry-check "$O" "$N"
  [ "$status" -eq 0 ] || { echo "$status $output"; cat "$N"; return 1; }
}

@test "restore appends to an existing section and keeps list indentation" {
  O="$BATS_TEST_TMPDIR/Old.md"
  N="$BATS_TEST_TMPDIR/New.md"
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' '' '## For Done' '' '- **F1 — Record the limit**' '  The command hangs on a named pipe.' '  Write a follow-up.' >"$O"
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' '' '## For Done' '' '**F3. New item**' '' 'Body of the new item.' >"$N"
  run "$FC" carry-check "$O" "$N" --restore
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  grep -qxF '  The command hangs on a named pipe.' "$N" || { cat "$N"; return 1; }
  grep -qxF 'Body of the new item.' "$N" || { cat "$N"; return 1; }
  run "$FC" carry-check "$O" "$N"
  [ "$status" -eq 0 ] || { echo "$status $output"; cat "$N"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "a heading finding ends at the next heading" {
  O="$BATS_TEST_TMPDIR/Old.md"
  N="$BATS_TEST_TMPDIR/New.md"
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' '' '## For Done' '' '### F2. Record the limit' '' 'The limit text.' '' '## Summary' '' 'SUMMARY-MARK' >"$O"
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' >"$N"
  run "$FC" carry-check "$O" "$N" --restore
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  grep -qxF 'The limit text.' "$N" || { cat "$N"; return 1; }
  [ "$(grep -c SUMMARY-MARK "$N")" -eq 0 ] || { cat "$N"; return 1; }
}

@test "carry-check refuses bad usage and a missing file" {
  carry_old
  run "$FC" carry-check
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  run "$FC" carry-check "$O"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  run "$FC" carry-check "$O" "$O" --bogus
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  run "$FC" carry-check "$BATS_TEST_TMPDIR/none.md" "$O"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  run "$FC" carry-check "$O" "$O" --done
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
}

@test "restore never writes into a code fence and checks what it wrote" {
  carry_old
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' '' '## Findings' '' '**m1. The marker is quoted**' '' '```' '[TASK_TYPE] = FEATURE' '```' >"$N"
  run "$FC" carry-check "$O" "$N" --restore
  [ "$status" -eq 0 ] || { echo "$status $output"; cat "$N"; return 1; }
  run "$FC" list "$N"
  grep -qF 'id=F1' <<<"$output" && grep -qF 'id=F2' <<<"$output" || { echo "$output"; cat "$N"; return 1; }
  run "$FC" carry-check "$O" "$N"
  [ "$status" -eq 0 ] || { echo "$status $output"; cat "$N"; return 1; }
}

@test "a marker near the top is not the closing block" {
  carry_old
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' '[REVIEW_SCOPE] = whole task' '' '## Summary' '' 'Fine.' >"$N"
  run "$FC" carry-check "$O" "$N" --restore
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  sec=$(grep -n '^## For Done$' "$N" | cut -d: -f1)
  sum=$(grep -n '^## Summary$' "$N" | cut -d: -f1)
  [ -n "$sec" ] && [ "$sec" -gt "$sum" ] || { cat "$N"; return 1; }
}

@test "a problem of the old review warns and does not switch carry-check off" {
  carry_old
  python3 - "$O" <<'PY'
import sys
p = sys.argv[1]
t = open(p).read().replace('## For Done', '## Findings\n\n**The total goes below zero on removal.**\n\n## For Done')
open(p, 'w').write(t)
PY
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' >"$N"
  run --separate-stderr "$FC" carry-check "$O" "$N"
  [ "$status" -eq 5 ] || { echo "$status $output $stderr"; return 1; }
  grep -qF 'lost id=F1' <<<"$output" || { echo "$output"; return 1; }
  grep -qF 'finding without an id' <<<"$stderr" || { echo "$stderr"; return 1; }
}

@test "restore puts the items after the last item, above a subheading of the section" {
  carry_old
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' '' '## For Done' '' '**F5. New item**' '' 'Body five.' '' '### Ops risks' '' '- none triggered' >"$N"
  run "$FC" carry-check "$O" "$N" --restore
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  f1=$(grep -n '^\*\*F1\.' "$N" | cut -d: -f1)
  ops=$(grep -n '^### Ops risks$' "$N" | cut -d: -f1)
  [ -n "$f1" ] && [ "$f1" -lt "$ops" ] || { cat "$N"; return 1; }
}

@test "Done entries as headings or table rows count as closed" {
  carry_old
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' >"$N"
  D="$BATS_TEST_TMPDIR/Done.md"
  printf '%s\n' '# Done' '' '## Review findings closed' '' '### F1. Moved' '' '| Id | How |' '|---|---|' '| F2 | recorded |' >"$D"
  run "$FC" carry-check "$O" "$N" --done "$D"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "a heading item keeps its subheadings, and prose after the last item does not make it changed" {
  O="$BATS_TEST_TMPDIR/Old.md"
  N="$BATS_TEST_TMPDIR/New.md"
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' '' '## For Done' '' '### F2. Record the limit' '' 'The limit.' '' '#### Why' '' 'WHY-MARK' '' '## Summary' '' 'Fine.' >"$O"
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' >"$N"
  run "$FC" carry-check "$O" "$N" --restore
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  grep -qxF 'WHY-MARK' "$N" || { cat "$N"; return 1; }
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' '' '## For Done' '' '**F1. A**' '' 'Body A.' '' 'None of these block.' >"$O"
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' '' '## For Done' '' '**F1. A**' '' 'Body A.' >"$N"
  run "$FC" carry-check "$O" "$N"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' '' '## For Done' '' '**F1. A**' '' 'Body A.' '' '---' '' 'Closing words.' >"$O"
  run "$FC" carry-check "$O" "$N"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' '' '## For Done' '' '**F1. A**' '' 'Body B.' >"$N"
  run "$FC" carry-check "$O" "$N"
  [ "$status" -eq 5 ] || { echo "a real rewording passed: $status $output"; return 1; }
}

@test "carry-check reads a repeat of the old review as a warning and of the new one as exit 2" {
  carry_old
  python3 - "$O" <<'PY2'
import sys
p = sys.argv[1]
t = open(p).read().replace('**F2. Record the adverb limit**', '**F1. Record the adverb limit**')
open(p, 'w').write(t)
PY2
  cp "$O" "$N"
  run --separate-stderr "$FC" carry-check "$O" "$N"
  [ "$status" -eq 2 ] || { echo "$status $output $stderr"; return 1; }
  carry_old
  cp "$O" "$N"
  python3 - "$O" <<'PY2'
import sys
p = sys.argv[1]
t = open(p).read().replace('**F2. Record the adverb limit**', '**F1. Record the adverb limit**')
open(p, 'w').write(t)
PY2
  run --separate-stderr "$FC" carry-check "$O" "$N"
  grep -qF 'fix-choice: warning: ' <<<"$stderr" || { echo "$stderr"; return 1; }
  grep -qF 'duplicate id F1' <<<"$stderr" || { echo "$stderr"; return 1; }
  [ "$status" -ne 2 ] || { echo "$status $output $stderr"; return 1; }
}

# A repeated archived id: the second item is matched by its title (scripts/lib/for_done_carry.py).
carry_repeat() {
  carry_old
  sed -i.bak 's/^\*\*F2\. Record the adverb limit\*\*/**F1. Record the adverb limit**/' "$O"
  rm -f "$O.bak"
}

@test "carry-check matches the second item of a repeated archived id by its title" {
  carry_repeat
  cat >"$N" <<'MD'
[REVIEW_STATUS] = APPROVED

## For Done

**F1. Move the Q6 decision**

Move the decision on Q6 into Questions.md.

**F3. Record the adverb limit**

Record that the command reads the file past the shared reader.
MD
  run --separate-stderr "$FC" carry-check "$O" "$N"
  [ "$status" -eq 0 ] || { echo "$status $output $stderr"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "carry-check names the second item of a repeated archived id changed when its text differs" {
  carry_repeat
  cat >"$N" <<'MD'
[REVIEW_STATUS] = APPROVED

## For Done

**F1. Move the Q6 decision**

Move the decision on Q6 into Questions.md.

**F3. Record the adverb limit**

Record that the command reads the file through its own reader.
MD
  run --separate-stderr "$FC" carry-check "$O" "$N"
  [ "$status" -eq 5 ] || { echo "$status $output $stderr"; return 1; }
  [ "$output" = 'changed id=F1 title=Record the adverb limit' ] || { echo "$output"; return 1; }
}

@test "carry-check names the second item of a repeated archived id lost" {
  carry_repeat
  cat >"$N" <<'MD'
[REVIEW_STATUS] = APPROVED

## For Done

**F1. Move the Q6 decision**

Move the decision on Q6 into Questions.md.
MD
  run --separate-stderr "$FC" carry-check "$O" "$N"
  [ "$status" -eq 5 ] || { echo "$status $output $stderr"; return 1; }
  [ "$output" = 'lost id=F1 title=Record the adverb limit' ] || { echo "$output"; return 1; }
}

@test "carry-check --restore renumbers the second item of a repeated archived id" {
  carry_repeat
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' '' '## Summary' '' 'Fine.' >"$N"
  run --separate-stderr "$FC" carry-check "$O" "$N" --restore
  [ "$status" -eq 0 ] || { echo "$status $output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'restored id=F1 title=Move the Q6 decision' 'restored id=F2 from=F1 title=Record the adverb limit')" ] \
    || { echo "$output"; return 1; }
  grep -qxF '**F2. Record the adverb limit**' "$N" || { cat "$N"; return 1; }
  run "$FC" list "$N"
  [ "$status" -eq 0 ] || { echo "$status $output"; cat "$N"; return 1; }
}

@test "carry-check --restore gives three items of one archived id three ids" {
  O="$BATS_TEST_TMPDIR/Old.md"
  N="$BATS_TEST_TMPDIR/New.md"
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' '' '## For Done' '' '**F1. A**' '' 'Body A.' '' '**F1. B**' '' 'Body B.' '' '**F1. C**' '' 'Body C.' >"$O"
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' '' '## Summary' '' 'Fine.' >"$N"
  run --separate-stderr "$FC" carry-check "$O" "$N" --restore
  [ "$status" -eq 0 ] || { echo "$status $output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'restored id=F1 title=A' 'restored id=F2 from=F1 title=B' 'restored id=F3 from=F1 title=C')" ] \
    || { echo "$output"; return 1; }
  run "$FC" list "$N"
  [ "$status" -eq 0 ] || { echo "$status $output"; cat "$N"; return 1; }
}

@test "carry-check --restore never gives a renumbered item another archived id" {
  O="$BATS_TEST_TMPDIR/Old.md"
  N="$BATS_TEST_TMPDIR/New.md"
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' '' '## For Done' '' '**F1. A**' '' 'Body A.' '' '**F1. B**' '' 'Body B.' '' '**F2. C**' '' 'Body C.' >"$O"
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' '' '## Summary' '' 'Fine.' >"$N"
  run --separate-stderr "$FC" carry-check "$O" "$N" --restore
  [ "$status" -eq 0 ] || { echo "$status $output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'restored id=F1 title=A' 'restored id=F3 from=F1 title=B' 'restored id=F2 title=C')" ] \
    || { echo "$output"; return 1; }
  run "$FC" list "$N"
  [ "$status" -eq 0 ] || { echo "$status $output"; cat "$N"; return 1; }
}

@test "carry-check --restore renumbers an item whose id a finding of the new file holds" {
  carry_old
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' '' '## Findings' '' '**F1. Other finding**' '' 'Something else.' >"$N"
  run --separate-stderr "$FC" carry-check "$O" "$N" --restore
  [ "$status" -eq 0 ] || { echo "$status $output $stderr"; return 1; }
  [ "$output" = "$(printf '%s\n' 'restored id=F3 from=F1 title=Move the Q6 decision' 'restored id=F2 title=Record the adverb limit')" ] \
    || { echo "$output"; return 1; }
  run "$FC" list "$N"
  [ "$status" -eq 0 ] || { echo "$status $output"; cat "$N"; return 1; }
}

@test "carry-check accepts an item the reviewer carried under another id of its letter" {
  carry_old
  cat >"$N" <<'MD'
[REVIEW_STATUS] = APPROVED

## For Done

**F1. Move the Q6 decision**

Move the decision on Q6 into Questions.md.

**F4. Record the adverb limit**

Record that the command reads the file past the shared reader.
MD
  run --separate-stderr "$FC" carry-check "$O" "$N"
  [ "$status" -eq 0 ] || { echo "$status $output $stderr"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "carry-check --done closes every item of a repeated archived id" {
  carry_repeat
  printf '%s\n' '[REVIEW_STATUS] = APPROVED' >"$N"
  D="$BATS_TEST_TMPDIR/Done.md"
  printf '%s\n' '# Done' '' '## Review findings closed' '' '- F1 — moved' >"$D"
  run --separate-stderr "$FC" carry-check "$O" "$N" --done "$D"
  [ "$status" -eq 0 ] || { echo "$status $output $stderr"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}
