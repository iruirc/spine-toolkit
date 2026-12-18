#!/usr/bin/env bats
# A task repository behind a link at the task root, the project's SPINE.md above the link and nothing above the
# task's physical path. Through the link every core script that takes a task folder finds the
# config; the physical path, spelled through the task root by task-dir.sh, is the same task; handed on bare,
# the resolver stops. A lint that resolved the path itself before asking task-ranges.sh or the
# resolver lost the config on every Validation and Review of such a task.
#
# Three layouts, the link pointing down and up, and a root the config names:
#   down/proj/Tasks -> ../proj-tasks
#   up/a/b/proj/Tasks -> ../../Tasks
#   work/proj/Work -> ../x-tasks, with "- Tasks: /Work/tasks" in proj/SPINE.md: the task root is the
#   folder "tasks" in the repository behind the link, the physical path is work/x-tasks/tasks

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  S="$ROOT/scripts"
  W="$BATS_TEST_TMPDIR/work space"
  build "$W/down/proj" "$W/down/proj-tasks" Tasks ../proj-tasks "$W/down/proj-tasks"
  build "$W/up/a/b/proj" "$W/up/a/Tasks" Tasks ../../Tasks "$W/up/a/Tasks"
  build "$W/work/proj" "$W/work/x-tasks/tasks" Work ../x-tasks "$W/work/x-tasks" '- Tasks: /Work/tasks'
}

repo() { git -C "$1" init -q -b main; commit "$1" "$2"; }

commit() {
  echo "$2 $RANDOM" >>"$1/$2"
  git -C "$1" add -- "$2"
  git -C "$1" -c user.name=t -c user.email=t@t commit -qm "$2"
}

# build <project root> <physical task root> <link name> <link target> <physical task repository>
# [<Paths line>]: both repositories, the task, its Base.md, and one commit in the project after it.
build() {
  local p="$1" r="$2" g="$5"
  mkdir -p "$p/Docs" "$r/ACTIVE/007-alpha"
  ln -s "$4" "$p/$3"
  printf '# Project\n' >"$p/SPINE.md"
  [ -z "${6:-}" ] || printf '\n## Paths\n\n%s\n' "$6" >>"$p/SPINE.md"
  printf '%s\n' "$3" >"$p/.gitignore"
  printf '# Report\n\nThe topic.\n\n## Where sources disagree\n\nNothing.\n' >"$p/Docs/Report.md"
  git -C "$p" init -q -b main
  git -C "$p" add SPINE.md .gitignore Docs
  git -C "$p" -c user.name=t -c user.email=t@t commit -qm init
  printf '[TASK_TYPE] = [FEATURE]\n' >"$r/ACTIVE/007-alpha/Task.md"
  repo "$g" tasks.txt
  "$S/task-ranges.sh" record "$(logical "$p" "$3" "$r" "$g")/ACTIVE/007-alpha"
  commit "$p" a.txt
}

# logical <project root> <link name> <physical task root> <physical task repository>: the task root
# spelled through the link: <project>/<link>, plus the folder the root holds inside the repository.
logical() { printf '%s\n' "$1/$2${3#"$4"}"; }

# layouts: "<project root>|<physical task root>|<task root through the link>|<task repository>"
layouts() {
  printf '%s\n' "$W/down/proj|$W/down/proj-tasks|$W/down/proj/Tasks|$W/down/proj-tasks" \
    "$W/up/a/b/proj|$W/up/a/Tasks|$W/up/a/b/proj/Tasks|$W/up/a/Tasks" \
    "$W/work/proj|$W/work/x-tasks/tasks|$W/work/proj/Work/tasks|$W/work/x-tasks"
}

@test "task-dir.sh spells the physical path through the task root" {
  while IFS='|' read -r P R T G; do
    run --separate-stderr "$S/task-dir.sh" "$R/ACTIVE/007-alpha" --from "$P"
    [ "$status" -eq 0 ] && [ "$output" = "$T/ACTIVE/007-alpha" ] || { echo "$P: $status $output $stderr"; return 1; }
  done < <(layouts)
}

@test "the resolver: the project's config through the link, a stop on the physical path" {
  while IFS='|' read -r P R T G; do
    run --separate-stderr "$S/resolve-settings.sh" json "$T/ACTIVE/007-alpha"
    [ "$status" -eq 0 ] || { echo "$P: $status $stderr"; return 1; }
    cfg="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["project_config"])' <<<"$output")"
    [ "$cfg" -ef "$P/SPINE.md" ] || { echo "$P: $cfg"; return 1; }
    run --separate-stderr "$S/resolve-settings.sh" json "$R/ACTIVE/007-alpha"
    [ "$status" -eq 2 ] || { echo "$P: $status"; return 1; }
    grep -qF 'no project config (SPINE.md) at or above' <<<"$stderr" || { echo "$P: $stderr"; return 1; }
  done < <(layouts)
}

