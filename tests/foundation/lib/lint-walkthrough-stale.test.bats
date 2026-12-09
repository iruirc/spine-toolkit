#!/usr/bin/env bats
# After Done the owner walks ManualChecks.md, records on a device and decides what comes next, and
# all of it lands in the task's records while Walkthrough.md keeps saying the recording is still to
# be taken. --stale is the measurement: a commit of Done.md, ManualChecks.md or Questions.md newer
# than the walkthrough's last commit, or than the [RECORDS_CHECKED] line its refresh wrote.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  LINT="$ROOT/scripts/lint-walkthrough.sh"
  REPO="$BATS_TEST_TMPDIR/work"
  TASK="$REPO/tasks/ACTIVE/001-x"
  mkdir -p "$TASK"
  git -C "$REPO" init -q -b main
  printf '[TASK_TYPE] = FEATURE\n' >"$TASK/Task.md"
  local f
  for f in Walkthrough.md Done.md ManualChecks.md Questions.md; do printf '%s\n' "$f" >"$TASK/$f"; done
  ci "documents" Task.md Walkthrough.md Done.md ManualChecks.md Questions.md
  DOCS="$(short HEAD)"
}

short() { git -C "$REPO" rev-parse --short=7 "$1"; }

# Commits the named files of the task folder, each first changed. $1 the message.
ci() {
  local m="$1" f
  shift
  for f in "$@"; do echo "$m $RANDOM" >>"$TASK/$f"; git -C "$TASK" add -- "$f"; done
  git -C "$REPO" -c user.name=t -c user.email=t@t commit -qm "$m"
}

stale_line() { printf 'Walkthrough.md: stale: %s changed %s after %s (%s)' "$1" "$2" "$3" "$TASK"; }

