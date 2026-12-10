#!/usr/bin/env bats
# A Validation that ran the project's own repository and never looked at the package next to it
# passed twice and left the red test to Review. This lint is the measurement the validator's own
# word was not: every repository the task touched has a row, and a row's count is the validator's own.

bats_require_minimum_version 1.5.0

# The project every test starts from is built once: the project repository, the package repository
# and the tasks repository, with the base recorded. Each test works on its own copy, because some
# remove Base.md, record again or stop tracking the tasks folder.
setup_file() {
  local ROOT PROJ TASK TR
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  TR="$ROOT/scripts/task-ranges.sh"
  PROJ="$BATS_FILE_TMPDIR/proj"
  TASK="$PROJ/Tasks/ACTIVE/001-x"
  mkdir -p "$TASK/validation-evidence/t" "$PROJ/Packages/Core"
  printf '## Paths\n\n- External packages: /Packages/*\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf 'Packages/\nTasks/\n' >"$PROJ/.gitignore"
  repo "$PROJ" .gitignore
  repo "$PROJ/Packages/Core" core.txt
  repo "$PROJ/Tasks" tasks.txt
  touch "$TASK/validation-evidence/t/app.log" "$TASK/validation-evidence/t/core.log"
  "$TR" record "$TASK"
}

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  LINT="$ROOT/scripts/lint-validation-scope.sh"
  TR="$ROOT/scripts/task-ranges.sh"
  PROJ="$BATS_TEST_TMPDIR/proj"
  TASK="$PROJ/Tasks/ACTIVE/001-x"
  cp -R "$BATS_FILE_TMPDIR/proj" "$PROJ"
}

repo() { git -C "$1" init -q -b main; commit "$1" "$2"; }

commit() { # $1 repository, $2 file inside it: one commit that touches only that file
  echo "$2 $RANDOM" >>"$1/$2"
  git -C "$1" add -- "$2"
  git -C "$1" -c user.name=t -c user.email=t@t commit -qm "$2"
}

track_tasks() { # the tasks folder tracked by the project repository instead of its own
  rm -rf "$PROJ/Tasks/.git"
  printf 'Packages/\n' >"$PROJ/.gitignore"
  commit "$PROJ" .gitignore
}

head7() { git -C "$1" rev-parse --short=7 HEAD; }

# row <repo> <module> <run> <tests> <head> <log>
row() { printf '| %s | %s | changed | %s | %s | %s | %s |\n' "$1" "$2" "$3" "$4" "$5" "$6"; }
# the two rows of a run that is current: the project's and Core's, each at its own HEAD
app_row() { row . App ran 12 "$(head7 "$PROJ")" validation-evidence/t/app.log; }
core_row() { row Packages/Core Core ran 7 "$(head7 "$PROJ/Packages/Core")" validation-evidence/t/core.log; }

# vmd <status> <row>...: a Validation.md with the header, the rows, Not reached and, for PASSED,
# PASSED_WITH_FLAKES, the records the validator writes into the closing block
vmd() {
  local status="$1"
  shift
  {
    printf '[VALIDATION_STATUS] = %s\n\n## Summary\n\nBuilt and ran it.\n\n## Regression set\n\n' "$status"
    printf '| Repository | Module | Why | Run | Tests | HEAD | Log |\n|---|---|---|---|---|---|---|\n'
    printf '%s\n' "$@"
    printf '\nNot reached: none\n'
    if [ "$status" = PASSED ] || [ "$status" = PASSED_WITH_FLAKES ]; then printf '\n'; "$TR" tips "$TASK" --kind validated; fi
  } >"$TASK/Validation.md"
}

finds() { # the lint's output has a finding of this class
  grep -q "^Validation.md: $1:" <<<"$output" || { echo "no $1 finding: $output"; return 1; }
}

