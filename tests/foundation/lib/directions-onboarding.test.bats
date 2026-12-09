#!/usr/bin/env bats
# Turning directions on is a command, not a hand edit: `directions.sh enable` creates the folder
# (beside a symlinked Tasks when the project keeps its tasks elsewhere) and writes the one line of
# `## Paths` that switches directions on, and it changes nothing it was not asked to.

setup() {
  # Claude Code sets it for its commands; directions.sh would then compare this core with the
  # owner's installed one (scripts/lib/core_compat.py stale_core).
  unset CLAUDECODE
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  DS="$ROOT/scripts/directions.sh"
  BASE="$(cd -- "$BATS_TEST_TMPDIR" && pwd -P)"
  PROJ="$BASE/proj"
  mkdir -p "$PROJ/Tasks"
  printf '## Project settings\n\n## Paths\n\n- Sources: /Sources\n' >"$PROJ/SPINE.md"
}

has() { printf '%s\n' "$1" | grep -qxF -- "$2" || { printf 'missing line: %s\n--- in:\n%s\n' "$2" "$1"; return 1; }; }

# a checksum of a tree: every path, link target and file content
tree_sum() {
  (cd "$1" && find . | LC_ALL=C sort | while read -r p; do
    if [ -L "$p" ]; then printf '%s -> %s\n' "$p" "$(readlink "$p")"
    elif [ -f "$p" ]; then printf '%s %s\n' "$p" "$(cksum <"$p")"
    else printf '%s\n' "$p"; fi
  done) | cksum
}

# a project whose Tasks is a symlink to x-tasks/tasks
linked_tasks() {
  rmdir "$PROJ/Tasks"
  mkdir -p "$BASE/x-tasks/tasks"
  ln -s ../x-tasks/tasks "$PROJ/Tasks"
}

# task <status> <slug> [Task.md line ...]
task() {
  local status="$1" slug="$2"
  shift 2
  mkdir -p "$PROJ/Tasks/$status/$slug"
  { printf '**Date:** 2026-01-02\n# %s\n\n' "$slug"; [ "$#" -eq 0 ] || printf '%s\n' "$@"; } >"$PROJ/Tasks/$status/$slug/Task.md"
}

# stage <direction> <slug>...: a stage listing the tasks, in the file of an existing direction
stage() {
  local f="$PROJ/Directions/$1.md" list
  shift
  list="$(IFS=,; printf '%s' "$*")"
  awk -v list="$list" '{ print } /^## Stages$/ { print ""; print "### 1. First"; print "Tasks: " list }' "$f" >"$f.tmp"
  mv "$f.tmp" "$f"
}

# the generated block of a direction, markers excluded
block() {
  sed -n '/spine:direction:begin/,/spine:direction:end/p' "$PROJ/Directions/$1.md" | sed '1d;$d'
}

@test "enable with a plain Tasks creates /Directions and writes the line" {
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -d "$PROJ/Directions" ]
  grep -qx -- '- Directions: /Directions' "$PROJ/SPINE.md"
  has "$output" 'created Directions (repository none)'
  has "$output" 'wrote - Directions: /Directions to SPINE.md'
  # the line is live: the dir subcommand now answers
  run "$DS" dir "$PROJ"
  [ "$output" = "$PROJ/Directions" ]
}

@test "enable follows a symlinked Tasks" {
  linked_tasks
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -d "$BASE/x-tasks/directions" ]
  [ -L "$PROJ/Directions" ]
  [ "$(readlink "$PROJ/Directions")" = ../x-tasks/directions ]
  has "$output" "created $BASE/x-tasks/directions (repository none)"
  has "$output" 'linked Directions -> ../x-tasks/directions (repository none)'
  grep -qx -- '- Directions: /Directions' "$PROJ/SPINE.md"
  run "$DS" dir "$PROJ"
  [ "$output" = "$BASE/x-tasks/directions" ]
}

@test "enable reports the repository of the folder it made" {
  linked_tasks
  git -C "$BASE/x-tasks" init -q
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  has "$output" "created $BASE/x-tasks/directions (repository $BASE/x-tasks)"
  has "$output" "linked Directions -> ../x-tasks/directions (repository $BASE/x-tasks)"
}