@test "task-ranges.sh ranges answers through the link" {
  while IFS='|' read -r P R T G; do
    run --separate-stderr "$S/task-ranges.sh" ranges "$T/ACTIVE/007-alpha" --since base
    [ "$status" -eq 0 ] || { echo "$P: $status $stderr"; return 1; }
    python3 -c 'import json,sys; r=json.load(sys.stdin)["repos"]; sys.exit(0 if r["."]["commits"] == 1 else 1)' <<<"$output" \
      || { echo "$P: $output"; return 1; }
  done < <(layouts)
}

@test "lint-validation-scope.sh answers through the link" {
  while IFS='|' read -r P R T G; do
    t="$T/ACTIVE/007-alpha"
    printf '[VALIDATION_STATUS] = FAILED\n\n## Regression set\n\n| Repository | Module | Why | Run | Tests | HEAD | Log |\n|---|---|---|---|---|---|---|\n' >"$t/Validation.md"
    run --separate-stderr "$S/lint-validation-scope.sh" "$t"
    [ "$status" -eq 1 ] || { echo "$P: $status $output $stderr"; return 1; }
    grep -qx 'Validation.md: missing: \. has changes and no row (## Regression set)' <<<"$output" || { echo "$P: $output"; return 1; }
  done < <(layouts)
}

@test "lint-report-links.sh finds the project root through the link" {
  while IFS='|' read -r P R T G; do
    t="$T/ACTIVE/007-alpha"
    # The lint resolves links from the task's physical folder against the physical project root.
    l="$(python3 -c 'import os,sys;r=os.path.realpath;print(os.path.relpath(r(sys.argv[1]),r(sys.argv[2])))' "$P/Docs/Report.md" "$t")"
    printf '# Plan\n\n[REPORT_DECISION] = needed\n[REPORT_PATH] = Docs/Report.md\n\n[r](%s)\n' "$l" >"$t/Plan.md"
    printf '# Done\n\n[r](%s)\n' "$l" >"$t/Done.md"
    # The folders above the status folder are not the task's: the walk stops at ACTIVE.
    printf '# Report\n\nKept in %s, %s and %s.\n\n## Where sources disagree\n\nNothing.\n' \
      "$(basename "$R")" "$(basename "$G")" "$(basename "$T")" >"$P/Docs/Report.md"
    run --separate-stderr "$S/lint-report-links.sh" "$t"
    [ "$status" -eq 0 ] || { echo "$P: $status $output $stderr"; return 1; }
  done < <(layouts)
}

@test "the task repository is one of the task's: names, unreachable, commits, owners" {
  while IFS='|' read -r P R T G; do
    t="$T/ACTIVE/007-alpha"
    # two commits that touch this task's folder, the way a phase-closing commit does
    rel="${R#"$G"}"; rel="${rel#/}"; note="${rel:+$rel/}ACTIVE/007-alpha/Note.md"
    commit "$G" "$note"
    a="$(git -C "$G" rev-parse HEAD)"
    commit "$G" "$note"
    b="$(git -C "$G" rev-parse HEAD)"
    run --separate-stderr "$S/task-ranges.sh" names "$t"
    [ "$status" -eq 0 ] || { echo "$P: $status $stderr"; return 1; }
    [ "$(wc -l <<<"$output" | tr -d ' ')" -eq 2 ] && [ "$(sed -n 1p <<<"$output")" = "proj ." ] \
      && [[ "$(sed -n 2p <<<"$output")" == "$(basename "$G") "* ]] || { echo "$P: $output"; return 1; }
    run --separate-stderr "$S/task-ranges.sh" unreachable "$t" "$a" "$b"
    [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$P: unreachable $status $output $stderr"; return 1; }
    run --separate-stderr "$S/task-ranges.sh" commits "$t" "$a..$b"
    [ "$status" -eq 0 ] && [ "$output" = "$(printf '%s\n%s' "$a" "$b")" ] || { echo "$P: commits $status $output $stderr"; return 1; }
    run --separate-stderr "$S/task-ranges.sh" owners "$t" "$b"
    [ "$status" -eq 0 ] && [ "$output" = "$b $(basename "$G")" ] || { echo "$P: owners $status $output $stderr"; return 1; }
  done < <(layouts)
}

@test "a Tasks folder inside the code repository is not a second repository" {
  p="$W/plain/proj"
  mkdir -p "$p/Tasks/ACTIVE/007-alpha"
  printf '# Project\n' >"$p/SPINE.md"
  printf '[TASK_TYPE] = [FEATURE]\n' >"$p/Tasks/ACTIVE/007-alpha/Task.md"
  git -C "$p" init -q -b main
  git -C "$p" add -A
  git -C "$p" -c user.name=t -c user.email=t@t commit -qm init
  "$S/task-ranges.sh" record "$p/Tasks/ACTIVE/007-alpha"
  commit "$p" a.txt
  head="$(git -C "$p" rev-parse HEAD)"
  run --separate-stderr "$S/task-ranges.sh" names "$p/Tasks/ACTIVE/007-alpha"
  [ "$status" -eq 0 ] && [ "$output" = "proj ." ] || { echo "$status $output $stderr"; return 1; }
  run --separate-stderr "$S/task-ranges.sh" unreachable "$p/Tasks/ACTIVE/007-alpha" "$head"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output $stderr"; return 1; }
}
