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
  while IFS='|' read -r profile from want; do
    fresh
    run --separate-stderr "$RT" archive "$T" --profile "$profile" --from "$from"
    [ "$status" -eq 0 ] || { echo "$profile $from: $stderr"; return 1; }
    [ "$(moved)" = "$want " ] || { echo "$profile $from: $(moved)"; return 1; }
    for f in $want; do [ ! -e "$T/$f.md" ] || { echo "$profile $from: $f.md is still there"; return 1; }; done
    for f in Task Questions Base Docs ManualChecks Walkthrough; do [ -f "$T/$f.md" ] || { echo "$f is gone"; return 1; }; done
  done <<'ROWS'
FEATURE|Research|Done Plan Research Review Validation
FEATURE|Plan|Done Plan Review Validation
FEATURE|Validation|Done Review Validation
BUG|Reproduce|Done Plan Reproduce Research Review Validation
BUG|Diagnose|Done Plan Research Review Validation
QUICK|Edit|Done Plan Review Validation
RESEARCH|Review|Done Review
EPIC|Acceptance|Done Validation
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
  while IFS='|' read -r profile from; do
    fresh
    cp "$T/Plan.md" "$BATS_TEST_TMPDIR/plan"
    run --separate-stderr "$RT" archive "$T" --profile "$profile" --from "$from"
    [ "$status" -eq 0 ] || { echo "$profile $from: $stderr"; return 1; }
    cmp "$T/Plan.md" "$BATS_TEST_TMPDIR/plan" || { echo "$profile $from: Plan.md"; return 1; }
    copy=("$T"/_archive/Plan-*.md)
    cmp "${copy[0]}" "$BATS_TEST_TMPDIR/plan" || { echo "$profile $from: no copy"; return 1; }
    [[ "$output" == *"/_archive/$(basename "${copy[0]}")"* ]] || { echo "$profile $from: $output"; return 1; }
  done <<'ROWS'
FEATURE|Execute
BUG|Fix
REFACTOR|Refactor
TEST|Write
EPIC|Execute
ROWS
}

@test "a missing document is skipped and an existing copy is never overwritten" {
  rm "$T/Done.md"
  mkdir "$T/_archive"
  local stamp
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
