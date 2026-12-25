#!/usr/bin/env bats
# The open-questions gate showed the first 80 characters of an item, so the options and the
# recommendation written under it never reached the person answering, and a numbered list was
# not seen at all.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  OQ="$ROOT/scripts/open-questions.sh"
  A="$BATS_TEST_TMPDIR/Research.md"
}

# One field of every item, one line each: $1 is a python expression over `i`.
field() { python3 -c 'import json,sys; [print(eval(sys.argv[1])) for i in json.load(sys.stdin)]' "$1"; }

@test "an item reaches the dialog with every sub-item under it" {
  cat >"$A" <<'MD'
## Requirements
### Known unknowns
- [u1] Offline sync conflicts — who decides: product, by Plan
  - keep the server copy (recommended)
  - keep the local copy
  - ask the user on every conflict
- [u2] Push payload size
MD
  run --separate-stderr "$OQ" "$A"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(field 'len(i["text"].splitlines())' <<<"$output")" = "$(printf '4\n1')" ] || { echo "$output"; return 1; }
  [ "$(field 'i["text"].splitlines()[-1]' <<<"$output" | head -1)" = '  - ask the user on every conflict' ] \
    || { echo "$output"; return 1; }
  [ "$(field 'i["text"]' <<<"$output" | tail -1)" = '- [u2] Push payload size' ] || { echo "$output"; return 1; }
}

@test "a numbered list is read, and a closed item is left out whatever its marker" {
  cat >"$A" <<'MD'
## Requirements
### Designer questions
1. [RESOLVED] Empty state illustration
2. Error copy for a lost connection
### Backend questions
1. Pagination cursor or offset
* [DEFERRED] Rate limits
MD
  run --separate-stderr "$OQ" "$A"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(field 'i["section"] + ": " + i["text"]' <<<"$output")" = "$(printf '%s\n%s' \
    'Designer questions: 2. Error copy for a lost connection' 'Backend questions: 1. Pagination cursor or offset')" ] \
    || { echo "$output"; return 1; }
}

@test "only the four sections count, and a section ends at the next heading" {
  cat >"$A" <<'MD'
## Findings
- not a question
### Open Questions
- Q1 Which cache
#### Notes
- a note under a deeper heading
### Risks
- a risk
MD
  run --separate-stderr "$OQ" "$A"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(field 'i["section"] + "|" + i["id"]' <<<"$output")" = 'Open Questions|Q1' ] || { echo "$output"; return 1; }
}

@test "the text after an item ends it, and a later item at the same depth starts again" {
  cat >"$A" <<'MD'
### Known unknowns
- [u1] First
  - an option
Paragraph between two lists.
- [u2] Second
MD
  run --separate-stderr "$OQ" "$A"
  [ "$(field 'i["text"]' <<<"$output")" = "$(printf '%s\n%s\n%s' '- [u1] First' '  - an option' '- [u2] Second')" ] \
    || { echo "$output"; return 1; }
}

@test "the id is the leading token, or the first 80 characters" {
  long="$(printf 'x%.0s' $(seq 1 100))"
  printf '### Open questions\n- D12: pick a store\n- %s\n' "$long" >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$(field 'i["id"]' <<<"$output")" = "$(printf 'D12\n%s' "${long:0:80}")" ] || { echo "$output"; return 1; }
}

@test "a recommendation is taken only when exactly one sub-item carries the mark" {
  cat >"$A" <<'MD'
### Open questions
- Q1 one mark
  - SQLite (Recommended) — the app already ships it
  - Realm
- Q2 no mark
  - SQLite
- Q3 two marks
  - SQLite (recommended)
  - Realm (recommended)
MD
  run --separate-stderr "$OQ" "$A"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(field 'i["recommended"]' <<<"$output")" = "$(printf '%s\n%s\n%s' 'SQLite — the app already ships it' None None)" ] \
    || { echo "$output"; return 1; }
}

@test "two artifacts are told apart, and a file with nothing open prints an empty array" {
  printf '### Open questions\n- Q1 in research\n' >"$A"
  printf '# Reproduce\n### Known unknowns\n- [u1] in reproduce\n' >"$BATS_TEST_TMPDIR/Reproduce.md"
  printf '# Plan\n- nothing here\n' >"$BATS_TEST_TMPDIR/Plan.md"
  run --separate-stderr "$OQ" "$A" "$BATS_TEST_TMPDIR/Reproduce.md"
  [ "$(field 'i["artifact"].rsplit("/", 1)[1] + " " + i["id"]' <<<"$output")" = "$(printf '%s\n%s' 'Research.md Q1' 'Reproduce.md [u1]')" ] \
    || { echo "$output"; return 1; }
  run --separate-stderr "$OQ" "$BATS_TEST_TMPDIR/Plan.md"
  [ "$status" -eq 0 ] && [ "$output" = '[]' ] || { echo "$output"; return 1; }
}

@test "no argument, or a file that is not there, is exit 2" {
  run "$OQ"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  grep -qF 'usage: open-questions.sh' <<<"$output" || { echo "$output"; return 1; }
  run "$OQ" "$BATS_TEST_TMPDIR/missing.md"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  grep -qF 'no such file' <<<"$output" || { echo "$output"; return 1; }
}

@test "a list or a heading inside a code block is not an item" {
  cat >"$A" <<'MD'
### Open questions
- Q1 Which config shape
  ```yaml
  - key: a
  ```
```
### Known unknowns
- not an item
```
MD
  run --separate-stderr "$OQ" "$A"
  [ "$(field 'i["id"] + " " + str(len(i["text"].splitlines()))' <<<"$output")" = 'Q1 4' ] || { echo "$output"; return 1; }
}

@test "a file with CRLF line endings is read the same" {
  printf '### Open questions\r\n- Q1 first\r\n  - yes (recommended)\r\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$(field 'repr(i["text"]) + " " + i["recommended"]' <<<"$output")" = "'- Q1 first\\n  - yes (recommended)' yes" ] || { echo "$output"; return 1; }
}

@test "an item the file ends inside is still collected, an unclosed code block included" {
  printf '### Open questions\n- Q1 last\n  ```\n  - key: a\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$(field 'i["id"] + " " + str(len(i["text"].splitlines()))' <<<"$output")" = 'Q1 3' ] || { echo "$output"; return 1; }
}

@test "the Known unknowns template of feature-requirements yields a recommendation" {
  awk '/^```markdown$/{f=1;next} f&&/^```$/{exit} f' "$ROOT/skills/feature-requirements/SKILL.md" >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$(field 'i["id"] + " " + str(i["recommended"])' <<<"$output" | grep '^\[u1\]')" = '[u1] <option A> — <why>' ] \
    || { echo "$output"; return 1; }
}

@test "rule 5 of task-documents names the mark the gate reads" {
  grep -qF 'the recommended one carries `(recommended)`' "$ROOT/skills/task-documents/SKILL.md" \
    || { echo "rule 5 does not say how a recommendation is marked"; return 1; }
}

@test "a closed bullet keeps its prefix and a log entry in the Questions.md form is not an open item" {
  cat >"$A" <<'MD'
### Open questions
- [RESOLVED] Q1 Does a promo code apply to discounted items
  - no, full-price items only
- [DEFERRED] Q2 Rounding of the total
- Q3 Which cache
## Open Questions Log
- [Research] Q1 — **Question:** does a promo code apply to discounted items?
  **Decision:** no, the code applies to full-price items only.
  **Rejected:** applying it to every item, because two discounts on one item can break the cap.
  **Decided by:** owner, 2026-11-07
MD
  run --separate-stderr "$OQ" "$A"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(field 'i["id"]' <<<"$output")" = 'Q3' ] || { echo "$output"; return 1; }
}

# The gate showed an empty prompt when Diagnose wrote its questions under a translated heading, as
# paragraphs: the script read nothing and said nothing. What it cannot read now goes to stderr.
W1='an open question outside a section the gate reads — expected a heading beginning "Open Questions"'
W2='a question written as a paragraph — expected a list item "- <ID>. …"'
W3="a heading inside a question section — expected its questions as list items right under that section's heading"
# Translated headings as \uXXXX escapes: no Cyrillic outside *.ru.md.
unescape() { python3 -c 'import sys; print(sys.argv[1].encode("ascii").decode("unicode_escape"))' "$1"; }
RU_OPEN="$(unescape '\u041e\u0442\u043a\u0440\u044b\u0442\u044b\u0435 \u0432\u043e\u043f\u0440\u043e\u0441\u044b')"
RU_DECISIONS="$(unescape '\u0420\u0435\u0448\u0435\u043d\u0438\u044f')"

@test "a translated heading over paragraph questions is reported, not collected" {
  printf '## %s for Plan\n\n**Q1. A zero-length word in a pause.** Plan decides.\n\n- Take the previous word (recommended).\n- Take a neighbour only on contact.\n' "$RU_OPEN" >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$status" -eq 0 ] && [ "$output" = '[]' ] || { echo "$status $output"; return 1; }
  [ "$stderr" = "open-questions: $A:1: $W1" ] || { echo "$stderr"; return 1; }
}

@test "a translated heading over list questions is reported" {
  printf '## %s\n- Q1. Which cache\n  - LRU (recommended)\n' "$RU_OPEN" >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$output" = '[]' ] || { echo "$output"; return 1; }
  [ "$stderr" = "open-questions: $A:1: $W1" ] || { echo "$stderr"; return 1; }
}

@test "a heading that begins with a section name is that section" {
  for h in '## Open questions for Plan' '### Open Questions: Diagnose'; do
    printf '%s\n- Q1. Which cache\n  - LRU (recommended)\n' "$h" >"$A"
    run --separate-stderr "$OQ" "$A"
    [ "$(field 'i["section"] + "|" + i["id"] + "|" + str(i["recommended"])' <<<"$output")" = "${h#* }|Q1|LRU" ] \
      || { echo "$output"; return 1; }
    [ -z "$stderr" ] || { echo "$stderr"; return 1; }
  done
}

@test "a section name followed by a letter is not that section" {
  printf '## Open questionsXYZ\n- Q1. x\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$output" = '[]' ] && [ -z "$stderr" ] || { echo "$output $stderr"; return 1; }
}