@test "enable takes a custom path literally under a symlinked Tasks" {
  linked_tasks
  run "$DS" enable "$PROJ" /notes/dirs
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -d "$PROJ/notes/dirs" ]
  [ ! -L "$PROJ/notes/dirs" ]
  [ ! -e "$PROJ/Directions" ]
  [ ! -e "$BASE/x-tasks/directions" ]
  grep -qx -- '- Directions: /notes/dirs' "$PROJ/SPINE.md"
}

@test "enable twice changes nothing" {
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ]
  before="$(tree_sum "$PROJ")"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$PROJ/Directions" ]
  [ "$(tree_sum "$PROJ")" = "$before" ]
  [ "$(grep -c 'Directions:' "$PROJ/SPINE.md")" -eq 1 ]
}

@test "enable twice under a symlinked Tasks changes nothing" {
  linked_tasks
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ]
  before="$(tree_sum "$PROJ")$(tree_sum "$BASE/x-tasks")"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$BASE/x-tasks/directions" ]
  [ "$(tree_sum "$PROJ")$(tree_sum "$BASE/x-tasks")" = "$before" ]
}

@test "enable with the line but no folder creates the folder only" {
  printf '## Paths\n\n- Directions: /dirs\n' >"$PROJ/SPINE.md"
  sum="$(cksum <"$PROJ/SPINE.md")"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -d "$PROJ/dirs" ]
  [ "$(cksum <"$PROJ/SPINE.md")" = "$sum" ]
  [ "$(grep -c 'Directions:' "$PROJ/SPINE.md")" -eq 1 ]
  has "$output" 'created dirs (repository none)'
  [ "$(printf '%s\n' "$output" | grep -c '^wrote')" -eq 0 ]
}

@test "enable with the folder but no line writes the line only" {
  mkdir "$PROJ/Directions"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(printf '%s\n' "$output" | grep -c '^created')" -eq 0 ]
  has "$output" 'wrote - Directions: /Directions to SPINE.md'
}

@test "enable refuses a folder inside Tasks" {
  before="$(tree_sum "$PROJ")"; sum="$(cksum <"$PROJ/SPINE.md")"
  run "$DS" enable "$PROJ" /Tasks/directions
  [ "$status" -eq 1 ]
  case "$output" in refused:*'lies inside the task root (Tasks)'*) ;; *) echo "$output"; return 1 ;; esac
  [ "$(tree_sum "$PROJ")" = "$before" ]
  [ "$(cksum <"$PROJ/SPINE.md")" = "$sum" ]
}

@test "enable refuses a path that lands in Tasks through a link" {
  mkdir -p "$PROJ/Tasks/x"
  ln -s Tasks/x "$PROJ/D"
  before="$(tree_sum "$PROJ")"
  run "$DS" enable "$PROJ" /D
  [ "$status" -eq 1 ]
  case "$output" in refused:*) ;; *) echo "$output"; return 1 ;; esac
  [ "$(tree_sum "$PROJ")" = "$before" ]
  ! grep -q 'Directions:' "$PROJ/SPINE.md"
}

@test "enable refuses a file in the way" {
  touch "$PROJ/Directions"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 1 ]
  case "$output" in refused:*) ;; *) echo "$output"; return 1 ;; esac
  ! grep -q 'Directions:' "$PROJ/SPINE.md"
}

@test "enable refuses a file where the real folder would go" {
  linked_tasks
  touch "$BASE/x-tasks/directions"
  before="$(tree_sum "$PROJ")"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 1 ]
  case "$output" in refused:*) ;; *) echo "$output"; return 1 ;; esac
  [ ! -e "$PROJ/Directions" ]
  [ "$(tree_sum "$PROJ")" = "$before" ]
}

@test "enable refuses a bad path and creates nothing" {
  before="$(tree_sum "$PROJ")"; sum="$(cksum <"$PROJ/SPINE.md")"
  for bad in Directions /a/../b / // /.. ../up; do
    run "$DS" enable "$PROJ" "$bad"
    [ "$status" -eq 1 ] || { echo "$bad: $status $output"; return 1; }
    case "$output" in refused:*) ;; *) echo "$bad: $output"; return 1 ;; esac
  done
  [ "$(tree_sum "$PROJ")" = "$before" ]
  [ "$(cksum <"$PROJ/SPINE.md")" = "$sum" ]
  [ ! -e "$BASE/b" ]
}

