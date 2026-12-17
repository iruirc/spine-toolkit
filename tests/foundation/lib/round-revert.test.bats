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

commit() { # $1 repository, $2 file inside it: one commit that holds only that file, whatever else is staged
  mkdir -p "$(dirname "$1/$2")"
  echo "$2 $RANDOM" >>"$1/$2"
  git -C "$1" add -- "$2"
  git -C "$1" -c user.name=t -c user.email=t@t commit -qm "$2" -- "$2"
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

@test "uncommitted work the base held does not refuse the revert" {
  # An environment the project keeps uncommitted: a staged edit and an untracked file, held by the base.
  echo "# env" >>"$PROJ/.gitignore"
  git -C "$PROJ" add .gitignore
  echo env >"$PROJ/env.local"
  "$TR" record "$TASK"
  grep -q '^\[BASE_DIRTY\] = \.: ' "$TASK/Base.md"
  commit "$PROJ" app.txt
  commit "$PROJ/Packages/Core" core.txt
  run "$RR" apply "$TASK" -m "fix: undo"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(git -C "$PROJ" show "$P0:app.txt")" = "$(cat "$PROJ/app.txt")" ]
  [ "$(git -C "$PROJ" log -1 --format=%s)" = "fix: undo" ]
  [ "$(git -C "$PROJ" show --name-only --format= HEAD)" = "app.txt" ] || { git -C "$PROJ" show --stat HEAD; return 1; }
  [ "$(git -C "$PROJ" status --porcelain -- .gitignore env.local)" = "$(printf 'M  .gitignore\n?? env.local')" ]
  [ "$(cat "$PROJ/env.local")" = env ]
}

@test "a revert of deleted, added, renamed and modified files restores the reviewed tree and leaves the environment" {
  commit "$PROJ" del.txt
  commit "$PROJ" ren.txt
  commit "$PROJ" mod.txt
  "$TR" tips "$TASK" --kind reviewed >"$TASK/Review.md"
  reviewed="$(head_of "$PROJ")"
  echo "# env" >>"$PROJ/.gitignore"
  git -C "$PROJ" add .gitignore
  echo env >"$PROJ/env.local"
  "$TR" record "$TASK"
  git -C "$PROJ" rm -q del.txt
  echo added >"$PROJ/new.txt"
  git -C "$PROJ" add new.txt
  git -C "$PROJ" mv ren.txt ren2.txt
  echo changed >>"$PROJ/mod.txt"
  git -C "$PROJ" add mod.txt
  git -C "$PROJ" -c user.name=t -c user.email=t@t commit -qm round -- del.txt new.txt ren.txt ren2.txt mod.txt
  commit "$PROJ/Packages/Core" core.txt
  run "$RR" apply "$TASK" -m "fix: undo"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  git -C "$PROJ" diff --quiet "$reviewed" HEAD -- . ':(exclude)Tasks' || { git -C "$PROJ" diff --stat "$reviewed" HEAD; return 1; }
  [ -f "$PROJ/del.txt" ] && [ -f "$PROJ/ren.txt" ] && [ ! -e "$PROJ/new.txt" ] && [ ! -e "$PROJ/ren2.txt" ]
  [ "$(git -C "$PROJ" log -1 --format=%s)" = "fix: undo" ]
  [ -z "$(git -C "$PROJ" show --name-only --format= HEAD | grep -E 'gitignore|env.local')" ]
  [ "$(git -C "$PROJ" status --porcelain -- .gitignore env.local)" = "$(printf 'M  .gitignore\n?? env.local')" ]
  [ "$(cat "$PROJ/env.local")" = env ]
}

@test "uncommitted work in a file the revert touches refuses it" {
  echo env >>"$PROJ/app.txt"
  cp "$PROJ/app.txt" "$BATS_TEST_TMPDIR/held"
  "$TR" record "$TASK"
  git -C "$PROJ" checkout -q -- app.txt
  commit "$PROJ" app.txt
  commit "$PROJ/Packages/Core" core.txt
  # The base held this edit of app.txt (same content as when recorded), but the round changed that file too.
  cp "$BATS_TEST_TMPDIR/held" "$PROJ/app.txt"
  [ -z "$("$TR" dirty "$TASK")" ]
  p="$(head_of "$PROJ")"
  c="$(head_of "$PROJ/Packages/Core")"
  run "$RR" apply "$TASK" -m "fix: undo"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ "$output" = "dirty ." ] || { echo "$output"; return 1; }
  [ "$(head_of "$PROJ")" = "$p" ]
  [ "$(head_of "$PROJ/Packages/Core")" = "$c" ]
  cmp -s "$PROJ/app.txt" "$BATS_TEST_TMPDIR/held"
}

@test "uncommitted work the base held, changed since, refuses the revert" {
  echo env >"$PROJ/env.local"
  "$TR" record "$TASK"
  commit "$PROJ" app.txt
  echo more >>"$PROJ/env.local"
  p="$(head_of "$PROJ")"
  run "$RR" apply "$TASK" -m "fix: undo"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ "$output" = "dirty ." ] || { echo "$output"; return 1; }
  [ "$(head_of "$PROJ")" = "$p" ]
}

