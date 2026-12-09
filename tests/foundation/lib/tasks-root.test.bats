#!/usr/bin/env bats
# The task root is one line of the project config, read in one place. A line read wrong sends every
# task folder, status move and permission to a different folder than the one the owner named, and a
# refused value replaced by the default would do it without a word.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  P="$BATS_TEST_TMPDIR/p"
  mkdir -p "$P"
}

py() {
  python3 -c "import sys; sys.dont_write_bytecode = True; sys.path.insert(0, '$ROOT/scripts/lib'); import tasks; $1"
}

# paths <line ...>: SPINE.md with a ## Paths block holding the lines
paths() {
  { printf '## Project settings\n\n## Paths\n\n'; printf '%s\n' "$@"; printf '\n## Rules\n\n- Tasks: /Elsewhere\n'; } >"$P/SPINE.md"
}

root_of() { py "print(tasks.tasks_root('$P/SPINE.md'))"; }

refused() {
  run py "
try:
    tasks.tasks_root('$P/SPINE.md')
except tasks.TasksRootError as e:
    print(e)
else:
    print('not refused')"
  [ "$status" -eq 0 ]
  case "$output" in "## Paths: Tasks '$1' "*) ;; *) echo "$output"; return 1 ;; esac
}

layout_of() { py "print(tasks.tasks_layout('$P/SPINE.md'))"; }

# link_error: the kind and the message of the WorkLinkError tasks_root raises, a line each
link_error() {
  py "
try:
    tasks.tasks_root('$P/SPINE.md')
except tasks.WorkLinkError as e:
    print(e.kind)
    print(e)
else:
    print('no error')"
}

work_refused() {
  run py "
try:
    tasks.tasks_root('$P/SPINE.md')
except tasks.WorkRootError as e:
    print(e)
else:
    print('not refused')"
  [ "$status" -eq 0 ]
  case "$output" in "## Paths: Work '$1' "*) ;; *) echo "$output"; return 1 ;; esac
}

@test "no lines, no Tasks folder gives <project>/Work/tasks" {
  paths '- Sources: /Sources'
  run root_of
  [ "$status" -eq 0 ]
  [ "$output" = "$P/Work/tasks" ]
  run layout_of
  [ "$output" = "default" ]
}

@test "empty Tasks line gives <project>/Work/tasks" {
  paths '- Tasks:   '
  run root_of
  [ "$output" = "$P/Work/tasks" ]
}

@test "no lines, a Tasks folder gives <project>/Tasks and layout legacy" {
  mkdir -p "$P/Tasks"
  paths '- Sources: /Sources'
  run root_of
  [ "$output" = "$P/Tasks" ]
  run layout_of
  [ "$output" = "legacy" ]
}

@test "no lines, a Tasks link gives <project>/Tasks and layout legacy" {
  ln -s ../missing-tasks "$P/Tasks"
  paths '- Sources: /Sources'
  run root_of
  [ "$output" = "$P/Tasks" ]
  run layout_of
  [ "$output" = "legacy" ]
}

@test "Work: /Work gives <project>/Work/tasks, layout work, nothing checked when Work is missing" {
  paths '- Work: /Work'
  run root_of
  [ "$status" -eq 0 ]
  [ "$output" = "$P/Work/tasks" ]
  run layout_of
  [ "$output" = "work" ]
  run py "print(tasks.work_link_state('$P/SPINE.md'))"
  [ "$output" = "none" ]
  [ ! -e "$P/Work" ]
}

@test "Work: without arrow over a link is accepted" {
  mkdir -p "$BATS_TEST_TMPDIR/tasks-repo"
  ln -s ../tasks-repo "$P/Work"
  paths '- Work: /Work'
  run root_of
  [ "$status" -eq 0 ]
  [ "$output" = "$P/Work/tasks" ]
}

@test "explicit Tasks: wins over Work:" {
  paths '- Work: /Work' '- Tasks: /Tasks'
  run root_of
  [ "$output" = "$P/Tasks" ]
  run layout_of
  [ "$output" = "tasks-line" ]
}

@test "Work: arrow, link ok gives the logical root" {
  mkdir -p "$BATS_TEST_TMPDIR/tasks-repo"
  ln -s ../tasks-repo "$P/Work"
  paths '- Work: /Work -> ../tasks-repo'
  run root_of
  [ "$status" -eq 0 ]
  [ "$output" = "$P/Work/tasks" ]
  run py "print(tasks.work_link_state('$P/SPINE.md'))"
  [ "$output" = "ok" ]
  run py "print(tasks.work_decl('$P/SPINE.md'))"
  [ "$output" = "('$P/Work', '../tasks-repo')" ]
}