@test "the decision log is neither a section nor a warning" {
  cat >"$A" <<'MD'
## Open Questions Log
- [Research] Q1 — **Question:** which cache?
  **Decision:** LRU (recommended)
MD
  run --separate-stderr "$OQ" "$A"
  [ "$output" = '[]' ] && [ -z "$stderr" ] || { echo "$output $stderr"; return 1; }
}

@test "a bold id is the item's id" {
  printf '### Open Questions\n- **Q1.** Which cache\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$(field 'i["id"] + "|" + i["text"]' <<<"$output")" = 'Q1|- **Q1.** Which cache' ] || { echo "$output"; return 1; }
}

@test "a question written as a paragraph under a read heading is reported on its line" {
  printf '## Open Questions\n\n**Q1. Which cache.** text\n\n- LRU (recommended)\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$stderr" = "$(printf 'open-questions: %s:3: %s\nopen-questions: %s:5: options absent' "$A" "$W2" "$A")" ] || { echo "$stderr"; return 1; }
  [ "$(field 'i["text"]' <<<"$output")" = '- LRU (recommended)' ] || { echo "$output"; return 1; }
}

@test "a mark inside a code block is not reported" {
  printf '## Notes\n```\n- x (recommended)\n```\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$output" = '[]' ] && [ -z "$stderr" ] || { echo "$output $stderr"; return 1; }
}

@test "one warning per section, at its heading, and read sections still print" {
  printf '### Open Questions\n- Q1. a\n## %s\n- A (recommended)\n- B (recommended)\n**Q2. b**\n' "$RU_DECISIONS" >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$(field 'i["id"]' <<<"$output")" = 'Q1' ] || { echo "$output"; return 1; }
  [ "$stderr" = "$(printf 'open-questions: %s:2: options absent\nopen-questions: %s:3: %s' "$A" "$A" "$W1")" ] || { echo "$stderr"; return 1; }
}

@test "a mark with no heading above is reported at its own line" {
  printf 'Intro.\n- A (recommended)\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$stderr" = "open-questions: $A:2: $W1" ] || { echo "$stderr"; return 1; }
}

@test "a warning counts CRLF lines" {
  printf 'Intro.\r\n- A (recommended)\r\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$stderr" = "open-questions: $A:2: $W1" ] || { echo "$stderr"; return 1; }
}

@test "a warning names its artifact" {
  R="$BATS_TEST_TMPDIR/Reproduce.md"
  printf 'Intro.\n- A (recommended)\n' >"$A"
  printf '# R\n## %s\n- B (recommended)\n' "$RU_DECISIONS" >"$R"
  run --separate-stderr "$OQ" "$A" "$R"
  [ "$stderr" = "$(printf 'open-questions: %s:2: %s\nopen-questions: %s:2: %s' "$A" "$W1" "$R" "$W1")" ] \
    || { echo "$stderr"; return 1; }
}

@test "rule 5 names the heading and the form the gate reads" {
  td="$ROOT/skills/task-documents/SKILL.md"
  for t in 'under a heading that begins `Open Questions`' '`- Q1. …`' 'goes under `## Open Questions`, written as rule 5 says'; do
    grep -qF -- "$t" "$td" || { echo "task-documents does not say: $t"; return 1; }
  done
}

@test "rule 5 says the heading's case does not matter and names the report of a question without options" {
  td="$ROOT/skills/task-documents/SKILL.md"
  for t in '`## Open questions` reads the same as `## Open Questions`' 'report a question with no options in `Open Questions` and `Known unknowns` as `options absent`' 'In `Designer questions` and `Backend questions` options are optional' 'as `options in the question line`'; do
    grep -qF -- "$t" "$td" || { echo "task-documents does not say: $t"; return 1; }
  done
}

@test "a subheading inside a question section is reported as one, not as a missing section" {
  printf '## Open Questions\n### For the owner\n- Q1. Which cache\n  - LRU (recommended)\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$stderr" = "open-questions: $A:2: $W3" ] || { echo "$stderr"; return 1; }
  printf '## Requirements\n### Known unknowns\n#### Data\n- [u1] x\n  - y (recommended)\n## Risks\n- r (recommended)\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$stderr" = "$(printf 'open-questions: %s:3: %s\nopen-questions: %s:6: %s' "$A" "$W3" "$A" "$W1")" ] || { echo "$stderr"; return 1; }
}

# The options of a question become the gate's buttons: a question whose options came without a
# recommendation offered no answer at all, and the owner could answer only by typing a letter.
opts() { field '"|".join("%s:%s:%s" % (o["label"], o["text"], o["recommended"]) for o in i["options"])'; }

@test "lettered options reach the gate as options, the mark read and stripped" {
  cat >"$A" <<'MD'
## Open Questions
- Q1. What should the command do when the output is a link? The owner decides by Plan.
  - A. Replace the link itself (recommended)
  - B) Refuse always
  - **C.** Ask
MD
  run "$OQ" "$A"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(opts <<<"$output")" = 'A:Replace the link itself:True|B:Refuse always:False|C:Ask:False' ] || { echo "$output"; return 1; }
}

@test "a numbered option is labelled by its number, an unmarked one by nothing" {
  cat >"$A" <<'MD'
## Open Questions
- Q1. Which store?
  1. SQLite (recommended)
  2. Realm
- Q2. Which store again?
  - SQLite
  - Realm (recommended)
MD
  run "$OQ" "$A"
  [ "$(opts <<<"$output")" = "$(printf '%s\n%s' '1:SQLite:True|2:Realm:False' 'None:SQLite:False|None:Realm:True')" ] || { echo "$output"; return 1; }
}

@test "an option over two lines and with a nested note is one option, whole" {
  cat >"$A" <<'MD'
## Open Questions
- Q1. What to do with the link?
  - A. Replace the link
    itself, atomically (recommended)
    - which keeps its target
  - B. Refuse
MD
  run "$OQ" "$A"
  [ "$(opts <<<"$output")" = 'A:Replace the link itself, atomically which keeps its target:True|B:Refuse:False' ] || { echo "$output"; return 1; }
}

@test "a Cyrillic letter marker is a label" {
  b="$(printf '\xd0\x91')"
  printf '## Open Questions\n- Q1. Which one?\n  - %s. Second (recommended)\n  - Other\n' "$b" >"$A"
  run "$OQ" "$A"
  [ "$(field 'i["options"][0]["label"]' <<<"$output")" = "$b" ] || { echo "$output"; return 1; }
}

@test "options without a mark or with two warn on the question's line" {
  cat >"$A" <<'MD'
## Open Questions
- Q1. Which one?
  - A. First
  - B. Second
  - C. Third
- Q2. Which store?
  - SQLite (recommended)
  - Realm (recommended)
MD
  run --separate-stderr "$OQ" "$A"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$(field 'i["id"]' <<<"$output")" = "$(printf 'Q1\nQ2')" ] || { echo "$output"; return 1; }
  [ "$stderr" = "$(printf '%s\n%s' "open-questions: $A:2: options without (recommended)" "open-questions: $A:6: options with more than one (recommended)")" ] \
    || { echo "$stderr"; return 1; }
}

@test "one unmarked option warns nothing" {
  printf '## Open Questions\n- Q1. Keep the server copy?\n  - Keep it\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
  [ "$(opts <<<"$output")" = 'None:Keep it:False' ] || { echo "$output"; return 1; }
}

@test "a closed item yields neither options nor a warning" {
  cat >"$A" <<'MD'
## Open Questions
- [RESOLVED] Q1. Which one?
  - A. First
  - B. Second
  - **Owner's decision (2026-12-15):** A.
MD
  run --separate-stderr "$OQ" "$A"
  [ "$output" = '[]' ] && [ -z "$stderr" ] || { echo "$output $stderr"; return 1; }
}

@test "the question from the case yields three options and a warning" {
  cat >"$A" <<'MD'
## Open Questions

- Q1. What should each command do when a link stands in place of the output? The question is open in `Task.md`. The owner decides by Plan.
  - A. Replace the link itself: write a temporary file beside it and rename it over the link; a dangling link counts as a taken name, so without `--force` it refuses. The link's target is not touched.
  - B. Always refuse, with `--force` or without: "a link stands in place of the output, remove it or give another path".
  - C. Ask: these commands have no dialog in the CLI, so the question would have to be added to all four.
- Q2. Does the task cover a link in place of the output's parent folder? Not checked.
MD
  run --separate-stderr "$OQ" "$A"
  [ "$(field '" ".join(str(o["label"]) for o in i["options"])' <<<"$output")" = "$(printf 'A B C\n')" ] || { echo "$output"; return 1; }
  [ "$stderr" = "$(printf 'open-questions: %s:3: options without (recommended)\nopen-questions: %s:7: options absent' "$A" "$A")" ] || { echo "$stderr"; return 1; }
}

@test "rule 5 says a question's sub-items are its options, one of two or more recommended" {
  td="$ROOT/skills/task-documents/SKILL.md"
  for t in 'direct sub-items of an open question are its options only' 'exactly one carries `(recommended)`' \
           "becomes its button's label" 'the recommended one carries `(recommended)`' '`(recommended — <why>)`'; do
    grep -qF -- "$t" "$td" || { echo "task-documents does not say: $t"; return 1; }
  done
}

@test "a line after the options at the options' column ends the last option" {
  cat >"$A" <<'MD'
## Open Questions
- Q2. When to add the dark theme?
  - after the first iteration (recommended)
  - right away
  The owner decides after the first iteration.
MD
  run "$OQ" "$A"
  [ "$(opts <<<"$output")" = 'None:after the first iteration:True|None:right away:False' ] || { echo "$output"; return 1; }
}

@test "the record's recommendation is its recommended option, marker stripped, wherever the mark stands" {
  cat >"$A" <<'MD'
## Open Questions
- Q1. Which one?
  - A. First, wrapped
    onto a second line (recommended)
  - B. Second
  - C. Third
  - D. Fourth
MD
  run "$OQ" "$A"
  [ "$(field 'i["recommended"]' <<<"$output")" = 'First, wrapped onto a second line' ] || { echo "$output"; return 1; }
}