@test "enable writes through a symlinked config" {
  mkdir "$BASE/notes"
  printf '## Paths\n\n- Sources: /Sources\n' >"$BASE/notes/SPINE.md"
  rm "$PROJ/SPINE.md"
  ln -s ../notes/SPINE.md "$PROJ/SPINE.md"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -L "$PROJ/SPINE.md" ]
  grep -qx -- '- Directions: /Directions' "$BASE/notes/SPINE.md"
  has "$output" "wrote - Directions: /Directions to $BASE/notes/SPINE.md"
}

@test "enable writes to the legacy config name" {
  rm "$PROJ/SPINE.md"
  printf '## Paths\n\n- Sources: /Sources\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  grep -qx -- '- Directions: /Directions' "$PROJ/CLAUDE-spine-toolkit.md"
  [ ! -e "$PROJ/SPINE.md" ]
  has "$output" 'wrote - Directions: /Directions to CLAUDE-spine-toolkit.md'
}

@test "enable places the line at the end of Paths, before the next block" {
  printf '## Paths\n\n- Sources: /Sources\n- Tests: /Tests\n\n## Other\n\ntext\n' >"$PROJ/SPINE.md"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ]
  [ "$(cat "$PROJ/SPINE.md")" = "$(printf '## Paths\n\n- Sources: /Sources\n- Tests: /Tests\n- Directions: /Directions\n\n## Other\n\ntext')" ]
}

@test "enable puts a blank line before the line after the template note" {
  printf '## Paths\n\n(optional: "- Sources: /Sources", "- Directions: /directions"\n\nA second paragraph of the note.)\n\n## Other\n' >"$PROJ/SPINE.md"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ]
  [ "$(cat "$PROJ/SPINE.md")" = "$(printf '## Paths\n\n(optional: "- Sources: /Sources", "- Directions: /directions"\n\nA second paragraph of the note.)\n\n- Directions: /Directions\n\n## Other')" ]
  run "$DS" dir "$PROJ"
  [ "$output" = "$PROJ/Directions" ]
}

@test "enable into an empty Paths block and a Paths block at the end of the file" {
  printf '## Paths\n' >"$PROJ/SPINE.md"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ]
  [ "$(cat "$PROJ/SPINE.md")" = "$(printf '## Paths\n\n- Directions: /Directions')" ]
}

@test "enable appends a Paths block when the config has none" {
  printf '## Project settings\n\n[LANG] = [en]\n' >"$PROJ/SPINE.md"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ]
  [ "$(cat "$PROJ/SPINE.md")" = "$(printf '## Project settings\n\n[LANG] = [en]\n\n## Paths\n\n- Directions: /Directions')" ]
  # a config without a final newline gets one first
  printf '## Project settings' >"$PROJ/SPINE.md"
  rm -rf "$PROJ/Directions"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ]
  [ "$(cat "$PROJ/SPINE.md")" = "$(printf '## Project settings\n\n## Paths\n\n- Directions: /Directions')" ]
}

@test "enable refuses without a project config" {
  rm "$PROJ/SPINE.md"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 1 ]
  case "$output" in refused:*) ;; *) echo "$output"; return 1 ;; esac
  [ ! -e "$PROJ/Directions" ]
}

@test "enable usage errors exit 2" {
  run "$DS" enable
  [ "$status" -eq 2 ]
  run "$DS" enable "$BASE/no-such-root"
  [ "$status" -eq 2 ]
  run "$DS" enable "$PROJ" /a /b
  [ "$status" -eq 2 ]
  for later in new assign; do
    run "$DS" "$later" "$PROJ"
    [ "$status" -eq 2 ] || { echo "$later: $status"; return 1; }
  done
}