@test "a repository with no [REVIEWED_COMMIT] record is unknown and nothing changes" {
  commit "$PROJ" app.txt
  commit "$PROJ/Packages/Core" core.txt
  grep -v 'Packages/Core' "$TASK/Review.md" >"$TASK/Review.tmp"
  mv "$TASK/Review.tmp" "$TASK/Review.md"
  p="$(head_of "$PROJ")"
  c="$(head_of "$PROJ/Packages/Core")"
  app="$(cat "$PROJ/app.txt")"
  run "$RR" check "$TASK"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ "$output" = "unknown Packages/Core" ] || { echo "$output"; return 1; }
  run "$RR" apply "$TASK" -m "fix: undo"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ "$output" = "unknown Packages/Core" ] || { echo "$output"; return 1; }
  [ "$(head_of "$PROJ")" = "$p" ]
  [ "$(head_of "$PROJ/Packages/Core")" = "$c" ]
  [ "$(cat "$PROJ/app.txt")" = "$app" ]
  [ -z "$(git -C "$PROJ" status --porcelain --untracked-files=all -- . ':(exclude)Tasks')" ]
  # green refuses too: with no reviewed sha for a repository no copy can be compared with it.
  copy Validation-2026-12-01T100000.md PASSED
  run "$RR" green "$TASK"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ -z "$output" ]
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

hook() { # $1 repository, $2 script body: a pre-commit hook that runs it and fails the commit
  git -C "$1" config core.hooksPath .git/hooks
  mkdir -p "$1/.git/hooks"
  printf '#!/bin/sh\n%s\nexit 1\n' "$2" >"$1/.git/hooks/pre-commit"
  chmod +x "$1/.git/hooks/pre-commit"
}

@test "a failed commit in a later repository rolls back the earlier ones" {
  commit "$PROJ" app.txt
  commit "$PROJ" Tasks/ACTIVE/001-x/Plan.md
  commit "$PROJ/Packages/Core" core.txt
  hook "$PROJ/Packages/Core" ':'
  p="$(head_of "$PROJ")"
  c="$(head_of "$PROJ/Packages/Core")"
  app="$(cat "$PROJ/app.txt")"
  plan="$(cat "$TASK/Plan.md")"
  run "$RR" apply "$TASK" -m "fix: undo"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  grep -qxF "apply-failed Packages/Core" <<<"$output" || { echo "$output"; return 1; }
  ! grep -q rollback-failed <<<"$output"
  [ "$(head_of "$PROJ")" = "$p" ]
  [ "$(head_of "$PROJ/Packages/Core")" = "$c" ]
  [ "$(cat "$PROJ/app.txt")" = "$app" ]
  [ "$(cat "$TASK/Plan.md")" = "$plan" ]
  [ -z "$(git -C "$PROJ" status --porcelain -- app.txt)" ]
  [ -z "$(git -C "$PROJ/Packages/Core" status --porcelain)" ]
}

@test "a rollback that fails names the repository left reverted" {
  commit "$PROJ" app.txt
  commit "$PROJ/Packages/Core" core.txt
  # The hook fails the commit in Core and edits a file the revert of the project changed.
  hook "$PROJ/Packages/Core" "echo late >>'$PROJ/app.txt'"
  c="$(head_of "$PROJ/Packages/Core")"
  run "$RR" apply "$TASK" -m "fix: undo"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  grep -qxF "apply-failed Packages/Core" <<<"$output" || { echo "$output"; return 1; }
  grep -qxF "rollback-failed ." <<<"$output" || { echo "$output"; return 1; }
  [ "$(head_of "$PROJ/Packages/Core")" = "$c" ]
}

@test "apply commits only the revert, not task documents someone staged" {
  commit "$PROJ" app.txt
  echo notes >>"$TASK/Notes.md"
  git -C "$PROJ" add Tasks/ACTIVE/001-x/Notes.md
  run "$RR" apply "$TASK" -m "fix: undo"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -z "$(git -C "$PROJ" show --name-only --format= HEAD | grep Notes.md)" ]
  [ "$(git -C "$PROJ" status --porcelain -- Tasks/ACTIVE/001-x/Notes.md)" = "A  Tasks/ACTIVE/001-x/Notes.md" ]
}

copy() { # $1 archive name, $2 status: a Validation copy whose records are where the repositories stand now
  mkdir -p "$TASK/_archive"
  { printf '[VALIDATION_STATUS] = %s\n\n' "$2"; "$TR" tips "$TASK" --kind validated; } >"$TASK/_archive/$1"
}

@test "green picks the newest passing archive" {
  copy Validation-2026-12-01T100000.md PASSED
  copy Validation-2026-12-02T100000.md FAILED
  copy Validation-2026-11-30T100000.md PASSED_WITH_FLAKES
  run "$RR" green "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(cd "$TASK" && pwd -P)/_archive/Validation-2026-12-01T100000.md" ] || { echo "$output"; return 1; }
  rm "$TASK/_archive/Validation-2026-12-01T100000.md" "$TASK/_archive/Validation-2026-11-30T100000.md"
  run "$RR" green "$TASK"
  [ "$status" -eq 1 ]
  [ -z "$output" ]
}

@test "green passes over a copy that checked other code than the reviewed" {
  copy Validation-2026-12-01T100000.md PASSED
  # Task documents committed after it do not make the code another.
  commit "$PROJ" Tasks/ACTIVE/001-x/Plan.md
  copy Validation-2026-12-02T100000.md PASSED
  # A copy from after a commit of code checked code the revert does not put back.
  commit "$PROJ/Packages/Core" core.txt
  copy Validation-2026-12-03T100000.md PASSED
  run "$RR" green "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$(cd "$TASK" && pwd -P)/_archive/Validation-2026-12-02T100000.md" ] || { echo "$output"; return 1; }
  # A copy with no record for a repository of the task confirms nothing about it.
  grep -v 'Packages/Core' "$TASK/_archive/Validation-2026-12-02T100000.md" >"$TASK/_archive/x"
  mv "$TASK/_archive/x" "$TASK/_archive/Validation-2026-12-02T100000.md"
  rm "$TASK/_archive/Validation-2026-12-01T100000.md"
  run "$RR" green "$TASK"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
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
