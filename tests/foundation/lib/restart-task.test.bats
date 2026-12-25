#!/usr/bin/env bats
# changed: sweep workflows
# scripts/restart-task.sh: `archive` takes the documents of the stages a restart runs again out of
# the task folder into _archive/, `landed` says whether any phase of the task was ever done, and
# `reset` puts a plan's phases, or one of them, back to waiting.
# The script runs scripts/lib/restart_task.py.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  RT="$ROOT/scripts/restart-task.sh"
  T="$BATS_TEST_TMPDIR/task"
  fresh
}

fresh() {
  rm -rf "$T"
  mkdir -p "$T"
  local f
  for f in Task Questions Base Docs ManualChecks Walkthrough Reproduce Research Plan Validation Review Done; do
    printf '%s\n' "$f" >"$T/$f.md"
  done
}

moved() { (cd "$T" && ls _archive | sed -E 's/-[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{6}(-[0-9]+)?\.md$//' | sort | tr '\n' ' '); }

# plan <file> <icon>...: a plan whose progress table has one row per icon
plan() {
  local file="$1" n=0 icon
  shift
  printf '# Plan\n\n| Phase | What | Status |\n|---|---|---|\n' >"$file"
  for icon in "$@"; do
    n=$((n + 1))
    printf '| %s | work | %s |\n' "$n" "$icon" >>"$file"
  done
}

@test "archive moves the documents of the stages that run again, and nothing else" {
  local kept="Run.json experiment/x phase-evidence/x 1.step/Plan.md"
  while IFS='|' read -r profile from want; do
    fresh
    mkdir "$T/experiment" "$T/phase-evidence" "$T/1.step"
    for f in $kept; do printf 'kept\n' >"$T/$f"; done
    run --separate-stderr "$RT" archive "$T" --profile "$profile" --from "$from"
    [ "$status" -eq 0 ] || { echo "$profile $from: $stderr"; return 1; }
    [ "$(moved)" = "$want " ] || { echo "$profile $from: $(moved)"; return 1; }
    for f in $want; do [ ! -e "$T/$f.md" ] || { echo "$profile $from: $f.md is still there"; return 1; }; done
    for f in Task Questions Base Docs ManualChecks Walkthrough; do [ -f "$T/$f.md" ] || { echo "$f is gone"; return 1; }; done
    for f in $kept; do [ "$(cat "$T/$f")" = kept ] || { echo "$profile $from: $f is gone"; return 1; }; done
  done <<'ROWS'
FEATURE|Research|Done Plan Research Review Validation
FEATURE|Plan|Done Plan Review Validation
FEATURE|Validation|Done Review Validation
BUG|Reproduce|Done Plan Reproduce Research Review Validation
BUG|Diagnose|Done Plan Research Review Validation
QUICK|Edit|Done Plan Review Validation
RESEARCH|Review|Done Review
EPIC|Acceptance|Done Validation
REFACTOR|Analyze|Done Plan Research Review Validation
TEST|Analyze|Done Plan Research Review Validation
REVIEW|Review|Review
ROWS
}

@test "archive prints one absolute path per document, from the last stage to the first, under one time" {
  cd "$BATS_TEST_TMPDIR"
  run --separate-stderr "$RT" archive task --profile FEATURE --from Plan
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 4 ] || { echo "$output"; return 1; }
  local i=0 name stamp=
  for name in Done Review Validation Plan; do
    [[ "${lines[$i]}" =~ ^/.*/_archive/$name-([0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{6})\.md$ ]] || { echo "${lines[$i]}"; return 1; }
    [ -z "$stamp" ] || [ "$stamp" = "${BASH_REMATCH[1]}" ] || { echo "$output"; return 1; }
    stamp="${BASH_REMATCH[1]}"
    [ "$(cat "${lines[$i]}")" = "$name" ]
    i=$((i + 1))
  done
}

@test "from a code stage the plan is copied, not moved" {
  while IFS='|' read -r profile from want; do
    fresh
    cp "$T/Plan.md" "$BATS_TEST_TMPDIR/plan"
    run --separate-stderr "$RT" archive "$T" --profile "$profile" --from "$from"
    [ "$status" -eq 0 ] || { echo "$profile $from: $stderr"; return 1; }
    cmp "$T/Plan.md" "$BATS_TEST_TMPDIR/plan" || { echo "$profile $from: Plan.md"; return 1; }
    copy=("$T"/_archive/Plan-*.md)
    cmp "${copy[0]}" "$BATS_TEST_TMPDIR/plan" || { echo "$profile $from: no copy"; return 1; }
    [[ "$output" == *"/_archive/$(basename "${copy[0]}")"* ]] || { echo "$profile $from: $output"; return 1; }
    [ "$(moved)" = "$want " ] || { echo "$profile $from: $(moved)"; return 1; }
    for f in $want; do [ "$f" = Plan ] || [ ! -e "$T/$f.md" ] || { echo "$profile $from: $f.md is still there"; return 1; }; done
  done <<'ROWS'
FEATURE|Execute|Done Plan Review Validation
BUG|Fix|Done Plan Review Validation
REFACTOR|Refactor|Done Plan Review Validation
TEST|Write|Done Plan Review Validation
EPIC|Execute|Done Plan Validation
ROWS
}

@test "a missing document is skipped and an existing copy is never overwritten" {
  rm "$T/Done.md"
  mkdir "$T/_archive"
  python3 -I - "$T/_archive" <<'PY'
import datetime, sys
now = datetime.datetime.now()
for s in range(-2, 60):
    name = 'Plan-%s.md' % (now + datetime.timedelta(seconds=s)).strftime('%Y-%m-%dT%H%M%S')
    with open('%s/%s' % (sys.argv[1], name), 'w') as fh:
        fh.write('earlier\n')
PY
  run --separate-stderr "$RT" archive "$T" --profile FEATURE --from Plan
  [ "$status" -eq 0 ] || { echo "$stderr"; return 1; }
  [[ "$output" != *"/Done-"* ]] || { echo "$output"; return 1; }
  [[ "${lines[2]}" =~ /_archive/Plan-[0-9T-]+-2\.md$ ]] || { echo "$output"; return 1; }
  [ "$(cat "${lines[2]}")" = "Plan" ]
  [ "$(grep -lx earlier "$T"/_archive/Plan-*.md | wc -l | tr -d ' ')" -eq 62 ]
}