@test "Work: arrow, no link, target there: missing-link and the ln command" {
  mkdir -p "$BATS_TEST_TMPDIR/tasks-repo"
  paths '- Work: /Work -> ../tasks-repo'
  run link_error
  [ "${lines[0]}" = "missing-link" ]
  [ "${lines[1]}" = "## Paths: Work '/Work -> ../tasks-repo': there is no link $P/Work; create it: ln -s ../tasks-repo $P/Work" ]
  [ ! -e "$P/Work" ]
}

@test "Work: arrow, no link, no target: missing-target names the absolute target, read physically" {
  paths '- Work: /Work -> ../tasks-repo'
  run link_error
  [ "${lines[0]}" = "missing-target" ]
  [ "${lines[1]}" = "## Paths: Work '/Work -> ../tasks-repo': the task repository ../tasks-repo ($(cd "$BATS_TEST_TMPDIR" && pwd -P)/tasks-repo) does not exist" ] || { echo "$output"; return 1; }
}

@test "Work: arrow over a folder: not-a-link, nothing changed on disk" {
  mkdir -p "$BATS_TEST_TMPDIR/tasks-repo" "$P/Work/tasks/TODO"
  paths '- Work: /Work -> ../tasks-repo'
  run link_error
  [ "${lines[0]}" = "not-a-link" ]
  [ "${lines[1]}" = "## Paths: Work '/Work -> ../tasks-repo': $P/Work is a folder, not the declared link to ../tasks-repo; move what it holds into the task repository, remove the folder, then: ln -s ../tasks-repo $P/Work" ]
  [ -d "$P/Work/tasks/TODO" ] && [ ! -L "$P/Work" ]
  [ -z "$(ls -A "$BATS_TEST_TMPDIR/tasks-repo")" ]
}

@test "Work: arrow, link elsewhere: wrong-target and the rm && ln command" {
  mkdir -p "$BATS_TEST_TMPDIR/tasks-repo" "$BATS_TEST_TMPDIR/other"
  ln -s ../other "$P/Work"
  paths '- Work: /Work -> ../tasks-repo'
  run link_error
  [ "${lines[0]}" = "wrong-target" ]
  [ "${lines[1]}" = "## Paths: Work '/Work -> ../tasks-repo': $P/Work links to ../other, not ../tasks-repo; replace it: rm $P/Work && ln -s ../tasks-repo $P/Work" ]
}

@test "a missing declared target is missing-target whatever link is at Work" {
  ln -s ../tasks-repo "$P/Work"
  paths '- Work: /Work -> ../tasks-repo'
  run link_error
  [ "${lines[0]}" = "missing-target" ] || { echo "$output"; return 1; }
  rm "$P/Work"
  ln -s ../nowhere "$P/Work"
  run link_error
  [ "${lines[0]}" = "missing-target" ] || { echo "$output"; return 1; }
  rm "$P/Work"
  mkdir -p "$BATS_TEST_TMPDIR/other"
  ln -s ../other "$P/Work"
  run link_error
  [ "${lines[0]}" = "missing-target" ] || { echo "$output"; return 1; }
}

@test "a dangling link to another folder is wrong-target when the declared target exists" {
  mkdir -p "$BATS_TEST_TMPDIR/tasks-repo"
  ln -s ../nowhere "$P/Work"
  paths '- Work: /Work -> ../tasks-repo'
  run link_error
  [ "${lines[0]}" = "wrong-target" ] || { echo "$output"; return 1; }
}

@test "a folder at Work stays not-a-link when the declared target is missing too" {
  mkdir -p "$P/Work/tasks/TODO"
  paths '- Work: /Work -> ../tasks-repo'
  run link_error
  [ "${lines[0]}" = "not-a-link" ] || { echo "$output"; return 1; }
  [ -d "$P/Work/tasks/TODO" ] && [ ! -L "$P/Work" ] || { echo "Work changed"; return 1; }
}

@test "an absolute target and a relative link to the same folder are ok" {
  mkdir -p "$BATS_TEST_TMPDIR/tasks-repo"
  ln -s ../tasks-repo "$P/Work"
  paths "- Work: /Work -> $BATS_TEST_TMPDIR/tasks-repo"
  run py "print(tasks.work_link_state('$P/SPINE.md'))"
  [ "$output" = "ok" ]
  run root_of
  [ "$output" = "$P/Work/tasks" ]
}

