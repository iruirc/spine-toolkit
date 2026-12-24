#!/usr/bin/env bats
# scripts/task-moved.sh commits the move of a task folder before its documents: git never holds a task in two
# status folders, whatever a refused commit left in the index, and a moved file keeps the version git had.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  TM="$ROOT/scripts/task-moved.sh"
  FIX="$ROOT/tests/foundation/fixtures/evidence"
  P="$(cd "$BATS_TEST_TMPDIR" && pwd -P)/proj"
  OLD="$P/Tasks/ACTIVE/001-x"; NEW="$P/Tasks/DONE/001-x"
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  mkdir -p "$OLD" "$P/Tasks/DONE"
  cp "$FIX/SPINE.md" "$P/SPINE.md"; printf '# Task\n' >"$OLD/Task.md"
  git -C "$P" init -q -b main; commit_all start
}

commit_all() { git -C "$P" add -A && git -C "$P" commit -qm "$1"; }
move() { mv "$OLD" "$P/Tasks/DONE/"; printf '[REVIEW_STATUS] = APPROVED\n' >"$NEW/Review.md"; }
moved() { "$TM" "$NEW" -m 'docs: move the task folder to DONE'; }
in_head() { git -C "${1:-$P}" ls-tree -r --name-only HEAD | grep 001-x | tr '\n' ' '; }
refuse() { printf '#!/bin/sh\necho no commits today >&2\nexit 1\n' >"$P/.git/hooks/pre-commit"; chmod +x "$P/.git/hooks/pre-commit"; }
# The orchestrator's order for a task folder with nothing foreign in it.
documents() {
  git -C "$NEW" diff --cached --quiet -- . || git -C "$NEW" reset -q -- . || return 1
  moved >/dev/null || return 1
  git -C "$NEW" add -A -- . && git -C "$NEW" commit -qm docs -- .
}
clean_and_single() {
  [ "$(in_head)" = "Tasks/DONE/001-x/Review.md Tasks/DONE/001-x/Task.md " ] || { in_head; return 1; }
  [ -z "$(git -C "$P" status --porcelain)" ] || { git -C "$P" status --porcelain; return 1; }
}

@test "a moved folder is one place in git after its documents commit" {
  move
  run moved
  [ "$status" -eq 0 ] && [ "$output" = "moved from=Tasks/ACTIVE/001-x to=Tasks/DONE/001-x" ] || { echo "$status $output"; return 1; }
  [ "$(git -C "$P" show --name-status --format= -M HEAD)" = "$(printf 'R100\tTasks/ACTIVE/001-x/Task.md\tTasks/DONE/001-x/Task.md')" ]
  documents
  clean_and_single
}

@test "a refused commit changes neither HEAD nor the index, and the next attempt leaves one place" {
  move; refuse
  before="$(git -C "$P" rev-parse HEAD) $(git -C "$P" status --porcelain)"
  run --separate-stderr moved
  [ "$status" -eq 1 ] && [ -z "$output" ] && [[ "$stderr" == *"no commits today"* ]] || { echo "$status $output $stderr"; return 1; }
  [ "$(git -C "$P" rev-parse HEAD) $(git -C "$P" status --porcelain)" = "$before" ]
  rm "$P/.git/hooks/pre-commit"
  documents
  clean_and_single
}

@test "a removal already staged by an earlier refused commit does not hide the old place" {
  move
  git -C "$P" add -A
  git -C "$P" status --porcelain | grep -q '^R '
  documents
  clean_and_single
}

@test "a task already committed in both places loses the old one, and the new one keeps its files" {
  move
  printf 'new\n' >>"$NEW/Task.md"
  git -C "$P" add -A; git -C "$P" commit -qm docs -- Tasks/DONE
  [ "$(in_head)" = "Tasks/ACTIVE/001-x/Task.md Tasks/DONE/001-x/Review.md Tasks/DONE/001-x/Task.md " ]
  moved
  clean_and_single
  [ "$(git -C "$P" show HEAD:Tasks/DONE/001-x/Task.md)" = "$(printf '# Task\nnew')" ]
}

@test "what else is staged stays staged and out of the move's commit" {
  printf 'a\n' >"$P/code"; commit_all code
  move
  printf 'b\n' >>"$P/code"; git -C "$P" add code
  moved
  [ "$(git -C "$P" diff --cached --name-only)" = code ]
  [ "$(git -C "$P" show HEAD:code)" = a ]
}

@test "a folder on the disk in two status folders is named, and nothing is committed or deleted" {
  cp -R "$OLD" "$P/Tasks/DONE/"
  head="$(git -C "$P" rev-parse HEAD)"
  run moved
  [ "$status" -eq 0 ] && [ "$output" = "both path=$OLD" ] || { echo "$status $output"; return 1; }
  [ "$(git -C "$P" rev-parse HEAD)" = "$head" ] && [ -f "$OLD/Task.md" ] && [ -f "$NEW/Task.md" ]
}