@test "records and Walkthrough.md in one commit are fresh" {
  run "$LINT" --stale "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

@test "a later ManualChecks.md commit is stale" {
  ci pass ManualChecks.md
  run "$LINT" --stale "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "$(stale_line "$(short HEAD)" ManualChecks.md "$DOCS")" ] || { echo "$output"; return 1; }
}

@test "Done.md and Questions.md count too; one line per commit, newest first" {
  ci decision Questions.md Done.md
  local first; first="$(short HEAD)"
  ci closing Done.md
  run "$LINT" --stale "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "$(stale_line "$(short HEAD)" Done.md "$DOCS")
$(stale_line "$first" 'Done.md, Questions.md' "$DOCS")" ] || { echo "$output"; return 1; }
}

@test "a commit touching none of the records is fresh" {
  ci plan Plan.md
  echo x >"$REPO/code.txt"; git -C "$REPO" add code.txt
  git -C "$REPO" -c user.name=t -c user.email=t@t commit -qm code
  run "$LINT" --stale "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

@test "[RECORDS_CHECKED] at the newest records commit is fresh, a records commit after it is not" {
  ci pass ManualChecks.md
  local pass; pass="$(short HEAD)"
  printf '[RECORDS_CHECKED] = %s\n' "$pass" >>"$TASK/Walkthrough.md"
  run "$LINT" --stale "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
  ci closing Done.md
  run "$LINT" --stale "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "$(stale_line "$(short HEAD)" Done.md "$pass")" ] || { echo "$output"; return 1; }
}

@test "a commit holding a record and Walkthrough.md is checked" {
  ci pass ManualChecks.md
  ci refresh Walkthrough.md Done.md
  run "$LINT" --stale "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

@test "[RECORDS_CHECKED] older than the file's last commit: the file decides" {
  printf '[RECORDS_CHECKED] = %s\n' "$DOCS" >>"$TASK/Walkthrough.md"
  ci pass ManualChecks.md
  ci refresh Walkthrough.md
  local refresh; refresh="$(short HEAD)"
  run "$LINT" --stale "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  ci closing Done.md
  run "$LINT" --stale "$TASK"
  [ "$output" = "$(stale_line "$(short HEAD)" Done.md "$refresh")" ] || { echo "$output"; return 1; }
}

@test "[RECORDS_CHECKED] not in the history is ignored" {
  printf '[RECORDS_CHECKED] = 0123456789abcdef0123456789abcdef01234567\n' >>"$TASK/Walkthrough.md"
  ci refresh Walkthrough.md
  local refresh; refresh="$(short HEAD)"
  ci pass ManualChecks.md
  run "$LINT" --stale "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "$(stale_line "$(short HEAD)" ManualChecks.md "$refresh")" ] || { echo "$output"; return 1; }
}

@test "no Done.md, no Walkthrough.md, an EPIC or a file never committed is not measured" {
  ci pass ManualChecks.md
  git -C "$REPO" rm -q "$TASK/Done.md"
  run "$LINT" --stale "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "no Done.md: $status $output"; return 1; }
  git -C "$REPO" checkout -q HEAD -- "$TASK/Done.md"
  printf '[TASK_TYPE] = EPIC\n' >"$TASK/Task.md"
  run "$LINT" --stale "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "EPIC: $status $output"; return 1; }
  printf '[TASK_TYPE] = FEATURE\n' >"$TASK/Task.md"
  mv "$TASK/Walkthrough.md" "$BATS_TEST_TMPDIR/w"
  run "$LINT" --stale "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "no Walkthrough.md: $status $output"; return 1; }
  local other="$REPO/tasks/ACTIVE/002-y"
  mkdir -p "$other"
  printf '[TASK_TYPE] = FEATURE\n' >"$other/Task.md"; echo w >"$other/Walkthrough.md"; echo d >"$other/Done.md"
  run "$LINT" --stale "$other"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "never committed: $status $output"; return 1; }
}

@test "a folder outside git is 2" {
  local out="$BATS_TEST_TMPDIR/plain/001-x"
  mkdir -p "$out"
  printf '[TASK_TYPE] = FEATURE\n' >"$out/Task.md"; echo w >"$out/Walkthrough.md"; echo d >"$out/Done.md"
  GIT_CEILING_DIRECTORIES="$BATS_TEST_TMPDIR" run "$LINT" --stale "$out"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
}

@test "--stale with --current, --history-only or --style is a usage error" {
  local a
  for a in '--current --stale' '--stale --current' '--history-only --stale' '--stale --history-only' '--style --stale' '--stale --style'; do
    # shellcheck disable=SC2086
    run "$LINT" $a "$TASK"
    [ "$status" -eq 2 ] || { echo "$a: $status $output"; return 1; }
  done
}

@test "the task folder's own repository is read" {
  local proj="$BATS_TEST_TMPDIR/proj"
  mkdir -p "$proj"
  git -C "$proj" init -q -b main
  printf 'work/\n' >"$proj/.gitignore"
  git -C "$proj" add .gitignore
  git -C "$proj" -c user.name=t -c user.email=t@t commit -qm ignore
  mv "$REPO" "$proj/work"
  REPO="$proj/work"; TASK="$REPO/tasks/ACTIVE/001-x"
  ci pass ManualChecks.md
  run "$LINT" --stale "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$output" = "$(stale_line "$(short HEAD)" ManualChecks.md "$DOCS")" ] || { echo "$output"; return 1; }
}

@test "an untracked or ignored task folder is answered without walking the history" {
  local proj="$BATS_TEST_TMPDIR/proj" bin="$BATS_TEST_TMPDIR/bin" real
  mkdir -p "$proj/Tasks/ACTIVE/001-x" "$bin"
  git -C "$proj" init -q -b main
  printf 'Tasks/\n' >"$proj/.gitignore"
  git -C "$proj" add .gitignore
  git -C "$proj" -c user.name=t -c user.email=t@t commit -qm ignore
  cp "$TASK"/*.md "$proj/Tasks/ACTIVE/001-x/"
  real="$(command -v git)"
  printf '#!/bin/sh\necho "$*" >>"%s/calls"\nexec "%s" "$@"\n' "$BATS_TEST_TMPDIR" "$real" >"$bin/git"
  chmod +x "$bin/git"
  PATH="$bin:$PATH" run "$LINT" --stale "$proj/Tasks/ACTIVE/001-x"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
  ! grep -q ' log ' "$BATS_TEST_TMPDIR/calls" || { cat "$BATS_TEST_TMPDIR/calls"; return 1; }
}