@test "enable reuses a plain Directions folder under a symlinked Tasks" {
  linked_tasks
  mkdir "$PROJ/Directions"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ ! -L "$PROJ/Directions" ]
  [ ! -e "$BASE/x-tasks/directions" ]
  [ "$(printf '%s\n' "$output" | grep -c '^\(created\|linked\)')" -eq 0 ]
  has "$output" 'wrote - Directions: /Directions to SPINE.md'
  grep -qx -- '- Directions: /Directions' "$PROJ/SPINE.md"
  run "$DS" dir "$PROJ"
  [ "$output" = "$PROJ/Directions" ]
}

@test "enable refuses a path below a file and changes nothing" {
  touch "$PROJ/a"
  before="$(tree_sum "$PROJ")"; sum="$(cksum <"$PROJ/SPINE.md")"
  run "$DS" enable "$PROJ" /a/b
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  case "$output" in refused:*) ;; *) echo "$output"; return 1 ;; esac
  [ "$(tree_sum "$PROJ")" = "$before" ]
  [ "$(cksum <"$PROJ/SPINE.md")" = "$sum" ]
}

@test "enable refuses a folder it cannot create without a traceback" {
  chmod 555 "$PROJ"
  run "$DS" enable "$PROJ" /sub/dir
  chmod 755 "$PROJ"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  case "$output" in refused:*) ;; *) echo "$output"; return 1 ;; esac
  ! grep -q 'Directions:' "$PROJ/SPINE.md"
}

@test "new refuses when directions are off" {
  before="$(tree_sum "$PROJ")"
  run "$DS" new "$PROJ" audio
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  case "$output" in refused:*) ;; *) echo "$output"; return 1 ;; esac
  grep -qF 'enable' <<<"$output"
  grep -qF '/direction-new' <<<"$output"
  [ "$(tree_sum "$PROJ")" = "$before" ]
}

@test "new refuses a bad name or an existing file" {
  "$DS" enable "$PROJ" >/dev/null
  for bad in Audio -x 'a b' readme none $'audio\n'; do
    before="$(tree_sum "$PROJ")"
    run "$DS" new "$PROJ" "$bad"
    [ "$status" -eq 1 ] || { echo "$bad: $status $output"; return 1; }
    case "$output" in refused:*) ;; *) echo "$bad: $output"; return 1 ;; esac
    [ "$(tree_sum "$PROJ")" = "$before" ]
  done
  run "$DS" new "$PROJ" audio
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  before="$(tree_sum "$PROJ")"
  run "$DS" new "$PROJ" audio
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  case "$output" in refused:*) ;; *) echo "$output"; return 1 ;; esac
  [ "$(tree_sum "$PROJ")" = "$before" ]
}

@test "new creates a file check accepts" {
  "$DS" enable "$PROJ" >/dev/null
  run "$DS" new "$PROJ" audio
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  has "$output" 'created Directions/audio.md (repository none)'
  f="$PROJ/Directions/audio.md"
  grep -qx '# audio' "$f"
  ! grep -qF '{{' "$f"
  [ "$(grep -c '^### ' "$f")" -eq 0 ]
  run "$DS" check "$PROJ"
  ! grep -qE 'section|markers' <<<"$output" || { echo "$output"; return 1; }
  block="$(sed -n '/spine:direction:begin/,/spine:direction:end/p' "$f" | sed '1d;$d')"
  [ -n "$block" ]
}

@test "new names the file under a symlinked Tasks by its real folder" {
  linked_tasks
  "$DS" enable "$PROJ" >/dev/null
  run "$DS" new "$PROJ" audio
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -f "$BASE/x-tasks/directions/audio.md" ]
  case "$output" in created*audio.md\ \(repository*\)*) ;; *) echo "$output"; return 1 ;; esac
}

@test "tasks lists open root tasks with their direction" {
  "$DS" enable "$PROJ" >/dev/null
  task TODO 001-a-a
  task ACTIVE 002-b-b '[DIRECTION] = [audio]'
  task DONE 003-c-c
  run "$DS" tasks "$PROJ"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 2 ]
  [ "$(printf '%s\n' "$output" | sed -n 1p)" = "$(printf '001-a-a\tTODO\t—')" ]
  [ "$(printf '%s\n' "$output" | sed -n 2p)" = "$(printf '002-b-b\tACTIVE\taudio')" ]
}

@test "tasks prints nothing when directions are off" {
  task TODO 001-a-a
  run "$DS" tasks "$PROJ"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -z "$output" ]
}

