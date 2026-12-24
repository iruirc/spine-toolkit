#!/usr/bin/env bats
# changed: sweep workflows
# scripts/restart-task.sh: `archive` takes the documents of the stages a restart runs again out of
# the task folder into _archive/, and `landed` says whether any phase of the task was ever done.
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