@test "nothing is done for a task that did not move, was never committed or has no commit under it" {
  head="$(git -C "$P" rev-parse HEAD)"
  run "$TM" "$OLD" -m m
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
  mkdir -p "$P/Tasks/ACTIVE/002-y"; printf '# Task\n' >"$P/Tasks/ACTIVE/002-y/Task.md"
  mv "$P/Tasks/ACTIVE/002-y" "$P/Tasks/DONE/"
  run "$TM" "$P/Tasks/DONE/002-y" -m m
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
  git -C "$P/Tasks/DONE/002-y" add -A -- .
  [ "$(git -C "$P" rev-parse HEAD)" = "$head" ]
  rm -rf "$P/.git"
  git -C "$P" init -q -b main
  run "$TM" "$OLD" -m m
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

# The move made the changed file look new: the owner's "remove" would have deleted it, and "leave out" would
# have taken it out of git with the old folder.
@test "after the move a committed file with a secret in its new version is a tracked one and keeps its older version" {
  "$ROOT/scripts/evidence.sh" keep "$FIX/secrets.log" "$OLD/validation-evidence/t" --name app
  commit_all evidence
  was="$(git -C "$P" show HEAD:Tasks/ACTIVE/001-x/validation-evidence/t/app.log)"
  move
  printf 'password=FAKE123\n' >>"$NEW/validation-evidence/t/app.log"
  moved
  run "$ROOT/scripts/stage-leftovers.sh" foreign "$NEW"
  [ "$status" -eq 1 ] && [ "$output" = "foreign tracked reason=secret path=validation-evidence/t/app.log" ] || { echo "$status $output"; return 1; }
  X=(-- . ':(exclude,literal)validation-evidence/t/app.log')
  git -C "$NEW" add -A "${X[@]}"; git -C "$NEW" commit -qm docs "${X[@]}"
  [ "$(git -C "$P" show HEAD:Tasks/DONE/001-x/validation-evidence/t/app.log)" = "$was" ]
  ! git -C "$P" ls-tree -r --name-only HEAD | grep -q ACTIVE
}

@test "a tasks repository of its own behind a link, a folder at the task root and a step of a moved epic" {
  R="$(dirname "$P")/tasks-repo"; Q="$(dirname "$P")/linked"
  mkdir -p "$R/001-x/1.step" "$R/ACTIVE" "$Q"; cp "$FIX/SPINE.md" "$Q/SPINE.md"; ln -s "$R" "$Q/Tasks"
  printf '# Task\n' | tee "$R/001-x/Task.md" >"$R/001-x/1.step/Task.md"
  git -C "$R" init -q -b main; git -C "$R" add -A; git -C "$R" commit -qm start
  mv "$R/001-x" "$R/ACTIVE/"
  run "$TM" "$Q/Tasks/ACTIVE/001-x/1.step" -m m
  [ "$status" -eq 0 ] && [ "$output" = "moved from=001-x to=ACTIVE/001-x" ] || { echo "$status $output"; return 1; }
  [ "$(in_head "$R")" = "ACTIVE/001-x/1.step/Task.md ACTIVE/001-x/Task.md " ] && [ -z "$(git -C "$R" status --porcelain)" ]
}

@test "a name with spaces and non-ASCII letters moves whole" {
  # An e with an acute accent in its decomposed form, which git on macOS stores composed.
  n="$(printf '003-caf\145\314\201 x')"
  mkdir -p "$P/Tasks/TODO/$n" "$P/Tasks/CHECK"; printf 'x\n' >"$P/Tasks/TODO/$n/$n \"q\".md"; commit_all n
  mv "$P/Tasks/TODO/$n" "$P/Tasks/CHECK/"
  run "$TM" "$P/Tasks/CHECK/$n" -m m
  [ "$status" -eq 0 ] && [[ "$output" == "moved from=Tasks/TODO/003-"* ]] || { echo "$status $output"; return 1; }
  [ -z "$(git -C "$P" status --porcelain)" ] || { git -C "$P" status --porcelain; return 1; }
}

@test "an unfinished merge is not ended by the move's commit" {
  move
  git -C "$P" rev-parse HEAD >"$P/.git/MERGE_HEAD"
  run --separate-stderr moved
  [ "$status" -eq 2 ] && [[ "$stderr" == *MERGE_HEAD* ]] && [ -f "$P/.git/MERGE_HEAD" ] || { echo "$status $stderr"; return 1; }
}

@test "a usage error and a folder outside the task root exit 2" {
  run "$TM" "$OLD"; [ "$status" -eq 2 ]
  run "$TM" "$OLD" -m ''; [ "$status" -eq 2 ]
  run "$TM" "$P/none" -m m; [ "$status" -eq 2 ]
  run "$TM" "$P" -m m; [ "$status" -eq 2 ]
}