@test "tasks and assign usage errors exit 2" {
  "$DS" enable "$PROJ" >/dev/null
  for args in "tasks $PROJ extra" "assign $PROJ" "assign $PROJ audio" "tasks $PROJ/nope"; do
    run "$DS" $args
    [ "$status" -eq 2 ] || { echo "$args: $status $output"; return 1; }
  done
}

@test "assign inserts after NEED_REVIEW and leaves the commented hint" {
  "$DS" enable "$PROJ" >/dev/null
  "$DS" new "$PROJ" audio >/dev/null
  task TODO 001-a-a '[NEED_REVIEW] = [on]' '# [DIRECTION] = [<name>|none]       # the hint' '[DEPENDS] = [002-b-b]'
  run "$DS" assign "$PROJ" audio 001-a-a
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  has "$output" 'assigned 001-a-a: — → audio'
  f="$PROJ/Tasks/TODO/001-a-a/Task.md"
  [ "$(grep -A1 -x '\[NEED_REVIEW\] = \[on\]' "$f" | tail -1)" = '[DIRECTION] = [audio]' ]
  grep -qxF '# [DIRECTION] = [<name>|none]       # the hint' "$f"
  grep -qx '\[DEPENDS\] = \[002-b-b\]' "$f"
}

@test "assign without NEED_REVIEW goes after the last field, else after the title" {
  "$DS" enable "$PROJ" >/dev/null
  "$DS" new "$PROJ" audio >/dev/null
  task TODO 001-a-a '[TASK_TYPE] = [QUICK]' '[NEED_TEST] = [on]' '# [DIRECTION] = [<name>|none]' '' 'text'
  task TODO 002-b-b '# [DIRECTION] = [<name>|none]' 'text'
  run "$DS" assign "$PROJ" audio 001-a-a 002-b-b
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ "$(grep -A1 -x '\[NEED_TEST\] = \[on\]' "$PROJ/Tasks/TODO/001-a-a/Task.md" | tail -1)" = '[DIRECTION] = [audio]' ]
  [ "$(sed -n 2,4p "$PROJ/Tasks/TODO/002-b-b/Task.md")" = "$(printf '# 002-b-b\n\n[DIRECTION] = [audio]')" ]
  [ "$(grep -c '^\[DIRECTION\]' "$PROJ/Tasks/TODO/002-b-b/Task.md")" -eq 1 ]
}

@test "assign replaces an existing line and handles none" {
  "$DS" enable "$PROJ" >/dev/null
  task TODO 001-a-a '[NEED_REVIEW] = [on]' '[DIRECTION] = [video]'
  run "$DS" assign "$PROJ" none 001-a-a
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  has "$output" 'assigned 001-a-a: video → none'
  f="$PROJ/Tasks/TODO/001-a-a/Task.md"
  [ "$(grep -c '^\[DIRECTION\]' "$f")" -eq 1 ]
  grep -qx '\[DIRECTION\] = \[none\]' "$f"
}

@test "assign keeps CRLF line endings" {
  "$DS" enable "$PROJ" >/dev/null
  "$DS" new "$PROJ" audio >/dev/null
  task TODO 001-a-a '[NEED_REVIEW] = [on]' 'text'
  f="$PROJ/Tasks/TODO/001-a-a/Task.md"
  sed 's/$/\r/' "$f" >"$f.crlf" && mv "$f.crlf" "$f"
  run "$DS" assign "$PROJ" audio 001-a-a
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ "$(grep -c "$(printf '\r')$" "$f")" -eq "$(wc -l <"$f" | tr -d ' ')" ]
  grep -q "^\[DIRECTION\] = \[audio\]$(printf '\r')$" "$f"
}

