#!/usr/bin/env bats
# When the owner closes a task whose Review is not APPROVED, Done.md carries a `## Open review findings`
# section that names every finding still open. scripts/done-open-findings.sh checks that section: it
# prints one line per gap (`missing section`, or `missing <id>` in argument order) and exits 1; it exits
# 0 and prints nothing when every id is named; it exits 2 when the file is absent or no argument is given.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  DOF="$ROOT/scripts/done-open-findings.sh"
  DONE="$BATS_TEST_TMPDIR/Done.md"
}

# done_md <line>... — writes the lines to Done.md, one per line
done_md() {
  printf '%s\n' "$@" >"$DONE"
}

@test "every id in the section passes silently" {
  done_md '# Done' '## Summary' 'text' '## Open review findings' '- M2: left open' '- D2: left open' '## Notes' 'x'
  run bash "$DOF" "$DONE" M2 D2
  [ "$status" -eq 0 ]
  [ "$output" = "" ]
}

@test "no section names the section only" {
  done_md '# Done' '## Summary' 'M2 is mentioned here'
  run bash "$DOF" "$DONE" M2
  [ "$status" -eq 1 ]
  [ "$output" = "missing section" ]
}

@test "an id outside the section is missing" {
  done_md '# Done' '## Summary' 'M2 is mentioned here' '## Open review findings' '- nothing' '## Notes' 'M2 again'
  run bash "$DOF" "$DONE" M2
  [ "$status" -eq 1 ]
  [ "$output" = "missing M2" ]
}

@test "a longer id does not count" {
  done_md '# Done' '## Open review findings' '- M21: left open'
  run bash "$DOF" "$DONE" M2
  [ "$status" -eq 1 ]
  [ "$output" = "missing M2" ]
}

@test "gaps come in argument order" {
  done_md '# Done' '## Open review findings' '- D2: left open'
  run bash "$DOF" "$DONE" M2 D2 m1
  [ "$status" -eq 1 ]
  [ "$output" = $'missing M2\nmissing m1' ]
}

@test "the section at the end of the file counts" {
  done_md '# Done' '## Open review findings' '- M2: left open'
  run bash "$DOF" "$DONE" M2
  [ "$status" -eq 0 ]
  [ "$output" = "" ]
}

@test "no id and the section present passes" {
  done_md '# Done' '## Open review findings' '- none'
  run bash "$DOF" "$DONE"
  [ "$status" -eq 0 ]
  [ "$output" = "" ]
}

@test "a missing file is exit 2" {
  run --separate-stderr bash "$DOF" "$BATS_TEST_TMPDIR/absent.md" M2
  [ "$status" -eq 2 ]
  [ "$output" = "" ]
  grep -qF -- "$BATS_TEST_TMPDIR/absent.md" <<<"$stderr"
}

@test "no argument is exit 2" {
  run --separate-stderr bash "$DOF"
  [ "$status" -eq 2 ]
  [ -n "$stderr" ]
}
