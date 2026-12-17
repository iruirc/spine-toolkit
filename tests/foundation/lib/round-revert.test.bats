#!/usr/bin/env bats
# scripts/round-revert.sh undoes a fix round's code in every repository or in none, and finds the
# last green Validation. A half-undone round leaves the repositories out of step with each other.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  RR="$ROOT/scripts/round-revert.sh"
  TR="$ROOT/scripts/task-ranges.sh"
  PROJ="$BATS_TEST_TMPDIR/proj"
  TASK="$PROJ/Tasks/ACTIVE/001-x"
  mkdir -p "$TASK" "$PROJ/Packages/Core"
  printf '## Paths\n\n- External packages: /Packages/*\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  # The tasks folder is tracked by the project repository: it is not ignored.
  printf 'Packages/\n' >"$PROJ/.gitignore"
  repo "$PROJ" app.txt
  git -C "$PROJ" add .gitignore CLAUDE-spine-toolkit.md
  git -C "$PROJ" -c user.name=t -c user.email=t@t commit -qm ignore
  repo "$PROJ/Packages/Core" core.txt
  "$TR" tips "$TASK" --kind reviewed >"$TASK/Review.md"
  P0="$(git -C "$PROJ" rev-parse HEAD)"
  C0="$(git -C "$PROJ/Packages/Core" rev-parse HEAD)"
}

repo() { git -C "$1" init -q -b main; commit "$1" "$2"; }

commit() { # $1 repository, $2 file inside it: one commit that touches only that file
  mkdir -p "$(dirname "$1/$2")"
  echo "$2 $RANDOM" >>"$1/$2"
  git -C "$1" add -- "$2"
  git -C "$1" -c user.name=t -c user.email=t@t commit -qm "$2"
}

head_of() { git -C "$1" rev-parse HEAD; }

@test "check prints the round's range per repository" {
  commit "$PROJ" app.txt
  commit "$PROJ/Packages/Core" core.txt
  run "$RR" check "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(wc -l <<<"$output" | tr -d ' ')" -eq 2 ] || { echo "$output"; return 1; }
  grep -qxF ". $P0..HEAD" <<<"$output" || { echo "$output"; return 1; }
  grep -qxF "Packages/Core $C0..HEAD" <<<"$output" || { echo "$output"; return 1; }
}

@test "apply undoes the round's code in every repository" {
  commit "$PROJ" app.txt
  commit "$PROJ" app.txt
  commit "$PROJ/Packages/Core" core.txt
  run "$RR" apply "$TASK" -m "fix: undo"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(git -C "$PROJ" show "$P0:app.txt")" = "$(cat "$PROJ/app.txt")" ]
  [ "$(git -C "$PROJ/Packages/Core" show "$C0:core.txt")" = "$(cat "$PROJ/Packages/Core/core.txt")" ]
  [ "$(git -C "$PROJ" log -1 --format=%s)" = "fix: undo" ]
  [ "$(git -C "$PROJ/Packages/Core" log -1 --format=%s)" = "fix: undo" ]
  [ "$(grep -cE '^[^ ]+: [0-9a-f]{40}$' <<<"$output")" -eq 2 ] || { echo "$output"; return 1; }
  grep -qxF ".: $(head_of "$PROJ")" <<<"$output" || { echo "$output"; return 1; }
  grep -qxF "Packages/Core: $(head_of "$PROJ/Packages/Core")" <<<"$output" || { echo "$output"; return 1; }
}

@test "apply keeps the task documents the round committed" {
  commit "$PROJ" app.txt
  commit "$PROJ" Tasks/ACTIVE/001-x/Plan.md
  commit "$PROJ/Packages/Core" core.txt
  plan="$(cat "$TASK/Plan.md")"
  run "$RR" apply "$TASK" -m "fix: undo"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(cat "$TASK/Plan.md")" = "$plan" ]
  [ -n "$plan" ]
  [ "$(git -C "$PROJ" show "$P0:app.txt")" = "$(cat "$PROJ/app.txt")" ]
  git -C "$PROJ" cat-file -e HEAD:Tasks/ACTIVE/001-x/Plan.md
}

@test "a repository the round did not touch is left alone" {
  commit "$PROJ/Packages/Core" core.txt
  run "$RR" apply "$TASK" -m "fix: undo"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(wc -l <<<"$output" | tr -d ' ')" -eq 1 ] || { echo "$output"; return 1; }
  [ "$(head_of "$PROJ")" = "$P0" ]
}

@test "uncommitted code refuses the revert and changes nothing" {
  commit "$PROJ" app.txt
  commit "$PROJ/Packages/Core" core.txt
  echo dirt >>"$PROJ/Packages/Core/core.txt"
  p="$(head_of "$PROJ")"
  c="$(head_of "$PROJ/Packages/Core")"
  run "$RR" apply "$TASK" -m "fix: undo"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  grep -qF "dirty Packages/Core" <<<"$output" || { echo "$output"; return 1; }
  [ "$(head_of "$PROJ")" = "$p" ]
  [ "$(head_of "$PROJ/Packages/Core")" = "$c" ]
}

@test "a rewritten history refuses the revert" {
  commit "$PROJ" app.txt
  # Amending the recorded commit leaves its sha outside the history of HEAD.
  git -C "$PROJ/Packages/Core" -c user.name=t -c user.email=t@t commit -q --amend -m rewritten
  commit "$PROJ/Packages/Core" core.txt
  p="$(head_of "$PROJ")"
  run "$RR" apply "$TASK" -m "fix: undo"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  grep -qF "rewritten Packages/Core" <<<"$output" || { echo "$output"; return 1; }
  [ "$(head_of "$PROJ")" = "$p" ]
}

@test "green picks the newest passing archive" {
  mkdir -p "$TASK/_archive"
  printf '[VALIDATION_STATUS] = PASSED\n' >"$TASK/_archive/Validation-2026-12-01T100000.md"
  printf '[VALIDATION_STATUS] = FAILED\n' >"$TASK/_archive/Validation-2026-12-02T100000.md"
  printf '[VALIDATION_STATUS] = PASSED_WITH_FLAKES\n' >"$TASK/_archive/Validation-2026-11-30T100000.md"
  run "$RR" green "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(cd "$TASK" && pwd -P)/_archive/Validation-2026-12-01T100000.md" ] || { echo "$output"; return 1; }
  rm "$TASK/_archive/Validation-2026-12-01T100000.md" "$TASK/_archive/Validation-2026-11-30T100000.md"
  run "$RR" green "$TASK"
  [ "$status" -eq 1 ]
  [ -z "$output" ]
}

@test "usage errors exit 2" {
  run "$RR"
  [ "$status" -eq 2 ]
  run "$RR" bogus "$TASK"
  [ "$status" -eq 2 ]
  run "$RR" apply "$TASK"
  [ "$status" -eq 2 ]
  run "$RR" check "$BATS_TEST_TMPDIR/missing"
  [ "$status" -eq 2 ]
}
