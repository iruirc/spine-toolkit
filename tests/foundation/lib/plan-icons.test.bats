#!/usr/bin/env bats
# scripts/plan-icons.sh migrate rewrites the status icons of a project's Plan.md files to the set
# of conventions/status-icons.md. These tests hold which files it reaches, which lines it changes
# and that a second run finds nothing.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  PI="$ROOT/scripts/plan-icons.sh"
  PROJ="$BATS_TEST_TMPDIR/proj"
  mkdir -p "$PROJ/Tasks"
  printf '## Project settings\n\n## Paths\n' >"$PROJ/SPINE.md"
}

# task <status> <slug>: the task folder, its Task.md and a Plan.md with the old icons
task() {
  mkdir -p "$PROJ/Tasks/$1/$2"
  printf '# %s\n\n**Date:** 2026-01-02\n' "$2" >"$PROJ/Tasks/$1/$2/Task.md"
  plan "$PROJ/Tasks/$1/$2/Plan.md"
}

# step <task dir> <path like 3d/01>: the step folder, 3d/01 is 3d.step/01.step
step() {
  local dir="$1/$(printf '%s' "$2" | sed 's|/|.step/|g').step"
  mkdir -p "$dir"
  plan "$dir/Plan.md"
}

plan() {
  cat >"$1" <<'PLAN'
# Plan

| # | Phase | Status |
|---|-------|--------|
| 1 | one | ⬜ |
| 2 | two | 🔄 |
| 3 | three | ⏸ |
| 4 | four | 🚫 |
| 5 | five | ⊘ |
| 6 | six | ✅ |
| R2 | review fixes | ⏸ |

## Detail

- ⊘ left by owner, 2026-01-02

the ⬜ rows wait

## ⬜ Heading
PLAN
}

@test "migrate converts the table rows and the left-by-owner line" {
  task ACTIVE 001-a
  f="$PROJ/Tasks/ACTIVE/001-a/Plan.md"
  run "$PI" migrate "$PROJ"
  [ "$status" -eq 0 ]
  [ "$output" = "migrated Tasks/ACTIVE/001-a/Plan.md: 7 marks" ] || { echo "$output"; return 1; }
  grep -qxF '| 1 | one | ⚪ |' "$f"
  grep -qxF '| 2 | two | 🔵 |' "$f"
  grep -qxF '| 3 | three | ⏸️ |' "$f"
  grep -qxF '| 4 | four | ⛔ |' "$f"
  grep -qxF '| 5 | five | ⏭️ |' "$f"
  grep -qxF '| 6 | six | ✅ |' "$f"
  grep -qxF '| R2 | review fixes | ⏸️ |' "$f"
  grep -qxF -- '- ⏭️ left by owner, 2026-01-02' "$f"
  grep -qxF 'the ⬜ rows wait' "$f"
  grep -qxF '## ⬜ Heading' "$f"
}

@test "an existing ⏸️ is not doubled" {
  task ACTIVE 001-a
  f="$PROJ/Tasks/ACTIVE/001-a/Plan.md"
  printf '| 3 | three | ⏸️ |\n' >"$f"
  cp "$f" "$BATS_TEST_TMPDIR/before"
  run "$PI" migrate "$PROJ"
  [ "$status" -eq 0 ]
  [ "$output" = "nothing to migrate" ]
  cmp "$f" "$BATS_TEST_TMPDIR/before"
  [ "$(grep -c $'⏸️️' "$f")" -eq 0 ]
}

@test "migrate reaches DONE tasks and steps at depth 2" {
  task DONE 002-b
  task ACTIVE 003-c
  step "$PROJ/Tasks/ACTIVE/003-c" 3d/01
  run "$PI" migrate "$PROJ"
  [ "$status" -eq 0 ]
  grep -qxF '| 1 | one | ⚪ |' "$PROJ/Tasks/DONE/002-b/Plan.md"
  grep -qxF '| 1 | one | ⚪ |' "$PROJ/Tasks/ACTIVE/003-c/3d.step/01.step/Plan.md"
  grep -qxF '| 1 | one | ⚪ |' "$PROJ/Tasks/ACTIVE/003-c/Plan.md"
  [[ "$output" == *"migrated Tasks/ACTIVE/003-c/3d.step/01.step/Plan.md: 7 marks"* ]] || { echo "$output"; return 1; }
}

@test "migrate reads the tasks root from ## Paths" {
  printf '## Project settings\n\n## Paths\n\n- Tasks: /work/tasks\n' >"$PROJ/SPINE.md"
  mkdir -p "$PROJ/work/tasks/TODO/001-a"
  plan "$PROJ/work/tasks/TODO/001-a/Plan.md"
  run "$PI" migrate "$PROJ"
  [ "$status" -eq 0 ]
  [ "$output" = "migrated work/tasks/TODO/001-a/Plan.md: 7 marks" ] || { echo "$output"; return 1; }
  grep -qxF '| 1 | one | ⚪ |' "$PROJ/work/tasks/TODO/001-a/Plan.md"
}

