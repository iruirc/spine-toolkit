#!/usr/bin/env bats
# The Work root is one link a project declares in ## Paths and the disk may not hold. work-root.sh is
# the one place that reports it, mends the missing link and lays a new root out; a refusal changes
# nothing on disk, because a folder in the link's place may hold tasks.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  WR="$ROOT/scripts/work-root.sh"
  P="$BATS_TEST_TMPDIR/proj"
  mkdir -p "$P" "$BATS_TEST_TMPDIR/repo"
}

# config <line ...>: SPINE.md with a ## Paths block holding the lines
config() {
  { printf '## Project settings\n\n## Paths\n\n'; [ "$#" -eq 0 ] || printf '%s\n' "$@"; printf '\n## Rules\n\n- Be kind\n'; } >"$P/SPINE.md"
}

@test "check: a missing link, with the task repository in place" {
  config '- Work: /Work -> ../repo'
  run "$WR" check "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "missing-link" ]
}

@test "check: a missing target" {
  config '- Work: /Work -> ../nowhere'
  run "$WR" check "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "missing-target" ]
}

@test "check: a folder where the link should be" {
  config '- Work: /Work -> ../repo'
  mkdir "$P/Work"
  run "$WR" check "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "not-a-link" ]
}

@test "check: a link to another folder" {
  config '- Work: /Work -> ../repo'
  mkdir "$BATS_TEST_TMPDIR/other"
  ln -s ../other "$P/Work"
  run "$WR" check "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "wrong-target" ]
}

@test "check: a link that reaches its target" {
  config '- Work: /Work -> ../repo'
  ln -s ../repo "$P/Work"
  run "$WR" check "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "ok" ]
}

@test "check: no arrow, or no Work line, is none" {
  config '- Work: /Work'
  run "$WR" check "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "none" ]
  config
  run "$WR" check "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "none" ]
}

@test "check: no config exits 2 with the reason on stderr" {
  run --separate-stderr "$WR" check "$P"
  [ "$status" -eq 2 ]
  [ -z "$output" ]
  [[ "$stderr" == *"SPINE.md"* ]] || { echo "$stderr"; return 1; }
}

@test "check: a refused Work line exits 2 with its message on stderr" {
  config '- Work: ~/Work'
  run --separate-stderr "$WR" check "$P"
  [ "$status" -eq 2 ]
  [ -z "$output" ]
  [[ "$stderr" == "## Paths: Work '~/Work' "* ]] || { echo "$stderr"; return 1; }
}

@test "usage: an unknown command or a missing project exits 2" {
  run "$WR"
  [ "$status" -eq 2 ]
  run "$WR" frobnicate "$P"
  [ "$status" -eq 2 ]
  run "$WR" check
  [ "$status" -eq 2 ]
}

@test "link: creates the declared link on missing-link" {
  config '- Work: /Work -> ../repo'
  run "$WR" link "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "linked Work -> ../repo" ]
  [ "$(readlink "$P/Work")" = "../repo" ]
  run "$WR" check "$P"
  [ "$output" = "ok" ]
}

@test "link: ok changes nothing" {
  config '- Work: /Work -> ../repo'
  ln -s ../repo "$P/Work"
  run "$WR" link "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "ok" ]
}

@test "link: no declared link is refused" {
  config '- Work: /Work'
  run "$WR" link "$P"
  [ "$status" -eq 1 ]
  [ "$output" = "refused: ## Paths declares no Work link" ]
  [ ! -e "$P/Work" ]
}

@test "link: a folder in the link's place is refused and left alone" {
  config '- Work: /Work -> ../repo'
  mkdir "$P/Work"
  touch "$P/Work/keep"
  run "$WR" link "$P"
  [ "$status" -eq 1 ]
  [[ "$output" == "refused: ## Paths: Work '/Work -> ../repo': "* ]] || { echo "$output"; return 1; }
  [[ "$output" == *"is a folder, not the declared link"* ]] || { echo "$output"; return 1; }
  [ ! -L "$P/Work" ]
  [ -f "$P/Work/keep" ]
}