@test "a complete record passes" {
  commit "$PROJ" a.txt
  commit "$PROJ/Packages/Core" c.txt
  vmd PASSED "$(app_row)" "$(core_row)"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "a section a fix round appends reaches nothing the lint reads" {
  commit "$PROJ" a.txt
  commit "$PROJ/Packages/Core" c.txt
  vmd PASSED "$(app_row)" "$(core_row)"
  run "$LINT" "$TASK"
  ok_status="$status"; ok_out="$output"
  printf '\n## After review fixes\n\nR1: no code since the last green Validation — task-ranges.sh untouched printed none.\n' >>"$TASK/Validation.md"
  run "$LINT" "$TASK"
  [ "$status|$output" = "$ok_status|$ok_out" ] || { echo "$ok_status|$ok_out"; echo "$status|$output"; return 1; }
  commit "$PROJ" b.txt
  run "$LINT" "$TASK"
  stale_status="$status"; stale_out="$output"
  [ "$stale_status" -eq 1 ] || { echo "$stale_status $stale_out"; return 1; }
  printf '\nR2: no code since the last green Validation — task-ranges.sh untouched printed none.\n' >>"$TASK/Validation.md"
  run "$LINT" "$TASK"
  [ "$status|$output" = "$stale_status|$stale_out" ] || { echo "$stale_status|$stale_out"; echo "$status|$output"; return 1; }
}

@test "no regression set is a section finding" {
  printf '[VALIDATION_STATUS] = FAILED\n\n## Summary\n\nNothing.\n' >"$TASK/Validation.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  finds section
}

@test "a table without the exact header is a section finding" {
  commit "$PROJ" a.txt
  vmd FAILED "$(app_row)"
  sed -i.bak 's/| Why |/| Reason |/' "$TASK/Validation.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  finds section
}

@test "a repository with commits and no row is missing" {
  commit "$PROJ" a.txt
  commit "$PROJ/Packages/Core" c.txt
  vmd FAILED "$(app_row)"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  finds missing
  grep -q 'missing:.*Packages/Core' <<<"$output" || { echo "$output"; return 1; }
  ! grep -q 'missing:.*[( ]\.[ )]' <<<"$output" || { echo "$output"; return 1; }
}

@test "uncommitted work counts as a change" {
  commit "$PROJ" a.txt
  echo more >>"$PROJ/Packages/Core/core.txt"
  vmd FAILED "$(app_row)"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  grep -q 'missing:.*Packages/Core' <<<"$output" || { echo "$output"; return 1; }
}

@test "uncommitted state recorded in the base is not a change of the task" {
  rm "$TASK/Base.md"
  echo local >>"$PROJ/Packages/Core/core.txt"
  "$TR" record "$TASK"
  commit "$PROJ" a.txt
  vmd FAILED "$(app_row)"
  run "$LINT" "$TASK"
  ! grep -q 'missing:.*Packages/Core' <<<"$output" || { echo "$output"; return 1; }
  echo again >>"$PROJ/Packages/Core/core.txt"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  grep -q 'missing:.*Packages/Core' <<<"$output" || { echo "$output"; return 1; }
}

@test "an unknown range still needs a row" {
  rm "$TASK/Base.md"
  git -C "$PROJ/Packages/Core" checkout -q --orphan fresh
  commit "$PROJ/Packages/Core" c.txt
  vmd FAILED "$(app_row)"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  grep -q 'missing:.*Packages/Core' <<<"$output" || { echo "$output"; return 1; }
}

@test "a ran row needs a count and a log" {
  commit "$PROJ" a.txt
  vmd FAILED "$(row . App ran — "$(head7 "$PROJ")" validation-evidence/t/nope.log)"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  finds count
  finds log
}

@test "a log outside the task folder is not a log of the task" {
  commit "$PROJ" a.txt
  : >"$BATS_TEST_TMPDIR/elsewhere.log"
  vmd FAILED "$(row . App ran 12 "$(head7 "$PROJ")" "$BATS_TEST_TMPDIR/elsewhere.log")"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  finds log
}

@test "a ran row behind a code commit is stale" {
  commit "$PROJ" a.txt
  commit "$PROJ/Packages/Core" c.txt
  vmd FAILED "$(app_row)" "$(core_row)"
  commit "$PROJ/Packages/Core" d.txt
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  finds stale
  grep -q 'stale:.*Packages/Core' <<<"$output" || { echo "$output"; return 1; }
}

@test "a ran row whose HEAD is no commit of the repository is stale" {
  commit "$PROJ" a.txt
  vmd FAILED "$(row . App ran 12 deadbee validation-evidence/t/app.log)"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  finds stale
}

@test "a commit only in the tasks folder leaves a ran row current" {
  track_tasks
  commit "$PROJ/Packages/Core" c.txt
  vmd PASSED "$(app_row)" "$(core_row)"
  commit "$PROJ" Tasks/ACTIVE/001-x/Notes.md
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "a wholly carried repository with new commits is a reach line, not a finding" {
  commit "$PROJ" a.txt
  old="$(head7 "$PROJ/Packages/Core")"
  commit "$PROJ/Packages/Core" c.txt
  vmd FAILED "$(app_row)" "$(row Packages/Core Core "carried $old" 7 "$old" validation-evidence/t/core.log)"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  grep -q '^Validation.md: reach:.*Packages/Core' <<<"$output" || { echo "$output"; return 1; }
  ! grep -q 'carried:' <<<"$output" || { echo "$output"; return 1; }
}

@test "a carried row next to a ran row of the same repository passes" {
  commit "$PROJ" a.txt
  old="$(head7 "$PROJ/Packages/Core")"
  commit "$PROJ/Packages/Core" c.txt
  vmd FAILED "$(app_row)" "$(row Packages/Core Storage "carried $old" 7 "$old" validation-evidence/t/core.log)" "$(core_row)"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "modules of one repository carried from two Validations pass while the newest row is current" {
  commit "$PROJ" a.txt
  s1="$(head7 "$PROJ/Packages/Core")"
  commit "$PROJ/Packages/Core" c.txt
  s2="$(head7 "$PROJ/Packages/Core")"
  # V1 ran A and B at s1, V2 ran A at s2 and carried B at s1, a later round touched only the app:
  # V3 runs the app and carries A at s2 and B at s1
  vmd FAILED "$(app_row)" "$(row Packages/Core A "carried $s2" 7 "$s2" validation-evidence/t/core.log)" "$(row Packages/Core B "carried $s1" 3 "$s1" validation-evidence/t/core.log)"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "a repository with no ran row whose every carried row is behind gets a reach line per row" {
  commit "$PROJ" a.txt
  s1="$(head7 "$PROJ/Packages/Core")"
  commit "$PROJ/Packages/Core" c.txt
  s2="$(head7 "$PROJ/Packages/Core")"
  commit "$PROJ/Packages/Core" d.txt
  vmd FAILED "$(app_row)" "$(row Packages/Core A "carried $s2" 7 "$s2" validation-evidence/t/core.log)" "$(row Packages/Core B "carried $s1" 3 "$s1" validation-evidence/t/core.log)"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ "$(grep -c '^Validation.md: reach:' <<<"$output")" -eq 2 ] || { echo "$output"; return 1; }
  grep -qxF "Validation.md: reach: 1 commits after $s2 in Packages/Core, confirm the diff does not reach A (row Packages/Core, A)" <<<"$output" || { echo "$output"; return 1; }
  grep -qxF "Validation.md: reach: 2 commits after $s1 in Packages/Core, confirm the diff does not reach B (row Packages/Core, B)" <<<"$output" || { echo "$output"; return 1; }
}

@test "a phase carry behind HEAD gets a reach line even beside a ran row of its repository" {
  # one repository: phase 1 ran Core whole, phase 2 committed elsewhere in it, and Validation ran
  # another module and carried Core from phase 1
  commit "$PROJ" core.txt
  s1="$(head7 "$PROJ")"
  commit "$PROJ" app.txt
  vmd FAILED "$(app_row)" "$(row . Core "carried $s1 (phase 1)" 7 "$s1" validation-evidence/t/core.log)"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ "$output" = "Validation.md: reach: 1 commits after $s1 in ., confirm the diff does not reach Core (row ., Core)" ] || { echo "$output"; return 1; }
}

@test "a validation carry behind HEAD beside a ran row of its repository gets no reach line" {
  commit "$PROJ" core.txt
  s1="$(head7 "$PROJ")"
  commit "$PROJ" app.txt
  vmd FAILED "$(app_row)" "$(row . Core "carried $s1 (validation)" 7 "$s1" validation-evidence/t/core.log)" "$(row . Lib "carried $s1" 3 "$s1" validation-evidence/t/core.log)"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "carried rows name their source" {
  commit "$PROJ" a.txt
  old="$(head7 "$PROJ/Packages/Core")"
  vmd PASSED "$(app_row)" "$(row Packages/Core A "carried $old (phase 1)" 7 "$old" validation-evidence/t/core.log)" "$(row Packages/Core B "carried $old (validation)" 3 "$old" validation-evidence/t/core.log)"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "a reach line next to a finding keeps exit 1" {
  commit "$PROJ" a.txt
  old="$(head7 "$PROJ/Packages/Core")"
  commit "$PROJ/Packages/Core" c.txt
  vmd FAILED "$(row . App ran — "$(head7 "$PROJ")" validation-evidence/t/app.log)" "$(row Packages/Core Core "carried $old (validation)" 7 "$old" validation-evidence/t/core.log)"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  finds count
  finds reach
}

@test "a carried repository nothing changed in after its sha passes" {
  commit "$PROJ" a.txt
  old="$(head7 "$PROJ/Packages/Core")"
  vmd FAILED "$(app_row)" "$(row Packages/Core Core "carried $old" 7 "$old" validation-evidence/t/core.log)"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "a carried sha off the history is a finding" {
  commit "$PROJ" a.txt
  vmd FAILED "$(app_row)" "$(row Packages/Core Core "carried deadbee" 7 deadbee validation-evidence/t/core.log)"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  grep -q 'carried:.*deadbee' <<<"$output" || { echo "$output"; return 1; }
}

@test "a carried sha off the history is a finding whatever its source" {
  commit "$PROJ" a.txt
  vmd FAILED "$(app_row)" "$(row Packages/Core Core "carried deadbee (phase 2)" 7 deadbee validation-evidence/t/core.log)"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  grep -q 'carried:.*deadbee' <<<"$output" || { echo "$output"; return 1; }
}

@test "PASSED without validated records is a record finding" {
  commit "$PROJ" a.txt
  commit "$PROJ/Packages/Core" c.txt
  vmd FAILED "$(app_row)" "$(core_row)"
  sed -i.bak 's/FAILED/PASSED/' "$TASK/Validation.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  finds record
  vmd FAILED "$(app_row)" "$(core_row)"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  ! grep -q 'record:' <<<"$output" || { echo "$output"; return 1; }
}

@test "PASSED_WITH_FLAKES without validated records is a record finding" {
  commit "$PROJ" a.txt
  commit "$PROJ/Packages/Core" c.txt
  vmd FAILED "$(app_row)" "$(core_row)"
  sed -i.bak 's/FAILED/PASSED_WITH_FLAKES/' "$TASK/Validation.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  finds record
  vmd PASSED_WITH_FLAKES "$(app_row)" "$(core_row)"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "a PASSED record that lacks one repository of the table names it" {
  commit "$PROJ" a.txt
  commit "$PROJ/Packages/Core" c.txt
  vmd PASSED "$(app_row)" "$(core_row)"
  grep -v '^\[VALIDATED_COMMIT\] = Packages/Core: ' "$TASK/Validation.md" >"$TASK/V2.md"
  mv "$TASK/V2.md" "$TASK/Validation.md"
  grep -q '^\[VALIDATED_COMMIT\] = \.: ' "$TASK/Validation.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  grep -q 'record:.*Packages/Core' <<<"$output" || { echo "$output"; return 1; }
}

@test "a single-module project passes with one row" {
  printf '## Paths\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  rm -rf "$PROJ/Packages" "$TASK/Base.md"
  "$TR" record "$TASK"
  commit "$PROJ" a.txt
  vmd PASSED "$(row . — ran 12 "$(head7 "$PROJ")" validation-evidence/t/app.log)"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "a row naming a repository the task does not have is a section finding, not a crash" {
  commit "$PROJ" a.txt
  vmd FAILED "$(app_row)" "$(row Packages/Nope Nope ran 1 deadbee validation-evidence/t/core.log)"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  finds section
}

@test "no Validation.md is nothing to measure" {
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "a repository git cannot read stops the lint with exit 2" {
  commit "$PROJ" a.txt
  vmd FAILED "$(app_row)"
  printf 'not an index' >"$PROJ/Packages/Core/.git/index"
  run "$LINT" "$TASK"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
}

@test "usage: a task directory and nothing else" {
  run "$LINT"
  [ "$status" -eq 2 ]
  run "$LINT" "$TASK/nope"
  [ "$status" -eq 2 ]
}

@test "a cell wrapped in backticks reads as its plain value" {
  commit "$PROJ" a.txt
  commit "$PROJ/Packages/Core" c.txt
  vmd PASSED "$(row . App ran 12 "\`$(head7 "$PROJ")\`" '`validation-evidence/t/app.log`')" "$(core_row)"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
  vmd PASSED "$(app_row)" "$(row Packages/Core Core "carried \`$(head7 "$PROJ/Packages/Core")\`" 7 "$(head7 "$PROJ/Packages/Core")" validation-evidence/t/core.log)"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

# A change that reaches no module — a .gitignore, documentation — has an empty regression set: the
# repository gets one none row, which covers it, and the lint leaves the graph to Review in a reach line.
# none_row <repo> <head> [module] [why] [tests] [log]
none_row() { printf '| %s | %s | %s | none | %s | %s | %s |\n' "$1" "${3:-—}" "${4:-no module reached}" "${5:-0}" "$2" "${6:-—}"; }
core7() { head7 "$PROJ/Packages/Core"; }

@test "a none row covers a repository whose change reaches no module" {
  commit "$PROJ" a.txt
  commit "$PROJ/Packages/Core" c.txt
  vmd PASSED "$(app_row)" "$(none_row Packages/Core "$(core7)")"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "Validation.md: reach: 1 commits in Packages/Core since base, confirm the diff reaches no module (row Packages/Core)" ] \
    || { echo "$output"; return 1; }
}

@test "a none row may be code-formatted and use a hyphen for the dash" {
  commit "$PROJ" a.txt
  commit "$PROJ/Packages/Core" c.txt
  vmd PASSED "$(app_row)" "| Packages/Core | - | \`no module reached\` | \`none\` | \`0\` | \`$(core7)\` | - |"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  ! grep -q 'missing:' <<<"$output" || { echo "$output"; return 1; }
}

@test "a none row with a module, a count, a log or another Why is a section finding" {
  commit "$PROJ" a.txt
  commit "$PROJ/Packages/Core" c.txt
  for bad in "$(none_row Packages/Core "$(core7)" Core)" \
             "$(none_row Packages/Core "$(core7)" — 'no module reached' 3)" \
             "$(none_row Packages/Core "$(core7)" — 'no module reached' 0 validation-evidence/t/core.log)" \
             "$(none_row Packages/Core "$(core7)" — changed)"; do
    vmd FAILED "$(app_row)" "$bad"
    run "$LINT" "$TASK"
    [ "$status" -eq 1 ] || { echo "$bad -> $status $output"; return 1; }
    finds section || { echo "$bad"; return 1; }
  done
}

@test "a none row next to another row of its repository is a section finding" {
  commit "$PROJ" a.txt
  commit "$PROJ/Packages/Core" c.txt
  for other in "$(core_row)" \
               "$(row Packages/Core Core "carried $(core7) (validation)" 7 "$(core7)" validation-evidence/t/core.log)" \
               "$(none_row Packages/Core "$(core7)")"; do
    vmd FAILED "$(app_row)" "$(none_row Packages/Core "$(core7)")" "$other"
    run "$LINT" "$TASK"
    [ "$status" -eq 1 ] || { echo "$other -> $status $output"; return 1; }
    grep -qF 'none is the only row of its repository' <<<"$output" || { echo "$other -> $output"; return 1; }
  done
}

@test "a none row whose HEAD has later commits is a stale finding" {
  commit "$PROJ" a.txt
  commit "$PROJ/Packages/Core" c.txt
  vmd FAILED "$(app_row)" "$(none_row Packages/Core "$(core7)")"
  commit "$PROJ/Packages/Core" d.txt
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  finds stale
}

@test "a passed Validation with no record for the none repository is a record finding" {
  commit "$PROJ" a.txt
  commit "$PROJ/Packages/Core" c.txt
  vmd PASSED "$(app_row)" "$(none_row Packages/Core "$(core7)")"
  grep -v '^\[VALIDATED_COMMIT\] = Packages/Core:' "$TASK/Validation.md" >"$BATS_TEST_TMPDIR/v.md"
  mv "$BATS_TEST_TMPDIR/v.md" "$TASK/Validation.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  finds record
}

@test "a failed Validation with a none row needs no record" {
  commit "$PROJ" a.txt
  commit "$PROJ/Packages/Core" c.txt
  vmd FAILED "$(app_row)" "$(none_row Packages/Core "$(core7)")"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "the project itself may have a none row" {
  commit "$PROJ" .gitignore
  vmd PASSED "$(none_row . "$(head7 "$PROJ")")"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "Validation.md: reach: 1 commits in . since base, confirm the diff reaches no module (row .)" ] || { echo "$output"; return 1; }
}

@test "a none row on a base that cannot be measured names its state, not a count" {
  rm "$TASK/Base.md"
  git -C "$PROJ/Packages/Core" checkout -q --orphan fresh
  commit "$PROJ/Packages/Core" c.txt
  vmd FAILED "$(app_row)" "$(none_row Packages/Core "$(core7)")"
  run "$LINT" "$TASK"
  ! grep -q 'None' <<<"$output" || { echo "$output"; return 1; }
  grep -qx 'Validation.md: reach: base unknown in Packages/Core, confirm the diff reaches no module (row Packages/Core)' <<<"$output" \
    || { echo "$output"; return 1; }
}

@test "one task-ranges call per run" {
  commit "$PROJ" a.txt
  commit "$PROJ/Packages/Core" c.txt
  cp -R "$ROOT/scripts" "$BATS_TEST_TMPDIR/s"
  printf '#!/usr/bin/env bash\necho "$*" >>"%s"\nexec "%s" "$@"\n' "$BATS_TEST_TMPDIR/calls.log" "$ROOT/scripts/task-ranges.sh" \
    >"$BATS_TEST_TMPDIR/s/task-ranges.sh"
  # Core's row names a HEAD that is not Core's: one finding, read from the same batch.
  vmd FAILED "$(app_row)" "$(row Packages/Core Core ran 7 "$(head7 "$PROJ")" validation-evidence/t/core.log)" "$(row Packages/Core Extra "carried $(head7 "$PROJ/Packages/Core")" — — —)"
  run "$BATS_TEST_TMPDIR/s/lint-validation-scope.sh" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  grep -q '^Validation.md: stale: HEAD [0-9a-f]* is not in the history of Packages/Core (row Packages/Core, Core)$' <<<"$output" || { echo "$output"; return 1; }
  [ "$(wc -l <"$BATS_TEST_TMPDIR/calls.log" | tr -d ' ')" = 1 ] || { cat "$BATS_TEST_TMPDIR/calls.log"; return 1; }
}

@test "a foreign repository's row with a sha HEAD is only a section finding" {
  commit "$PROJ" a.txt
  commit "$PROJ/Packages/Core" c.txt
  vmd FAILED "$(app_row)" "$(core_row)" "$(row nope — ran 1 "$(head7 "$PROJ")" validation-evidence/t/core.log)"
  run --separate-stderr "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$(grep -c nope <<<"$output")" = 1 ] || { echo "$output"; return 1; }
  grep -qx 'Validation.md: section: nope is not a repository of the task (row nope)' <<<"$output" || { echo "$output"; return 1; }
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}