# alias_project: the project at <tmp>/alias/p, where alias is a link to <tmp>/deep/real, so a `..`
# out of the project reads one folder logically and another physically; PHYS is the physical real
alias_project() {
  mkdir -p "$BATS_TEST_TMPDIR/deep/real/p" "$BATS_TEST_TMPDIR/deep/real/repo"
  ln -s "$BATS_TEST_TMPDIR/deep/real" "$BATS_TEST_TMPDIR/alias"
  P="$BATS_TEST_TMPDIR/alias/p"
  PHYS="$(cd "$BATS_TEST_TMPDIR/deep/real" && pwd -P)"
}

@test "under a linked folder, a link to ../repo is ok through either spelling of the project" {
  alias_project
  paths '- Work: /Work -> ../repo'
  ln -s ../repo "$P/Work"
  for c in "$P" "$PHYS/p"; do
    run py "print(tasks.work_link_state('$c/SPINE.md'))"
    [ "$output" = "ok" ] || { echo "$c: $output"; return 1; }
    run py "print(tasks.tasks_root('$c/SPINE.md'))"
    [ "$output" = "$c/Work/tasks" ] || { echo "$c: $output"; return 1; }
    run "$ROOT/scripts/work-root.sh" check "$c"
    [ "$output" = "ok" ] || { echo "$c: $output"; return 1; }
  done
}

@test "under a linked folder, a target is read from the physical folder of the link, as the kernel reads it" {
  alias_project
  mkdir -p "$BATS_TEST_TMPDIR/deep/sib"
  paths '- Work: /Work -> ../../sib'
  ln -s ../../sib "$P/Work"
  [ -d "$P/Work" ] || { echo "the kernel does not reach ../../sib"; return 1; }
  for c in "$P" "$PHYS/p"; do
    run py "print(tasks.work_link_state('$c/SPINE.md'))"
    [ "$output" = "ok" ] || { echo "$c: $output"; return 1; }
    run "$ROOT/scripts/work-root.sh" check "$c"
    [ "$output" = "ok" ] || { echo "$c: $output"; return 1; }
  done
}

@test "under a linked folder, missing-target names the physical absolute target" {
  alias_project
  rmdir "$PHYS/repo"
  paths '- Work: /Work -> ../repo'
  run link_error
  [ "${lines[0]}" = "missing-target" ] || { echo "$output"; return 1; }
  [ "${lines[1]}" = "## Paths: Work '/Work -> ../repo': the task repository ../repo ($PHYS/repo) does not exist" ] || { echo "$output"; return 1; }
  ln -s ../repo "$P/Work"
  run link_error
  [ "${lines[0]}" = "missing-target" ] || { echo "$output"; return 1; }
  run RS tasks-root "$P"
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
  [[ "$output" == *"($PHYS/repo) does not exist"* ]] || { echo "$output"; return 1; }
}

@test "Work: arrow and a Tasks folder: Work/tasks, layout work" {
  mkdir -p "$BATS_TEST_TMPDIR/tasks-repo" "$P/Tasks"
  ln -s ../tasks-repo "$P/Work"
  paths '- Work: /Work -> ../tasks-repo'
  run root_of
  [ "$output" = "$P/Work/tasks" ]
  run layout_of
  [ "$output" = "work" ]
}

@test "the commands quote paths with spaces" {
  P="$BATS_TEST_TMPDIR/p q"
  mkdir -p "$P" "$BATS_TEST_TMPDIR/tasks repo"
  paths "- Work: /Work -> ../tasks repo"
  run link_error
  [ "${lines[0]}" = "missing-link" ]
  case "${lines[1]}" in *"ln -s '../tasks repo' '$P/Work'") ;; *) echo "${lines[1]}"; return 1 ;; esac
}

@test "Tasks: /Tasks with Work arrow missing is not checked" {
  paths '- Work: /Work -> ../tasks-repo' '- Tasks: /Tasks'
  run root_of
  [ "$status" -eq 0 ]
  [ "$output" = "$P/Tasks" ]
}

@test "check_under_work checks only paths under Work" {
  paths '- Work: /Work -> ../tasks-repo'
  run py "tasks.check_under_work('$P/SPINE.md', '$P/Other/d'); print('clear')"
  [ "$output" = "clear" ]
  run py "tasks.check_under_work('$P/SPINE.md', '$P/Work/directions')"
  [ "$status" -ne 0 ]
  case "$output" in *"WorkLinkError: ## Paths: Work "*) ;; *) echo "$output"; return 1 ;; esac
}

@test "refuses Work ~/x" {
  paths '- Work: ~/x'
  work_refused '~/x'
}

@test "refuses Work / (the project itself)" {
  paths '- Work: /'
  work_refused '/'
}