@test "assign refuses as a whole" {
  "$DS" enable "$PROJ" >/dev/null
  "$DS" new "$PROJ" audio >/dev/null
  task TODO 001-a-a '[NEED_REVIEW] = [on]'
  task DONE 003-c-c '[NEED_REVIEW] = [on]'
  mkdir -p "$PROJ/Tasks/TODO/001-a-a/1.step"
  printf '[STATUS] = [PENDING]\n' >"$PROJ/Tasks/TODO/001-a-a/1.step/Task.md"
  before="$(tree_sum "$PROJ")"
  for args in "audio 001-a-a 009-z-z" "audio 001-a-a 003-c-c" "audio 001-a-a 001-a-a/1" "zzz 001-a-a"; do
    run "$DS" assign "$PROJ" $args
    [ "$status" -eq 1 ] || { echo "$args: $status $output"; return 1; }
    case "$output" in refused:*) ;; *) echo "$args: $output"; return 1 ;; esac
    [ "$(tree_sum "$PROJ")" = "$before" ] || { echo "$args: changed"; return 1; }
  done
}

@test "assign refuses when directions are off" {
  task TODO 001-a-a '[NEED_REVIEW] = [on]'
  before="$(tree_sum "$PROJ")"
  run "$DS" assign "$PROJ" none 001-a-a
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  case "$output" in refused:*) ;; *) echo "$output"; return 1 ;; esac
  [ "$(tree_sum "$PROJ")" = "$before" ]
}

@test "assign moves a task between directions" {
  "$DS" enable "$PROJ" >/dev/null
  "$DS" new "$PROJ" a >/dev/null
  "$DS" new "$PROJ" b >/dev/null
  task TODO 001-a-a '[NEED_REVIEW] = [on]' '[DIRECTION] = [a]'
  stage a 001-a-a
  "$DS" generate "$PROJ" >/dev/null
  block a | grep -qF '001-a-a'
  run "$DS" assign "$PROJ" b 001-a-a
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  has "$output" 'assigned 001-a-a: a → b'
  block b | grep -qF '001-a-a'
  ! block a | grep -qF '001-a-a'
  printf '%s\n' "$output" | grep -E 'stage-foreign' | grep -qF '001-a-a' || { echo "$output"; return 1; }
}

@test "assign writes a repeated slug once" {
  "$DS" enable "$PROJ" >/dev/null
  "$DS" new "$PROJ" audio >/dev/null
  task TODO 001-a-a '[NEED_REVIEW] = [on]' '# [DIRECTION] = [<name>|none]'
  run "$DS" assign "$PROJ" audio 001-a-a 001-a-a
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ "$(printf '%s\n' "$output" | grep -c '^assigned ')" -eq 1 ]
  f="$PROJ/Tasks/TODO/001-a-a/Task.md"
  [ "$(grep -c '^\[DIRECTION\]' "$f")" -eq 1 ]
  before="$(tree_sum "$PROJ")"
  run "$DS" assign "$PROJ" audio 001-a-a
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  has "$output" 'assigned 001-a-a: audio → audio'
  [ "$(grep -c '^\[DIRECTION\]' "$f")" -eq 1 ]
  [ "$(tree_sum "$PROJ")" = "$before" ]
}

@test "after assign, check has no no-direction for the assigned ones" {
  "$DS" enable "$PROJ" >/dev/null
  "$DS" new "$PROJ" audio >/dev/null
  task TODO 001-a-a '[NEED_REVIEW] = [on]'
  task TODO 002-b-b '[NEED_REVIEW] = [on]'
  task ACTIVE 003-c-c '[NEED_REVIEW] = [on]'
  "$DS" assign "$PROJ" audio 001-a-a >/dev/null
  "$DS" assign "$PROJ" none 002-b-b >/dev/null
  run "$DS" check "$PROJ"
  [ "$(printf '%s\n' "$output" | grep -c 'no-direction')" -eq 1 ] || { echo "$output"; return 1; }
  printf '%s\n' "$output" | grep 'no-direction' | grep -qF '003-c-c' || { echo "$output"; return 1; }
}

@test "an empty Directions line is off, and the next line is not its value" {
  printf '## Paths\n\n- Directions:\n- Sources: /Sources\n' >"$PROJ/SPINE.md"
  mkdir -p "$PROJ/- Sources: /Sources"
  run "$DS" dir "$PROJ"
  [ "$status" -eq 0 ]
  [ -z "$output" ] || { echo "dir: $output"; return 1; }
  run "$DS" generate "$PROJ"
  [ "$status" -eq 0 ]
  [ -z "$output" ] || { echo "generate: $output"; return 1; }
}

