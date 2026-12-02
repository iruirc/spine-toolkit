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

@test "no Tasks line gives <project>/Tasks" {
  paths '- Sources: /Sources'
  run root_of
  [ "$status" -eq 0 ]
  [ "$output" = "$P/Tasks" ]
}

@test "empty Tasks line gives <project>/Tasks" {
  paths '- Tasks:   '
  run root_of
  [ "$output" = "$P/Tasks" ]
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

@test "task_folders with no Tasks line is unchanged" {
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