@test "link: a link to another folder is refused and left alone" {
  config '- Work: /Work -> ../repo'
  mkdir "$BATS_TEST_TMPDIR/other"
  ln -s ../other "$P/Work"
  run "$WR" link "$P"
  [ "$status" -eq 1 ]
  [[ "$output" == "refused: "*"links to ../other, not ../repo"* ]] || { echo "$output"; return 1; }
  [ "$(readlink "$P/Work")" = "../other" ]
}

@test "link: a missing target is refused and no link is made" {
  config '- Work: /Work -> ../nowhere'
  run "$WR" link "$P"
  [ "$status" -eq 1 ]
  [[ "$output" == "refused: "*"does not exist"* ]] || { echo "$output"; return 1; }
  [ ! -L "$P/Work" ]
}

@test "init folder: writes the line and leaves .gitignore alone" {
  config
  run "$WR" init "$P" folder
  [ "$status" -eq 0 ]
  [ "$output" = "wrote - Work: /Work" ]
  grep -qx -- '- Work: /Work' "$P/SPINE.md"
  [ ! -e "$P/.gitignore" ]
  [ ! -e "$P/Work" ]
}

@test "init folder-ignored: adds the anchored /Work to .gitignore once" {
  config
  run "$WR" init "$P" folder-ignored
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "wrote - Work: /Work" ] || { echo "$output"; return 1; }
  [ "${lines[1]}" = "ignored /Work in .gitignore" ] || { echo "$output"; return 1; }
  [ "$(cat "$P/.gitignore")" = "/Work" ] || { cat "$P/.gitignore"; return 1; }
}

@test "init folder-ignored: each spelling of an entry already there is recognized" {
  for entry in Work /Work Work/ /Work/; do
    config
    printf 'build/\n%s\n' "$entry" >"$P/.gitignore"
    run "$WR" init "$P" folder-ignored
    [ "$status" -eq 0 ] || { echo "$entry: $output"; return 1; }
    [ "$output" = "wrote - Work: /Work" ] || { echo "$entry: $output"; return 1; }
    [ "$(cat "$P/.gitignore")" = "$(printf 'build/\n%s' "$entry")" ] || { echo "$entry:"; cat "$P/.gitignore"; return 1; }
  done
}

@test "init folder-ignored: an entry that is already there is not repeated" {
  config
  printf 'build/\n/Work/\n' >"$P/.gitignore"
  run "$WR" init "$P" folder-ignored
  [ "$status" -eq 0 ]
  [ "$output" = "wrote - Work: /Work" ]
  [ "$(cat "$P/.gitignore")" = "$(printf 'build/\n/Work/')" ]
}

@test "init folder-ignored: an entry is added after a last line with no newline" {
  config
  printf 'build/' >"$P/.gitignore"
  run "$WR" init "$P" folder-ignored
  [ "$status" -eq 0 ]
  [ "$(cat "$P/.gitignore")" = "$(printf 'build/\n/Work')" ] || { cat "$P/.gitignore"; return 1; }
}

@test "init <path> commit: a relative link, the arrow line, .gitignore untouched, then check is ok" {
  config
  run "$WR" init "$P" "$BATS_TEST_TMPDIR/repo" commit
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "linked Work -> ../repo" ]
  [ "${lines[1]}" = "wrote - Work: /Work -> ../repo" ]
  [ "${#lines[@]}" -eq 2 ]
  [ "$(readlink "$P/Work")" = "../repo" ]
  grep -qx -- '- Work: /Work -> ../repo' "$P/SPINE.md"
  [ ! -e "$P/.gitignore" ]
  run "$WR" check "$P"
  [ "$output" = "ok" ]
}

