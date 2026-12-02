#!/usr/bin/env bats
# scripts/lib/tasks.py is the one reader of Tasks/: docs-route and the directions script both
# stand on it. A task read wrong here is read wrong everywhere, silently.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  PROJ="$BATS_TEST_TMPDIR/proj"
  mkdir -p "$PROJ/Tasks"
}

py() {
  python3 -c "import sys; sys.dont_write_bytecode = True; sys.path.insert(0, '$ROOT/scripts/lib'); import tasks; $1"
}

@test "task_folders skips .git, _calibration and non-task folders" {
  mkdir -p "$PROJ/Tasks/.git/hooks" "$PROJ/Tasks/_calibration/x" "$PROJ/Tasks/TODO/notes" "$PROJ/Tasks/TODO/001-foo-bar"
  run py "print(tasks.task_folders('$PROJ'))"
  [ "$status" -eq 0 ]
  [ "$output" = "['Tasks/TODO/001-foo-bar']" ]
}

@test "load_tasks reads direction, depends, date and steps" {
  t="$PROJ/Tasks/ACTIVE/001-foo-bar"
  mkdir -p "$t/1.step" "$t/10.step" "$t/2.step" "$t/address-form.step"
  printf '**Date:** 2026-11-01\n\n[DIRECTION] = [audio]\n[DEPENDS] = [002-baz-qux , 003-a-b/2,]\n' >"$t/Task.md"
  printf '[STATUS] = [DONE]\n[DEPENDS] = [1]\n' >"$t/1.step/Task.md"
  run py "
t = tasks.load_tasks('$PROJ')['001-foo-bar']
s = {x.name: x for x in t.steps}
print(t.number, t.status, t.path, t.direction, t.opened)
print(t.depends)
print([x.name for x in t.steps])
print(s['1'].status, s['2'].status, s['10'].depends, s['address-form'].depends)
print(tasks.load_tasks('$PROJ').keys())"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "001 ACTIVE Tasks/ACTIVE/001-foo-bar audio 2026-11-01" ]
  [ "${lines[1]}" = "['002-baz-qux', '003-a-b/2']" ]
  [ "${lines[2]}" = "['1', '2', '10', 'address-form']" ]
  [ "${lines[3]}" = "DONE None [] []" ]
  [ "${lines[4]}" = "dict_keys(['001-foo-bar'])" ]
}

@test "load_tasks reads steps of steps" {
  t="$PROJ/Tasks/ACTIVE/001-foo-bar"
  mkdir -p "$t/3d.step/01.step" "$t/3d.step/10.step" "$t/3d.step/2.step" "$t/4.step"
  run py "
t = tasks.load_tasks('$PROJ')['001-foo-bar']
print([(p, d) for p, d, _ in tasks.walk_steps(t.steps)])"
  [ "$status" -eq 0 ]
  [ "$output" = "[('4', 1), ('3d', 1), ('3d/01', 2), ('3d/2', 2), ('3d/10', 2)]" ]
}

@test "find_step follows a path" {
  t="$PROJ/Tasks/ACTIVE/001-foo-bar"
  mkdir -p "$t/3d.step/01.step"
  printf '[STATUS] = [DONE]\n' >"$t/3d.step/01.step/Task.md"
  run py "
t = tasks.load_tasks('$PROJ')['001-foo-bar']
print(tasks.find_step(t, '3d/01').status)
print(tasks.find_step(t, '3d/99'))
print(tasks.find_step(t, '01'))"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "DONE" ]
  [ "${lines[1]}" = "None" ]
  [ "${lines[2]}" = "None" ]
}

@test "a commented field is not a value" {
  t="$PROJ/Tasks/TODO/001-foo-bar"
  mkdir -p "$t"
  printf '# [DIRECTION] = [audio]\n' >"$t/Task.md"
  run py "print(tasks.load_tasks('$PROJ')['001-foo-bar'].direction)"
  [ "$status" -eq 0 ]
  [ "$output" = "None" ]
}

@test "list_field splits on commas, strips and drops empty items" {
  run py "print(tasks.list_field(' a , b,, c/2 ,'), tasks.list_field(None), tasks.list_field(''))"
  [ "$output" = "['a', 'b', 'c/2'] [] []" ]
}

@test "SLUG needs a letter to start the first word" {
  run py "print(tasks.SLUG.findall('001-foo-bar 555-123-4567 100-1-2 042-9lives-x 120-a1-b2'))"
  [ "$status" -eq 0 ]
  [ "$output" = "['001-foo-bar', '120-a1-b2']" ]
}

@test "SLUG ignores one-word numbers" {
  run py "print(tasks.SLUG.findall('001-foo-bar 100-track x001-foo-bar see 002-a-b-c.'))"
  [ "$status" -eq 0 ]
  [ "$output" = "['001-foo-bar', '002-a-b-c']" ]
}