@test "enable fills an empty Directions line in place" {
  printf '## Paths\n\n- Directions:\n- Sources: /Sources\n' >"$PROJ/SPINE.md"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -d "$PROJ/Directions" ]
  [ "$(ls -A "$PROJ" | grep -c Sources)" -eq 0 ]
  [ "$(grep -c 'Directions:' "$PROJ/SPINE.md")" -eq 1 ]
  [ "$(cat "$PROJ/SPINE.md")" = "$(printf '## Paths\n\n- Directions: /Directions\n- Sources: /Sources')" ]
  has "$output" 'wrote - Directions: /Directions to SPINE.md'
  run "$DS" dir "$PROJ"
  [ "$output" = "$PROJ/Directions" ]
}

@test "enable keeps the project's own folder when Tasks links to a repository root" {
  mkdir -p "$BASE/x-tasks"
  git -C "$BASE/x-tasks" init -q
  rmdir "$PROJ/Tasks"
  ln -s ../x-tasks "$PROJ/Tasks"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -d "$PROJ/Directions" ]
  [ ! -L "$PROJ/Directions" ]
  [ ! -e "$BASE/directions" ]
  [ ! -e "$BASE/x-tasks/directions" ]
  has "$output" 'created Directions (repository none)'
  grep -qx -- '- Directions: /Directions' "$PROJ/SPINE.md"
}

@test "assign names a foreign stage entry by the configured path" {
  linked_tasks
  "$DS" enable "$PROJ" >/dev/null
  "$DS" new "$PROJ" a >/dev/null
  "$DS" new "$PROJ" b >/dev/null
  task TODO 001-a-a '[NEED_REVIEW] = [on]' '[DIRECTION] = [a]'
  stage a 001-a-a
  run "$DS" assign "$PROJ" b 001-a-a
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  printf '%s\n' "$output" | grep 'stage-foreign' | grep -qF 'Directions/a.md' || { echo "$output"; return 1; }
  ! printf '%s\n' "$output" | grep -qF 'x-tasks' || { echo "$output"; return 1; }
}

# the Work layout: Work links to the tasks repository, whose tasks folder is the task root
work_layout() {
  mkdir -p "$BASE/x-tasks/tasks"
  ln -s ../x-tasks "$PROJ/Work"
  rmdir "$PROJ/Tasks"
  printf '## Project settings\n\n## Paths\n\n- Tasks: /Work/tasks\n' >"$PROJ/SPINE.md"
}

@test "enable beside a configured root" {
  work_layout
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -d "$BASE/x-tasks/directions" ]
  [ ! -e "$PROJ/Directions" ]
  grep -qx -- '- Directions: /Work/directions' "$PROJ/SPINE.md"
  run "$DS" dir "$PROJ"
  [ "$output" = "$BASE/x-tasks/directions" ]
}

@test "enable beside a root under the project" {
  mkdir -p "$PROJ/work-items"
  rmdir "$PROJ/Tasks"
  printf '## Project settings\n\n## Paths\n\n- Tasks: /work-items\n' >"$PROJ/SPINE.md"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -d "$PROJ/directions" ]
  grep -qx -- '- Directions: /directions' "$PROJ/SPINE.md"
  [ "$(ls "$PROJ" | grep -c '^Directions$')" -eq 0 ]
  [ ! -e "$PROJ/work-items/directions" ]
}

@test "enable refuses inside the configured root" {
  work_layout
  before="$(tree_sum "$BASE")"
  run "$DS" enable "$PROJ" /Work/tasks/d
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [[ "$output" == refused:*inside* ]] || { echo "$output"; return 1; }
  [ "$(tree_sum "$BASE")" = "$before" ]
}

@test "enable with a refused Tasks line exits 2 with the reason and changes nothing" {
  printf '## Project settings\n\n## Paths\n\n- Tasks: ~/t\n' >"$PROJ/SPINE.md"
  before="$(tree_sum "$BASE")"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 2 ]
  case "$output" in "## Paths: Tasks '~/t' "*) ;; *) echo "$output"; return 1 ;; esac
  [ "$(tree_sum "$BASE")" = "$before" ]
}