@test "a refused call changes nothing" {
  while IFS='|' read -r args; do
    # shellcheck disable=SC2086
    run --separate-stderr "$RT" archive $args
    [ "$status" -eq 2 ] || { echo "$args: $status"; return 1; }
    [ -n "$stderr" ] || { echo "$args: no message"; return 1; }
    [ ! -e "$T/_archive" ] || { echo "$args: _archive"; return 1; }
    [ -f "$T/Done.md" ] || { echo "$args: Done.md moved"; return 1; }
  done <<ROWS
$T --profile FEATURE --from Fix
$T --profile NOPE --from Plan
$T --profile FEATURE
$T --from Plan
$BATS_TEST_TMPDIR/absent --profile FEATURE --from Plan
ROWS
}

@test "an error of the system ends in one line and exit 2" {
  printf 'a file\n' >"$T/_archive"
  run --separate-stderr "$RT" archive "$T" --profile FEATURE --from Plan
  [ "$status" -eq 2 ] || { echo "$status $stderr"; return 1; }
  [ "${#stderr_lines[@]}" -eq 1 ] || { echo "$stderr"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
  [ -f "$T/Done.md" ]
}

@test "an error after a move leaves the moved paths printed" {
  run --separate-stderr python3 -I - "$ROOT/scripts/lib" "$T" <<'PY'
import os, sys
sys.path.insert(0, sys.argv[1])
import restart_task
rename, calls = os.rename, []
def failing(source, target):
    calls.append(source)
    if len(calls) > 1:
        raise OSError('no more moves')
    rename(source, target)
os.rename = failing
sys.exit(restart_task.main(['restart-task.sh', 'archive', sys.argv[2], '--profile', 'FEATURE', '--from', 'Plan']))
PY
  [ "$status" -eq 2 ] || { echo "$status $stderr"; return 1; }
  [ "${#lines[@]}" -eq 1 ] || { echo "$output"; return 1; }
  [[ "${lines[0]}" == */_archive/Done-*.md ]] || { echo "$output"; return 1; }
  [ -f "${lines[0]}" ]
  [ -f "$T/Review.md" ]
}

@test "landed reads the plan and the archived plans" {
  landed() {
    run --separate-stderr "$RT" landed "$T"
    [ "$status" -eq 0 ] && [ "$output" = "$1" ] || { echo "want $1, got $status $output $stderr"; return 1; }
  }
  plan "$T/Plan.md" ⚪ ⚪
  landed false
  plan "$T/Plan.md" ✅ ⚪
  landed true
  rm "$T/Plan.md"
  mkdir "$T/_archive"
  plan "$T/_archive/Plan-x.md" ✅
  landed true
  rm -r "$T/_archive"
  landed false
  printf '# Plan\n\nPhase 1 is ✅ done.\n\n```\n| 1 | shown | ✅ |\n```\n\n| Phase | What | Status |\n|---|---|---|\n| 1 | work | ⚪ |\n' >"$T/Plan.md"
  landed false
}

@test "the progress rows are those of the first table with an icon, id without its decoration" {
  run python3 -I - "$ROOT/scripts/lib" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
from restart_task import progress
lines = '''| Risk | Where |
|---|---|
| a ✅ in prose | 1 |

| Status | Phase | What |
|---|---|---|
| ✅ | **Phase 1** | one |
| ⏸ | `R1` | two |
| ⏭️ | 3 | three \\| more |

| 9 | later table | ⚪ |
'''.split('\n')
for row in progress(lines):
    print(row.line, row.id, row.icon)
PY
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = $'6 1 ✅\n7 R1 ⏸\n8 3 ⏭️' ] || { echo "$output"; return 1; }
}

@test "a status cell may go on with words after its icon" {
  printf '| Phase | What | Status |\n|---|---|---|\n| 1 | work | ✅ DONE |\n' >"$T/Plan.md"
  run "$RT" landed "$T"
  [ "$output" = true ] || { echo "$output"; return 1; }
  printf '| Phase | What | Status |\n|---|---|---|\n| 1 | shows ✅ when done | ⚪ PENDING |\n| 2 | ends ✅ | x✅ |\n' >"$T/Plan.md"
  run "$RT" landed "$T"
  [ "$output" = false ] || { echo "$output"; return 1; }
  run python3 -I - "$ROOT/scripts/lib" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
from restart_task import progress
lines = '''| What | Phase | Status |
|---|---|---|
| a | 1 | ✅ DONE |
| b | 2 | ⚪ PENDING |
| c | 3 | ⏭️ SKIPPED (reason) |
| d | 4 | **✅ done** |
| ✅ criteria met | 5 | 🔵 |
| the ✅ mark | 6 | ✅done |'''.split('\n')
for row in progress(lines):
    print(row.id, row.icon)
PY
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = $'a ✅\nb ⚪\nc ⏭️\nd ✅\n✅ criteria met 🔵' ] || { echo "$output"; return 1; }
}

