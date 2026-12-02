#!/usr/bin/env bats
# Turning directions on is a command, not a hand edit: `directions.sh enable` creates the folder
# (beside a symlinked Tasks when the project keeps its tasks elsewhere) and writes the one line of
# `## Paths` that switches directions on, and it changes nothing it was not asked to.

setup() {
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
  case "$output" in refused:*) ;; *) echo "$output"; return 1 ;; esac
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
  for later in new tasks assign; do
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
  for bad in Audio -x 'a b' readme; do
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
