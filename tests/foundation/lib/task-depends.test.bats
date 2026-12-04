#!/usr/bin/env bats
# A task that waits for another names it in [DEPENDS]. At the task's first run the orchestrator asks
# this script which of those are not DONE and how to run each (Resolution Algorithm, step 1.6). It
# reads only the folder's own Task.md, directions on or off, and "met" is only DONE, as in the
# direction tables (conventions/directions.md, Statuses).

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  TDP="$ROOT/scripts/task-depends.sh"
  PROJ="$BATS_TEST_TMPDIR/proj"
  mkdir -p "$PROJ/Tasks"
  : >"$PROJ/SPINE.md"
  task ACTIVE 182-ui-api '[TASK_TYPE] = [EPIC]'
  step 182-ui-api 3d.step '[STATUS] = [PENDING]'
  step 182-ui-api 3d.step/01.step '[STATUS] = [PENDING]'
  step 182-ui-api 21.step '[STATUS] = [DONE]'
}

# task <STATUS> <slug> [<Task.md line>...]
task() {
  local st="$1" slug="$2"; shift 2
  mkdir -p "$PROJ/Tasks/$st/$slug"
  printf '%s\n' '# Task' "$@" >"$PROJ/Tasks/$st/$slug/Task.md"
}

# step <epic slug> <path under the epic> [<Task.md line>...] — the epic lives in ACTIVE
step() {
  local epic="$1" rel="$2"; shift 2
  mkdir -p "$PROJ/Tasks/ACTIVE/$epic/$rel"
  printf '%s\n' '# Step' "$@" >"$PROJ/Tasks/ACTIVE/$epic/$rel/Task.md"
}

waiting() { task TODO 226-wait "$@"; W="$PROJ/Tasks/TODO/226-wait"; }

@test "no field, no output" {
  waiting
  run --separate-stderr "$TDP" "$W"
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "a commented field is no field" {
  task ACTIVE 218-dep
  waiting '# [DEPENDS] = [218-dep]'
  run --separate-stderr "$TDP" "$W"
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "every dependency DONE is met" {
  task DONE 218-dep
  waiting '[DEPENDS] = [218-dep, 182-ui-api/21]'
  run --separate-stderr "$TDP" "$W"
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "an open task prints its status and its folder name" {
  task ACTIVE 218-dep
  waiting '[DEPENDS] = [218-dep]'
  run --separate-stderr "$TDP" "$W"
  [ "$status" -eq 1 ]
  [ "$output" = "$(printf '218-dep\tACTIVE\t218-dep')" ]
}

@test "an open step prints an absolute path task-dir.sh resolves" {
  waiting '[DEPENDS] = [182-ui-api/3d/01]'
  run --separate-stderr "$TDP" "$W"
  [ "$status" -eq 1 ]
  [ "$output" = "$(printf '182-ui-api/3d/01\tPENDING\t%s' "$PROJ/Tasks/ACTIVE/182-ui-api/3d.step/01.step")" ]
  arg="$(cut -f3 <<<"$output")"
  run --separate-stderr "$ROOT/scripts/task-dir.sh" "$arg" --from "$PROJ"
  [ "$status" -eq 0 ] || { echo "task-dir.sh: $status $stderr"; return 1; }
}

@test "closed without DONE prints the status and no argument" {
  task UNABLE_FIX 218-dep
  step 182-ui-api 21.step '[STATUS] = [SKIPPED]'
  waiting '[DEPENDS] = [218-dep, 182-ui-api/21]'
  run --separate-stderr "$TDP" "$W"
  [ "$status" -eq 1 ]
  [ "$output" = "$(printf '218-dep\tUNABLE_FIX\t\n182-ui-api/21\tSKIPPED\t')" ]
}

@test "a dependency that names nothing is missing" {
  waiting '[DEPENDS] = [999-nothing, 182-ui-api/77]'
  run --separate-stderr "$TDP" "$W"
  [ "$status" -eq 1 ]
  [ "$output" = "$(printf '999-nothing\tmissing\t\n182-ui-api/77\tmissing\t')" ]
}

@test "the order of [DEPENDS] is kept and met ones are left out" {
  task TODO 300-b; task DONE 218-dep; task TODO 100-a
  waiting '[DEPENDS] = [300-b, 218-dep, 100-a]'
  run --separate-stderr "$TDP" "$W"
  [ "$status" -eq 1 ]
  [ "$output" = "$(printf '300-b\tTODO\t300-b\n100-a\tTODO\t100-a')" ]
}

@test "an epic reads only its own field, not its steps'" {
  task ACTIVE 218-dep
  step 182-ui-api 3d.step/01.step '[STATUS] = [PENDING]' '[DEPENDS] = [218-dep]'
  run --separate-stderr "$TDP" "$PROJ/Tasks/ACTIVE/182-ui-api"
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "a step reads its own field" {
  task ACTIVE 218-dep
  step 182-ui-api 3d.step/01.step '[STATUS] = [PENDING]' '[DEPENDS] = [218-dep]'
  run --separate-stderr "$TDP" "$PROJ/Tasks/ACTIVE/182-ui-api/3d.step/01.step"
  [ "$status" -eq 1 ]
  [ "$output" = "$(printf '218-dep\tACTIVE\t218-dep')" ]
}

@test "refusals exit 2 with a reason and no traceback" {
  waiting
  mkdir -p "$PROJ/Tasks/TODO/empty" "$BATS_TEST_TMPDIR/bare/x"
  : >"$BATS_TEST_TMPDIR/bare/x/Task.md"
  for args in "" "$W|$W" "$PROJ/Tasks/TODO/empty" "$BATS_TEST_TMPDIR/bare/x"; do
    IFS='|' read -r -a a <<<"$args"
    run --separate-stderr "$TDP" "${a[@]}"
    [ "$status" -eq 2 ] || { echo "[$args]: $status"; return 1; }
    [ -n "$stderr" ] || { echo "[$args]: no reason"; return 1; }
    ! grep -q Traceback <<<"$stderr" || { echo "[$args]: $stderr"; return 1; }
  done
}