@test "list lines inside a code block at the options' column are no options" {
  cat >"$A" <<'MD'
## Open Questions
- Q1. Which form?
  ```
  - not an option
  1. nor this
  ```
  - A. First (recommended)
  - B. Second
MD
  run "$OQ" "$A"
  [ "$(field '" ".join(str(o["label"]) for o in i["options"])' <<<"$output")" = 'A B' ] || { echo "$output"; return 1; }
}

@test "an option wholly in bold is labelled by its letter, the bold dropped" {
  printf '## Open Questions\n- Q1. Which one?\n  - **A. First** (recommended)\n  - **B. Second**\n' >"$A"
  run "$OQ" "$A"
  [ "$(opts <<<"$output")" = 'A:First:True|B:Second:False' ] || { echo "$output"; return 1; }
}

@test "a bold or a late closing mark closes the item" {
  cat >"$A" <<'MD'
## Open Questions
- **[RESOLVED]** Q1. Which one?
  - A. First
  - B. Second
- **[DEFERRED] Q2. Which store?**
  - SQLite
  - Realm
- **U3** [RESOLVED]: which cache?
  - memory
  - disk
- Q4. Still open?
  - Yes
MD
  run --separate-stderr "$OQ" "$A"
  [ "$(field 'i["id"]' <<<"$output")" = 'Q4' ] && [ -z "$stderr" ] || { echo "$output $stderr"; return 1; }
}

@test "a mark with its reason after a dash counts, the reason kept in brackets" {
  cat >"$A" <<'MD'
## Open Questions
- Q1. Which filter picks the copies of one file?
  - Prefix and suffix (recommended — removes the glob and keeps old copies)
  - Strict parsing (Recommended – drops copies with an odd label)
  - startsWith and endsWith
MD
  run --separate-stderr "$OQ" "$A"
  [ "$(opts <<<"$output")" = 'None:Prefix and suffix (removes the glob and keeps old copies):True|None:Strict parsing (drops copies with an odd label):True|None:startsWith and endsWith:False' ] \
    || { echo "$output"; return 1; }
  [ "$stderr" = "open-questions: $A:2: options with more than one (recommended)" ] || { echo "$stderr"; return 1; }
}

@test "an open question without options is reported on stderr as options absent" {
  cat >"$A" <<'MD'
## Open questions

- **Q1.** Should checkout refuse an expired promo code?
MD
  run --separate-stderr "$OQ" "$A"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(field 'len(i["options"])' <<<"$output")" = 0 ] || { echo "$output"; return 1; }
  [ "$stderr" = "open-questions: $A:3: options absent" ] || { echo "$stderr"; return 1; }
}

@test "a known unknown without options is reported too" {
  cat >"$A" <<'MD'
## Requirements
### Known unknowns
- [u1] Push payload size
MD
  run --separate-stderr "$OQ" "$A"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$stderr" = "open-questions: $A:3: options absent" ] || { echo "$stderr"; return 1; }
}

@test "designer and backend questions without options are not reported" {
  cat >"$A" <<'MD'
## Requirements
### Designer questions
1. Error copy for a lost connection
### Backend questions
1. Rate limit of the cart API
MD
  run --separate-stderr "$OQ" "$A"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(field 'i["id"]' <<<"$output" | wc -l | tr -d ' ')" = 2 ] || { echo "$output"; return 1; }
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}

@test "a question with one option is not reported" {
  cat >"$A" <<'MD'
## Open questions

- Q1. Should checkout refuse an expired promo code?
  - Refuse
MD
  run --separate-stderr "$OQ" "$A"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}

# A proposed answer written in the question's own line, not as an option: the window then showed the
# proposal in the question and said beside it that there were no options. The Russian marker is bytes:
# scripts/lint-i18n.sh keeps Cyrillic out of test files.
P=$'\xd0\x9f\xd1\x80\xd0\xb5\xd0\xb4\xd0\xbb\xd0\xbe\xd0\xb6\xd0\xb5\xd0\xbd\xd0\xb8\xd0\xb5'
INLINE='options in the question line'

@test "a designer question with one recommended option offers it to accept" {
  printf '## Requirements\n### Designer questions\n1. What is the knob called?\n   - Orbit engine force (recommended)\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
  [ "$(field 'i["recommended"]' <<<"$output")" = 'Orbit engine force' ] || { echo "$output"; return 1; }
  [ "$(field 'len(i["options"])' <<<"$output")" = 1 ] || { echo "$output"; return 1; }
}

@test "a proposal in a designer question's line is reported" {
  printf '## Requirements\n### Designer questions\n1. What is the knob called? %s: Orbit engine force\n' "$P" >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$stderr" = "open-questions: $A:3: $INLINE" ] || { echo "$stderr"; return 1; }
}

@test "a proposal on the wrapped part of a backend question's line is reported" {
  printf '## Requirements\n### Backend questions\n1. Which copy for a lost connection?\n   **Proposal:** "Connection lost"\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$stderr" = "open-questions: $A:3: $INLINE" ] || { echo "$stderr"; return 1; }
}

@test "a marker before the question mark is not a proposal" {
  printf '## Requirements\n### Designer questions\n1. Recommendation: which colour?\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
  printf '## Open Questions\n- Q1. Recommendation: which colour?\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$stderr" = "open-questions: $A:2: options absent" ] || { echo "$stderr"; return 1; }
}