@test "refuses Work /../x" {
  paths '- Work: /../x -> ../t'
  work_refused '/../x -> ../t'
}

@test "/Tasks/ and blanks give <project>/Tasks" {
  paths '  -   Tasks:   /Tasks/   '
  run root_of
  [ "$output" = "$P/Tasks" ]
}

@test "the guidance paragraph is not a Tasks line" {
  { printf '## Paths\n\n(optional: "- Sources: /Sources",\n- Tasks: /Nope\n"- Directions: /Directions")\n\n- Tasks: /Work/t\n'; } >"$P/SPINE.md"
  run root_of
  [ "$output" = "$P/Work/t" ]
}

@test "/Work/tasks through a link stays logical" {
  mkdir -p "$BATS_TEST_TMPDIR/x-tasks/tasks"
  ln -s ../x-tasks "$P/Work"
  paths '- Tasks: /Work/tasks'
  run root_of
  [ "$output" = "$P/Work/tasks" ]
}

@test "refuses ~" {
  paths '- Tasks: ~/tasks'
  refused '~/tasks'
}

@test "refuses /../x" {
  paths '- Tasks: /../x'
  refused '/../x'
}

@test "refuses / (the project itself)" {
  paths '- Tasks: /'
  refused '/'
}

@test "refuses the Directions folder" {
  paths '- Directions: /Work/d' '- Tasks: /Work/d'
  refused '/Work/d'
}

@test "refuses a path inside Directions" {
  paths '- Directions: /Work/d' '- Tasks: /Work/d/t'
  refused '/Work/d/t'
}

@test "a sibling of Directions is not inside it" {
  paths '- Directions: /Work/d' '- Tasks: /Work/dt'
  run root_of
  [ "$output" = "$P/Work/dt" ]
}

@test "find_config prefers SPINE.md and walks up" {
  mkdir -p "$P/a/b"
  : >"$P/SPINE.md"
  : >"$P/CLAUDE-spine-toolkit.md"
  run py "print(tasks.find_config('$P/a/b'))"
  [ "$output" = "$P/SPINE.md" ]
  rm "$P/SPINE.md"
  run py "print(tasks.find_config('$P/a/b'))"
  [ "$output" = "$P/CLAUDE-spine-toolkit.md" ]
}

@test "task_folders on the Work layout" {
  mkdir -p "$BATS_TEST_TMPDIR/x-tasks/tasks/ACTIVE/001-a-a"
  : >"$BATS_TEST_TMPDIR/x-tasks/tasks/ACTIVE/001-a-a/Task.md"
  ln -s ../x-tasks "$P/Work"
  paths '- Tasks: /Work/tasks'
  run py "print(tasks.task_folders('$P'))"
  [ "$output" = "['Work/tasks/ACTIVE/001-a-a']" ]
  run py "t = tasks.load_tasks('$P')['001-a-a']; print(t.status, t.slug, t.path)"
  [ "$output" = "ACTIVE 001-a-a Work/tasks/ACTIVE/001-a-a" ]
}

@test "task_folders with no lines reads a legacy Tasks folder" {
  mkdir -p "$P/Tasks/ACTIVE/001-a-a"
  paths '- Sources: /Sources'
  run py "print(tasks.task_folders('$P'))"
  [ "$output" = "['Tasks/ACTIVE/001-a-a']" ]
}

@test "task_folders with no config reads <project>/Tasks" {
  mkdir -p "$P/Tasks/ACTIVE/001-a-a"
  run py "print(tasks.task_folders('$P'))"
  [ "$output" = "['Tasks/ACTIVE/001-a-a']" ]
}

@test "task_folders with a missing root and no link is empty" {
  paths '- Work: /Work'
  run py "print(tasks.task_folders('$P'))"
  [ "$output" = "[]" ]
}

@test "task_folders lets a broken declared link through" {
  paths '- Work: /Work -> ../tasks-repo'
  run py "tasks.task_folders('$P')"
  [ "$status" -ne 0 ]
  case "$output" in *"WorkLinkError: ## Paths: Work "*) ;; *) echo "$output"; return 1 ;; esac
}

@test "task_folders lets a refused value through" {
  paths '- Tasks: /'
  run py "tasks.task_folders('$P')"
  [ "$status" -ne 0 ]
  case "$output" in *"TasksRootError: ## Paths: Tasks '/' "*) ;; *) echo "$output"; return 1 ;; esac
}

# resolve-settings.sh: the same root as a field of the contract and as a command of its own

