#!/usr/bin/env bats
# A refresh that only ever appends kept sections of commits a reset and a squash had dropped, and
# the Done agent called the file consistent; a later Done cut the file short with a patch of its own
# and nobody noticed. This lint is the measurement neither claim had.

# The repository every test starts from is built once, with the history the dropped-commit findings
# need: two reachable commits and one a reset dropped. Each test works on its own copy, because some
# add commits or rewrite Task.md and Base.md.
setup_file() {
  local ROOT PROJ TASK
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  PROJ="$BATS_FILE_TMPDIR/proj"
  TASK="$PROJ/Tasks/ACTIVE/001-x"
  mkdir -p "$TASK"
  printf '## Paths\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf 'Tasks/\n' >"$PROJ/.gitignore"
  git -C "$PROJ" init -q -b main
  commit .gitignore
  "$ROOT/scripts/task-ranges.sh" record "$TASK"
  commit a.txt; export A1="$(hex_word_sha a.txt)"
  commit b.txt; export A2="$(hex_word_sha b.txt)"
  commit c.txt; export GONE="$(git -C "$PROJ" rev-parse --short HEAD)"
  git -C "$PROJ" reset -q --hard HEAD~1
}

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  LINT="$ROOT/scripts/lint-walkthrough.sh"
  PROJ="$BATS_TEST_TMPDIR/proj"
  TASK="$PROJ/Tasks/ACTIVE/001-x"
  cp -R "$BATS_FILE_TMPDIR/proj" "$PROJ"
}

commit() {
  echo "$1 $RANDOM" >>"$PROJ/$1"
  git -C "$PROJ" add -- "$1"
  git -C "$PROJ" -c user.name=t -c user.email=t@t commit -qm "$1"
}

# The short sha of HEAD, amended until it holds a digit and a letter. A1 and A2 stand bare in
# ## What changed, where the lint takes a word for a commit only then, so a sha of digits alone,
# about one run in thirty, read as no reference and failed the test. Amending keeps the history's
# length. $1 the file HEAD's commit touched.
hex_word_sha() {
  local s
  s="$(git -C "$PROJ" rev-parse --short HEAD)"
  while [[ ! $s =~ [0-9] || ! $s =~ [a-f] ]]; do
    echo "$1 $RANDOM" >>"$PROJ/$1"
    git -C "$PROJ" add -- "$1"
    git -C "$PROJ" -c user.name=t -c user.email=t@t commit -q --amend --no-edit
    s="$(git -C "$PROJ" rev-parse --short HEAD)"
  done
  echo "$s"
}

# $1 deep|brief, $2 the body of ## Commits, $3 the perimeter's Range cell ("-" leaves the table
# out), $4 its Commits cell. Every section the depth requires is present, and every numbered
# commit section carries **In short:**, so the style class has nothing to say about it.
walkthrough() {
  local range="${3:-$A1..$A2}" count="${4:-2}" s
  {
    printf '# Walkthrough\n[COVERS] = %s..%s\n\n' "$A1" "$A2"
    [ "$range" = - ] || printf '| Repository | Range | Commits | ± lines |\n|---|---|---|---|\n| `proj` | `%s` | %s | +2/−0 |\n' "$range" "$count"
    for s in 'What changed' Summary Glossary 'Commit order' 'Plan vs. outcome' Commits 'How it works' 'Out of scope' Follow-ups; do
      [ "$1" = deep ] || case "$s" in Glossary | 'Commit order' | 'Out of scope') continue ;; esac
      printf '\n## %s\n\n' "$s"
      case "$s" in
        Commits) printf '%s\n' "$2" | awk '{ print } /^### [0-9]/ { print "\n**In short:** x." }' ;;
        'How it works') printf -- '- Only `proj@%s` is named here.\n' "$GONE" ;;
        *) printf 'x\n' ;;
      esac
    done
  } >"$TASK/Walkthrough.md"
}

@test "a deep section and a bookkeeping range naming a dropped commit are findings" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n- `proj@%s` inside a section is prose, not a log line.\n\n### 2. `proj@%s` — second\n\n### 3. `proj@%s` — dropped\n\n### Bookkeeping\n\n- `proj@%s..%s` — two commits.' "$A1" "$GONE" "$A2" "$GONE" "$A2" "$GONE")"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "$(printf 'Walkthrough.md: unreachable: %s is not in the task'"'"'s history (### 3)\nWalkthrough.md: unreachable: %s is not in the task'"'"'s history (Bookkeeping)' "$GONE" "$GONE")" ] \
    || { echo "$output"; return 1; }
}

@test "a brief log line naming a dropped commit is a finding" {
  walkthrough brief "$(printf -- '- `proj@%s` `feat: a` — first.\n- `proj@%s` `feat: b` — second.\n- `proj@%s` `feat: c` — dropped.' "$A1" "$A2" "$GONE")"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: unreachable: $GONE is not in the task's history (brief)" ] || { echo "$output"; return 1; }
}