@test "a marker inside a longer word is not a proposal" {
  printf '## Requirements\n### Designer questions\n1. Which layout? Counterproposal: none\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}

@test "a question with options and a marker in its line gets no new warning" {
  printf '## Open Questions\n- Q1. Which colour? Suggestion: blue\n  - Blue (recommended)\n  - Red\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}

@test "a closed item with a proposal in its line is not reported" {
  printf '## Requirements\n### Designer questions\n1. [RESOLVED] Which name? Proposal: X\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
  [ "$output" = '[]' ] || { echo "$output"; return 1; }
}

@test "a proposal in an Open Questions line replaces options absent" {
  printf '## Open Questions\n- Q1. Which colour? Proposal: blue\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$stderr" = "open-questions: $A:2: $INLINE" ] || { echo "$stderr"; return 1; }
}

@test "a question mark inside a code span is not the question's" {
  printf '## Requirements\n### Designer questions\n1. Should `x?.y` keep Recommendation: as its label, or go?\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}

@test "a marker inside a fenced block of a question is not a proposal" {
  printf '## Requirements\n### Designer questions\n1. Which label stays?\n   ```\n   Proposal: inside fence\n   ```\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}

@test "a marker after a hyphen is part of a longer word" {
  printf '## Requirements\n### Designer questions\n1. Which one? Not-Proposal: x\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}

@test "a closing mark after a plain id closes the item, whatever follows the id" {
  printf '## Open Questions\n\n- Q1. [RESOLVED] a?\n- Q2: [DEFERRED] b?\n- Q3 [RESOLVED] c?\n- [Q4], [RESOLVED] d?\n- Q5) [DEFERRED] e?\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$status" -eq 0 ] && [ "$output" = '[]' ] && [ -z "$stderr" ] || { echo "$output$stderr"; return 1; }
}

@test "a closing mark later in the text closes nothing" {
  printf '## Open Questions\n\n- Q1. Does [RESOLVED] stay in the list?\n  - Yes (recommended)\n  - No\n' >"$A"
  run --separate-stderr "$OQ" "$A"
  [ "$(field 'i["id"]' <<<"$output")" = Q1 ] || { echo "$output"; return 1; }
}

log() { # the log the next tests read
  cat >"$BATS_TEST_TMPDIR/Questions.md" <<'MD'
# Questions

## Open Questions Log

- [Research] q1 — **Question:** which store keeps the cart?
  **Decision:** deferred
  **Rejected:** none offered
  **Decided by:** owner, 2026-12-01
- [Plan] C2 — **Question:** the load test has run
  **Decision:** accepted
  **Rejected:** deferred; resolved
  **Decided by:** owner, 2026-12-02
- [Plan] [Q1] — **Question:** which store keeps the cart?
  **Decision:** the server copy,
  since the cart follows the account
  **Rejected:** the local copy
  **Decided by:** owner, 2026-12-03

## Notes

- [Plan] Q2 — **Question:** not an entry of the log
MD
}

@test "--log gives each item its last log entry, the id read whatever its case and brackets" {
  log
  printf '## Open Questions\n\n- Q1. Which store?\n  - A (recommended)\n- Q2. Which key?\n  - A (recommended)\n- C2. Which load?\n  - A (recommended)\n' >"$A"
  run --separate-stderr "$OQ" --log "$BATS_TEST_TMPDIR/Questions.md" "$A"
  [ "$status" -eq 0 ] || { echo "$stderr"; return 1; }
  [ "$(field '(i["logged"] or {}).get("decision")' <<<"$output")" = "$(printf 'the server copy, since the cart follows the account\nNone\nNone')" ] || { echo "$output"; return 1; }
  [ "$(field 'i["logged"] and i["logged"]["question"] + "|" + i["logged"]["decided_by"]' <<<"$output" | head -1)" = 'which store keeps the cart?|owner, 2026-12-03' ] || { echo "$output"; return 1; }
}

@test "--log with no such file leaves every logged null, and without --log there is no such field" {
  printf '## Open Questions\n\n- Q1. Which store?\n  - A (recommended)\n' >"$A"
  run --separate-stderr "$OQ" --log "$BATS_TEST_TMPDIR/none.md" "$A"
  [ "$status" -eq 0 ] && [ "$(field 'i["logged"]' <<<"$output")" = None ] || { echo "$output$stderr"; return 1; }
  run --separate-stderr "$OQ" "$A"
  [ "$(field '"logged" in i' <<<"$output")" = False ] || { echo "$output"; return 1; }
}

@test "--log with no value or no artifact is exit 2" {
  run "$OQ" --log; [ "$status" -eq 2 ] || return 1
  run "$OQ" --log "$A"; [ "$status" -eq 2 ]
}

# What --log gives for Q1..Q4, "<question>|<decision>" or None, one line each.
logged() {
  printf '## Open Questions\n\n- Q1. a?\n  - A (recommended)\n- Q2. b?\n  - A (recommended)\n- Q3. c?\n  - A (recommended)\n- Q4. d?\n  - A (recommended)\n' >"$A"
  run --separate-stderr "$OQ" --log "$BATS_TEST_TMPDIR/Questions.md" "$A"
  [ "$status" -eq 0 ] || { echo "$stderr"; return 1; }
  field 'i["logged"] and i["logged"]["question"] + "|" + i["logged"]["decision"]' <<<"$output"
}

@test "--log reads an entry of the old form: deferred, or what follows RESOLVED" {
  printf '%s\n' '## Open Questions Log' \
    '- [plan] q1 — DEFERRED until the release' \
    '- [plan] q2 — RESOLVED: keep the server copy,' \
    '  since the cart follows the account' \
    '- [plan] q3 — **Question:** which key?' \
    '  **Decision:** the account id' >"$BATS_TEST_TMPDIR/Questions.md"
  out="$(logged)"
  [ "$out" = "$(printf '%s\n' '|deferred' '|keep the server copy, since the cart follows the account' 'which key?|the account id' None)" ] \
    || { echo "$out"; return 1; }
}

@test "--log reads no entry inside a code block and none of review-close" {
  printf '%s\n' '## Open Questions Log' \
    '```' '- [Plan] Q1 — **Question:** an example?' '  **Decision:** no' '```' \
    '- [Review] review-close — **Question:** close with findings open?' \
    '  **Decision:** yes' >"$BATS_TEST_TMPDIR/Questions.md"
  out="$(logged)"
  [ "$out" = "$(printf 'None\nNone\nNone\nNone')" ] || { echo "$out"; return 1; }
}

@test "--log reads a CRLF log the same" {
  log
  lf="$(logged)"
  python3 - "$BATS_TEST_TMPDIR/Questions.md" <<'PY'
import sys
b = open(sys.argv[1], 'rb').read()
open(sys.argv[1], 'wb').write(b.replace(b'\n', b'\r\n'))
PY
  out="$(logged)"
  [ "$out" = "$lf" ] && grep -q 'server copy' <<<"$out" || { echo "$out"; return 1; }
}

plan() {
  cat >"$BATS_TEST_TMPDIR/Plan.md" <<'MD'
## For the owner

### Open Questions

- Q2. Which key? Decided by the owner before phase 2.
  - A (recommended)
  - B
- Q3. [DEFERRED] Which label?
  - A (recommended)
- Q4. [RESOLVED] Which color?
  - A (recommended)
- [RESOLVED] Q5. Which size?
  - A (recommended)
  - B
  - B, the owner's words
  **Plan again:** B

## For the implementer

### Phase 1. Cart
**Waits for answer:** Q1, Q4

### Phase 2. Keys
- **Waits for answer:** [q2], Q3 and Q9

~~~
**Waits for answer:** Q8
~~~

### Phase 3. Labels
**Waits for answer:** the owner
MD
}
W() { run --separate-stderr "$OQ" waits "$BATS_TEST_TMPDIR/Plan.md" --log "$BATS_TEST_TMPDIR/Questions.md"; }

@test "waits lists what has no answer, by state, and what is not in the plan yet" {
  log; plan; W
  [ "$status" -eq 0 ] || { echo "$stderr"; return 1; }
  [ "$(field '"%s|%s|%s|%s" % (i["id"], i["state"], i["phase"], (i["item"] or {}).get("id"))' <<<"$output")" = "$(printf '%s\n' \
    'Q5|replan|Open Questions|None' 'q2|open|Phase 2. Keys|Q2' 'Q3|deferred|Phase 2. Keys|Q3' \
    'Q9|unknown|Phase 2. Keys|None' 'None|unknown|Phase 3. Labels|None')" ] || { echo "$output"; return 1; }
  [ "$(field 'i["line"]' <<<"$output" | sed -n 2p)" = 24 ] || { echo "$output"; return 1; }
  [ "$(field 'i["item"] and i["item"]["logged"]' <<<"$output" | sed -n 2p)" = None ] || { echo "$output"; return 1; }
}

@test "waits reads a CRLF plan the same" {
  log; plan; W; lf="$output"
  python3 - "$BATS_TEST_TMPDIR/Plan.md" <<'PY'
import sys
b = open(sys.argv[1], 'rb').read()
open(sys.argv[1], 'wb').write(b.replace(b'\n', b'\r\n'))
PY
  W; [ "$output" = "$lf" ] && grep -q '"line": 24' <<<"$output" || { echo "$output"; return 1; }
}

@test "waits reads no phase from a heading inside a code block" {
  printf '### Phase 1\n```\n### Not a phase\n```\n**Waits for answer:** Q1\n' >"$BATS_TEST_TMPDIR/Plan.md"
  W; [ "$(field 'i["phase"]' <<<"$output")" = 'Phase 1' ] || { echo "$output"; return 1; }
}

@test "a question only the log holds is answered by its last entry, or deferred by it" {
  log
  printf '### Phase 1\n**Waits for answer:** Q1\n' >"$BATS_TEST_TMPDIR/Plan.md"
  W; [ "$output" = '[]' ] || { echo "$output"; return 1; }
  printf '%s\n' '# Q' '## Open Questions Log' '- [Research] Q1 — **Question:** which store?' '  **Decision:** Deferred' >"$BATS_TEST_TMPDIR/Questions.md"
  W; [ "$(field 'i["state"] + str(i["item"])' <<<"$output")" = deferredNone ] || { echo "$output"; return 1; }
}

@test "an entry with no decision answers nothing" {
  printf '### Phase 1\n**Waits for answer:** Q1\n' >"$BATS_TEST_TMPDIR/Plan.md"
  printf '%s\n' '## Open Questions Log' '- [Research] Q1 — **Question:** which store?' >"$BATS_TEST_TMPDIR/Questions.md"
  W; [ "$(field 'i["state"]' <<<"$output")" = unknown ] || { echo "$output"; return 1; }
}

@test "an old plan with no wait line waits for nothing, and waits with no plan is exit 2" {
  printf '### Phase 1\nWaits for: the owner on Q1\n' >"$BATS_TEST_TMPDIR/Plan.md"
  W; [ "$status" -eq 0 ] && [ "$output" = '[]' ] || { echo "$output"; return 1; }
  rm "$BATS_TEST_TMPDIR/Plan.md"; W; [ "$status" -eq 2 ] || return 1
  run "$OQ" waits; [ "$status" -eq 2 ]
}

# "<id> <state> <line>" of every entry, ";" between them, for a plan made of the given lines.
waited() {
  printf '%s\n' "$@" >"$BATS_TEST_TMPDIR/Plan.md"
  W
  [ "$status" -eq 0 ] || { echo "$stderr"; return 1; }
  field '"%s %s %s" % (i["id"], i["state"], i["line"])' <<<"$output" | paste -s -d ';' -
}

@test "every Plan again line gives replan, under the id of the item above it in its section" {
  local q='## Open Questions' out
  out="$(waited "$q" '- [RESOLVED] Which size?' '  **Plan again:** B')"; [ "$out" = 'None replan 3' ] || { echo "1 $out"; return 1; }
  out="$(waited "$q" '- Q5. [RESOLVED] Which size?' '**Plan again:** B')"; [ "$out" = 'Q5 replan 3' ] || { echo "2 $out"; return 1; }
  out="$(waited "$q" '- Q5. [RESOLVED] Which size?' '- **Plan again:** B')"; [ "$out" = 'Q5 replan 3' ] || { echo "3 $out"; return 1; }
  out="$(waited "$q" '- Q5. Which size?' '  **Plan again:** B')"; [ "$out" = 'Q5 replan 3' ] || { echo "4 $out"; return 1; }
  out="$(waited "$q" '- Q5. [RESOLVED] a?' '## Notes' '**Plan again:** B')"; [ "$out" = 'None replan 4' ] || { echo "5 $out"; return 1; }
  out="$(waited "$q" '- Q5. [RESOLVED] a?' '```' '**Plan again:** B' '```')"; [ -z "$out" ] || { echo "6 $out"; return 1; }
  out="$(waited "$q" '- [x] Q5. [RESOLVED] a?' '- [ ] **Plan again**: B')"; [ "${out#* }" = 'replan 3' ] || { echo "7 $out"; return 1; }
}

# Q1 is answered and Q2 is open; $1 is what the wait line says.
answered_q1() { waited '## Open Questions' '- Q1. [RESOLVED] a?' '- Q2. b?' '### Phase 1' "**Waits for answer:** $1" "${@:2}"; }

@test "a wait line with punctuation around an id reads it" {
  local rest out
  for rest in 'Q1, Q2—key' 'Q1, _Q2_' 'Q1, «Q2»' 'Q1, Q2?' 'Q1, "Q2"!'; do
    out="$(answered_q1 "$rest")"
    [ "$out" = 'Q2 open 5' ] || { echo "$rest: $out"; return 1; }
  done
}

@test "what a wait line holds and cannot be read is unknown, never dropped" {
  local out
  out="$(answered_q1 'Q1, Q2-Q3')"; [ "$out" = 'Q2-Q3 unknown 5;Q2 open 5;Q3 unknown 5' ] || { echo "1 $out"; return 1; }
  out="$(answered_q1 'Q1..Q1')"; [ "$out" = 'Q1..Q1 unknown 5' ] || { echo "2 $out"; return 1; }
  out="$(answered_q1 'Q1, Q2-key')"; [ "$out" = 'Q2-key unknown 5' ] || { echo "3 $out"; return 1; }
  out="$(answered_q1 'Q1, Q2a')"; [ "$out" = 'Q2a unknown 5' ] || { echo "4 $out"; return 1; }
  out="$(answered_q1 'Q1,' 'Q2')"; [ "$out" = 'Q1, unknown 5' ] || { echo "5 $out"; return 1; }
}

@test "a wait line is read after a checkbox and with the colon outside the bold" {
  local line out
  for line in '- [ ] **Waits for answer:** Q2' '* [x] **Waits for answer**: Q2' '**Waits for answer**: Q2'; do
    out="$(waited '### Phase 1' "$line")"
    [ "$out" = 'Q2 unknown 2' ] || { echo "$line: $out"; return 1; }
  done
}

@test "[ASSUMED] closes an item wherever [RESOLVED] does, and answers a wait line" {
  printf '## Open Questions\n\n- [ASSUMED] Q1. a?\n- Q2. [ASSUMED] b?\n- **U3** [ASSUMED]: c?\n- **[ASSUMED] Q4. d?**\n\n### Phase 1\n**Waits for answer:** Q1, Q2, U3, Q4\n' >"$BATS_TEST_TMPDIR/Plan.md"
  run --separate-stderr "$OQ" "$BATS_TEST_TMPDIR/Plan.md"
  [ "$output" = '[]' ] && [ -z "$stderr" ] || { echo "$output$stderr"; return 1; }
  W; [ "$output" = '[]' ] || { echo "$output"; return 1; }
}

decisions() { # Q1 the agent's, Q2 the agent's and then the owner's, Q3 the owner's
  cat >"$BATS_TEST_TMPDIR/Questions.md" <<'MD'
## Open Questions Log

- [Plan] Q1 — **Question:** which store?
  **Decision:** the server copy
  **Rejected:** the local copy
  **Decided by:** agent (Plan, auto), 2026-12-25
- [Plan] Q2 — **Question:** which key?
  **Decision:** the account id
  **Rejected:** the email
  **Decided by:** agent (Plan, auto), 2026-12-25
- [Plan] Q2 — **Question:** which key?
  **Decision:** the email
  **Rejected:** the account id
  **Decided by:** owner, 2026-12-26
- [Plan] Q3 — **Question:** which label?
  **Decision:** the short one
  **Rejected:** none offered
  **Decided by:** owner, 2026-12-26
MD
}

@test "assumed lists the decisions still the agent's, and the questions left open once" {
  decisions
  printf '## Open Questions\n\n- Q1. which store?\n  - A (recommended)\n- Q7. which color?\n' >"$BATS_TEST_TMPDIR/Research.md"
  printf '## Open Questions\n\n- Q7. which color?\n' >"$BATS_TEST_TMPDIR/Plan.md"
  run --separate-stderr "$OQ" assumed "$BATS_TEST_TMPDIR"
  [ "$status" -eq 0 ] || { echo "$stderr"; return 1; }
  got="$(python3 -c 'import json,sys; d=json.load(sys.stdin); print([i["id"] for i in d["assumed"]], [(i["id"], i["artifact"].rsplit("/",1)[1]) for i in d["open"]])' <<<"$output")"
  [ "$got" = "['Q1'] [('Q7', 'Plan.md')]" ] || { echo "$got"; return 1; }
}

@test "assumed with no files gives two empty lists, and with no folder exit 2" {
  mkdir "$BATS_TEST_TMPDIR/empty"
  run --separate-stderr "$OQ" assumed "$BATS_TEST_TMPDIR/empty"
  [ "$status" -eq 0 ] && [ "$output" = '{"assumed": [], "open": []}' ] || { echo "$output"; return 1; }
  run "$OQ" assumed "$BATS_TEST_TMPDIR/none"; [ "$status" -eq 2 ] || return 1
  run "$OQ" assumed; [ "$status" -eq 2 ]
}

# ids <task dir>: the ids of assumed, then those of open
ids() { "$OQ" assumed "$1" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(*[i["id"] for i in d["assumed"]], "|", *[i["id"] for i in d["open"]])'; }

@test "assumed follows the order of the last entries, and a question put off stays open" {
  decisions
  cat >>"$BATS_TEST_TMPDIR/Questions.md" <<'MD'
- [Plan] [q4] — **Question:** which icon?
  **Decision:** the round one
  **Decided by:** agent (Plan, auto), 2026-12-26
- [Plan] Q1 — **Question:** which store?
  **Decision:** the local copy
  **Decided by:** agent (Plan, auto), 2026-12-27
- [Plan] Q3 — **Question:** which label?
  **Decision:** deferred
  **Decided by:** owner, 2026-12-27
MD
  printf '## Open Questions\n\n- Q1. which store?\n- Q3. which label?\n' >"$BATS_TEST_TMPDIR/Plan.md"
  out="$(ids "$BATS_TEST_TMPDIR")"; [ "$out" = 'q4 Q1 | Q3' ] || { echo "$out"; return 1; }
}

@test "a number the owner closed in one document is not open in another" {
  local d="$BATS_TEST_TMPDIR" mark from to out
  for mark in RESOLVED DEFERRED; do
    for from in Research Reproduce Plan; do
      for to in Research Reproduce Plan; do
        [ "$from" != "$to" ] || continue
        rm -f "$d"/*.md
        printf '## Open Questions\n\n- [%s] Q1. a?\n' "$mark" >"$d/$from.md"
        printf '## Open Questions\n\n- Q1. a?\n- Q2. b?\n' >"$d/$to.md"
        out="$(ids "$d")"; [ "$out" = '| Q2' ] || { echo "$mark $from $to: $out"; return 1; }
      done
    done
  done
}

@test "a question marked put off is open when the log's last word on it is a deferral" {
  local d="$BATS_TEST_TMPDIR" out
  printf '## Open Questions\n\n- [DEFERRED] Q1. which store?\n  - A (recommended)\n  - B\n- **Q2** [DEFERRED]: which key?\n- [DEFERRED] which icon?\n' >"$d/Plan.md"
  # No log, then a log that does not name them: the mark alone closes them.
  out="$(ids "$d")"; [ "$out" = '|' ] || { echo "no log: $out"; return 1; }
  printf '## Open Questions Log\n\n- [Plan] Q9 — **Question:** a?\n  **Decision:** b\n  **Decided by:** owner, 2026-12-26\n' >"$d/Questions.md"
  out="$(ids "$d")"; [ "$out" = '|' ] || { echo "no entry: $out"; return 1; }
  # The last entry of each is a deferral.
  cat >>"$d/Questions.md" <<'MD'
- [Plan] Q1 — **Question:** which store?
  **Decision:** A
  **Decided by:** agent (Plan, auto), 2026-12-26
- [Plan] Q1 — **Question:** which store?
  **Decision:** deferred
  **Decided by:** owner, 2026-12-27
- [Plan] Q2 — DEFERRED until the release
MD
  out="$(ids "$d")"; [ "$out" = '| Q1 Q2' ] || { echo "deferral: $out"; return 1; }
  # Once per id, the record of Plan.md kept, whole.
  printf '## Open Questions\n\n- Q1. which store?\n' >"$d/Research.md"
  out="$("$OQ" assumed "$d" | python3 -c 'import json,sys; print([(r["id"], r["artifact"].rsplit("/",1)[1], r["recommended"], len(r["options"])) for r in json.load(sys.stdin)["open"] if r["id"] == "Q1"])')"
  [ "$out" = "[('Q1', 'Plan.md', 'A', 2)]" ] || { echo "$out"; return 1; }
  rm "$d/Research.md"
  # A later decision closes it, the mark still on the item.
  printf '%s\n' '- [Plan] Q1 — **Question:** which store?' '  **Decision:** B' '  **Decided by:** owner, 2026-12-28' >>"$d/Questions.md"
  out="$(ids "$d")"; [ "$out" = '| Q2' ] || { echo "decision: $out"; return 1; }
}

auto_plan() {
  cat >"$BATS_TEST_TMPDIR/Plan.md" <<'MD'
### Open Questions

- Q1. Which store? Decided by the owner at Plan.
  - the server copy (recommended — it follows the account)
  - the local copy
- Q2. Which key?
  - the account id
  - the email

~~~
- Q8. An example?
  - yes (recommended)
**Waits for answer:** Q1
~~~

### Phase 1. Cart
**Waits for answer:** Q1

### Phase 2. Keys
**Waits for answer:** Q1, Q2
MD
}
AS() { run --separate-stderr "$OQ" assume --log "$BATS_TEST_TMPDIR/Questions.md" --stage Plan "$@"; }

@test "assume takes the recommended option, records it and frees the phases that waited" {
  auto_plan; AS "$BATS_TEST_TMPDIR/Plan.md"
  [ "$status" -eq 0 ] && [ "$output" = "$(printf 'assumed Q1\nleft Q2')" ] || { echo "$output$stderr"; return 1; }
  p="$(cat "$BATS_TEST_TMPDIR/Plan.md")"
  grep -qF -- '- [ASSUMED] Q1. Which store?' <<<"$p" || { echo "$p"; return 1; }
  [ "$(grep -cF '**Waits for answer:** Q1' <<<"$p")" -eq 1 ] || { echo "the example, and only it, keeps Q1: $p"; return 1; }
  grep -qxF -- '**Waits for answer:** Q2' <<<"$p" || { echo "$p"; return 1; }
  q="$(cat "$BATS_TEST_TMPDIR/Questions.md")"
  grep -qF -- '- [Plan] Q1 — **Question:** Which store?' <<<"$q" || { echo "$q"; return 1; }
  grep -qF -- '**Decision:** the server copy' <<<"$q" || { echo "$q"; return 1; }
  grep -qxF -- '  **Rejected:** the local copy' <<<"$q" || { echo "$q"; return 1; }
  grep -qE -- '^  \*\*Decided by:\*\* agent \(Plan, auto\), [0-9]{4}-[0-9]{2}-[0-9]{2}$' <<<"$q" || { echo "$q"; return 1; }
}

@test "a repeated assume adds nothing, and an item written open again only gets its mark" {
  auto_plan; AS "$BATS_TEST_TMPDIR/Plan.md"; cp "$BATS_TEST_TMPDIR/Questions.md" "$BATS_TEST_TMPDIR/q1"
  AS "$BATS_TEST_TMPDIR/Plan.md"; [ "$output" = 'left Q2' ] || { echo "$output"; return 1; }
  auto_plan; AS "$BATS_TEST_TMPDIR/Plan.md"
  [ "$output" = "$(printf 'assumed Q1\nleft Q2')" ] || { echo "$output"; return 1; }
  cmp "$BATS_TEST_TMPDIR/Questions.md" "$BATS_TEST_TMPDIR/q1"
}

# logged_as <question> <decision> <decided by>: a log holding one entry, for Q1
logged_as() {
  printf '## Open Questions Log\n\n- [Plan] q1 — **Question:** %s\n  **Decision:** %s\n  **Rejected:** none offered\n  **Decided by:** %s, 2026-12-01\n' "$@" >"$BATS_TEST_TMPDIR/Questions.md"
}

@test "assume leaves alone what the owner decided or deferred, and a repeated number" {
  same='which  store? decided by the **owner** at Plan.'
  for t in "owner|$same|the local copy|owner" "deferred|$same|deferred|owner" "conflict|Which color?|red|agent (Plan, auto)"; do
    IFS='|' read -r word q d by <<<"$t"
    auto_plan; logged_as "$q" "$d" "$by"
    cp "$BATS_TEST_TMPDIR/Plan.md" "$BATS_TEST_TMPDIR/p0"; cp "$BATS_TEST_TMPDIR/Questions.md" "$BATS_TEST_TMPDIR/q0"
    AS "$BATS_TEST_TMPDIR/Plan.md"
    [ "$output" = "$(printf '%s Q1\nleft Q2' "$word")" ] || { echo "$word: $output"; return 1; }
    cmp "$BATS_TEST_TMPDIR/Plan.md" "$BATS_TEST_TMPDIR/p0" && cmp "$BATS_TEST_TMPDIR/Questions.md" "$BATS_TEST_TMPDIR/q0" || return 1
  done
}

@test "--pick records another option with its reason, and needs the reason" {
  auto_plan; cp "$BATS_TEST_TMPDIR/Plan.md" "$BATS_TEST_TMPDIR/p0"
  AS --pick Q1:2 "$BATS_TEST_TMPDIR/Plan.md" </dev/null
  [ "$status" -eq 2 ] && cmp "$BATS_TEST_TMPDIR/Plan.md" "$BATS_TEST_TMPDIR/p0" && [ ! -e "$BATS_TEST_TMPDIR/Questions.md" ] || { echo "$output"; return 1; }
  AS --pick Q1:2 "$BATS_TEST_TMPDIR/Plan.md" <<<'the server has no such table'
  [ "$status" -eq 0 ] && [ "$output" = 'assumed Q1' ] || { echo "$output$stderr"; return 1; }
  grep -qF -- '**Decision:** the local copy' "$BATS_TEST_TMPDIR/Questions.md" || return 1
  grep -qE -- '\*\*Rejected:\*\* the server copy.* — the server has no such table$' "$BATS_TEST_TMPDIR/Questions.md" || { cat "$BATS_TEST_TMPDIR/Questions.md"; return 1; }
  AS --pick Q1:9 "$BATS_TEST_TMPDIR/Plan.md" <<<'why'; [ "$status" -eq 2 ] || return 1
  AS --pick Q9:1 "$BATS_TEST_TMPDIR/Plan.md" <<<'why'; [ "$status" -eq 2 ]
}

@test "--only decides the named questions, and one number in two documents is one entry" {
  auto_plan; cp "$BATS_TEST_TMPDIR/Plan.md" "$A"
  AS --only Q2 "$A" "$BATS_TEST_TMPDIR/Plan.md"; [ "$output" = 'left Q2' ] || { echo "$output"; return 1; }
  AS --only q1 "$A" "$BATS_TEST_TMPDIR/Plan.md"; [ "$output" = 'assumed Q1' ] || { echo "$output"; return 1; }
  grep -qF '[ASSUMED] Q1' "$A" && grep -qF '[ASSUMED] Q1' "$BATS_TEST_TMPDIR/Plan.md" || return 1
  [ "$(grep -c '^- \[Plan\]' "$BATS_TEST_TMPDIR/Questions.md")" -eq 1 ]
}

@test "assume keeps CRLF line endings and leaves the code block as it is" {
  auto_plan
  python3 -c 'import sys; p=sys.argv[1]; b=open(p,"rb").read(); open(p,"wb").write(b.replace(b"\n",b"\r\n"))' "$BATS_TEST_TMPDIR/Plan.md"
  AS "$BATS_TEST_TMPDIR/Plan.md"
  python3 -c 'import sys; b=open(sys.argv[1],"rb").read(); assert b.count(b"\n")==b.count(b"\r\n"); assert b"- [ASSUMED] Q1." in b; assert b"\r\n- Q8. An example?" in b' "$BATS_TEST_TMPDIR/Plan.md"
}

@test "assume leaves to the owner a number closed by a mark in another document" {
  local d="$BATS_TEST_TMPDIR" word mark
  for word in owner:RESOLVED deferred:DEFERRED; do
    mark="${word#*:}" word="${word%:*}"
    auto_plan; cp "$d/Plan.md" "$d/p0"
    printf '## Open Questions\n\n- [%s] Q1. Which store?\n' "$mark" >"$A"; cp "$A" "$d/r0"
    AS "$A" "$d/Plan.md"
    [ "$output" = "$(printf '%s Q1\nleft Q2' "$word")" ] || { echo "$output$stderr"; return 1; }
    AS --pick Q1:2 "$d/Plan.md" "$A" <<<'why'
    [ "$status" -eq 0 ] && [ "$output" = "$word Q1" ] || { echo "$output$stderr"; return 1; }
    cmp "$d/Plan.md" "$d/p0" && cmp "$A" "$d/r0" && [ ! -e "$d/Questions.md" ] || return 1
  done
}

@test "--pick refuses what the owner decided or deferred, and a repeated number" {
  local d="$BATS_TEST_TMPDIR" t word q dec by
  for t in 'owner||x|owner' 'deferred|Which color?|deferred|owner' 'conflict|Which color?|x|owner'; do
    IFS='|' read -r word q dec by <<<"$t"
    auto_plan; logged_as "$q" "$dec" "$by"; cp "$d/Plan.md" "$d/p0"; cp "$d/Questions.md" "$d/q0"
    AS --pick Q1:2 "$d/Plan.md" <<<'why'
    [ "$status" -eq 0 ] && [ "$output" = "$word Q1" ] || { echo "$word: $output$stderr"; return 1; }
    cmp "$d/Plan.md" "$d/p0" && cmp "$d/Questions.md" "$d/q0" || return 1
  done
}

@test "--pick changes the agent's own decision once, and assume keeps it after that" {
  local d="$BATS_TEST_TMPDIR"
  auto_plan; AS "$d/Plan.md"; cp "$d/Plan.md" "$d/p1"
  AS --pick q1:2 "$d/Plan.md" <<<'no such table'
  [ "$output" = 'assumed Q1' ] && cmp "$d/Plan.md" "$d/p1" || { echo "$output$stderr"; return 1; }
  [ "$(grep -c '^- \[Plan\] Q1' "$d/Questions.md")" -eq 2 ] || return 1
  cp "$d/Questions.md" "$d/q2"
  AS --pick Q1:2 "$d/Plan.md" <<<'another reason'
  [ "$output" = 'assumed Q1' ] && cmp "$d/Questions.md" "$d/q2" || { echo "$output$stderr"; return 1; }
  auto_plan; AS "$d/Plan.md"
  [ "$output" = "$(printf 'assumed Q1\nleft Q2')" ] && cmp "$d/Questions.md" "$d/q2"
}

@test "one number on two different questions is a conflict, and so is a number of the estimation gate" {
  local d="$BATS_TEST_TMPDIR"
  printf '## Open Questions\n\n- Q1. Which color?\n  - red (recommended)\n- C2. Which load?\n  - high (recommended)\n' >"$A"
  auto_plan; cp "$A" "$d/r0"; cp "$d/Plan.md" "$d/p0"
  AS "$A" "$d/Plan.md"
  [ "$output" = "$(printf 'conflict Q1\nconflict C2\nleft Q2')" ] || { echo "$output$stderr"; return 1; }
  cmp "$A" "$d/r0" && cmp "$d/Plan.md" "$d/p0" && [ ! -e "$d/Questions.md" ]
}

@test "the log holds the question without its number, whatever the item's form" {
  local d="$BATS_TEST_TMPDIR"
  cat >"$A" <<'MD'
## Open Questions
- **Q1. S3 or a disk?** It holds
  the images.
  - S3 (recommended)
* **[u2]** **Which** key?
	- the email (recommended)
3. Q3 — How to load?
   - Deferred loading (recommended)
   - at once
- Which size?
  - small (recommended)
MD
  AS "$A"
  [ "$output" = "$(printf 'assumed Q1\nassumed u2\nassumed Q3\nleft %s:10' "$A")" ] || { echo "$output$stderr"; return 1; }
  grep -qxF -- '- [ASSUMED] **Q1. S3 or a disk?** It holds' "$A" && grep -qxF -- '* [ASSUMED] **[u2]** **Which** key?' "$A" \
    && grep -qxF -- '3. [ASSUMED] Q3 — How to load?' "$A" || { cat "$A"; return 1; }
  grep -qxF -- '- [Plan] Q1 — **Question:** **S3 or a disk?** It holds the images.' "$d/Questions.md" \
    && grep -qxF -- '- [Plan] u2 — **Question:** **Which** key?' "$d/Questions.md" \
    && grep -qxF -- '- [Plan] Q3 — **Question:** How to load?' "$d/Questions.md" \
    && grep -qxF -- '  **Rejected:** none offered' "$d/Questions.md" || { cat "$d/Questions.md"; return 1; }
  # An option that opens with the word deferred is a decision, never a deferral.
  out="$(ids "$d")"; [ "$out" = 'Q1 u2 Q3 | Which size?' ] || { echo "$out"; return 1; }
  sed 's/\[ASSUMED\] //' "$A" >"$d/r"; mv "$d/r" "$A"; cp "$d/Questions.md" "$d/q1"
  AS --only Q1,U2,q3 "$A"
  [ "$output" = "$(printf 'assumed Q1\nassumed u2\nassumed Q3')" ] && cmp "$d/Questions.md" "$d/q1" || { echo "$output$stderr"; return 1; }
}

# after_q1 <lines from the wait line on>: those lines once Q1 is decided and Q2 is left open, "/" for a line break
after_q1() {
  local d="$BATS_TEST_TMPDIR"
  printf '## Open Questions\n- Q1. a?\n  - A (recommended)\n- Q2. b?\n\n### Phase 1\n%b' "$1" >"$d/Plan.md"
  rm -f "$d/Questions.md"; AS "$d/Plan.md"
  [ "$output" = "$(printf 'assumed Q1\nleft Q2')" ] || { echo "$output$stderr"; return 1; }
  sed -n '7,$p' "$d/Plan.md" | tr '\n' '/'
}

@test "a decided number leaves a wait line of numbers and their notes" {
  local rest want got w='**Waits for answer:** '
  while IFS='|' read -r rest want; do
    got="$(after_q1 "$w$rest\n\nend\n")"
    [ "$got" = "${want:+$w$want/}/end/" ] || { echo "$rest: $got"; return 1; }
  done <<'EOF'
Q1|
[q1]|
Q1, Q1|
Q1 (the store, or Q2)|
Q2, Q1|Q2
Q2, Q1, Q3|Q2, Q3
Q1; Q2 / Q3|Q2 / Q3
Q1 Q2|Q2
**Q2**, **Q1**|**Q2**
**Q1 (the store)**, `Q2`|`Q2`
Q1 (needs the v2 API), Q2|Q2
Q1 (the store), Q2 (the key)|Q2 (the key)
Q2 (the key, not Q1), Q1 (the store)|Q2 (the key, not Q1)
Q11, Q1|Q11
EOF
  # What follows is a line of its own: a list item, a key, a heading, a code block, a table.
  for rest in '- [ ] step' '**Goal:** x' '### Phase 2' '~~~\nx\n~~~' '| a |'; do
    got="$(after_q1 "$w""Q1\n$rest\n")"
    [ "$got" = "$(printf '%b\n' "$rest" | tr '\n' '/')" ] || { echo "$rest: $got"; return 1; }
  done
  got="$(after_q1 "- [ ] **Waits for answer**: Q1\n- next\n")"; [ "$got" = '- next/' ] || { echo "$got"; return 1; }
}

@test "a wait line that holds anything else stays byte for byte, and its number is answered" {
  local text got w='**Waits for answer:** '
  while IFS= read -r text; do
    got="$(after_q1 "$text\n")"
    [ "$got" = "$(printf '%b\n' "$text" | tr '\n' '/')" ] || { echo "$text: $got"; return 1; }
    [ "$("$OQ" waits "$BATS_TEST_TMPDIR/Plan.md" | field 'i["id"]' | grep -cx 'Q1')" -eq 0 ] || { echo "$text: still waits"; return 1; }
  done <<'EOF'
**Waits for answer:** Q1 — until then do not touch the migration
**Waits for answer:** Q1, legal sign-off
**Waits for answer:** Q2, Q1. Do not start before the release.
**Waits for answer:** Q1 (which store the\ncart uses). Do step 1.2 only after review.
**Waits for answer:** Q1\nDo step 1.2 only after review.
**Waits for answer:** Q2 (not Q1)
**Waits for answer:** Q2, (the store) Q1
**Waits for answer:** Q1 (the store (the cart's)), Q2
**Waits for answer:** **Q1, Q2**
**Waits for answer:** Q1 and Q2
**Waits for answer:** Q1, Q2-Q3
**Waits for answer:** Q1-key
**Waits for answer:** Q1,\nQ2
- **Waits for answer:** Q1\n  - only the store
- **Waits for answer:** Q1\n\n  The store part.
**Waits for answer:**\n\nend
**Waits for answer:** \n- [ ] step
**Waits for answer:** the owner
EOF
  # Nothing decided: the file is not written at all.
  printf '## Open Questions\n- Q2. b?\n\n### Phase 1\n**Waits for answer:**\n' >"$BATS_TEST_TMPDIR/Plan.md"
  cp "$BATS_TEST_TMPDIR/Plan.md" "$BATS_TEST_TMPDIR/p0"; AS "$BATS_TEST_TMPDIR/Plan.md"
  [ "$output" = 'left Q2' ] && cmp "$BATS_TEST_TMPDIR/Plan.md" "$BATS_TEST_TMPDIR/p0"
}

@test "the entry goes to the end of the last log section, whatever stands after it" {
  local d="$BATS_TEST_TMPDIR"
  auto_plan
  printf '# Questions\r\n\r\n## Open Questions Log\r\n\r\n- [Plan] Q7 — **Question:** a b c?\r\n  **Decision:** d\r\n\r\n### More\r\n- [Plan] Q8 — **Question:** e?\r\n  **Decision:** f\r\n## Notes\r\n\r\nlast' >"$d/real.md"
  chmod 640 "$d/real.md"; ln -s real.md "$d/Questions.md"
  AS "$d/Plan.md"
  [ -L "$d/Questions.md" ] && [ "$(ls -l "$d/real.md" | cut -c1-10)" = '-rw-r-----' ] || { ls -l "$d"; return 1; }
  python3 - "$d/real.md" <<'PY'
import sys
b = open(sys.argv[1], 'rb').read().decode()
assert b.count('\n') == b.count('\r\n'), b
assert '  **Decision:** f\r\n- [Plan] Q1 — ' in b, b
assert '\r\n\r\n## Notes\r\n\r\nlast' in b and b.endswith('last'), b
PY
  printf 'Some notes' >"$d/real.md"; auto_plan; AS "$d/Plan.md"
  [ "$(sed -n 1,4p "$d/real.md"; sed -n 5p "$d/real.md" | cut -d' ' -f1-3)" = "$(printf 'Some notes\n\n## Open Questions Log\n\n- [Plan] Q1')" ] \
    || { cat "$d/real.md"; return 1; }
}

@test "assume writes nothing on a wrong call or a log that cannot take the entry" {
  local d="$BATS_TEST_TMPDIR" P="$BATS_TEST_TMPDIR/Plan.md"
  auto_plan; cp "$P" "$d/p0"
  bad() { "$@" </dev/null; [ "$status" -eq 2 ] && [ -z "$output" ] && cmp "$P" "$d/p0" || { echo "$* -> $status $output"; return 1; }; }
  bad AS || return 1
  bad AS "$P" "$d/none.md" || return 1
  bad AS --only Q1,Q9 "$P" || return 1
  bad AS --only '' "$P" || return 1
  bad AS --only Q1 --pick Q1:1 "$P" || return 1
  bad AS --pick Q1 "$P" || return 1
  bad AS --other "$P" || return 1
  bad AS --stage '' "$P" || return 1
  bad AS --stage 'Plan]' "$P" || return 1
  bad AS --log "$P" "$P" || return 1
  bad AS --log "$d/none/Questions.md" "$P" || return 1
  [ ! -e "$d/Questions.md" ] || return 1
  AS --pick Q1:0 "$P" <<<'why'; [ "$status" -eq 2 ] || return 1
  printf '## Open Questions Log\n\n```\nnever closed\n' >"$d/Questions.md"; cp "$d/Questions.md" "$d/q0"
  bad AS "$P" && cmp "$d/Questions.md" "$d/q0"
}

@test "--pick tells apart options that differ in markup or case only" {
  local d="$BATS_TEST_TMPDIR"
  printf '## Open Questions\n- Q1. Which column?\n  - user_id (recommended)\n  - userid\n  - `userid`\n  - UserId\n' >"$A"
  AS "$A"
  for n in 2 3 4; do
    AS --pick "Q1:$n" "$A" <<<'why'; [ "$output" = 'assumed Q1' ] || { echo "$output$stderr"; return 1; }
    [ "$(grep -c '^- \[Plan\] Q1' "$d/Questions.md")" -eq "$n" ] || { cat "$d/Questions.md"; return 1; }
  done
}

@test "an entry the log reader cannot read may be the owner's answer: a conflict" {
  local d="$BATS_TEST_TMPDIR" line
  while IFS= read -r line; do
    auto_plan; cp "$d/Plan.md" "$d/p0"
    printf '## Open Questions Log\n\n%s\n' "$line" >"$d/Questions.md"; cp "$d/Questions.md" "$d/q0"
    AS "$d/Plan.md"; [ "$output" = "$(printf 'conflict Q1\nleft Q2')" ] || { echo "$line: $output$stderr"; return 1; }
    AS --pick Q1:2 "$d/Plan.md" <<<'why'; [ "$output" = 'conflict Q1' ] || { echo "$line: $output$stderr"; return 1; }
    cmp "$d/Plan.md" "$d/p0" && cmp "$d/Questions.md" "$d/q0" || return 1
  done <<'EOF'
- Q1 — RESOLVED: B by the owner
- **Q1.** B by the owner
* [Plan] Q1 — **Question:** Which store?
- [Plan] Q1: the local copy
- [Plan] Q1 — the owner chose the local copy
- [Plan] Q1 — **Rejected:** the server copy
- [Plan] Q1 — **Decided by:** owner, 2026-12-01
  - [Plan] Q1 — RESOLVED: the local copy
- [RESOLVED] [q1] the local copy
1. Q1 the local copy
### Q1 — RESOLVED: B
Q1: the local copy
| Q1 | the local copy |
EOF
}

@test "only the last entry of the question itself, in the log, makes that conflict" {
  local d="$BATS_TEST_TMPDIR" good='- [Plan] Q1 — **Question:** Which store? Decided by the owner at Plan.\n  **Decision:** x\n  **Decided by:** agent (Plan, auto), 2026-12-01\n'
  auto_plan; printf "## Open Questions Log\n\n- Q1 — RESOLVED: B\n$good" >"$d/Questions.md"
  AS --only Q1 "$d/Plan.md"; [ "$output" = 'assumed Q1' ] || { echo "$output$stderr"; return 1; }
  auto_plan; printf "## Open Questions Log\n\n$good- Q1 — RESOLVED: B\n" >"$d/Questions.md"
  AS --only Q1 "$d/Plan.md"; [ "$output" = 'conflict Q1' ] || { echo "$output$stderr"; return 1; }
  auto_plan; printf '## Notes\n\n- Q1 — a note\n\n## Open Questions Log\n\n- Q11 — RESOLVED: B\n- [Plan] Q7 — **Question:** a?\n  **Decision:** as in\n  Q1: no\n\n```\n- Q1 — an example\n```\n' >"$d/Questions.md"
  AS --only Q1 "$d/Plan.md"; [ "$output" = 'assumed Q1' ] || { echo "$output$stderr"; return 1; }
}

@test "copies of a question with different options are a conflict, a copy with none is not" {
  local d="$BATS_TEST_TMPDIR" opts
  for opts in '  - the local copy (recommended)\n  - the server copy' '  - the server copy (recommended — it follows the account)' \
    '  - the server copy (it follows the account)\n  - the local copy (recommended)' \
    '  - the server copy (no cache) (recommended)\n  - the local copy'; do
    auto_plan; printf "## Open Questions\n- Q1. Which store? Decided by the owner at Plan.\n$opts\n" >"$A"
    cp "$A" "$d/r0"; cp "$d/Plan.md" "$d/p0"
    AS --only Q1 "$A" "$d/Plan.md"; [ "$output" = 'conflict Q1' ] || { echo "$opts: $output$stderr"; return 1; }
    AS --pick Q1:1 "$A" "$d/Plan.md" <<<'why'; [ "$output" = 'conflict Q1' ] || { echo "$opts: $output$stderr"; return 1; }
    cmp "$A" "$d/r0" && cmp "$d/Plan.md" "$d/p0" && [ ! -e "$d/Questions.md" ] || return 1
  done
  printf '## Open Questions\n- Q1. Which store? Decided by the owner at Plan.\n' >"$A"
  AS --only Q1 "$d/Plan.md" "$A"; [ "$output" = 'assumed Q1' ] || { echo "$output$stderr"; return 1; }
  # What the owner decided stays the owner's, whatever the options.
  auto_plan; printf '## Open Questions\n- Q1. Which store? Decided by the owner at Plan.\n  - x\n' >"$A"
  logged_as '' x owner; AS --only Q1 "$A" "$d/Plan.md"; [ "$output" = 'owner Q1' ] || { echo "$output$stderr"; return 1; }
}

@test "a pick that met a conflict is repeated after one wording, and the plain call keeps it" {
  local d="$BATS_TEST_TMPDIR" opts='  - the local copy (recommended)\n  - the server copy\n'
  auto_plan; printf "## Open Questions\n- Q1. Which storage?\n$opts" >"$A"
  printf "## Open Questions\n- Q1. Which store?\n$opts" >"$d/Plan.md"
  AS --pick Q1:2 "$A" "$d/Plan.md" <<<'it follows the account'
  [ "$output" = 'conflict Q1' ] && [ ! -e "$d/Questions.md" ] || { echo "$output$stderr"; return 1; }
  sed 's/Which storage?/Which store?/' "$A" >"$d/r1"; cp "$d/r1" "$A"
  AS --pick Q1:2 "$A" "$d/Plan.md" <<<'it follows the account'
  [ "$output" = 'assumed Q1' ] || { echo "$output$stderr"; return 1; }
  cp "$d/Questions.md" "$d/q0"
  AS "$A" "$d/Plan.md"
  [ "$status" -eq 0 ] && cmp "$d/Questions.md" "$d/q0" || { echo "$output$stderr"; return 1; }
  grep -qxF '  **Decision:** the server copy' "$d/Questions.md" && grep -qF 'it follows the account' "$d/Questions.md" || { cat "$d/Questions.md"; return 1; }
  grep -qF -- '- [ASSUMED] Q1. Which store?' "$A" && grep -qF -- '- [ASSUMED] Q1. Which store?' "$d/Plan.md"
}

@test "after the lists are unified a pick takes its number from the item as it now stands" {
  local d="$BATS_TEST_TMPDIR" plan='## Open Questions\n- Q1. Which store?\n  - server\n  - local (recommended)\n  - none\n'
  lists() { rm -f "$d/Questions.md"; printf '## Open Questions\n- Q1. Which store?\n  - local (recommended)\n  - server\n  - none\n' >"$A"; printf "$plan" >"$d/Plan.md"; }
  # "server" is option 2 of Research's list and option 1 of the plan's.
  lists; AS --pick Q1:2 "$A" "$d/Plan.md" <<<'why'
  [ "$output" = 'conflict Q1' ] && [ ! -e "$d/Questions.md" ] || { echo "$output$stderr"; return 1; }
  printf "$plan" >"$A"; AS --pick Q1:1 "$A" "$d/Plan.md" <<<'why'
  [ "$output" = 'assumed Q1' ] && grep -qxF '  **Decision:** server' "$d/Questions.md" || { echo "$output$stderr"; return 1; }
  # The number from before names another option.
  lists; printf "$plan" >"$A"; AS --pick Q1:2 "$A" "$d/Plan.md" <<<'why'
  grep -qxF '  **Decision:** local' "$d/Questions.md" || { cat "$d/Questions.md"; return 1; }
}

@test "a new plan's unmarked item keeps the option the agent logged, not the recommended one" {
  local d="$BATS_TEST_TMPDIR" plan='## Open Questions\n- Q1. Which store?\n  - server\n  - local (recommended)\n'
  printf "$plan" >"$d/Plan.md"; AS --pick Q1:1 "$d/Plan.md" <<<'why'; cp "$d/Questions.md" "$d/q0"
  printf "$plan" >"$d/Plan.md"; AS "$d/Plan.md"
  [ "$output" = 'assumed Q1' ] && cmp "$d/Questions.md" "$d/q0" && grep -qF -- '- [ASSUMED] Q1.' "$d/Plan.md" || { echo "$output$stderr"; return 1; }
}

@test "a file that is not UTF-8 or cannot be written is one line on stderr and exit 2" {
  local d="$BATS_TEST_TMPDIR"
  one() { [ "$status" -eq 2 ] && [ -z "$output" ] && [ "$(wc -l <<<"$stderr")" -eq 1 ] && grep -qF -- "$1" <<<"$stderr" || { echo "$status $output $stderr"; return 1; }; }
  auto_plan; cp "$d/Plan.md" "$d/p0"
  printf '## Open Questions\n- Q3. caf\351?\n' >"$A"
  AS "$d/Plan.md" "$A"; one "$A" || return 1
  printf '# caf\351\n' >"$d/Questions.md"; AS "$d/Plan.md"; one "$d/Questions.md" || return 1
  cmp "$d/Plan.md" "$d/p0" && rm "$d/Questions.md" || return 1
  mkdir "$d/ro"; mv "$d/Plan.md" "$d/ro/"; chmod 555 "$d/ro"
  AS "$d/ro/Plan.md"; chmod 755 "$d/ro"
  one "already saved: $d/Questions.md" && grep -q 'Q1' "$d/Questions.md" && cmp "$d/ro/Plan.md" "$d/p0"
}

@test "copies that differ only in the reason of the recommendation are one list of options" {
  local d="$BATS_TEST_TMPDIR" opt
  for opt in '(recommended)' '(recommended — one copy (the newer) is enough)' '(recommended - it follows\n    the account)'; do
    auto_plan; rm -f "$d/Questions.md"
    printf "## Open Questions\n- Q1. Which store? Decided by the owner at Plan.\n  - the server copy $opt\n  - the local copy\n" >"$A"
    AS --only Q1 "$A" "$d/Plan.md"; [ "$output" = 'assumed Q1' ] || { echo "$opt: $output$stderr"; return 1; }
    grep -qxF -- '  **Decision:** the server copy (it follows the account)' "$d/Questions.md" || { cat "$d/Questions.md"; return 1; }
    cp "$d/Questions.md" "$d/q1"
    AS --pick Q1:1 "$d/Plan.md" "$A" <<<'why'
    [ "$output" = 'assumed Q1' ] && cmp "$d/Questions.md" "$d/q1" || { echo "$opt: $output$stderr"; return 1; }
  done
}

@test "a bullet inside another question's entry opens none, and a decision after other text is read" {
  local d="$BATS_TEST_TMPDIR"
  auto_plan
  printf '%s\n' '## Open Questions Log' '' '- [Plan] Q7 — **Question:** a?' '  **Decision:** b' \
    '  - Q1 stays as it is' '  * [Plan] Q1 — as before' >"$d/Questions.md"
  AS --only Q1 "$d/Plan.md"; [ "$output" = 'assumed Q1' ] || { echo "$output$stderr"; return 1; }
  auto_plan
  printf '%s\n' '## Open Questions Log' '' '- [Plan] Q1 — **Rejected:** a' '  **Decision:** b' \
    '  **Decided by:** owner, 2026-12-01' >"$d/Questions.md"
  AS --only Q1 "$d/Plan.md"; [ "$output" = 'owner Q1' ] || { echo "$output$stderr"; return 1; }
}

@test "--pick leaves a question that has not exactly one recommended option, as the plain call does" {
  local d="$BATS_TEST_TMPDIR" opts n
  for opts in '  - the server copy\n  - the local copy\n' '  - the server copy (recommended)\n  - the local copy (recommended)\n' '  - the server copy\n' ''; do
    printf "## Open Questions\n- Q1. Which store?\n$opts\n**Waits for answer:** Q1\n" >"$A"; cp "$A" "$d/r0"
    AS "$A"; [ "$status" -eq 0 ] && [ "$output" = 'left Q1' ] || { echo "$opts: $output$stderr"; return 1; }
    for n in 1 2 9; do
      AS --pick "Q1:$n" "$A" <<<'why'
      [ "$status" -eq 0 ] && [ "$output" = 'left Q1' ] || { echo "$opts pick $n: $status $output$stderr"; return 1; }
    done
    cmp "$A" "$d/r0" && [ ! -e "$d/Questions.md" ] || return 1
  done
  # The agent's own decision from before is not replaced either.
  printf '## Open Questions\n- [ASSUMED] Q1. Which store?\n  - the server copy\n  - the local copy\n' >"$A"; cp "$A" "$d/r0"
  logged_as 'Which store?' 'the server copy' 'agent (Plan, auto)'; cp "$d/Questions.md" "$d/q0"
  AS --pick Q1:2 "$A" <<<'why'
  [ "$status" -eq 0 ] && [ "$output" = 'left Q1' ] && cmp "$A" "$d/r0" && cmp "$d/Questions.md" "$d/q0" || { echo "$output$stderr"; return 1; }
}

@test "the header says that --pick leaves a question without a recommendation" {
  sed -n '2,/^set /p' "$OQ" | tr -s '\n# ' ' ' | grep -qF 'not exactly one recommended option, with --pick too'
}