@test "init <path> ignore: also ignores Work" {
  config
  run "$WR" init "$P" "$BATS_TEST_TMPDIR/repo" ignore
  [ "$status" -eq 0 ]
  [ "${lines[2]}" = "ignored /Work in .gitignore" ] || { echo "$output"; return 1; }
  [ "$(grep -cx '/Work' "$P/.gitignore")" -eq 1 ] || { cat "$P/.gitignore"; return 1; }
}

@test "init <path>: a relative path is kept as given, an absolute one through a link is resolved" {
  config
  ln -s repo "$BATS_TEST_TMPDIR/alias"
  run "$WR" init "$P" ../alias commit
  [ "$status" -eq 0 ]
  [ "$(readlink "$P/Work")" = "../alias" ] || { readlink "$P/Work"; return 1; }
  rm "$P/Work"
  config
  run "$WR" init "$P" "$BATS_TEST_TMPDIR/alias" commit
  [ "$status" -eq 0 ]
  [ "$(readlink "$P/Work")" = "../repo" ] || { readlink "$P/Work"; return 1; }
}

# alias_project: the project at <tmp>/alias/p, where alias is a link to <tmp>/deep/real, so a `..`
# out of the project reads one folder logically and another physically; PHYS is the physical real
alias_project() {
  mkdir -p "$BATS_TEST_TMPDIR/deep/real/p" "$BATS_TEST_TMPDIR/deep/real/repo"
  ln -s "$BATS_TEST_TMPDIR/deep/real" "$BATS_TEST_TMPDIR/alias"
  P="$BATS_TEST_TMPDIR/alias/p"
  PHYS="$(cd "$BATS_TEST_TMPDIR/deep/real" && pwd -P)"
}

@test "init <path>: a relative path is taken from the project, whatever the current folder" {
  alias_project
  for cwd in "$BATS_TEST_TMPDIR" "$P"; do
    rm -f "$P/Work"
    config
    cd "$cwd"
    run "$WR" init "$P" ../repo commit
    [ "$status" -eq 0 ] || { echo "from $cwd: $output"; return 1; }
    [ "${lines[0]}" = "linked Work -> ../repo" ] || { echo "from $cwd: $output"; return 1; }
    grep -qx -- '- Work: /Work -> ../repo' "$P/SPINE.md" || { echo "from $cwd:"; cat "$P/SPINE.md"; return 1; }
    run "$WR" check "$P"
    [ "$output" = "ok" ] || { echo "from $cwd: $output"; return 1; }
  done
}

@test "init <path>: an absolute path through a linked folder is written relative to the physical project" {
  alias_project
  for path in "$BATS_TEST_TMPDIR/alias/repo" "$PHYS/repo"; do
    rm -f "$P/Work"
    config
    run "$WR" init "$P" "$path" commit
    [ "$status" -eq 0 ] || { echo "$path: $output"; return 1; }
    [ "$(readlink "$P/Work")" = "../repo" ] || { echo "$path: $(readlink "$P/Work")"; return 1; }
    run "$WR" check "$P"
    [ "$output" = "ok" ] || { echo "$path: $output"; return 1; }
  done
}

@test "init <path>: no commit or ignore word is a usage error and changes nothing" {
  config
  cp "$P/SPINE.md" "$BATS_TEST_TMPDIR/before"
  run "$WR" init "$P" "$BATS_TEST_TMPDIR/repo"
  [ "$status" -eq 2 ]
  run "$WR" init "$P" "$BATS_TEST_TMPDIR/repo" maybe
  [ "$status" -eq 2 ]
  cmp "$P/SPINE.md" "$BATS_TEST_TMPDIR/before"
  [ ! -e "$P/Work" ]
}