@test "grouped and prefixed headings and multi-sha lines are read whole" {
  walkthrough deep "$(printf '### 10–14. `proj@%s`, `proj@%s` — grouped\n\n### 18. app **`%s`** — prefixed\n\n### Bookkeeping\n\n- `proj@%s`, `proj@%s` (`app`) — two lines.' "$A1" "$GONE" "$A2" "$A2" "$GONE")"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "$(printf 'Walkthrough.md: unreachable: %s is not in the task'"'"'s history (### 10–14)\nWalkthrough.md: unreachable: %s is not in the task'"'"'s history (Bookkeeping)\nWalkthrough.md: heading: 2 commits in one section (### 10–14)\nWalkthrough.md: style: commit reference without repository (### 18)' "$GONE" "$GONE")" ] \
    || { echo "$output"; return 1; }
}

@test "a longer fence holding a shorter one does not hide what follows it" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n````markdown\n```swift\nlet x = 1\n````\n\n### 2. `proj@%s` — second\n\n### 3. `proj@%s` — dropped' "$A1" "$A2" "$GONE")"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: unreachable: $GONE is not in the task's history (### 3)" ] || { echo "$output"; return 1; }
}

@test "a file cut short from a heading its own text mentions is a finding" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\nThe deferred part went to ## Follow-ups.\n\n### 2. `proj@%s` — second' "$A1" "$A2")"
  python3 - "$TASK/Walkthrough.md" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
open(p, 'w', encoding='utf-8').write(s[:s.index('## Follow-ups')].rstrip() + '\n\n## Follow-ups\n\nnone\n')
PY
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "$(printf 'Walkthrough.md: section: missing (## Out of scope)\nWalkthrough.md: missing: %s is not named in ## Commits (proj)' "$A2")" ] \
    || { echo "$output"; return 1; }
}

@test "a deep file may leave out its glossary and How it works" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `proj@%s` — second' "$A1" "$A2")"
  python3 - "$TASK/Walkthrough.md" <<'PY2'
import re, sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
s = re.sub(r'\n## (Glossary|How it works)\n\n[^\n]*\n', '\n', s)
open(p, 'w', encoding='utf-8').write(s)
PY2
  grep -q '^## Glossary' "$TASK/Walkthrough.md" && { echo "the fixture still has a glossary"; return 1; }
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "a numbered deep heading with no sha is a finding" {
  walkthrough deep "$(printf '### 1. The first change\n\n**Files:** `.` `proj@%s`\n\n### 2. `proj@%s` — second' "$A1" "$A2")"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "$(printf 'Walkthrough.md: heading: 0 commits in one section (### 1)\nWalkthrough.md: missing: %s is not named in ## Commits (proj)' "$A1")" ] || { echo "$output"; return 1; }
}

@test "a deep section per phase instead of per commit is a finding" {
  walkthrough deep "$(printf '### 1. Phase one — `proj@%s`, `proj@%s`' "$A1" "$A2")"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'Walkthrough.md: heading: 2 commits in one section (### 1)' ] || { echo "$output"; return 1; }
}

@test "a header count the range does not hold is a finding" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `proj@%s` — second' "$A1" "$A2")" "" 3
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'Walkthrough.md: count: the header says 3, the range holds 2 (proj)' ] || { echo "$output"; return 1; }
}

@test "a header with no perimeter is a finding" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `proj@%s` — second' "$A1" "$A2")" -
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'Walkthrough.md: section: no perimeter table with Range and Commits (header)' ] || { echo "$output"; return 1; }
}

@test "a perimeter ending on a dropped commit is a finding, not an error" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `proj@%s` — second' "$A1" "$A2")" "$A1..$GONE" 3
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: unreachable: $GONE is not in the task's history (header proj)" ] || { echo "$output"; return 1; }
}

@test "whole files at both depths pass silently, bookkeeping ranges included" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### Bookkeeping\n\n- `proj@%s` — one commit.' "$A1" "$A2")"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "deep: $status $output"; return 1; }
  walkthrough deep "$(printf '### Bookkeeping\n\n- `proj@%s..%s` — two commits.' "$A1" "$A2")"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "a range: $status $output"; return 1; }
  walkthrough brief "$(printf -- '- `proj@%s` `feat: a` — first.\n- `proj@%s` `feat: b` — second.' "$A1" "$A2")"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "brief: $status $output"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "a range no repository holds is a finding, not an error" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### Bookkeeping\n\n- `proj@%s..%s` — written backwards.' "$A1" "$A2" "$A1")"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "$(printf 'Walkthrough.md: range: %s..%s is not a range of one repository (Bookkeeping)\nWalkthrough.md: missing: %s is not named in ## Commits (proj)' "$A2" "$A1" "$A2")" ] || { echo "$output"; return 1; }
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `proj@%s` — second' "$A1" "$A2")" "$A2..$A1"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "header: $status $output"; return 1; }
  [ "$output" = "Walkthrough.md: range: $A2..$A1 is not a range of one repository (header proj)" ] || { echo "$output"; return 1; }
}

@test "a bullet wrapped onto a second line is read whole" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### Bookkeeping\n\n- Two phase-closing commits in the task repository,\n  `proj@%s` among them.' "$A1" "$A2")"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "a table after the perimeter is not read as its rows" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `proj@%s` — second' "$A1" "$A2")"
  python3 - "$TASK/Walkthrough.md" "$A1" "$GONE" <<'PY2'
import sys
p, a, gone = sys.argv[1:]
s = open(p, encoding='utf-8').read()
i = s.index('\n## What changed')
extra = '\n| Build | Where | Runs | Result |\n|---|---|---|---|\n| ci | `proj@%s..%s` | 1 | green |\n' % (a, gone)
open(p, 'w', encoding='utf-8').write(s[:i] + extra + s[i:])
PY2
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "no walkthrough, no base and an epic are not measured" {
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "no file: $status $output"; return 1; }
  walkthrough deep "$(printf '### 1. `proj@%s` — dropped' "$GONE")"
  printf '[TASK_TYPE] = [EPIC]\n' >"$TASK/Task.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "epic: $status $output"; return 1; }
  printf '[TASK_TYPE] = [FEATURE]\n' >"$TASK/Task.md"
  rm "$TASK/Base.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "no base: $status $output"; return 1; }
}

@test "--current passes a file naming the newest commit, and a later code commit puts it behind" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `proj@%s` — second' "$A1" "$A2")"
  run "$LINT" --current "$TASK"
  [ "$status" -eq 0 ] || { echo "current: $status $output"; return 1; }
  # Done's own report lands in the tasks folder: not a commit the file owes a line.
  echo done >"$TASK/Done.md"
  git -C "$PROJ" add -f -- "$TASK/Done.md"
  git -C "$PROJ" -c user.name=t -c user.email=t@t commit -qm done
  run "$LINT" --current "$TASK"
  [ "$status" -eq 0 ] || { echo "a tasks-folder commit: $status $output"; return 1; }
  commit d.txt; d="$(git -C "$PROJ" rev-parse --short=7 HEAD)"
  run "$LINT" --current "$TASK"
  [ "$status" -eq 1 ] || { echo "a code commit: $status $output"; return 1; }
  grep -qF "Walkthrough.md: behind: $d is not named in ## Commits (proj)" <<<"$output" || { echo "$output"; return 1; }
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "without --current: $status $output"; return 1; }
}

@test "--current reads nothing to measure as behind, and any finding as not current" {
  run "$LINT" --current "$TASK"
  [ "$status" -eq 1 ] || { echo "no file: $status $output"; return 1; }
  grep -qF 'Walkthrough.md: behind: no file, no Base.md, or an EPIC' <<<"$output" || { echo "$output"; return 1; }
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `proj@%s` — second\n\n### 3. `proj@%s` — dropped' "$A1" "$A2" "$GONE")"
  run "$LINT" --current "$TASK"
  [ "$status" -eq 1 ] || { echo "a finding: $status $output"; return 1; }
  grep -qF 'unreachable' <<<"$output" || { echo "$output"; return 1; }
}

@test "a usage error exits 2" {
  run "$LINT"
  [ "$status" -eq 2 ] || { echo "no args: $status"; return 1; }
  run "$LINT" "$BATS_TEST_TMPDIR/nowhere"
  [ "$status" -eq 2 ] || { echo "no dir: $status"; return 1; }
  run "$LINT" --current
  [ "$status" -eq 2 ] || { echo "--current alone: $status"; return 1; }
}

@test "--history-only stays quiet about a file behind the task's last commit" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first' "$A1")"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "without the flag: $status $output"; return 1; }
  grep -qF "Walkthrough.md: missing: $A2 is not named in ## Commits (proj)" <<<"$output" || { echo "$output"; return 1; }
  run "$LINT" --history-only "$TASK"
  [ "$status" -eq 0 ] || { echo "with the flag: $status $output"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "--history-only still reports a commit history no longer holds" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `proj@%s` — second\n\n### 3. `proj@%s` — dropped' "$A1" "$A2" "$GONE")"
  run "$LINT" --history-only "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: unreachable: $GONE is not in the task's history (### 3)" ] || { echo "$output"; return 1; }
}

@test "--history-only with --current or --style is a usage error" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `proj@%s` — second' "$A1" "$A2")"
  styled x x x
  run "$LINT" --history-only --current "$TASK"
  [ "$status" -eq 2 ] || { echo "history then current: $status $output"; return 1; }
  run "$LINT" --current --history-only "$TASK"
  [ "$status" -eq 2 ] || { echo "current then history: $status $output"; return 1; }
  run "$LINT" --history-only --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 2 ] || { echo "history then style: $status $output"; return 1; }
  run "$LINT" --style --history-only "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 2 ] || { echo "style then history: $status $output"; return 1; }
  grep -qF 'usage: ' <<<"$output" || { echo "$output"; return 1; }
}

@test "every usage text names --words-per-sentence <n>, in task mode, with --current and in --style" {
  for args in "" "--current" "--history-only" "--style" "--style --words-per-sentence 12"; do
    run "$LINT" $args
    [ "$status" -eq 2 ] || { echo "'$args': $status $output"; return 1; }
    grep -qF 'usage: ' <<<"$output" || { echo "'$args': $output"; return 1; }
    [ "$(grep -cF -- '[--words-per-sentence <n>] [--current | --history-only] <task-dir>' <<<"$output")" -eq 1 ] || { echo "'$args' task line: $output"; return 1; }
    [ "$(grep -cF -- '--style [--words-per-sentence <n>] <path-to-Walkthrough.md>' <<<"$output")" -eq 1 ] || { echo "'$args' style line: $output"; return 1; }
  done
  run "$LINT" --words-per-sentence 0 "$TASK"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  grep -qF -- '[--words-per-sentence <n>] [--current | --history-only] <task-dir>' <<<"$output" || { echo "$output"; return 1; }
}

# The style class: how the prose of the file reads, not what it says about the history.
STYLE="$BATS_TEST_DIRNAME/../../fixtures/walkthrough-style"

# $1 the body of ## What changed, $2 the body of ## Summary, $3 the body of ## Commits, $4 the body of
# ## Glossary, placed after ## Summary as the skill orders them (no glossary when empty).
styled() {
  {
    printf '# Walkthrough\n[COVERS] = a..b\n\n## What changed\n\n%s\n\n## Summary\n\n%s\n\n' "$1" "$2"
    [ -z "${4:-}" ] || printf '## Glossary\n\n%s\n\n' "$4"
    printf '## Commits\n\n%s\n' "$3"
  } >"$BATS_TEST_TMPDIR/w.md"
}

# The same file with ## Glossary ($4) printed above ## Summary: the order the skill retired.
styled_glossary_first() {
  printf '# Walkthrough\n[COVERS] = a..b\n\n## What changed\n\n%s\n\n## Glossary\n\n%s\n\n## Summary\n\n%s\n\n## Commits\n\n%s\n' \
    "$1" "$4" "$2" "$3" >"$BATS_TEST_TMPDIR/w.md"
}

# One Russian phrase of the style tests, by its key in phrases.ru.md: the .bats file holds no Cyrillic.
ru() {
  sed -n "s/^$1: //p" "$STYLE/phrases.ru.md"
}

@test "style: a sentence over thirty words is a finding with its word count" {
  run "$LINT" --style "$STYLE/long-sentences.en.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: sentence of 38 words (## Summary)" ] || { echo "$output"; return 1; }
}

@test "style: the same rule reads a Russian file" {
  run "$LINT" --style "$STYLE/bad.ru.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: sentence of 35 words (## Summary)" ] || { echo "$output"; return 1; }
}

@test "style: a sentence of exactly thirty words passes and thirty-one does not" {
  local w30 w31
  w30="$(printf 'word %.0s' $(seq 30))"
  w31="$(printf 'word %.0s' $(seq 31))"
  styled 'x' "${w30%% }." x
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  styled 'x' "${w31%% }." x
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: sentence of 31 words (## Summary)" ] || { echo "$output"; return 1; }
}

@test "style: a list without final dots is not one long sentence" {
  local item="$(printf 'word %.0s' $(seq 12))"
  styled x "$(printf -- '- %s\n- %s\n- %s\n1. %s\n2. %s' "$item" "$item" "$item" "$item" "$item")" x
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "style: a full stop inside a code span or after a list number does not split a sentence" {
  local w29="$(printf 'word %.0s' $(seq 27))"
  # 27 words + two spans = 29 words, one sentence although each span holds a full stop and a space.
  styled x "1. ${w29}\`a. b\` \`c. d\`." x
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  # One more word and the same sentence is over the limit: the span did not hide it.
  styled x "1. word word ${w29}\`a. b\` \`c. d\`." x
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: sentence of 31 words (## Summary)" ] || { echo "$output"; return 1; }
}

@test "style: an identifier in what changed is a finding, a table row there too" {
  styled "$(printf 'The cart now reads `CartTotals` first.\n\n| Before | After |\n|---|---|\n| a | `CartTotals` |')" x x
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: identifier in ## What changed (## What changed)" ] || { echo "$output"; return 1; }
  styled "$(printf '| Before | After |\n|---|---|\n| a | `CartTotals` |')" x x
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: identifier in ## What changed (## What changed)" ] || { echo "$output"; return 1; }
}

@test "style: identifiers outside what changed are not rule b" {
  styled 'No names here.' 'The total comes from `CartTotals` only.' x
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "style: a sentence that starts with an identifier is a finding" {
  styled x "$(printf 'The total is right. `CartTotals` now adds delivery last.')" x
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: sentence starts with an identifier (## Summary)" ] || { echo "$output"; return 1; }
}

@test "style: a bullet that starts with an identifier is a finding, a commit log line is not" {
  styled x "- \`CartTotals\` adds delivery last." x
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: sentence starts with an identifier (## Summary)" ] || { echo "$output"; return 1; }
  styled x x "$(printf -- '- `MyApp@a1b2c3d` `feat: a` — first, see `CartTotals` and `CartStore`.\n- `MyApp@a1b2c3d..e4f5a6b` — two commits.')"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "style: a brief log bullet that names a type and closes on a path is a log line" {
  styled x x "$(printf -- '- `MyApp@a1b2c3d` `feat(domain): add CartReader` — introduces the read side, so the UI can\n  move off `CartService` before the write side is touched. `Sources/Domain/Cart*`.\n  **Changes:** 1.')"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "style: three identifiers in one sentence are a finding, two are not" {
  styled x 'The `CartTotals` type reads `CartStore` and writes `CartLog` last.' x
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: 3 identifiers in one sentence (## Summary)" ] || { echo "$output"; return 1; }
  styled x 'The `CartTotals` type reads `CartStore`. It writes `CartLog` last.' x
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "style: a deep commit section without In short is a finding, Bookkeeping is not" {
  styled x x "$(printf '### 1. `MyApp@a1b2c3d` — first\n\nText.\n\n### Bookkeeping\n\n- `MyApp@a1b2c3d` — formatting.')"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: missing **In short:** (### 1)" ] || { echo "$output"; return 1; }
}

@test "style: a commit section with sub-headings also needs How verified" {
  styled x x "$(printf '### 1. `MyApp@a1b2c3d` — first\n\n**In short:** one.\n\n#### In the code\n\nText.\n\n### 2. `MyApp@e4f5a6b` — second\n\n**In short:** two.\n\n#### In the code\n\nText.\n\n**How verified:** a test.\n\n### 3. `MyApp@0a1b2c3` — third\n\n**In short:** three.')"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: missing **How verified:** (### 1)" ] || { echo "$output"; return 1; }
}

@test "style: a commit section with sub-headings also needs In the code" {
  styled x x "$(printf '### 1. `MyApp@a1b2c3d` — first\n\n**In short:** one.\n\n#### How it is closed\n\nText.\n\n**How verified:** a test.\n\n### 2. `MyApp@e4f5a6b` — second\n\n**In short:** two.\n\n#### How it is closed\n\nText.\n\n#### In the code\n\nText.\n\n**How verified:** a test.\n\n### 3. `MyApp@0a1b2c3` — third\n\n**In short:** three.')"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: missing #### In the code (### 1)" ] || { echo "$output"; return 1; }
}

# The sub-heading In the code replaced; an older file still carries it.
@test "style: a commit section with What appeared is a finding, beside In the code or without it" {
  styled x x "$(printf '### 1. `MyApp@a1b2c3d` — first\n\n**In short:** one.\n\n#### How it is closed\n\nText.\n\n#### What appeared\n\nA new type.\n\n#### In the code\n\nText.\n\n**How verified:** a test.\n\n### 2. `MyApp@e4f5a6b` — second\n\n**In short:** two.\n\n#### How it is closed\n\nText.\n\n#### What appeared\n\nA new type.\n\n**How verified:** a test.\n\n### 3. `MyApp@0a1b2c3` — third\n\n**In short:** three.\n\n#### How it is closed\n\nText.\n\n#### In the code\n\nText.\n\n**How verified:** a test.')"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: #### What appeared is retired (### 1)
Walkthrough.md: style: missing #### In the code (### 2)
Walkthrough.md: style: #### What appeared is retired (### 2)" ] || { echo "$output"; return 1; }
}

@test "style: a brief file is not asked about What appeared" {
  styled x x "$(printf -- '- `MyApp@a1b2c3d` `feat: a` — first.\n\n#### What appeared\n\nA new type.')"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

# $1 the body under #### In the code, $2 what follows it inside the same commit section.
in_code() {
  styled x x "$(printf '### 1. `MyApp@a1b2c3d` — first\n\n**In short:** one.\n\n#### How it is closed\n\nText.\n\n#### In the code\n\n%s\n\n**How verified:** a test.\n\n%s' "$1" "$2")"
}

IDS='`startPinch` calls `finishScale` and `resetZoom` in turn.'

@test "style: identifiers inside In the code are not findings, the same sentence elsewhere is" {
  in_code "$IDS" ''
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  styled x x "$(printf '### 1. `MyApp@a1b2c3d` — first\n\n**In short:** one.\n\n#### How it is closed\n\n%s\n\n#### In the code\n\nText.\n\n**How verified:** a test.' "$IDS")"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: sentence starts with an identifier (#### How it is closed)
Walkthrough.md: style: 3 identifiers in one sentence (#### How it is closed)" ] || { echo "$output"; return 1; }
}

@test "style: a long sentence inside In the code is still a finding" {
  in_code "$(printf 'w%.0s ' $(seq 1 30))end." ''
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: sentence of 31 words (#### In the code)" ] || { echo "$output"; return 1; }
}

@test "style: prose after a fence inside In the code keeps the exemption" {
  in_code "$(printf '```\nstartPinch -> finishScale\n```\n\n%s' "$IDS")" ''
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "style: a fifth-level heading under In the code keeps the exemption" {
  in_code "$(printf '##### Before\n\n%s' "$IDS")" "$(printf '#### Why A and not B\n\n%s' "$IDS")"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: sentence starts with an identifier (#### Why A and not B)
Walkthrough.md: style: 3 identifiers in one sentence (#### Why A and not B)" ] || { echo "$output"; return 1; }
}

@test "style: How verified after In the code is checked as before" {
  styled x x "$(printf '### 1. `MyApp@a1b2c3d` — first\n\n**In short:** one.\n\n#### How it is closed\n\nText.\n\n#### In the code\n\n%s\n\n**How verified:** `CH4` proves `startPinch` reaches `finishScale` and `resetZoom`.' "$IDS")"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: sentence starts with an identifier (#### In the code)
Walkthrough.md: style: 4 identifiers in one sentence (#### In the code)" ] || { echo "$output"; return 1; }
}

@test "style: a brief file needs no commit labels" {
  styled x x "$(printf -- '- `MyApp@a1b2c3d` `feat: a` — first.\n- `MyApp@e4f5a6b` `feat: b` — second.')"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "style: tables, fences, headings, quotes and label lines full of backticks are not prose" {
  styled x "$(printf '| `A` `B` `C` `D` | `E` starts a cell. |\n|---|---|\n\n```\n`A` `B` `C` `D`. `E` starts a line.\n```\n\n> `A` `B` `C` `D` in a quote.\n\n**Files:** `A` (+1), `B` (+2), `C` (+3), `D` (+4).\n**Changes:** `A`, `B`, `C`, `D`.\n\n### `A` `B` `C` `D` heading')" x
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "style: a wrapped Files line is one label line" {
  styled x "$(printf '**Files:** `A` (+1), `B` (+2),\n  `C` (+3), `D` (+4).')" x
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "style: the clean files pass" {
  run "$LINT" --style "$STYLE/clean.en.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -z "$output" ]
  run "$LINT" --style "$STYLE/clean.ru.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -z "$output" ]
}

@test "style: a glossary term in what changed is a finding, by its stem" {
  styled "$(ru set-changed)" x x "$(ru set-glossary)"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: glossary term in ## What changed ($(ru set-term))" ] || { echo "$output"; return 1; }
}

@test "style: a head of two names gives two terms" {
  styled 'Gift wrapping is free now.' x x '**Cart total, or Gift wrapping (`Wrap`)** — x.'
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'Walkthrough.md: style: glossary term in ## What changed (Gift wrapping)' ] || { echo "$output"; return 1; }
}

@test "style: a list-item glossary head is read too" {
  styled "$(ru set-changed)" x x "$(ru list-glossary)"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: glossary term in ## What changed ($(ru set-term))" ] || { echo "$output"; return 1; }
}

@test "style: a short Latin word is matched whole, with an English ending only" {
  styled 'A card and a carry bag.' x x '**Cart** — x.'
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  styled 'Two carts.' x x '**Cart** — x.'
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'Walkthrough.md: style: glossary term in ## What changed (Cart)' ] || { echo "$output"; return 1; }
}

@test "style: a term of several words matches only whole" {
  styled "$(ru line-changed)" x x "$(ru line-glossary)"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "style: a head with a code span and a full stop gives its words, never an empty term" {
  local glossary
  glossary="$(printf '%s\n\n%s' "$(ru raw-glossary)" '**`Code`** — x.')"
  styled "$(ru raw-partial)" x x "$glossary"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  styled "$(ru raw-whole)" x x "$glossary"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: glossary term in ## What changed ($(ru raw-term))" ] || { echo "$output"; return 1; }
}

@test "style: a short word in a term is matched whole" {
  styled "$(ru kind-changed)" x x "$(ru kind-glossary)"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "style: a term's word takes an ending from a closed set, never any word on its stem" {
  local pair
  for pair in field topic row; do
    styled "$(ru $pair-changed)" x x "$(ru $pair-glossary)"
    run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
    [ "$status" -eq 0 ] || { echo "$pair: $status $output"; return 1; }
  done
  styled 'The state is kept.' x x '**Status** — x.'
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "status: $status $output"; return 1; }
}

@test "style: an English word drops a final e or y before its ending" {
  styled 'Two items are reserved.' x x '**Reserve** — x.'
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'Walkthrough.md: style: glossary term in ## What changed (Reserve)' ] || { echo "$output"; return 1; }
  styled 'Old entries stay.' x x '**Entry** — x.'
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'Walkthrough.md: style: glossary term in ## What changed (Entry)' ] || { echo "$output"; return 1; }
}

@test "style: an adjective of a term takes an adjective's ending" {
  styled "$(ru raw-inflected)" x x "$(ru raw-glossary)"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: glossary term in ## What changed ($(ru raw-term))" ] || { echo "$output"; return 1; }
}

@test "style: the bold row labels of What changed are not prose" {
  styled "$(printf '%s\n\n%s\n%s\n%s\n%s\n%s' '### The cart keeps its total' \
    '| | |' '|---|---|' '| **Before:** | The total was lost. |' '| **After:** | The total stays. |' '| **Commits:** | 1 |')" \
    x x '**Commit** — x.'
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  styled 'Two commits land.' x x '**Commit** — x.'
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
}

@test "style: glossary above summary is a finding at deep only" {
  styled_glossary_first x x x '**Goods total** — the sum of item prices.'
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = 'Walkthrough.md: style: ## Glossary above ## Summary' ] || { echo "$output"; return 1; }
  styled x x x '**Goods total** — the sum of item prices.'
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "after: $status $output"; return 1; }
  styled x x "$(printf -- '- `MyApp@a1b2c3d` `feat: a` — first.')"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  ! grep -qF 'above' <<<"$output" || { echo "brief: $output"; return 1; }
}

@test "style: a calque in a commit section is a finding, not in a fence" {
  styled x x "$(printf '### 1. `proj@abc1234` — x\n\n**In short:** %s' "$(ru calque-sentence)")"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: calque ($(ru calque-label)) (### 1)" ] || { echo "$output"; return 1; }
  styled x x "$(printf '### 1. `proj@abc1234` — x\n\n**In short:** x.\n\n```\n%s\n```' "$(ru calque-sentence)")"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "fence: $status $output"; return 1; }
}

@test "style: a directory or a missing file exits 2" {
  run "$LINT" --style "$BATS_TEST_TMPDIR"
  [ "$status" -eq 2 ]
  run "$LINT" --style "$BATS_TEST_TMPDIR/nope.md"
  [ "$status" -eq 2 ]
  run "$LINT" --style
  [ "$status" -eq 2 ]
}

@test "style: a task directory reports the style findings after the history ones" {
  walkthrough brief "$(printf -- '- `proj@%s` `feat: a` — first.\n- `proj@%s` `feat: b` — second.' "$A1" "$A2")"
  sed -i.bak 's/^x$/The total comes from `A` and `B` and `C`./' "$TASK/Walkthrough.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [[ "$output" == *"Walkthrough.md: style: identifier in ## What changed (## What changed)"* ]] || { echo "$output"; return 1; }
  [[ "$output" == *"Walkthrough.md: style: 3 identifiers in one sentence (## Summary)"* ]] || { echo "$output"; return 1; }
}

# Style findings reach the writer once (spec D-7): --current decides whether Done dispatches the
# writer again, so a style finding left after the implementing stage must not make the file stale.
@test "--current ignores a style finding: the file is current, with no output" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `proj@%s` — second' "$A1" "$A2")"
  sed -i.bak 's/^x$/The total comes from `A` and `B` and `C`./' "$TASK/Walkthrough.md"
  run "$LINT" --current "$TASK"
  [ "$status" -eq 0 ] || { echo "a style finding made the file stale: $status $output"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "the same style finding is still reported without --current" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `proj@%s` — second' "$A1" "$A2")"
  sed -i.bak 's/^x$/The total comes from `A` and `B` and `C`./' "$TASK/Walkthrough.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  grep -qF 'Walkthrough.md: style: 3 identifiers in one sentence (## Summary)' <<<"$output" || { echo "$output"; return 1; }
  ! grep -qv '^Walkthrough.md: style: ' <<<"$output" || { echo "a finding other than style: $output"; return 1; }
}

# The threshold is the budget key words-per-sentence of the directory the file sits in.
fifteen() { printf 'one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen.'; }

@test "style: a Task.md budget of 12 flags a 15-word sentence, the default passes it" {
  mkdir -p "$BATS_TEST_TMPDIR/d"
  styled x "$(fifteen)" x
  mv "$BATS_TEST_TMPDIR/w.md" "$BATS_TEST_TMPDIR/d/Walkthrough.md"
  run "$LINT" --style "$BATS_TEST_TMPDIR/d/Walkthrough.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  : >"$BATS_TEST_TMPDIR/d/SPINE.md"
  printf '[TASK_TYPE] = [BUG]\n[BUDGETS] = [words-per-sentence: 12]\n' >"$BATS_TEST_TMPDIR/d/Task.md"
  run "$LINT" --style "$BATS_TEST_TMPDIR/d/Walkthrough.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: sentence of 15 words (## Summary)" ] || { echo "$output"; return 1; }
}

@test "style: a task directory reads its own words-per-sentence" {
  walkthrough brief "$(printf -- '- `proj@%s` `feat: a` — first.\n- `proj@%s` `feat: b` — second.' "$A1" "$A2")"
  sed -i.bak "s/^x\$/$(fifteen)/" "$TASK/Walkthrough.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[BUDGETS] = [words-per-sentence: 12]\n' >"$TASK/Task.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  grep -qF 'Walkthrough.md: style: sentence of 15 words (## What changed)' <<<"$output" || { echo "$output"; return 1; }
  [ "$(grep -c 'style: sentence of' <<<"$output")" -ge 1 ]
}

@test "style: a Device line is not prose" {
  styled x "$(printf '**Device:** %s\n\nShort.' "$(printf 'word %.0s' $(seq 40))")" x
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "style: a resolver failure is exit 2 in both modes" {
  cp -R "$ROOT/scripts" "$BATS_TEST_TMPDIR/scripts"
  # task-ranges.sh shares the resolver: only the reading the style pass makes (its caller is the
  # lint's python, not a shell script) fails.
  printf '#!/usr/bin/env bash\ncase "$(ps -o comm= -p "$PPID")" in *ython*) exit 1 ;; esac\nexec "%s/scripts/resolve-settings.sh" "$@"\n' "$ROOT" >"$BATS_TEST_TMPDIR/scripts/resolve-settings.sh"
  chmod +x "$BATS_TEST_TMPDIR/scripts/resolve-settings.sh"
  styled x x x
  run "$BATS_TEST_TMPDIR/scripts/lint-walkthrough.sh" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  [[ "$output" == *"lint-walkthrough.sh: resolve-settings.sh failed for $BATS_TEST_TMPDIR"* ]] || { echo "$output"; return 1; }
  walkthrough brief "$(printf -- '- `proj@%s` `feat: a` — first.\n- `proj@%s` `feat: b` — second.' "$A1" "$A2")"
  run "$BATS_TEST_TMPDIR/scripts/lint-walkthrough.sh" "$TASK"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  [[ "$output" == *"lint-walkthrough.sh: resolve-settings.sh failed for $TASK"* ]] || { echo "$output"; return 1; }
}

@test "a walkthrough ending in a closing block passes, and COVERS stays on line 2" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### Bookkeeping\n\n- `proj@%s` — one commit.' "$A1" "$A2")"
  printf '\n**Run:** drive_app=off; directive: «leave the cart package alone»\n**Device:** Phone B, set by this run\n' >>"$TASK/Walkthrough.md"
  [ "$(sed -n 2p "$TASK/Walkthrough.md" | cut -c1-9)" = '[COVERS] ' ]
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "--words-per-sentence replaces the resolved threshold in both modes" {
  mkdir -p "$BATS_TEST_TMPDIR/d"
  styled x "$(fifteen)" x
  mv "$BATS_TEST_TMPDIR/w.md" "$BATS_TEST_TMPDIR/d/Walkthrough.md"
  run "$LINT" --style --words-per-sentence 12 "$BATS_TEST_TMPDIR/d/Walkthrough.md"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Walkthrough.md: style: sentence of 15 words (## Summary)" ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[BUDGETS] = [words-per-sentence: 12]\n' >"$BATS_TEST_TMPDIR/d/Task.md"
  run "$LINT" --words-per-sentence 15 --style "$BATS_TEST_TMPDIR/d/Walkthrough.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  walkthrough brief "$(printf -- '- `proj@%s` `feat: a` — first.\n- `proj@%s` `feat: b` — second.' "$A1" "$A2")"
  sed -i.bak "s/^x\$/$(fifteen)/" "$TASK/Walkthrough.md"
  run "$LINT" --words-per-sentence 12 "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  grep -qF 'Walkthrough.md: style: sentence of 15 words (## What changed)' <<<"$output" || { echo "$output"; return 1; }
  run "$LINT" --words-per-sentence 12 --current "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "--words-per-sentence takes a positive integer, anything else is usage" {
  styled x x x
  for bad in 0 -1 abc ''; do
    run "$LINT" --style --words-per-sentence "$bad" "$BATS_TEST_TMPDIR/w.md"
    [ "$status" -eq 2 ] || { echo "'$bad': $status $output"; return 1; }
    run "$LINT" --words-per-sentence "$bad" "$TASK"
    [ "$status" -eq 2 ] || { echo "'$bad' task: $status $output"; return 1; }
  done
  run "$LINT" --words-per-sentence
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
}

@test "a prefixed reference names the commit it holds" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `proj@%s` — second\n\n### Bookkeeping\n\n- `proj@%s..%s` — both again.' "$A1" "$A2" "$A1" "$A2")"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "a prefixed reference in prose is a commit, not an identifier" {
  printf '# W\n\n## Summary\n\nThe change `proj@%s` moved the check, and `proj@%s` and `proj@%s` followed it.\n' "$A1" "$A2" "$A1" >"$BATS_TEST_TMPDIR/w.md"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "behind names the repository by its folder" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first' "$A1")" "$A1..$A1" 1
  run "$LINT" --current "$TASK"
  grep -qxF "Walkthrough.md: behind: $A2 is not named in ## Commits (proj)" <<<"$output" || { echo "$output"; return 1; }
}

@test "a bare reference is a style line wherever it stands" {
  walkthrough deep "$(printf '### 1. `%s` — first\n\n### 2. `proj@%s` — second\n\n### Bookkeeping\n\n- `%s` — again.' "$A1" "$A2" "$A2")"
  python3 - "$TASK/Walkthrough.md" "$A1" <<'PY'
import sys
p, s = sys.argv[1], sys.argv[2]
t = open(p, encoding='utf-8').read()
open(p, 'w', encoding='utf-8').write(t.replace('## Plan vs. outcome\n\nx', '## Plan vs. outcome\n\n| Planned | Landed | Why | Trigger |\n|---|---|---|---|\n| a | b `%s` | c | Review |' % s, 1))
PY
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  for w in '## Plan vs. outcome' '### 1' 'Bookkeeping'; do
    grep -qxF "Walkthrough.md: style: commit reference without repository ($w)" <<<"$output" || { echo "$output"; return 1; }
  done
  [ "$(grep -c 'without repository' <<<"$output")" -eq 3 ] || { echo "$output"; return 1; }
}

@test "a brief log line and a What changed sha without a repository are style lines" {
  walkthrough brief "$(printf -- '- `%s` `feat: a` — first.\n- `proj@%s` `feat: b` — second.' "$A1" "$A2")"
  python3 - "$TASK/Walkthrough.md" "$A1" "$A2" <<'PY'
import sys
p, a, b = sys.argv[1:]
t = open(p, encoding='utf-8').read()
open(p, 'w', encoding='utf-8').write(t.replace('## What changed\n\nx', '## What changed\n\n1. A change (commits %s, proj@%s).' % (a, b), 1))
PY
  run "$LINT" "$TASK"
  [ "$(grep -c 'without repository' <<<"$output")" -eq 2 ] || { echo "$output"; return 1; }
  grep -qxF 'Walkthrough.md: style: commit reference without repository (brief)' <<<"$output" \
    && grep -qxF 'Walkthrough.md: style: commit reference without repository (## What changed)' <<<"$output" \
    || { echo "$output"; return 1; }
}

@test "a hex word without a digit is not a commit reference" {
  printf '# W\n\n## What changed\n\n1. The cafebabe and facade cases.\n' >"$BATS_TEST_TMPDIR/w.md"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "COVERS, the perimeter's Range and a fence need no repository" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n```\ngit show %s\n`%s`\n```\n\n### 2. `proj@%s` — second' "$A1" "$A1" "$A1" "$A2")"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "--style reports a bare reference too" {
  printf '# W\n\n## Summary\n\nThe change `%s` moved it.\n' "$A1" >"$BATS_TEST_TMPDIR/w.md"
  run "$LINT" --style "$BATS_TEST_TMPDIR/w.md"
  [ "$output" = "Walkthrough.md: style: commit reference without repository (## Summary)" ] || { echo "$output"; return 1; }
}

@test "--current says nothing about a bare reference" {
  walkthrough deep "$(printf '### 1. `%s` — first\n\n### 2. `%s` — second' "$A1" "$A2")"
  run "$LINT" --current "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

core() { # a package Packages/Core with one commit, exported as C1
  mkdir -p "$PROJ/Packages/Core"
  printf '## Paths\n\n- External packages: /Packages/*\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf 'Tasks/\nPackages/\n' >"$PROJ/.gitignore"
  git -C "$PROJ/Packages/Core" init -q -b main
  echo c >"$PROJ/Packages/Core/c.txt"; git -C "$PROJ/Packages/Core" add c.txt
  git -C "$PROJ/Packages/Core" -c user.name=t -c user.email=t@t commit -qm c
  C1="$(git -C "$PROJ/Packages/Core" rev-parse --short HEAD)"
}

@test "a name that is no repository of the task is a finding, in a heading and in the header" {
  walkthrough deep "$(printf '### 1. `other@%s` — first\n\n### 2. `proj@%s` — second' "$A1" "$A2")"
  python3 -c 'import sys; p=sys.argv[1]; t=open(p).read(); open(p,"w").write(t.replace("| `proj` |", "| `nope` |", 1))' "$TASK/Walkthrough.md"
  run "$LINT" "$TASK"
  grep -qxF 'Walkthrough.md: repository: other is not a repository of the task (### 1)' <<<"$output" \
    && grep -qxF 'Walkthrough.md: style: nope is not a repository of the task (header nope)' <<<"$output" \
    || { echo "$output"; return 1; }
}

@test "a sha of another repository is a finding, each end of a range on its own" {
  core
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `proj@%s` — second\n\n### 3. `proj@%s` — core\n\n### Bookkeeping\n\n- `Core@%s..%s` — both.' "$A1" "$A2" "$C1" "$A1" "$A2")"
  run "$LINT" "$TASK"
  for l in "repository: $C1 is not in proj (### 3)" "repository: $A1 is not in Core (Bookkeeping)" "repository: $A2 is not in Core (Bookkeeping)"; do
    grep -qxF "Walkthrough.md: $l" <<<"$output" || { echo "$output"; return 1; }
  done
}

@test "a multi-repository walkthrough with right names is clean" {
  core
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `Core@%s` — core\n\n### 3. `proj@%s` — second' "$A1" "$C1" "$A2")"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "a sha nowhere outside ## Commits is not a repository finding" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `proj@%s` — second' "$A1" "$A2")"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "--current reports a wrong repository" {
  core
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `Core@%s` — second' "$A1" "$A2")"
  run "$LINT" --current "$TASK"
  grep -qxF "Walkthrough.md: repository: $A2 is not in Core (### 2)" <<<"$output" || { echo "$output"; return 1; }
}

@test "a path name of colliding checkouts is a repository" {
  core
  mkdir -p "$PROJ/Vendor/Core"
  printf '## Paths\n\n- External packages: /Packages/*\n- External packages: /Vendor/*\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  git -C "$PROJ/Vendor/Core" init -q -b main
  echo v >"$PROJ/Vendor/Core/v.txt"; git -C "$PROJ/Vendor/Core" add v.txt
  git -C "$PROJ/Vendor/Core" -c user.name=t -c user.email=t@t commit -qm v
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `Packages/Core@%s` — core\n\n### 3. `proj@%s` — second' "$A1" "$C1" "$A2")"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "--current passes an old file whose perimeter names the project as ." {
  walkthrough deep "$(printf '### 1. `%s` — first\n\n### 2. `%s` — second' "$A1" "$A2")"
  python3 -c 'import sys; p=sys.argv[1]; t=open(p).read(); open(p,"w").write(t.replace("| `proj` |", "| `.` |", 1))' "$TASK/Walkthrough.md"
  run "$LINT" --current "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "an address in What changed is not a commit reference" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `proj@%s` — second' "$A1" "$A2")"
  python3 -c 'import sys; p=sys.argv[1]; t=open(p).read(); open(p,"w").write(t.replace("## What changed\n\nx", "## What changed\n\nMail to dev@%s.com now arrives." % sys.argv[2], 1))' "$TASK/Walkthrough.md" "$A1"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "a name@version no repository holds is not a repository finding" {
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### 2. `proj@%s` — second' "$A1" "$A2")"
  python3 -c 'import sys; p=sys.argv[1]; t=open(p).read(); open(p,"w").write(t.replace("## Summary\n\nx", "## Summary\n\nThe pin moved to `lodash@1234567` here.", 1))' "$TASK/Walkthrough.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "one task-ranges call per run, --current included" {
  # A copy of the plugin's scripts and runtimes, the one task-ranges.sh in it logging each call: the
  # style pass resolves its budget through the plugin root beside the scripts.
  mkdir "$BATS_TEST_TMPDIR/plugin"
  cp -R "$ROOT/scripts" "$ROOT/runtimes" "$BATS_TEST_TMPDIR/plugin"
  printf '#!/usr/bin/env bash\necho "$*" >>"%s"\nexec "%s" "$@"\n' "$BATS_TEST_TMPDIR/calls.log" "$ROOT/scripts/task-ranges.sh" \
    >"$BATS_TEST_TMPDIR/plugin/scripts/task-ranges.sh"
  # Two named ranges, a perimeter row whose count is wrong, and a prefixed reference in the prose.
  walkthrough deep "$(printf '### 1. `proj@%s` — first\n\n### Bookkeeping\n\n- `proj@%s..%s` — both.\n- `proj@%s..%s` — the second.' "$A1" "$A1" "$A2" "$A2" "$A2")" "$A1..$A2" 3
  python3 -c 'import sys; p=sys.argv[1]; t=open(p).read(); open(p,"w").write(t.replace("## Summary\n\nx", "## Summary\n\nThe change `proj@%s` moved it." % sys.argv[2], 1))' "$TASK/Walkthrough.md" "$A1"
  run "$BATS_TEST_TMPDIR/plugin/scripts/lint-walkthrough.sh" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  grep -qxF "Walkthrough.md: count: the header says 3, the range holds 2 (proj)" <<<"$output" || { echo "$output"; return 1; }
  [ "$(wc -l <"$BATS_TEST_TMPDIR/calls.log" | tr -d ' ')" = 1 ] || { cat "$BATS_TEST_TMPDIR/calls.log"; return 1; }
  rm "$BATS_TEST_TMPDIR/calls.log"
  commit d.txt; d="$(git -C "$PROJ" rev-parse --short=7 HEAD)"
  run "$BATS_TEST_TMPDIR/plugin/scripts/lint-walkthrough.sh" --current "$TASK"
  [ "$status" -eq 1 ] || { echo "current: $status $output"; return 1; }
  grep -qxF "Walkthrough.md: behind: $d is not named in ## Commits (proj)" <<<"$output" || { echo "$output"; return 1; }
  [ "$(wc -l <"$BATS_TEST_TMPDIR/calls.log" | tr -d ' ')" = 1 ] || { cat "$BATS_TEST_TMPDIR/calls.log"; return 1; }
}