@test "migrate leaves _archive alone" {
  task ACTIVE 001-a
  a="$PROJ/Tasks/ACTIVE/001-a/_archive/Plan-2026-01-01T000000.md"
  mkdir -p "$(dirname "$a")"
  plan "$a"
  cp "$a" "$BATS_TEST_TMPDIR/before"
  run "$PI" migrate "$PROJ"
  [ "$status" -eq 0 ]
  cmp "$a" "$BATS_TEST_TMPDIR/before"
  [[ "$output" != *_archive* ]] || { echo "$output"; return 1; }
}

@test "--dry-run writes nothing and shows the lines" {
  task ACTIVE 001-a
  f="$PROJ/Tasks/ACTIVE/001-a/Plan.md"
  cp "$f" "$BATS_TEST_TMPDIR/before"
  run "$PI" migrate "$PROJ" --dry-run
  [ "$status" -eq 0 ]
  cmp "$f" "$BATS_TEST_TMPDIR/before"
  [[ "$output" == *"would migrate Tasks/ACTIVE/001-a/Plan.md: 7 marks"* ]] || { echo "$output"; return 1; }
  printf '%s\n' "$output" | grep -qxF -- '- | 2 | two | 🔄 |'
  printf '%s\n' "$output" | grep -qxF -- '+ | 2 | two | 🔵 |'
}

@test "a second run changes nothing" {
  task ACTIVE 001-a
  task DONE 002-b
  run "$PI" migrate "$PROJ"
  [ "$status" -eq 0 ]
  cp "$PROJ/Tasks/ACTIVE/001-a/Plan.md" "$BATS_TEST_TMPDIR/a"
  cp "$PROJ/Tasks/DONE/002-b/Plan.md" "$BATS_TEST_TMPDIR/b"
  run "$PI" migrate "$PROJ"
  [ "$status" -eq 0 ]
  [ "$output" = "nothing to migrate" ]
  cmp "$PROJ/Tasks/ACTIVE/001-a/Plan.md" "$BATS_TEST_TMPDIR/a"
  cmp "$PROJ/Tasks/DONE/002-b/Plan.md" "$BATS_TEST_TMPDIR/b"
}

@test "line endings survive" {
  task ACTIVE 001-a
  f="$PROJ/Tasks/ACTIVE/001-a/Plan.md"
  printf '| 1 | one | ⬜ |\r\n| 2 | two | 🔄 |\r\n' >"$f"
  run "$PI" migrate "$PROJ"
  [ "$status" -eq 0 ]
  printf '| 1 | one | ⚪ |\r\n| 2 | two | 🔵 |\r\n' >"$BATS_TEST_TMPDIR/want"
  cmp "$f" "$BATS_TEST_TMPDIR/want"
}

@test "wrong arguments and a refused tasks root exit 1" {
  run "$PI"
  [ "$status" -eq 1 ]
  [[ "$output" == *usage* ]] || { echo "$output"; return 1; }
  run "$PI" migrate
  [ "$status" -eq 1 ]
  [[ "$output" == *usage* ]] || { echo "$output"; return 1; }
  run "$PI" frobnicate "$PROJ"
  [ "$status" -eq 1 ]
  [[ "$output" == *usage* ]] || { echo "$output"; return 1; }
  printf '## Project settings\n\n## Paths\n\n- Tasks: /..\n' >"$PROJ/SPINE.md"
  run "$PI" migrate "$PROJ"
  [ "$status" -eq 1 ]
  [[ "$output" == "## Paths: Tasks '/..'"* ]] || { echo "$output"; return 1; }
}

@test "no skill, prelude or profile writes an old icon" {
  run python3 -I - "$ROOT" <<'PY'
import os, re, sys
root = sys.argv[1]
old = re.compile('[⬜🔄🚫⊘]|⏸(?!️)')
for top in ('skills', 'workflow-src', 'workflows'):
    for dirpath, _, names in os.walk(os.path.join(root, top)):
        for name in sorted(names):
            if not name.endswith(('.md', '.js')):
                continue
            path = os.path.join(dirpath, name)
            with open(path, encoding='utf-8') as fh:
                for n, line in enumerate(fh, 1):
                    if old.search(line):
                        print('%s:%d' % (os.path.relpath(path, root), n))
PY
  [ "$status" -eq 0 ]
  [ -z "$output" ] || { echo "$output"; return 1; }
}