@test "init: a path that is not a folder is refused and nothing changes" {
  config
  cp "$P/SPINE.md" "$BATS_TEST_TMPDIR/before"
  run "$WR" init "$P" "$BATS_TEST_TMPDIR/nowhere" ignore
  [ "$status" -eq 1 ]
  [ "$output" = "refused: no task repository at $BATS_TEST_TMPDIR/nowhere" ]
  cmp "$P/SPINE.md" "$BATS_TEST_TMPDIR/before"
  [ ! -e "$P/Work" ]
  [ ! -e "$P/.gitignore" ]
}

@test "init: the project itself or a folder that holds it is refused and nothing changes" {
  config
  cp "$P/SPINE.md" "$BATS_TEST_TMPDIR/before"
  for path in . "$P" .. "$BATS_TEST_TMPDIR" /; do
    run "$WR" init "$P" "$path" commit
    [ "$status" -eq 1 ] || { echo "$path: $status $output"; return 1; }
    [[ "$output" == "refused: $path is the project folder or a folder that holds it"* ]] || { echo "$path: $output"; return 1; }
    cmp "$P/SPINE.md" "$BATS_TEST_TMPDIR/before" || { echo "$path: config changed"; return 1; }
    [ ! -e "$P/Work" ] && [ ! -L "$P/Work" ] || { echo "$path: Work made"; return 1; }
  done
  (cd "$P" && "$WR" init . . ignore) && { echo "init . . accepted"; return 1; }
  [ ! -L "$P/Work" ] && [ ! -e "$P/.gitignore" ] || { echo "init . . changed the disk"; return 1; }
}

@test "init: a Work line already there is refused" {
  config '- Work: /Work'
  run "$WR" init "$P" folder
  [ "$status" -eq 1 ]
  [ "$output" = "refused: the task root is already set (work)" ]
}

@test "init: a Tasks line already there is refused" {
  config '- Tasks: /Tasks'
  run "$WR" init "$P" folder
  [ "$status" -eq 1 ]
  [ "$output" = "refused: the task root is already set (tasks-line)" ]
}

@test "init: a Tasks folder already there is refused" {
  config
  mkdir "$P/Tasks"
  run "$WR" init "$P" "$BATS_TEST_TMPDIR/repo" commit
  [ "$status" -eq 1 ]
  [ "$output" = "refused: the task root is already set (legacy)" ]
  [ ! -e "$P/Work" ]
}

@test "init: a Work folder or link already in the project is refused for a path and nothing changes" {
  config
  mkdir "$P/Work"
  cp "$P/SPINE.md" "$BATS_TEST_TMPDIR/before"
  run "$WR" init "$P" "$BATS_TEST_TMPDIR/repo" commit
  [ "$status" -eq 1 ]
  [[ "$output" == "refused: "* ]] || { echo "$output"; return 1; }
  cmp "$P/SPINE.md" "$BATS_TEST_TMPDIR/before"
  [ ! -L "$P/Work" ]
}

@test "init: a config with no ## Paths gets the block" {
  printf '## Project settings\n\n- Language: en\n' >"$P/SPINE.md"
  run "$WR" init "$P" folder
  [ "$status" -eq 0 ]
  [ "$(cat "$P/SPINE.md")" = "$(printf '## Project settings\n\n- Language: en\n\n## Paths\n\n- Work: /Work')" ]
}

@test "init: an empty Work line is filled in place" {
  config '- Sources: /Sources' '- Work:'
  run "$WR" init "$P" folder
  [ "$status" -eq 0 ]
  [ "$(grep -c 'Work:' "$P/SPINE.md")" -eq 1 ]
  grep -qx -- '- Work: /Work' "$P/SPINE.md"
}

@test "init: the legacy config name is written in place" {
  printf '## Paths\n\n- Sources: /Sources\n' >"$P/CLAUDE-spine-toolkit.md"
  run "$WR" init "$P" folder
  [ "$status" -eq 0 ]
  grep -qx -- '- Work: /Work' "$P/CLAUDE-spine-toolkit.md"
  [ ! -e "$P/SPINE.md" ]
}