@test "the stage lists are those of the workflows" {
  run python3 -I - "$ROOT/scripts/lib" "$ROOT"/workflows/profile-*.js <<'PY'
import os, re, sys
sys.path.insert(0, sys.argv[1])
from restart_task import STAGES
found = {}
for path in sys.argv[2:]:
    with open(path, encoding='utf-8') as fh:
        order = re.search(r"^const ORDER = \[([^\]]*)\]", fh.read(), flags=re.M)
    found[os.path.basename(path)[len('profile-'):-len('.js')].upper()] = re.findall(r"'([^']+)'", order.group(1))
library = {profile: list(stages) for profile, stages in STAGES.items()}
if library != found:
    sys.exit('library %r\nworkflows %r' % (library, found))
PY
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

# The plan the reset tests start from: $T/Plan.md, and a copy of it in $B.
fixture() {
  P="$T/Plan.md" B="$BATS_TEST_TMPDIR/before"
  cat >"$P" <<'MD'
# Plan

## For the owner

| Phase | What | Status |
|---|---|---|
| 1 | model | ✅ DONE |
| 2 | screen | 🔵 |
| 2.3 | list | **✅** |
| 3 | export | ⏭️ SKIPPED (no need) |
| R1 | fixes | ✅ |
| R10 | more fixes | ⏸️ |

## For the implementer

### Phase 1 — model

**Verification:** internal
- [x] build
  ran: . core HEAD abc1234 tests 3 result "3 passed" log phase-evidence/phase-1/core.log
- [X] types

```
| 1 | ✅ |
- [x] sample
ran: sample
```

### **2.** screen

- [x] layout
- [ ] wiring

### `2.3` list

- [x] rows
- ran: . app HEAD abc1234 tests 5 result "5 passed" log phase-evidence/phase-2.3/app.log

### 3 export

- [x] file
ran: . export HEAD abc1234 tests 1 result "1 passed" log phase-evidence/phase-3/export.log

### Phase R1 — Review fixes 1

- [x] m1 — Title
- [x] m2 — Carried
  → R2
- [x] m3 — Left
  - ⏭️ left by owner, 2026-01-01

### R10. Review fixes 10

- [x] m4 — Other

## Estimation

One day.
MD
  cp "$P" "$B"
}

# reset <args>...: the call succeeds and prints $want
reset() {
  run --separate-stderr "$RT" reset "$P" "$@"
  [ "$status" -eq 0 ] && [ "$output" = "$want" ] || { echo "$*: $status $output $stderr"; return 1; }
}

changes() { diff "$B" "$P" | grep '^[<>]' || true; }

# the fixture after a full reset, rounds still in place
all_reset() {
  python3 -I - "$B" <<'PY'
import sys
with open(sys.argv[1], encoding='utf-8') as fh:
    text = fh.read()
for old, new in (('✅ DONE |', '⚪ |'), ('| 🔵 |', '| ⚪ |'), ('| **✅** |', '| ⚪ |'),
                 ('- [x] build', '- [ ] build'), ('- [X] types', '- [ ] types'),
                 ('- [x] layout', '- [ ] layout'), ('- [x] rows', '- [ ] rows')):
    assert old in text, old
    text = text.replace(old, new)
print(''.join(l for l in text.splitlines(True)
              if not l.startswith(('  ran: . core', '- ran: . app'))), end='')
PY
}

@test "reset puts every phase back" {
  fixture
  want='phases=3 rounds=2 skipped=1' reset
  all_reset | python3 -I -c '
import sys
text = sys.stdin.read()
head, rest = text.split("### Phase R1", 1)
head = "".join(l for l in head.splitlines(True) if not l.startswith("| R"))
print(head + "## Estimation" + rest.split("## Estimation", 1)[1], end="")' >"$BATS_TEST_TMPDIR/want"
  diff "$BATS_TEST_TMPDIR/want" "$P"
  run grep -E '^\| R1|Review fixes' "$P"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
}

@test "reset --phase touches that phase alone" {
  fixture
  want='phases=1 rounds=0 skipped=0' reset --phase 2
  [ "$(changes)" = '< | 2 | screen | 🔵 |
> | 2 | screen | ⚪ |
< - [x] layout
> - [ ] layout' ] || { changes; return 1; }
  fixture
  want='phases=1 rounds=0 skipped=0' reset --phase 2.3
  [ "$(changes)" = '< | 2.3 | list | **✅** |
> | 2.3 | list | ⚪ |
< - [x] rows
< - ran: . app HEAD abc1234 tests 5 result "5 passed" log phase-evidence/phase-2.3/app.log
> - [ ] rows' ] || { changes; return 1; }
  fixture
  want='phases=1 rounds=0 skipped=0' reset --phase 3
  [ "$(changes)" = '< | 3 | export | ⏭️ SKIPPED (no need) |
> | 3 | export | ⚪ |
< - [x] file
< ran: . export HEAD abc1234 tests 1 result "1 passed" log phase-evidence/phase-3/export.log
> - [ ] file' ] || { changes; return 1; }
}

@test "reset --phase R1 keeps a decided finding" {
  fixture
  want='phases=1 rounds=0 skipped=0' reset --phase R1
  [ "$(changes)" = '< | R1 | fixes | ✅ |
> | R1 | fixes | ⚪ |
< - [x] m1 — Title
> - [ ] m1 — Title' ] || { changes; return 1; }
}

@test "reset --keep-rounds leaves the rounds" {
  fixture
  want='phases=3 rounds=0 skipped=1' reset --keep-rounds
  all_reset >"$BATS_TEST_TMPDIR/want"
  diff "$BATS_TEST_TMPDIR/want" "$P"
  fixture
  run --separate-stderr "$RT" reset "$P" --keep-rounds --phase 1
  [ "$status" -eq 2 ] || { echo "$status"; return 1; }
  cmp "$P" "$B"
}

@test "reset keeps CRLF endings" {
  fixture
  sed -i.bak 's/$/\r/' "$P" && rm "$P.bak"
  cp "$P" "$B"
  local before after removed
  before=$(grep -c $'\r$' "$B")
  want='phases=3 rounds=2 skipped=1' reset
  after=$(grep -c $'\r$' "$P")
  removed=$(($(wc -l <"$B") - $(wc -l <"$P")))
  [ "$removed" -gt 0 ] && [ "$((before - after))" -eq "$removed" ] || { echo "$before $after $removed"; return 1; }
  [ "$after" -eq "$(wc -l <"$P")" ] || { echo "a line lost its CR"; return 1; }
}

@test "reset --dry-run writes nothing" {
  fixture
  want='phases=3 rounds=2 skipped=1' reset --dry-run
  cmp "$P" "$B"
  want='phases=1 rounds=0 skipped=0' reset --phase 2 --dry-run
  cmp "$P" "$B"
}

@test "reset refuses a plan it cannot read" {
  refused() {
    cp "$P" "$B"
    run --separate-stderr "$RT" reset "$P" "$@"
    [ "$status" -eq 2 ] && [ -n "$stderr" ] && [ -z "$output" ] || { echo "$*: $status $output $stderr"; return 1; }
    cmp "$P" "$B"
  }
  fixture
  refused --phase 9
  sed -i.bak 's/^### Phase 1 — model$/### model/' "$P"
  refused --phase 1
  printf '# Plan\n\nNo table.\n- [x] a\n' >"$P"
  refused
  rm "$P"
  run --separate-stderr "$RT" reset "$P"
  [ "$status" -eq 2 ] && [ "${#stderr_lines[@]}" -eq 1 ] || { echo "$status $stderr"; return 1; }
}

@test "reset leaves another phase's section inside the named one, and a skipped one inside a reset one" {
  P="$T/Plan.md" B="$BATS_TEST_TMPDIR/before"
  printf '%s\n' '| Phase | What | Status |' '|---|---|---|' '| 1 | a | ✅ |' '| 1.1 | b | ⏭ |' \
    '| 2 | Review fixes 1 | ✅ |' '' '## 1 a' '- [x] a' '### 1.1 b' '- [x] b' '## 2 Review fixes 1' '- [x] c' >"$P"
  cp "$P" "$B"
  want='phases=1 rounds=0 skipped=0' reset --phase 1
  [ "$(changes)" = '< | 1 | a | ✅ |
> | 1 | a | ⚪ |
< - [x] a
> - [ ] a' ] || { changes; return 1; }
  cp "$B" "$P"
  want='phases=2 rounds=0 skipped=1' reset
  grep -qxF -- '- [x] b' "$P"
  grep -qxF -- '- [ ] c' "$P"
  grep -qxF -- '## 2 Review fixes 1' "$P"
}

@test "a table of covered items before the progress table is passed over" {
  P="$T/Plan.md" B="$BATS_TEST_TMPDIR/before"
  printf '%s\n' '| Need | Covered |' '|---|---|' '| a | ✅ covered |' '| b | later |' '' \
    '| Phase | What | Status |' '|---|---|---|' '| 1 | a | ✅ |' '| 2 | b | ⚪ |' >"$P"
  cp "$P" "$B"
  want='phases=2 rounds=0 skipped=0' reset
  [ "$(changes)" = '< | 1 | a | ✅ |
> | 1 | a | ⚪ |' ] || { changes; return 1; }
}

# risky <id> <id> <row>...: a table of risks or criteria with these ids, then a phase table with these rows
risky() {
  local a="$1" b="$2"; shift 2
  P="$T/Plan.md" B="$BATS_TEST_TMPDIR/before"
  { printf '%s\n' '| Id | What | State |' '|---|---|---|' "| $a | loss | ✅ covered |" "| $b | crash | ✅ covered |" '' \
      '| Phase | What | Status |' '|---|---|---|'; printf '| %s |\n' "$@"; } >"$P"
  cp "$P" "$B"
}

@test "a table of risks marked covered is not the progress table" {
  local ids
  for ids in 'loss crash' 'R1 R2' 'AC1 AC2' 'RISK-1 RISK-2'; do
    # shellcheck disable=SC2086
    risky $ids '1 | a | ✅' '2.3 | b | ✅' 'R1 | Review fixes 1 | ✅'
    want='phases=2 rounds=1 skipped=0' reset
    [ "$(changes)" = '< | 1 | a | ✅ |
< | 2.3 | b | ✅ |
< | R1 | Review fixes 1 | ✅ |
> | 1 | a | ⚪ |
> | 2.3 | b | ⚪ |' ] || { echo "$ids"; changes; return 1; }
  done
  # Ids with a letter, and phases named by a word alone: only the R<n> of a risk may not win.
  risky R1 R2 'A1 | a | ✅' 'A2 | b | ⚪'
  want='phases=2 rounds=0 skipped=0' reset
  grep -qxF '| A1 | a | ⚪ |' "$P"
  risky R1 R2 'model | a | ✅' 'screen | b | ⚪'
  want='phases=2 rounds=0 skipped=0' reset
  grep -qxF '| R1 | loss | ✅ covered |' "$P"
  # An id cell with a title and no separator is a phase's too.
  risky loss crash '1 Setup | a | ✅' '2 Screen | b | ✅'
  want='phases=2 rounds=0 skipped=0' reset
  grep -qxF '| 1 Setup | a | ⚪ |' "$P"
}

@test "landed is not deceived by a table of risks, in the plan or in an archived one" {
  local ids
  for ids in 'loss crash' 'R1 R2'; do
    # shellcheck disable=SC2086
    risky $ids '1 | a | ⚪'
    run "$RT" landed "$T"
    [ "$output" = false ] || { echo "$ids: $output"; return 1; }
    mkdir -p "$T/_archive"
    mv "$P" "$T/_archive/Plan-x.md"
    run "$RT" landed "$T"
    [ "$output" = false ] || { echo "$ids, archived: $output"; return 1; }
    rm -r "$T/_archive"
    # shellcheck disable=SC2086
    risky $ids '1 | a | ✅'
    sed -i.bak 's/✅ covered/⚪ open/' "$P" && rm "$P.bak"
    run "$RT" landed "$T"
    [ "$output" = true ] || { echo "$ids: $output"; return 1; }
    rm "$P"
  done
}

@test "a done or waiting icon may carry U+FE0F" {
  P="$T/Plan.md"
  python3 -I - "$P" <<'PY'
import sys
with open(sys.argv[1], 'w', encoding='utf-8') as fh:
    fh.write('| Phase | What | Status |\n|---|---|---|\n| 1 | a | \u2705\ufe0f DONE |\n| 2 | b | \u26aa\ufe0f |\n')
PY
  run "$RT" landed "$T"
  [ "$output" = true ] || { echo "$output"; return 1; }
  want='phases=2 rounds=0 skipped=0' reset
  [ "$(cat "$P")" = $'| Phase | What | Status |\n|---|---|---|\n| 1 | a | ⚪ |\n| 2 | b | ⚪ |' ] || { cat "$P"; return 1; }
}

# table <row>...: a plan in $P with these `id|status` rows, then the text of stdin
table() {
  P="$T/Plan.md" B="$BATS_TEST_TMPDIR/before"
  { printf '| Phase | Status |\n|---|---|\n'; printf '| %s |\n' "$@"; printf '\n'; cat; } >"$P"
  cp "$P" "$B"
}

# refused <args>...: exit 2, a message, the plan as it was
refused() {
  cp "$P" "$B"
  run --separate-stderr "$RT" reset "$P" "$@"
  [ "$status" -eq 2 ] && [ -n "$stderr" ] && [ -z "$output" ] || { echo "$*: $status $output $stderr"; return 1; }
  cmp "$P" "$B"
}

steps_plan() {
  table '1 | ✅' '2 | ✅' '3 | ⏭️' <<'MD'
## Risk 2 - notes

- [x] risk

### Phase 1

#### Step 2

- [x] one-two

#### Step 3

- [x] one-three

### Phase 2

- [x] two

### Phase 3

- [x] three
MD
}

@test "a Phase heading beats a heading that only carries the number" {
  steps_plan
  want='phases=1 rounds=0 skipped=0' reset --phase 2
  [ "$(changes)" = '< | 2 | ✅ |
> | 2 | ⚪ |
< - [x] two
> - [ ] two' ] || { changes; return 1; }
  steps_plan
  want='phases=2 rounds=0 skipped=1' reset
  grep -qxF -- '- [x] three' "$P"
  grep -qxF -- '- [ ] one-three' "$P"
  table '2 | ✅' <<'MD'
## 2. Critical paths

- [x] path

### Phase 2

- [x] two
MD
  want='phases=1 rounds=0 skipped=0' reset --phase 2
  grep -qxF -- '- [x] path' "$P"
  grep -qxF -- '- [ ] two' "$P"
}

@test "the Russian word for a phase counts as Phase, in a heading and in a cell" {
  P="$T/Plan.md" B="$BATS_TEST_TMPDIR/before"
  python3 -I - "$P" <<'PY'
import sys
word = '\u0424\u0430\u0437\u0430'
with open(sys.argv[1], 'w', encoding='utf-8') as fh:
    fh.write('| Phase | Status |\n|---|---|\n| %s 2 | \u2705 |\n\n## Step 2\n- [x] step\n\n## %s 2\n- [x] two\n'
             % (word, word.upper()))
PY
  want='phases=1 rounds=0 skipped=0' reset --phase 2
  grep -qxF -- '- [x] step' "$P"
  grep -qxF -- '- [ ] two' "$P"
}

@test "a heading inside another phase's section is not the named phase's" {
  table '1 | ✅' '2 | ✅' <<'MD'
## 1. Model

### 2. a numbered step

- [x] step

## 2. Screen

- [x] two
MD
  want='phases=1 rounds=0 skipped=0' reset --phase 2
  grep -qxF -- '- [x] step' "$P"
  grep -qxF -- '- [ ] two' "$P"
}

@test "two sections for the named phase are refused with their lines" {
  table '2 | ✅' <<'MD'
### Phase 2

- [x] a

### Phase 2

- [x] b
MD
  refused --phase 2
  [[ "$stderr" == *"5"*"9"* ]] || { echo "$stderr"; return 1; }
}

@test "an id cell that holds the title too gives the id alone" {
  run python3 -I - "$ROOT/scripts/lib" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
from restart_task import progress
cells = ['1: Setup', '**2.** Baseline capture', 'Phase 3 - Reshape', 'R1 \u2014 fixes', '2.3) list',
         '\u0424\u0430\u0437\u0430 4 \u2013 x', 'A1. y', 'Step 5: z', '6 things', '7-8: range', 'Setup']
lines = ['| Phase | Status |', '|---|---|'] + ['| %s | \u2705 |' % c for c in cells]
for row in progress(lines):
    print(row.id)
PY
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = $'1\n2\n3\nR1\n2.3\n4\nA1\nStep 5: z\n6 things\n7-8: range\nSetup' ] || { echo "$output"; return 1; }
  table '1: Setup | ✅' '1. Again | ✅' <<'MD'
## Phase 1

- [x] a
MD
  refused --phase 1
}

@test "a status cell may open with a checkbox" {
  P="$T/Plan.md" B="$BATS_TEST_TMPDIR/before"
  printf '%s\n' '| Done | Phase | What |' '|---|---|---|' '| - [x] ✅ | 1 | a |' '' '## Phase 1' '- [x] a' >"$P"
  want='phases=1 rounds=0 skipped=0' reset --phase 1
  grep -qxF -- '| - [ ] ⚪ | 1 | a |' "$P"
  grep -qxF -- '- [ ] a' "$P"
  printf '%s\n' '| Box | Phase | Status |' '|---|---|---|' '| - [x] | 1 | ✅ |' '' '## Phase 1' >"$P"
  want='phases=1 rounds=0 skipped=0' reset --phase 1
  grep -qxF -- '| - [x] | 1 | ⚪ |' "$P"
}

@test "a decision mark belongs to the item it is indented under" {
  table 'R1 | ✅' <<'MD'
## Review fixes 1

- [x] m1 — Parent
  - [x] nested
  → R2
- [x] m2 — Other
  - [x] inner
    → R2
- [x] m3 — Third
  - [x] sub
→ R2
MD
  want='phases=1 rounds=0 skipped=0' reset --phase R1
  [ "$(changes)" = '< | R1 | ✅ |
> | R1 | ⚪ |
< - [x] m2 — Other
> - [ ] m2 — Other' ] || { changes; return 1; }
}

@test "numbered items are unticked too" {
  table '1 | ✅' <<'MD'
## Phase 1

1. [x] a
2) [X] b
MD
  want='phases=1 rounds=0 skipped=0' reset
  grep -qxF '1. [ ] a' "$P"
  grep -qxF '2) [ ] b' "$P"
}

@test "a full reset notes the sections and rows it could not pair" {
  orphans() {
    table '1 | ✅' '2 | ⏭️' 'R1 | ✅' <<'MD'
## Phase 1

- [x] a

## Review fixes 4

- [x] old
MD
  }
  orphans
  want='phases=1 rounds=1 skipped=1' reset
  [ "${#stderr_lines[@]}" -eq 3 ] || { echo "$stderr"; return 1; }
  [[ "$stderr" == *"phase 2"* && "$stderr" == *R1* && "$stderr" == *"Review fixes 4"* ]] || { echo "$stderr"; return 1; }
  run grep -E 'Review fixes|old' "$P"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  orphans
  want='phases=1 rounds=0 skipped=1' reset --keep-rounds
  [[ "$stderr" == *"Review fixes 4"* && "$stderr" != *R1* ]] || { echo "$stderr"; return 1; }
  grep -qxF -- '- [x] old' "$P"
}

@test "a heading that only mentions Review fixes is nobody's round" {
  table '3 | ⏭️' 'R1 | ✅' <<'MD'
### Phase 3: Clean up after Review fixes 1

- [x] three

## Review fixes 1

- [x] m1

## Decisions after Review fixes 4

- [x] decided

### Input from Review fixes 4

- [x] input
MD
  sed -n '/^### Phase 3/,/^## Review fixes 1$/p' "$P" | sed '$d' >"$BATS_TEST_TMPDIR/three"
  want='phases=0 rounds=1 skipped=1' reset
  sed -n '/^### Phase 3/,/^## Decisions/p' "$P" | sed '$d' | diff "$BATS_TEST_TMPDIR/three" -
  grep -qx '## Decisions after Review fixes 4' "$P"
  grep -qx '### Input from Review fixes 4' "$P"
  run grep -cE 'm1|^## Review fixes 1' "$P"
  [ "$output" = 0 ] || { echo "$output"; return 1; }
}

@test "a round's own heading may carry its label" {
  local head
  for head in 'Review fixes 1' 'R1. Review fixes 1 (P0)' 'Phase R1 — **Review fixes 1**' 'Phase R1 - Review fixes 1:'; do
    table 'R1 | ✅' <<<"## $head"
    want='phases=0 rounds=1 skipped=0' reset
    run grep -c 'Review fixes' "$P"
    [ "$output" = 0 ] || { echo "$head"; return 1; }
  done
  table 'R1 | ✅' <<<'## R2 — Review fixes 1'
  want='phases=0 rounds=1 skipped=0' reset
  grep -qx '## R2 — Review fixes 1' "$P"
}

@test "a round with two sections is refused by name and leaves whole or not at all" {
  rounds() {
    table 'R1 | ✅' <<'MD'
## Review fixes 1

- [x] a

## Other

## Phase R1: Review fixes 1

- [x] b
MD
  }
  rounds
  refused --phase R1
  [[ "$stderr" == *"5"*"11"* ]] || { echo "$stderr"; return 1; }
  want='phases=0 rounds=1 skipped=0' reset
  run grep -cE 'Review fixes|\[x\]' "$P"
  [ "$output" = 0 ] || { echo "$output"; return 1; }
  grep -qx '## Other' "$P"
  rounds
  want='phases=0 rounds=0 skipped=0' reset --keep-rounds
  cmp "$P" "$B"
}

@test "a removed round section keeps the lines of a phase inside it" {
  table '2 | ✅' <<'MD'
## Review fixes 4

- [x] old

### 2. Screen

- [x] two
MD
  want='phases=1 rounds=0 skipped=0' reset
  grep -qx '### 2. Screen' "$P"
  grep -qxF -- '- [ ] two' "$P"
  [[ "$stderr" == *"keeps the lines of phase 2"* ]] || { echo "$stderr"; return 1; }
  run grep -cE 'old|Review fixes' "$P"
  [ "$output" = 0 ] || { echo "$output"; return 1; }
  table '3 | ⏭️' 'R1 | ✅' <<'MD'
## Phase 3

### Review fixes 1

- [x] inside
MD
  want='phases=0 rounds=1 skipped=1' reset
  grep -qx '### Review fixes 1' "$P"
  grep -qxF -- '- [x] inside' "$P"
  [[ "$stderr" == *"keeps the lines of phase 3"* ]] || { echo "$stderr"; return 1; }
}

@test "a subphase keeps its own section whatever its heading" {
  subphase() {
    table "2 | $1" '2.3 | ✅' <<'MD'
### Phase 2

- [x] two

#### 2.3 Capture

- [x] capture
MD
  }
  subphase ✅
  want='phases=1 rounds=0 skipped=0' reset --phase 2
  grep -qxF -- '- [ ] two' "$P"
  grep -qxF -- '- [x] capture' "$P"
  subphase ⏭️
  want='phases=1 rounds=0 skipped=1' reset
  grep -qxF -- '- [x] two' "$P"
  grep -qxF -- '- [ ] capture' "$P"
}

@test "a checkbox in a code block does not end a decided item" {
  table 'R1 | ✅' <<'MD'
## Review fixes 1

- [x] m1
  → R2

```
- [ ] sample
```

  - [x] nested after the block
MD
  want='phases=1 rounds=0 skipped=0' reset --phase R1
  [ "$(changes)" = '< | R1 | ✅ |
> | R1 | ⚪ |' ] || { changes; return 1; }
}

@test "a heading inside a phase's own section does not make it ambiguous" {
  table '2 | ✅' <<'MD'
### Phase 2

- [x] two

#### Phase 2 checks

- [x] check
MD
  want='phases=1 rounds=0 skipped=0' reset --phase 2
  grep -qxF -- '- [ ] two' "$P"
  grep -qxF -- '- [ ] check' "$P"
}

@test "a weaker heading inside a skipped section is not reset" {
  table '3 | ⏭️' '4 | ✅' '5 | ✅' <<'MD'
## 3. Export

- [x] three

### 4. a numbered step

- [x] four

### Step 5

- [x] five
MD
  want='phases=2 rounds=0 skipped=1' reset
  run grep -c '^- \[x\]' "$P"
  [ "$output" = 3 ] || { cat "$P"; return 1; }
}

@test "a round with its row may head its section with a title or with its label alone" {
  local head
  for head in 'Phase R1 - Review fixes 1: tests of the adapter' 'Review fixes 1 - tests from the review' \
              'Phase R1 - Review fixes 1 – three minors' 'R1. Review fixes 1 — minors' 'Phase R1' 'Phase R1: adapter tests'; do
    table 'R1 | ✅' <<<$'## '"$head"$'\n\n- [x] old'
    want='phases=0 rounds=1 skipped=0' reset
    run grep -c 'old' "$P"
    [ "$output" = 0 ] || { echo "kept: $head"; return 1; }
  done
  for head in 'Phase 14 - Review fixes 1: tests' 'Phase 3: Clean up after Review fixes 1' 'Notes - Review fixes 1' \
              'R2 - Review fixes 1: tests' 'R1 — Review fixes 2: tests' 'Phase R1.2 split' \
              'R1' 'R1: adapter tests'; do
    table 'R1 | ✅' <<<$'## '"$head"$'\n\n- [x] old'
    want='phases=0 rounds=1 skipped=0' reset
    grep -q 'old' "$P" || { echo "removed: $head"; return 1; }
  done
  table '1 | ✅' <<<$'## Review fixes 1 - tests\n\n- [x] old\n\n## R1 - data loss\n\n- [x] risk'
  want='phases=1 rounds=0 skipped=0' reset
  grep -qx '## Review fixes 1 - tests' "$P"
  grep -qx '## R1 - data loss' "$P"
  table 'R1 | ✅' <<<$'### R1 - data loss\n\n- [x] risk'
  want='phases=0 rounds=1 skipped=0' reset
  [[ "$stderr" == *"no section Review fixes 1"* ]] || { echo "$stderr"; return 1; }
  grep -qx '### R1 - data loss' "$P"
  table 'R1 | ✅' <<<$'## Phase R1 - data loss\n\n- [x] risk\n\n## Review fixes 1\n\n- [x] old'
  want='phases=0 rounds=1 skipped=0' reset
  grep -qx '## Phase R1 - data loss' "$P"
  run grep -c 'old' "$P"
  [ "$output" = 0 ]
}

@test "a row whose id reads Review fixes <n> is round n" {
  titled() {
    table 'Review fixes 1 | ✅' '2 | ✅' <<'MD'
## Phase 2

- [x] two

## Review fixes 1

- [x] old
MD
  }
  titled
  want='phases=1 rounds=1 skipped=0' reset
  run grep -cE 'Review fixes|old' "$P"
  [ "$output" = 0 ] || { cat "$P"; return 1; }
  titled
  want='phases=1 rounds=0 skipped=0' reset --keep-rounds
  grep -qx '| Review fixes 1 | ✅ |' "$P"
  grep -qxF -- '- [x] old' "$P"
  titled
  want='phases=1 rounds=0 skipped=0' reset --phase R1
  grep -qxF -- '- [ ] old' "$P"
}

@test "--keep-rounds edits nothing inside a round's section" {
  table '2 | ✅' 'R1 | ✅' <<'MD'
## Review fixes 1

- [x] old

### Phase 2

- [x] two
ran: x
MD
  want='phases=1 rounds=0 skipped=0' reset --keep-rounds
  [ "$(changes)" = '< | 2 | ✅ |
> | 2 | ⚪ |' ] || { changes; return 1; }
}

@test "reset --phase R1 says which lines of its section it left to another phase" {
  table '2 | ✅' 'R1 | ✅' <<'MD'
## Review fixes 1

- [x] old

### 2. Screen

- [x] two
MD
  want='phases=1 rounds=0 skipped=0' reset --phase R1
  grep -qxF -- '- [x] two' "$P"
  [[ "$stderr" == *"keeps the lines of phase 2"* ]] || { echo "$stderr"; return 1; }
}

# tables <line>...: a plan of these lines, with a copy to compare with
tables() { P="$T/Plan.md" B="$BATS_TEST_TMPDIR/before"; printf '%s\n' "$@" >"$P"; cp "$P" "$B"; }

@test "a table headed Phase goes before one that only has numbers and icons" {
  local head russian
  russian="$(printf '\320\244\320\260\320\267\320\260')"
  # Criteria numbered like phases, above the phases.
  for head in Phase "$russian" Step '# | **Phase**'; do
    tables '| # | Criterion | State |' '|---|---|---|' '| 1 | a | ✅ covered |' '| 2 | b | ✅ covered |' '' \
      "| $head | Status |" '|---|---|---|' '| 1 | a | ✅ |' '| 2 | b | ✅ |'
    [ "$head" = '# | **Phase**' ] || sed -i.bak "s/^| $head | Status |/| $head | What | Status |/" "$P"
    cp "$P" "$B"
    run --separate-stderr "$RT" reset "$P"
    [ "$status" -eq 0 ] || { echo "$head: $stderr"; return 1; }
    [ "$output" = 'phases=2 rounds=0 skipped=0' ] || { echo "$head: $output"; return 1; }
    [ "$(changes)" = '< | 1 | a | ✅ |
< | 2 | b | ✅ |
> | 1 | a | ⚪ |
> | 2 | b | ⚪ |' ] || { echo "$head"; changes; return 1; }
    [ "$stderr" = 'restart-task.sh: the table at line 1 has phase numbers and icons too, not reset: the phases are those of the table at line 6' ] \
      || { echo "$head: $stderr"; return 1; }
  done
  # Phases named by a word, a numbered table below.
  tables '| Phase | What | Status |' '|---|---|---|' '| Setup | a | ✅ |' '| WP1 | b | ✅ |' '' \
    '| # | Check | State |' '|---|---|---|' '| 1 | c | ✅ |' '| 2 | d | ✅ |'
  run --separate-stderr "$RT" reset "$P"
  [ "$status" -eq 0 ]
  grep -qxF '| Setup | a | ⚪ |' "$P"
  grep -qxF '| 1 | c | ✅ |' "$P"
}

@test "a Phase column that is no name of the row, or a table of rounds alone, does not count" {
  tables '| # | Criterion | Phase | State |' '|---|---|---|---|' '| 1 | a | 2 | ✅ covered |' '' \
    '| Phase | What | Status |' '|---|---|---|' '| 1 | a | ✅ |'
  run --separate-stderr "$RT" reset "$P"
  grep -qxF '| 1 | a | 2 | ✅ covered |' "$P"
  grep -qxF '| 1 | a | ⚪ |' "$P"
  tables '| # | What | Status |' '|---|---|---|' '| 1 | a | ✅ |' '' \
    '| Phase | What | Status |' '|---|---|---|' '| R1 | Review fixes 1 | ✅ |'
  run --separate-stderr "$RT" reset "$P"
  [ "$output" = 'phases=1 rounds=0 skipped=0' ] || { echo "$output"; return 1; }
  grep -qxF '| 1 | a | ⚪ |' "$P"
}

@test "phases split over two tables are named before anything is written" {
  tables '| Phase | What | Status |' '|---|---|---|' '| 1 | a | ✅ |' '' \
    '| Phase | What | Status |' '|---|---|---|' '| 2 | b | ✅ |' '' '## Phase 1' '- [x] a' '## Phase 2' '- [x] b'
  run --separate-stderr "$RT" reset "$P" --dry-run
  [ "$status" -eq 0 ]
  [[ "$stderr" == *'the table at line 5 has phase numbers and icons too, not reset'* ]] || { echo "$stderr"; return 1; }
  cmp "$P" "$B"
  run --separate-stderr "$RT" reset "$P" --phase 2
  [ "$status" -eq 2 ]
  [[ "$stderr" == *'no phase 2 in the progress table at line 1'* ]] || { echo "$stderr"; return 1; }
  cmp "$P" "$B"
  run --separate-stderr "$RT" reset "$P" --phase 1
  [ "$status" -eq 0 ]
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}

@test "reopen marks Done.md as a task back in work, reopened reads the mark, close takes it off" {
  is() { run --separate-stderr "$RT" reopened "$T"; [ "$status" -eq 0 ] && [ "$output" = "$1" ] || { echo "want $1, got $status $output $stderr"; return 1; }; }
  printf '# Done\n\n[DONE_COMMIT] = .: 1a2b\n[REVIEW_FIXES] = 2\n' >"$T/Done.md"
  cp "$T/Done.md" "$BATS_TEST_TMPDIR/before.md"
  is false
  for _ in 1 2; do run "$RT" reopen "$T"; [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }; done
  is true
  [ "$(grep -cE '^\[REOPENED\] = [0-9]{4}-[0-9]{2}-[0-9]{2}$' "$T/Done.md")" -eq 1 ]
  grep -qxF '[REVIEW_FIXES] = 2' "$T/Done.md"
  run "$ROOT/scripts/lint-artifact-readability.sh" --words-per-sentence 30 "$T/Done.md"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  for _ in 1 2; do run "$RT" close "$T"; [ "$status" -eq 0 ] || { echo "$output"; return 1; }; done
  is false
  cmp "$T/Done.md" "$BATS_TEST_TMPDIR/before.md"
}

@test "reopen and close leave a task with no Done.md as it is, and the mark in prose is no mark" {
  rm "$T/Done.md"
  for c in reopen close; do run "$RT" "$c" "$T"; [ "$status" -eq 0 ] && [ ! -e "$T/Done.md" ] || { echo "$c: $output"; return 1; }; done
  [ "$("$RT" reopened "$T")" = false ]
  printf 'The line [REOPENED] = 2026-01-01 was here.' >"$T/Done.md"
  [ "$("$RT" reopened "$T")" = false ]
  "$RT" reopen "$T"
  [ "$("$RT" reopened "$T")" = true ]
  run "$RT" reopen "$T/none"
  [ "$status" -eq 2 ]
}

@test "close keeps the mark while a phase is still to do, and names it" {
  plan "$T/Plan.md" ✅ ⚪ ⏭️ 🔵
  "$RT" reopen "$T"
  run --separate-stderr "$RT" close "$T"
  [ "$status" -eq 0 ] && [ "$output" = $'2\n4' ] || { echo "$status $output $stderr"; return 1; }
  [ "$("$RT" reopened "$T")" = true ]
  printf '# Plan\n\n| Phase | What | Status |\n|---|---|---|\n| 1 | work | ✅ |\n| R1 | Review fixes 1 | ⏸️ |\n' >"$T/Plan.md"
  run "$RT" close "$T"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
  [ "$("$RT" reopened "$T")" = false ]
  # A task with no mark is not judged.
  plan "$T/Plan.md" ⚪
  run "$RT" close "$T"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
}