RS() { SPINE_PLUGIN_REGISTRY="$BATS_TEST_TMPDIR/no-registry.json" "$ROOT/scripts/resolve-settings.sh" "$@"; }

contract_field() { python3 -c 'import json,sys; print("<%s>" % json.load(sys.stdin)[sys.argv[1]])' "$1"; }

@test "json prints tasks_root" {
  mkdir -p "$P/Tasks/ACTIVE/001-a-a"
  : >"$P/Tasks/ACTIVE/001-a-a/Task.md"
  paths '- Sources: /Sources'
  run RS json "$P/Tasks/ACTIVE/001-a-a"
  [ "$status" -eq 0 ]
  [ "$(contract_field tasks_root <<<"$output")" = "<$P/Tasks>" ]
  mkdir -p "$BATS_TEST_TMPDIR/x-tasks/tasks/ACTIVE/001-a-a"
  : >"$BATS_TEST_TMPDIR/x-tasks/tasks/ACTIVE/001-a-a/Task.md"
  ln -s ../x-tasks "$P/Work"
  paths '- Tasks: /Work/tasks'
  run RS json "$P/Work/tasks/ACTIVE/001-a-a"
  [ "$status" -eq 0 ]
  [ "$(contract_field tasks_root <<<"$output")" = "<$P/Work/tasks>" ]
}

@test "json prints an empty tasks_root with no config" {
  mkdir -p "$BATS_TEST_TMPDIR/bare"
  run RS json "$BATS_TEST_TMPDIR/bare"
  [ "$status" -eq 0 ]
  [ "$(contract_field tasks_root <<<"$output")" = "<>" ]
}

@test "json refuses a bad Tasks line" {
  mkdir -p "$P/Tasks/ACTIVE/001-a-a"
  : >"$P/Tasks/ACTIVE/001-a-a/Task.md"
  paths '- Tasks: /'
  run RS json "$P/Tasks/ACTIVE/001-a-a"
  [ "$status" -eq 2 ]
  case "$output" in *"## Paths: Tasks '/' "*) ;; *) echo "$output"; return 1 ;; esac
}

@test "tasks-root from a nested folder" {
  mkdir -p "$P/Work/tasks/ACTIVE/001-a-a"
  paths '- Tasks: /Work/tasks'
  run RS tasks-root "$P/Work/tasks/ACTIVE/001-a-a"
  [ "$status" -eq 0 ]
  [ "$output" = "$P/Work/tasks" ]
}

@test "tasks-root with no config exits 2" {
  mkdir -p "$BATS_TEST_TMPDIR/bare"
  run RS tasks-root "$BATS_TEST_TMPDIR/bare"
  [ "$status" -eq 2 ]
  [ "$output" = "no project config (SPINE.md) at or above $BATS_TEST_TMPDIR/bare" ]
}

@test "tasks-root with no argument uses the current folder" {
  mkdir -p "$P/Work/tasks/ACTIVE"
  paths '- Tasks: /Work/tasks'
  cd "$P/Work/tasks/ACTIVE"
  run RS tasks-root
  [ "$status" -eq 0 ]
  [ "$output" = "$P/Work/tasks" ]
}

@test "tasks-root names a refused Tasks line" {
  paths '- Tasks: ~/x'
  run RS tasks-root "$P"
  [ "$status" -eq 2 ]
  case "$output" in "## Paths: Tasks '~/x' "*) ;; *) echo "$output"; return 1 ;; esac
}

@test "tasks-layout prints the layout word" {
  mkdir -p "$P/Tasks"
  paths '- Sources: /Sources'
  run RS tasks-layout "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "legacy" ]
  paths '- Work: /Work'
  run RS tasks-layout "$P"
  [ "$output" = "work" ]
}

@test "tasks-layout names a refused line and a missing config" {
  paths '- Work: ~/x'
  run RS tasks-layout "$P"
  [ "$status" -eq 2 ]
  case "$output" in "## Paths: Work '~/x' "*) ;; *) echo "$output"; return 1 ;; esac
  mkdir -p "$BATS_TEST_TMPDIR/bare"
  run RS tasks-layout "$BATS_TEST_TMPDIR/bare"
  [ "$status" -eq 2 ]
  [ "$output" = "no project config (SPINE.md) at or above $BATS_TEST_TMPDIR/bare" ]
}

@test "tasks-root names a broken declared link" {
  paths '- Work: /Work -> ../tasks-repo'
  run RS tasks-root "$P"
  [ "$status" -eq 2 ]
  case "$output" in "## Paths: Work '/Work -> ../tasks-repo': the task repository "*) ;; *) echo "$output"; return 1 ;; esac
}
