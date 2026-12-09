#!/usr/bin/env bats
# A direction's task table is generated, never written: the status of a task lives in its folder
# and nowhere else. These tests hold what the generator derives from the tasks and what it leaves
# alone in the handwritten half of the file.

bats_require_minimum_version 1.5.0

setup() {
  # Claude Code sets it for its commands; directions.sh would then compare this core with the
  # owner's installed one (scripts/lib/core_compat.py stale_core).
  unset CLAUDECODE
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  DS="$ROOT/scripts/directions.sh"
  PROJ="$BATS_TEST_TMPDIR/proj"
  mkdir -p "$PROJ/Tasks" "$PROJ/directions"
  project
}

project() {
  printf '## Project settings\n\n## Paths\n\n- Directions: /directions\n' >"$PROJ/SPINE.md"
}

# task <status> <slug> [Task.md line ...]
task() {
  local status="$1" slug="$2"
  shift 2
  mkdir -p "$PROJ/Tasks/$status/$slug"
  { printf '# %s\n\n**Date:** 2026-01-02\n\n' "$slug"; [ "$#" -eq 0 ] || printf '%s\n' "$@"; } >"$PROJ/Tasks/$status/$slug/Task.md"
}

# step <slug> <name or path> <status> [Task.md line ...]: 3d/01 is 3d.step/01.step, its parent made first
step() {
  local slug="$1" name="$2" status="$3" dir
  shift 3
  dir="$(ls -d "$PROJ"/Tasks/*/"$slug")/$(printf '%s' "$name" | sed 's|/|.step/|g').step"
  mkdir -p "$dir"
  { printf '[STATUS] = [%s]\n' "$status"; [ "$#" -eq 0 ] || printf '%s\n' "$@"; } >"$dir/Task.md"
}

# direction <name>: the stages (stdin) go into a complete file with the markers under ## Tasks
direction() {
  {
    printf '> Status: LIVE\n> Last reviewed with Tasks: 2026-01-02\n\n# %s\n\n## Goal\n\nA goal.\n\n## Stages\n\n' "$1"
    cat
    printf '\n## Tasks\n<!-- spine:direction:begin -->\n<!-- spine:direction:end -->\n\n## Journal\n- 2026-01-02 — a note\n'
  } >"$PROJ/directions/$1.md"
}

# the generated block of a direction, markers excluded
block() {
  sed -n '/spine:direction:begin/,/spine:direction:end/p' "$PROJ/directions/$1.md" | sed '1d;$d'
}

# generate, then fail the test unless the exit status is 0
gen() {
  run "$DS" generate "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

has() { printf '%s\n' "$1" | grep -qxF -- "$2" || { printf 'missing line: %s\n--- in:\n%s\n' "$2" "$1"; return 1; }; }

mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1"; }

@test "generate orders rows by stage then number and puts unstaged last" {
  task TODO 003-c-c '[DIRECTION] = [audio]'
  task TODO 001-a-a '[DIRECTION] = [audio]'
  task TODO 002-b-b '[DIRECTION] = [audio]'
  direction audio <<'EOF'
### 1. First
Tasks: 003-c-c
Exit: e

### 2. Second
Tasks: 001-a-a
Exit: e
EOF
  gen
  rows="$(block audio | grep '^| [0-9—] | 0' | cut -d'|' -f2-3)"
  [ "$rows" = "$(printf ' 1 | 003-c-c \n 2 | 001-a-a \n — | 002-b-b ')" ] || { block audio; return 1; }
}

@test "the table has the header, the lists and the stages line" {
  task TODO 001-a-a '[DIRECTION] = [audio]'
  direction audio <<'EOF'
### 1. First
Tasks: 001-a-a
Exit: e
EOF
  gen
  out="$(block audio)"
  has "$out" '| Stage | Task | Status | Waits for | Opened |'
  has "$out" '|---|---|---|---|---|'
  has "$out" '| 1 | 001-a-a | ⚪ TODO | — | 2026-01-02 |'
  has "$out" 'Ready: 001-a-a'
  has "$out" 'Blocked: —'
  has "$out" 'Stages: 1 0/1'
  has "$out" 'Legend: ⚪ TODO/PENDING'
  [ -z "$(printf '%s\n' "$out" | sed -n '4p')" ] || { echo "$out"; return 1; }
}

@test "epic steps follow the epic" {
  task ACTIVE 001-epic-x '[DIRECTION] = [audio]'
  step 001-epic-x 1 DONE
  step 001-epic-x address-form PENDING
  task TODO 002-b-b '[DIRECTION] = [audio]'
  direction audio <<'EOF'
### 1. First
Tasks: 001-epic-x
Exit: e
EOF
  gen
  out="$(block audio)"
  case "$(printf '%s\n' "$out" | sed -n '3p')" in '| 1 | 001-epic-x | 🔵 ACTIVE | —'*) ;; *) echo "$out"; return 1 ;; esac
  case "$(printf '%s\n' "$out" | sed -n '4p')" in '| | ↳ 001/1 | ✅ DONE | '*) ;; *) echo "$out"; return 1 ;; esac
  case "$(printf '%s\n' "$out" | sed -n '5p')" in '| | ↳ 001/address-form | ⚪ PENDING | '*) ;; *) echo "$out"; return 1 ;; esac
  case "$(printf '%s\n' "$out" | sed -n '6p')" in '| — | 002-b-b | '*) ;; *) echo "$out"; return 1 ;; esac
}

@test "waits for marks met and unmet dependencies" {
  task DONE 001-a-a '[DIRECTION] = [audio]'
  task ACTIVE 003-c-c '[DIRECTION] = [audio]'
  task TODO 002-b-b '[DIRECTION] = [audio]' '[DEPENDS] = [001-a-a, 003-c-c]'
  direction audio </dev/null
  gen
  has "$(block audio)" '| — | 002-b-b | ⛔ TODO | 001 ✓, 003 ✗ | 2026-01-02 |'
}

@test "ready is TODO with all dependencies met" {
  task DONE 001-a-a '[DIRECTION] = [audio]'
  task TODO 002-met '[DIRECTION] = [audio]'
  task TODO 003-met-too '[DIRECTION] = [audio]' '[DEPENDS] = [001-a-a]'
  task ACTIVE 004-active '[DIRECTION] = [audio]'
  task BACKLOG 005-backlog '[DIRECTION] = [audio]'
  task ACTIVE 006-open '[DIRECTION] = [audio]'
  task TODO 007-unmet '[DIRECTION] = [audio]' '[DEPENDS] = [006-open]'
  task ACTIVE 008-epic-x '[DIRECTION] = [audio]'
  step 008-epic-x 1 DONE
  step 008-epic-x 2 PENDING '[DEPENDS] = [001-a-a]'
  step 008-epic-x 3 PENDING '[DEPENDS] = [006-open]'
  step 008-epic-x 4 IN_PROGRESS
  direction audio </dev/null
  gen
  has "$(block audio)" 'Ready: 002-met, 003-met-too, 008/2'
}

@test "a pending step of a closed epic is not ready" {
  task DONE 001-epic-x '[DIRECTION] = [audio]'
  step 001-epic-x 1 PENDING
  direction audio </dev/null
  gen
  has "$(block audio)" 'Ready: —'
}

# a step folder whose Task.md has no [STATUS] line: step <slug> <name> writes one, this does not
nostatus_step() {
  local dir
  dir="$(ls -d "$PROJ"/Tasks/*/"$1")/$2.step"
  mkdir -p "$dir"
  printf '# a step without a status\n' >"$dir/Task.md"
}

@test "the status cell carries its icon" {
  task TODO 001-a-a '[DIRECTION] = [audio]'
  task ACTIVE 002-b-b '[DIRECTION] = [audio]'
  task DONE 003-c-c '[DIRECTION] = [audio]'
  task BACKLOG 004-d-d '[DIRECTION] = [audio]'
  task RESEARCH 005-e-e '[DIRECTION] = [audio]'
  task CHECK 006-f-f '[DIRECTION] = [audio]'
  task UNABLE_FIX 007-g-g '[DIRECTION] = [audio]'
  task ACTIVE 008-epic-x '[DIRECTION] = [audio]'
  step 008-epic-x 1 PENDING
  step 008-epic-x 2 IN_PROGRESS
  step 008-epic-x 3 DONE
  step 008-epic-x 4 DEFERRED
  step 008-epic-x 5 BLOCKED
  step 008-epic-x 6 SKIPPED
  direction audio </dev/null
  gen
  out="$(block audio)"
  has "$out" '| — | 001-a-a | ⚪ TODO | — | 2026-01-02 |'
  has "$out" '| — | 002-b-b | 🔵 ACTIVE | — | 2026-01-02 |'
  has "$out" '| — | 003-c-c | ✅ DONE | — | 2026-01-02 |'
  has "$out" '| — | 004-d-d | 💤 BACKLOG | — | 2026-01-02 |'
  has "$out" '| — | 005-e-e | 🔍 RESEARCH | — | 2026-01-02 |'
  has "$out" '| — | 006-f-f | 🧪 CHECK | — | 2026-01-02 |'
  has "$out" '| — | 007-g-g | ❌ UNABLE_FIX | — | 2026-01-02 |'
  has "$out" '| | ↳ 008/1 | ⚪ PENDING | — | — |'
  has "$out" '| | ↳ 008/2 | 🔵 IN_PROGRESS | — | — |'
  has "$out" '| | ↳ 008/3 | ✅ DONE | — | — |'
  has "$out" '| | ↳ 008/4 | ⏸️ DEFERRED | — | — |'
  has "$out" '| | ↳ 008/5 | ⛔ BLOCKED | — | — |'
  has "$out" '| | ↳ 008/6 | ⏭️ SKIPPED | — | — |'
}

@test "an open item with an unmet dependency shows the blocked icon" {
  task ACTIVE 001-a-a '[DIRECTION] = [audio]'
  task TODO 002-b-b '[DIRECTION] = [audio]' '[DEPENDS] = [001-a-a]'
  task DONE 003-c-c '[DIRECTION] = [audio]' '[DEPENDS] = [001-a-a]'
  direction audio </dev/null
  gen
  out="$(block audio)"
  has "$out" '| — | 002-b-b | ⛔ TODO | 001 ✗ | 2026-01-02 |'
  has "$out" '| — | 003-c-c | ✅ DONE | 001 ✗ | 2026-01-02 |'
  has "$out" 'Blocked: 002-b-b (001)'
}

@test "a step without a status renders a dash" {
  task ACTIVE 001-epic-x '[DIRECTION] = [audio]'
  nostatus_step 001-epic-x 1
  direction audio </dev/null
  gen
  has "$(block audio)" '| | ↳ 001/1 | — | — | — |'
}

@test "a step without a status that waits for something is blocked and shows the blocked icon" {
  task ACTIVE 001-epic-x '[DIRECTION] = [audio]'
  nostatus_step 001-epic-x 1
  printf '[DEPENDS] = [002-b-b]\n' >>"$(ls -d "$PROJ"/Tasks/*/001-epic-x)/1.step/Task.md"
  task ACTIVE 002-b-b '[DIRECTION] = [audio]'
  direction audio </dev/null
  gen
  has "$(block audio)" '| | ↳ 001/1 | ⛔ — | 002 ✗ | — |'
  has "$(block audio)" 'Blocked: 001/1 (002)'
}

@test "steps are indented by depth and leave the stage empty" {
  task ACTIVE 001-epic-x '[DIRECTION] = [audio]'
  step 001-epic-x 1 PENDING
  step 001-epic-x 3d IN_PROGRESS
  step 001-epic-x 3d/01 PENDING
  direction audio <<'EOF2'
### 1. First
Tasks: 001-epic-x
Exit: e
EOF2
  gen
  em="$(printf '\xe2\x80\x83\xe2\x80\x83')"
  out="$(block audio)"
  has "$out" '| 1 | 001-epic-x | 🔵 ACTIVE | — | 2026-01-02 |'
  has "$out" '| | ↳ 001/1 | ⚪ PENDING | — | — |'
  has "$out" '| | ↳ 001/3d | 🔵 IN_PROGRESS | — | — |'
  has "$out" "$(printf '| | %s↳ 001/3d/01 | ⚪ PENDING | — | — |' "$em")"
  has "$out" 'Ready: 001/1, 001/3d/01'
}

@test "a closed epic folds its steps into a counter" {
  task DONE 001-epic-x '[DIRECTION] = [audio]'
  step 001-epic-x 1 DONE
  step 001-epic-x 2 DONE
  step 001-epic-x 3 SKIPPED
  task UNABLE_FIX 002-epic-y '[DIRECTION] = [audio]'
  step 002-epic-y 1 DONE
  direction audio </dev/null
  gen
  out="$(block audio)"
  has "$out" '| — | 001-epic-x | ✅ DONE | — | 2026-01-02 |'
  has "$out" '| | ↳ 3 steps: 2 ✅ · 1 ⏭️ | | | |'
  has "$out" '| | ↳ 1 step: 1 ✅ | | | |'
  [ "$(printf '%s\n' "$out" | grep -cF '↳ 001/')" -eq 0 ]
  # the counter follows its epic
  [ "$(printf '%s\n' "$out" | sed -n '4p')" = '| | ↳ 3 steps: 2 ✅ · 1 ⏭️ | | | |' ]
}

@test "a counter lists DONE and SKIPPED first, then the rest, a missing status last" {
  task DONE 001-epic-x '[DIRECTION] = [audio]'
  step 001-epic-x 1 PENDING
  step 001-epic-x 2 SKIPPED
  step 001-epic-x 3 DONE
  step 001-epic-x 4 DEFERRED
  step 001-epic-x 5 BLOCKED
  step 001-epic-x 6 PENDING
  nostatus_step 001-epic-x 7
  direction audio </dev/null
  gen
  has "$(block audio)" '| | ↳ 7 steps: 1 ✅ · 1 ⏭️ · 2 ⚪ · 1 ⏸️ · 1 ⛔ · 1 — | | | |'
}

@test "an open epic shows closed steps and folds a closed step's own steps" {
  task ACTIVE 001-epic-x '[DIRECTION] = [audio]'
  step 001-epic-x 01 DONE
  step 001-epic-x 01/a DONE
  step 001-epic-x 01/b DONE
  step 001-epic-x 02 PENDING
  direction audio </dev/null
  gen
  em="$(printf '\xe2\x80\x83\xe2\x80\x83')"
  out="$(block audio)"
  [ "$(printf '%s\n' "$out" | sed -n '4,6p')" = "$(printf '%s\n' \
    '| | ↳ 001/01 | ✅ DONE | — | — |' \
    "| | ${em}↳ 2 steps: 2 ✅ | | | |" \
    '| | ↳ 001/02 | ⚪ PENDING | — | — |')" ] || { echo "$out"; return 1; }
  [ "$(printf '%s\n' "$out" | grep -cF '001/01/a')" -eq 0 ]
}

@test "steps under a closed step are neither ready nor blocked" {
  task ACTIVE 001-epic-x '[DIRECTION] = [audio]'
  step 001-epic-x 01 DONE
  step 001-epic-x 01/a PENDING '[DEPENDS] = [002-b-b]'
  step 001-epic-x 01/b PENDING
  task ACTIVE 002-b-b '[DIRECTION] = [audio]'
  direction audio </dev/null
  gen
  out="$(block audio)"
  has "$out" 'Ready: —'
  has "$out" 'Blocked: —'
  has "$out" '| | ↳ 001/01 | ✅ DONE | — | — |'
}

@test "a nested step is ready and blocked by its number and path" {
  task ACTIVE 001-epic-x '[DIRECTION] = [audio]'
  step 001-epic-x 3d IN_PROGRESS
  step 001-epic-x 3d/01 PENDING
  step 001-epic-x 3d/02 PENDING '[DEPENDS] = [001-epic-x/3d/01]'
  direction audio </dev/null
  gen
  out="$(block audio)"
  has "$out" 'Ready: 001/3d/01'
  has "$out" 'Blocked: 001/3d/02 (001/3d/01)'
  printf '%s\n' "$out" | grep -qF '↳ 001/3d/02 | ⛔ PENDING | 001/3d/01 ✗ |'
}

@test "the legend lists only the icons present" {
  task DONE 001-a-a '[DIRECTION] = [audio]'
  task TODO 002-b-b '[DIRECTION] = [audio]'
  direction audio </dev/null
  direction empty </dev/null
  gen
  has "$(block audio)" 'Legend: ✅ DONE · ⚪ TODO/PENDING'
  has "$(block empty)" 'Legend: —'
}

@test "the legend names the blocked icon and follows the order of the icons" {
  task ACTIVE 001-a-a '[DIRECTION] = [audio]'
  task TODO 002-b-b '[DIRECTION] = [audio]' '[DEPENDS] = [001-a-a]'
  task CHECK 003-c-c '[DIRECTION] = [audio]'
  direction audio </dev/null
  gen
  has "$(block audio)" 'Legend: 🔵 ACTIVE/IN_PROGRESS · 🧪 CHECK · ⛔ waits for an unmet dependency'
}

@test "blocked names the dependency and unable to fix" {
  task ACTIVE 003-c-c '[DIRECTION] = [audio]'
  task UNABLE_FIX 005-e-e '[DIRECTION] = [audio]'
  task TODO 002-b-b '[DIRECTION] = [audio]' '[DEPENDS] = [003-c-c]'
  task TODO 004-d-d '[DIRECTION] = [audio]' '[DEPENDS] = [005-e-e]'
  direction audio </dev/null
  gen
  has "$(block audio)" 'Blocked: 002-b-b (003), 004-d-d (005 unable to fix)'
}

@test "a dependency on a step is met only by DONE" {
  task ACTIVE 001-epic-x '[DIRECTION] = [other]'
  step 001-epic-x 2 DEFERRED
  step 001-epic-x 3 DONE
  task TODO 002-b-b '[DIRECTION] = [audio]' '[DEPENDS] = [001-epic-x/2]'
  task TODO 003-c-c '[DIRECTION] = [audio]' '[DEPENDS] = [001-epic-x/3]'
  direction audio </dev/null
  gen
  out="$(block audio)"
  has "$out" '| — | 002-b-b | ⛔ TODO | 001/2 ✗ | 2026-01-02 |'
  has "$out" '| — | 003-c-c | ⚪ TODO | 001/3 ✓ | 2026-01-02 |'
}

@test "a named step dependency renders as short ref" {
  task ACTIVE 001-epic-x '[DIRECTION] = [audio]'
  step 001-epic-x address-form DONE
  task TODO 002-b-b '[DIRECTION] = [audio]' '[DEPENDS] = [001-epic-x/address-form]'
  direction audio </dev/null
  gen
  out="$(block audio)"
  has "$out" '| — | 002-b-b | ⚪ TODO | 001/address-form ✓ | 2026-01-02 |'
  printf '%s\n' "$out" | grep -qF '↳ 001/address-form | ✅ DONE'
}

@test "a dependency in another direction is resolved" {
  task DONE 001-a-a '[DIRECTION] = [video]'
  task TODO 002-b-b '[DIRECTION] = [audio]' '[DEPENDS] = [001-a-a]'
  direction audio </dev/null
  direction video </dev/null
  gen
  has "$(block audio)" '| — | 002-b-b | ⚪ TODO | 001 ✓ | 2026-01-02 |'
  [ "$(block video | grep -c '001-a-a')" -eq 1 ]
}

@test "stages line counts closed tasks" {
  task DONE 001-a-a '[DIRECTION] = [audio]'
  task UNABLE_FIX 002-b-b '[DIRECTION] = [audio]'
  task TODO 003-c-c '[DIRECTION] = [audio]'
  task ACTIVE 004-d-d '[DIRECTION] = [audio]'
  direction audio <<'EOF'
### 1. First
Tasks: 001-a-a, 002-b-b
Exit: e

### 2. Second
Tasks: 003-c-c
Exit: e

### 3. Third
Tasks: 004-d-d, 005-gone-x
Exit: e
EOF
  gen
  has "$(block audio)" 'Stages: 1 done · 2 0/1 · 3 0/1'
}

@test "text outside the markers is kept byte for byte" {
  task TODO 001-a-a '[DIRECTION] = [audio]'
  direction audio <<'EOF'
### 1. First
Tasks: 001-a-a
Exit: e
EOF
  f="$PROJ/directions/audio.md"
  printf 'trailing space   \nno newline at end' >>"$f"
  cp "$f" "$BATS_TEST_TMPDIR/before"
  gen
  ! cmp -s "$f" "$BATS_TEST_TMPDIR/before"
  b=$(grep -n 'spine:direction:begin' "$BATS_TEST_TMPDIR/before" | cut -d: -f1)
  e=$(grep -n 'spine:direction:end' "$BATS_TEST_TMPDIR/before" | cut -d: -f1)
  b2=$(grep -n 'spine:direction:begin' "$f" | cut -d: -f1)
  e2=$(grep -n 'spine:direction:end' "$f" | cut -d: -f1)
  [ "$b" = "$b2" ]
  head -n "$b" "$BATS_TEST_TMPDIR/before" >"$BATS_TEST_TMPDIR/h1"
  head -n "$b" "$f" >"$BATS_TEST_TMPDIR/h2"
  tail -n +"$e" "$BATS_TEST_TMPDIR/before" >"$BATS_TEST_TMPDIR/t1"
  tail -n +"$e2" "$f" >"$BATS_TEST_TMPDIR/t2"
  cmp "$BATS_TEST_TMPDIR/h1" "$BATS_TEST_TMPDIR/h2"
  cmp "$BATS_TEST_TMPDIR/t1" "$BATS_TEST_TMPDIR/t2"
}

@test "an unchanged block is not rewritten" {
  task TODO 001-a-a '[DIRECTION] = [audio]'
  direction audio </dev/null
  run "$DS" generate "$PROJ"
  [ "$status" -eq 0 ]
  [ "$output" = "regenerated directions/audio.md" ]
  touch -t 202001010101 "$PROJ/directions/audio.md"
  before="$(mtime "$PROJ/directions/audio.md")"
  run "$DS" generate "$PROJ"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$before" = "$(mtime "$PROJ/directions/audio.md")" ]
}

@test "missing or broken markers refuse the file" {
  task TODO 001-a-a '[DIRECTION] = [audio]'
  printf '# Audio\n\n## Tasks\n\nnothing here\n' >"$PROJ/directions/audio.md"
  printf '# V\n\n<!-- spine:direction:end -->\nx\n<!-- spine:direction:begin -->\n' >"$PROJ/directions/video.md"
  direction text </dev/null
  cp "$PROJ/directions/audio.md" "$BATS_TEST_TMPDIR/audio.before"
  cp "$PROJ/directions/video.md" "$BATS_TEST_TMPDIR/video.before"
  run "$DS" generate "$PROJ"
  [ "$status" -eq 1 ]
  case "$output" in *"refused directions/audio.md"*) ;; *) echo "$output"; return 1 ;; esac
  case "$output" in *"refused directions/video.md"*) ;; *) echo "$output"; return 1 ;; esac
  case "$output" in *"regenerated directions/text.md"*) ;; *) echo "$output"; return 1 ;; esac
  cmp "$PROJ/directions/audio.md" "$BATS_TEST_TMPDIR/audio.before"
  cmp "$PROJ/directions/video.md" "$BATS_TEST_TMPDIR/video.before"
}

@test "a direction named by a task but absent is not created" {
  task TODO 001-a-a '[DIRECTION] = [video]'
  direction audio </dev/null
  gen
  [ ! -e "$PROJ/directions/video.md" ]
}

@test "no Directions line means off" {
  printf '## Project settings\n\n## Paths\n\n- External packages: /Packages/*\n' >"$PROJ/SPINE.md"
  task TODO 001-a-a '[DIRECTION] = [audio]'
  direction audio </dev/null
  cp "$PROJ/directions/audio.md" "$BATS_TEST_TMPDIR/before"
  run "$DS" dir "$PROJ"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run "$DS" generate "$PROJ"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  cmp "$PROJ/directions/audio.md" "$BATS_TEST_TMPDIR/before"
}

@test "dir prints the directions folder" {
  run "$DS" dir "$PROJ"
  [ "$status" -eq 0 ]
  [ "$output" = "$(cd "$PROJ/directions" && pwd -P)" ]
}

@test "dir prints nothing when the configured directions folder does not exist" {
  rmdir "$PROJ/directions"
  run "$DS" dir "$PROJ"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "symlinked Tasks and directions resolve" {
  rm -rf "$PROJ/Tasks" "$PROJ/directions"
  mkdir -p "$BATS_TEST_TMPDIR/repo/tasks/TODO/001-a-a" "$BATS_TEST_TMPDIR/repo/directions"
  printf '# 001\n\n**Date:** 2026-01-02\n\n[DIRECTION] = [audio]\n' >"$BATS_TEST_TMPDIR/repo/tasks/TODO/001-a-a/Task.md"
  ln -s ../repo/tasks "$PROJ/Tasks"
  ln -s ../repo/directions "$PROJ/directions"
  printf '## Goal\n## Stages\n## Tasks\n<!-- spine:direction:begin -->\n<!-- spine:direction:end -->\n## Journal\n' >"$BATS_TEST_TMPDIR/repo/directions/audio.md"
  run "$DS" dir "$PROJ"
  [ "$status" -eq 0 ]
  [ "$output" = "$(cd "$BATS_TEST_TMPDIR/repo/directions" && pwd -P)" ]
  run "$DS" generate "$PROJ"
  [ "$status" -eq 0 ]
  [ "$output" = "regenerated directions/audio.md" ]
  grep -qF '| — | 001-a-a | ⚪ TODO | — | 2026-01-02 |' "$BATS_TEST_TMPDIR/repo/directions/audio.md"
}

@test "CRLF and trailing spaces parse like LF" {
  task DONE 001-a-a '[DIRECTION] = [audio]'
  task TODO 002-b-b '[DIRECTION] = [audio]' '[DEPENDS] = [001-a-a]'
  direction audio <<'EOF'
### 1. First
Tasks: 001-a-a,
Exit: e

### 2. Second
Tasks: 002-b-b
Exit: e
EOF
  cp "$PROJ/directions/audio.md" "$BATS_TEST_TMPDIR/pristine"
  gen
  block audio >"$BATS_TEST_TMPDIR/lf"
  # the same file with CRLF endings and trailing spaces after the Tasks: slugs
  sed -e 's/^Tasks:.*$/& /' -e 's/$/\r/' "$BATS_TEST_TMPDIR/pristine" >"$PROJ/directions/audio.md"
  run "$DS" generate "$PROJ"
  [ "$status" -eq 0 ]
  sed -n '/spine:direction:begin/,/spine:direction:end/p' "$PROJ/directions/audio.md" | sed '1d;$d' | tr -d '\r' >"$BATS_TEST_TMPDIR/crlf"
  cmp "$BATS_TEST_TMPDIR/lf" "$BATS_TEST_TMPDIR/crlf"
  has "$(cat "$BATS_TEST_TMPDIR/crlf")" 'Stages: 1 done · 2 0/1'
  # the block takes the file's line endings: no bare LF left in a CRLF file
  [ "$(grep -c $'\r$' "$PROJ/directions/audio.md")" -eq "$(wc -l <"$PROJ/directions/audio.md" | tr -d ' ')" ]
}

@test "usage errors exit 2" {
  run "$DS"
  [ "$status" -eq 2 ]
  run "$DS" frobnicate "$PROJ"
  [ "$status" -eq 2 ]
  run "$DS" generate "$PROJ/missing"
  [ "$status" -eq 2 ]
}

@test "README.md in the directions folder is the index, not a direction" {
  task TODO 001-a-a '[DIRECTION] = [audio]'
  direction audio </dev/null
  printf '# Directions\n\nNo markers here.\n' >"$PROJ/directions/README.md"
  cp "$PROJ/directions/README.md" "$BATS_TEST_TMPDIR/readme.before"
  run "$DS" generate "$PROJ"
  [ "$status" -eq 0 ]
  [ "$output" = "regenerated directions/audio.md" ]
  cmp "$PROJ/directions/README.md" "$BATS_TEST_TMPDIR/readme.before"
}

@test "markers shown in a fenced example are not the pair" {
  task TODO 001-a-a '[DIRECTION] = [audio]'
  {
    printf '# audio\n\n## Goal\n\nWrite the block like this:\n\n```\n<!-- spine:direction:begin -->\n<!-- spine:direction:end -->\n```\n\n'
    printf '## Stages\n\n## Tasks\n<!-- spine:direction:begin -->\n<!-- spine:direction:end -->\n\n## Journal\n'
  } >"$PROJ/directions/audio.md"
  gen
  [ "$output" = "regenerated directions/audio.md" ]
  has "$(block audio)" '| — | 001-a-a | ⚪ TODO | — | 2026-01-02 |'
  # the example above the real block is untouched
  [ "$(sed -n '8,9p' "$PROJ/directions/audio.md" | grep -c 'spine:direction')" -eq 2 ]
  [ "$(sed -n '10p' "$PROJ/directions/audio.md")" = '```' ]
}

@test "an open step of a closed epic is not blocked" {
  task ACTIVE 002-open '[DIRECTION] = [audio]'
  task DONE 001-epic-x '[DIRECTION] = [audio]'
  step 001-epic-x 1 PENDING '[DEPENDS] = [002-open]'
  direction audio </dev/null
  gen
  out="$(block audio)"
  has "$out" 'Blocked: —'
  has "$out" 'Ready: —'
}

# ---- check ----

# findings, one per line, kinds only
kinds() { printf '%s\n' "$1" | awk -F': ' 'NF >= 3 { print $2 }'; }

@test "each defect is reported exactly once" {
  # the defects are spread over files and tasks so that none of them causes another
  task TODO 001-a-a '[DIRECTION] = [audio]'
  task TODO 002-b-b '[DIRECTION] = [audio]' '[DEPENDS] = [003-c-c]'
  task TODO 003-c-c '[DIRECTION] = [audio]' '[DEPENDS] = [002-b-b]'
  task TODO 004-d-d '[DIRECTION] = [video]'
  task TODO 005-e-e
  task TODO 006-f-f '[DIRECTION] = [ghost]'
  task TODO 007-g-g '[DIRECTION] = [video]' '[DEPENDS] = [009-no-such]'
  direction audio <<'EOF2'
### 1. First
Tasks: 001-a-a, 002-b-b, 003-c-c
Exit: e

### 2. Second
Tasks: 001-a-a, 004-d-d
Exit: e

## Notes

- [x] 001-a-a
Mentions 008-ghost-task by name.
EOF2
  direction video </dev/null
  sed -i.bak '/^## Journal/d' "$PROJ/directions/video.md"
  direction music </dev/null
  sed -i.bak '/spine:direction/d' "$PROJ/directions/music.md"
  rm "$PROJ"/directions/*.bak
  run "$DS" check "$PROJ"
  [ "$status" -eq 1 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 10 ] || { echo "$output"; return 1; }
  want="$(printf '%s\n' markers section status-mark unknown-task missing-direction no-direction unknown-dependency cycle stage-twice stage-foreign | sort)"
  [ "$(kinds "$output" | sort)" = "$want" ] || { echo "$output"; return 1; }
  has "$output" "Tasks/TODO/006-f-f: missing-direction: [DIRECTION] names ghost, and directions/ghost.md is not there"
  has "$output" 'Tasks/TODO/005-e-e: no-direction: open task without a [DIRECTION] line'
  has "$output" 'Tasks/TODO/002-b-b: cycle: cycle: 002 → 003 → 002'
}

@test "false positives stay silent" {
  task TODO 001-a-a '[DIRECTION] = [audio]'
  task TODO 002-b-b '[DIRECTION] = [audio]'
  direction audio <<'EOF2'
### 1. First
Tasks: 001-a-a
Exit: e

## Notes

The work is done when the session is stable. [x] shipped, as agreed.
Gap above 100 and a phrase like `100-track` is not a task, nor is `001` bare.
Task 002-b-b is open and sits outside every stage: the table shows it as —.
EOF2
  gen
  run "$DS" check "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -z "$output" ]
}

@test "the generated block and fenced code are not hand-written text" {
  task DONE 001-a-a '[DIRECTION] = [audio]'
  task ACTIVE 002-b-b '[DIRECTION] = [audio]'
  direction audio <<'EOF2'
### 1. First
Tasks: 001-a-a, 002-b-b
Exit: e

## Notes

```
- [ ] `001-a-a`
| 1 | 001-a-a | DONE |
```
EOF2
  gen
  has "$(block audio)" '| 1 | 001-a-a | ✅ DONE | — | 2026-01-02 |'
  run "$DS" check "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -z "$output" ]
}

@test "status marks in the hand-written part are findings" {
  task DONE 001-a-a '[DIRECTION] = [audio]'
  direction audio <<'EOF2'
### 1. First
Tasks: 001-a-a
Exit: e

## Notes

- [x] 001-a-a
- [X] `001`
- [ ] `001-a-a`
| 001-a-a | DONE |
| 001-a-a | PENDING | x |
| 001-a-a | the work is done |
EOF2
  run "$DS" check "$PROJ"
  [ "$status" -eq 1 ]
  [ "$(kinds "$output" | sort -u)" = "status-mark" ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 5 ] || { echo "$output"; return 1; }
  case "$output" in 'directions/audio.md:'*) ;; *) echo "$output"; return 1 ;; esac
}

@test "check skips README.md in the directions folder" {
  task TODO 001-a-a '[DIRECTION] = [audio]'
  direction audio </dev/null
  printf '# Directions\n\nNo markers or sections here, and 001-a-a is [x] done.\n' >"$PROJ/directions/README.md"
  run "$DS" check "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -z "$output" ]
}

@test "unknown tasks and steps are named wherever they are written" {
  task ACTIVE 001-epic-x '[DIRECTION] = [audio]'
  step 001-epic-x 1 DONE
  step 001-epic-x address-form PENDING
  direction audio <<'EOF2'
### 1. First
Tasks: 001-epic-x, 002-gone-x, nonsense, —
Exit: e

## Notes

See 001-epic-x/address-form and 001-epic-x/1, but not 001-epic-x/7 or 003-gone-too.
Files such as 001-epic-x/Task.md and Tasks/DONE/001-epic-x/attachments/x.png are paths, not steps.
EOF2
  run "$DS" check "$PROJ"
  [ "$status" -eq 1 ]
  [ "$(kinds "$output" | sort -u)" = "unknown-task" ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 3 ] || { echo "$output"; return 1; }
  printf '%s\n' "$output" | grep -q '002-gone-x'
  ! printf '%s\n' "$output" | grep -q 'nonsense'
  printf '%s\n' "$output" | grep -q '001-epic-x/7'
  printf '%s\n' "$output" | grep -q '003-gone-too'
}

@test "a short number in DEPENDS is an unknown dependency with a hint" {
  task TODO 001-a-a '[DIRECTION] = [audio]' '[DEPENDS] = [ 503 , ]'
  direction audio </dev/null
  run "$DS" check "$PROJ"
  [ "$status" -eq 1 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 1 ] || { echo "$output"; return 1; }
  case "$output" in 'Tasks/TODO/001-a-a: unknown-dependency: '*'write the full slug'*) ;; *) echo "$output"; return 1 ;; esac
}

@test "an unknown step in a root or step DEPENDS is an unknown dependency" {
  task ACTIVE 001-epic-x '[DIRECTION] = [audio]' '[DEPENDS] = [002-b-b/9]'
  step 001-epic-x 1 PENDING '[DEPENDS] = [001-epic-x/2, 001-epic-x]'
  task TODO 002-b-b '[DIRECTION] = [audio]'
  direction audio </dev/null
  run "$DS" check "$PROJ"
  [ "$status" -eq 1 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 2 ] || { echo "$output"; return 1; }
  printf '%s\n' "$output" | grep -q '^Tasks/ACTIVE/001-epic-x: unknown-dependency: .*002-b-b/9'
  printf '%s\n' "$output" | grep -q '^Tasks/ACTIVE/001-epic-x/1.step: unknown-dependency: .*001-epic-x/2'
}

@test "a cycle prints the chain" {
  task TODO 002-b-b '[DIRECTION] = [audio]' '[DEPENDS] = [001-a-a]'
  task TODO 001-a-a '[DIRECTION] = [audio]' '[DEPENDS] = [002-b-b]'
  direction audio </dev/null
  run "$DS" check "$PROJ"
  [ "$status" -eq 1 ]
  [ "$output" = 'Tasks/TODO/001-a-a: cycle: cycle: 001 → 002 → 001' ]
}

@test "a cycle through steps uses short refs and is reported once" {
  task ACTIVE 001-epic-x '[DIRECTION] = [audio]'
  step 001-epic-x 1 PENDING '[DEPENDS] = [001-epic-x/2]'
  step 001-epic-x 2 PENDING '[DEPENDS] = [001-epic-x/1]'
  task TODO 002-b-b '[DIRECTION] = [audio]' '[DEPENDS] = [002-b-b]'
  direction audio </dev/null
  run "$DS" check "$PROJ"
  [ "$status" -eq 1 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 2 ] || { echo "$output"; return 1; }
  has "$output" 'Tasks/ACTIVE/001-epic-x/1.step: cycle: cycle: 001/1 → 001/2 → 001/1'
  has "$output" 'Tasks/TODO/002-b-b: cycle: cycle: 002 → 002'
}

@test "--task keeps the task's findings and counts the rest" {
  task TODO 001-a-a '[DIRECTION] = [audio]'
  task TODO 002-b-b
  direction audio <<'EOF2'
### 1. First
Tasks: 001-a-a, 009-gone-x
Exit: e

## Notes

- [x] 001-a-a
EOF2
  direction video </dev/null
  sed -i.bak '/^## Journal/d' "$PROJ/directions/video.md"
  rm "$PROJ"/directions/video.md.bak
  run "$DS" check "$PROJ" --task "$PROJ/Tasks/TODO/001-a-a"
  [ "$status" -eq 1 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 3 ] || { echo "$output"; return 1; }
  [ "$(kinds "$output" | sort | tr '\n' ' ')" = "status-mark unknown-task " ] || { echo "$output"; return 1; }
  [ "$(printf '%s\n' "$output" | tail -n 1)" = '2 more findings elsewhere — run directions.sh check' ]
}

@test "--task with only foreign findings prints just the trailer" {
  task TODO 001-a-a '[DIRECTION] = [audio]'
  task TODO 002-b-b
  direction audio </dev/null
  run "$DS" check "$PROJ" --task "Tasks/TODO/001-a-a"
  [ "$status" -eq 1 ]
  [ "$output" = '1 more findings elsewhere — run directions.sh check' ]
}

@test "--task with nothing to report is silent and exits 0" {
  task TODO 001-a-a '[DIRECTION] = [audio]'
  direction audio </dev/null
  run "$DS" check "$PROJ" --task "$PROJ/Tasks/TODO/001-a-a"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "check flags Directions inside the task root" {
  mkdir -p "$PROJ/Work/tasks/d"
  printf '## Project settings\n\n## Paths\n\n- Tasks: /Work/tasks\n- Directions: /Work/tasks/d\n' >"$PROJ/SPINE.md"
  run "$DS" check "$PROJ"
  [ "$status" -eq 1 ]
  has "$output" 'Work/tasks/d: directions-location: Directions lies inside the task root Work/tasks'
}

@test "check does not flag Directions beside the task root" {
  mkdir -p "$PROJ/Work/tasks" "$PROJ/Work/directions"
  printf '## Project settings\n\n## Paths\n\n- Tasks: /Work/tasks\n- Directions: /Work/directions\n' >"$PROJ/SPINE.md"
  run "$DS" check "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "check is silent when directions are off" {
  printf '## Project settings\n' >"$PROJ/SPINE.md"
  task TODO 001-a-a
  run "$DS" check "$PROJ"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "check reports a file's missing sections and status header one line each" {
  task TODO 001-a-a '[DIRECTION] = [audio]'
  printf '# audio\n\n## Goal\n\n## Tasks\n<!-- spine:direction:begin -->\n<!-- spine:direction:end -->\n' >"$PROJ/directions/audio.md"
  run "$DS" check "$PROJ"
  [ "$status" -eq 1 ]
  [ "$(kinds "$output" | sort -u)" = "section" ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 3 ] || { echo "$output"; return 1; }
  printf '%s\n' "$output" | grep -q '## Stages'
  printf '%s\n' "$output" | grep -q '## Journal'
  printf '%s\n' "$output" | grep -q 'Status:'
}

@test "check usage errors exit 2" {
  run "$DS" check "$PROJ" --bogus
  [ "$status" -eq 2 ]
  run "$DS" check "$PROJ" --task
  [ "$status" -eq 2 ]
  run "$DS" check "$PROJ" --task "Tasks/TODO/999-none-such"
  [ "$status" -eq 2 ]
}

@test "a placeholder on a Tasks line is not a reference" {
  task TODO 001-a-a '[DIRECTION] = [audio]'
  direction audio <<'EOF2'
### 1. First
Tasks: 001-a-a
Exit: e

### 2. Second
Tasks: —
Exit: e

### 3. Third
Tasks: TBD
Exit: e

### 4. Fourth
Tasks: (not filed yet)
Exit: e
EOF2
  run "$DS" check "$PROJ"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -z "$output" ]
}

@test "a bare task number on a Tasks line is an unknown task with a hint" {
  task TODO 001-a-a '[DIRECTION] = [audio]'
  direction audio <<'EOF2'
### 1. First
Tasks: 001-a-a, 503, 503/2, —

### 2. Second
Tasks: -, TBD, (not filed yet)
EOF2
  run "$DS" check "$PROJ"
  [ "$status" -eq 1 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 2 ] || { echo "$output"; return 1; }
  case "$output" in *': unknown-task: no task 503: write the full slug'*) ;; *) echo "$output"; return 1 ;; esac
  case "$output" in *': unknown-task: no task 503/2: write the full slug'*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a file with broken markers gets one markers finding and no status marks" {
  task DONE 001-a-a '[DIRECTION] = [audio]'
  direction audio </dev/null
  gen
  grep -q 'DONE' "$PROJ/directions/audio.md"
  sed -i.bak '/spine:direction:end/d' "$PROJ/directions/audio.md"
  rm "$PROJ/directions/audio.md.bak"
  run "$DS" check "$PROJ"
  [ "$status" -eq 1 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 1 ] || { echo "$output"; return 1; }
  [ "$(kinds "$output")" = "markers" ]
}

@test "--task with directions off is silent and exits 0 whatever it names" {
  printf '## Project settings\n' >"$PROJ/SPINE.md"
  run "$DS" check "$PROJ" --task "Tasks/TODO/999-none-such"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "check is silent when the configured directions folder does not exist" {
  task TODO 001-a-a
  rmdir "$PROJ/directions"
  run "$DS" check "$PROJ"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run "$DS" check "$PROJ" --task "Tasks/TODO/001-a-a"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "--task on a folder that is not under Tasks/STATUS is silent and exits 0" {
  task TODO 001-a-a
  mkdir -p "$PROJ/Tasks/002-b-b"
  direction audio </dev/null
  run "$DS" check "$PROJ" --task "$PROJ/Tasks/002-b-b"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run "$DS" check "$PROJ" --task "Tasks/002-b-b"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "--task takes an epic's step folder as the epic" {
  task ACTIVE 001-epic-x '[DIRECTION] = [audio]'
  step 001-epic-x 1 PENDING '[DEPENDS] = [009-gone-x]'
  task TODO 002-b-b
  direction audio </dev/null
  run "$DS" check "$PROJ" --task "$PROJ/Tasks/ACTIVE/001-epic-x/1.step"
  [ "$status" -eq 1 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 2 ] || { echo "$output"; return 1; }
  has "$output" 'Tasks/ACTIVE/001-epic-x/1.step: unknown-dependency: [DEPENDS] names 009-gone-x, which is no task'
  has "$output" '1 more findings elsewhere — run directions.sh check'
}

@test "a dependency on a nested step is met only by DONE" {
  task ACTIVE 001-epic-x '[DIRECTION] = [audio]'
  step 001-epic-x 3d PENDING
  step 001-epic-x 3d/01 DONE
  step 001-epic-x 3d/02 PENDING
  task TODO 002-b-b '[DIRECTION] = [audio]' '[DEPENDS] = [001-epic-x/3d/01]'
  task TODO 003-c-c '[DIRECTION] = [audio]' '[DEPENDS] = [001-epic-x/3d/02]'
  task TODO 004-d-d '[DIRECTION] = [audio]' '[DEPENDS] = [001-epic-x/3d]'
  direction audio </dev/null
  gen
  out="$(block audio)"
  printf '%s\n' "$out" | grep -F ' 002-b-b ' | grep -qF '001/3d/01 ✓' || { echo "$out"; return 1; }
  printf '%s\n' "$out" | grep -F ' 003-c-c ' | grep -qF '001/3d/02 ✗' || { echo "$out"; return 1; }
  printf '%s\n' "$out" | grep -F ' 004-d-d ' | grep -qF '001/3d ✗' || { echo "$out"; return 1; }
}

@test "an unknown nested step in DEPENDS is an unknown dependency" {
  task ACTIVE 001-epic-x '[DIRECTION] = [audio]' '[DEPENDS] = [001-epic-x/3d/99]'
  step 001-epic-x 3d PENDING
  step 001-epic-x 3d/01 PENDING '[DEPENDS] = [001-epic-x/3d/98]'
  direction audio </dev/null
  run "$DS" check "$PROJ"
  [ "$status" -eq 1 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 2 ] || { echo "$output"; return 1; }
  has "$output" 'Tasks/ACTIVE/001-epic-x: unknown-dependency: [DEPENDS] names 001-epic-x/3d/99, which is no step of 001-epic-x'
  has "$output" 'Tasks/ACTIVE/001-epic-x/3d.step/01.step: unknown-dependency: [DEPENDS] names 001-epic-x/3d/98, which is no step of 001-epic-x'
}

@test "nested step references in the text are checked" {
  task ACTIVE 001-epic-x '[DIRECTION] = [audio]'
  step 001-epic-x 3d PENDING
  step 001-epic-x 3d/01 DONE
  cat >"$PROJ/directions/audio.md" <<'EOF2'
> Status: LIVE
> Last reviewed with Tasks: 2026-01-02

# audio

## Goal

See 001-epic-x/3d/01 and 001-epic-x/3d/99 and 001-epic-x/Task.md here.

## Stages

### 1. First
Tasks: 001-epic-x
Exit: e

## Tasks
<!-- spine:direction:begin -->
<!-- spine:direction:end -->

## Journal
- 2026-01-02 — a note
EOF2
  gen
  run "$DS" check "$PROJ"
  [ "$status" -eq 1 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 1 ] || { echo "$output"; return 1; }
  [ "${output#*: unknown-task: }" = 'no step 001-epic-x/3d/99' ] || { echo "$output"; return 1; }
}

@test "a cycle through a nested step" {
  task ACTIVE 001-epic-x '[DIRECTION] = [audio]'
  step 001-epic-x 3d PENDING
  step 001-epic-x 3d/01 PENDING '[DEPENDS] = [002-b-b]'
  task TODO 002-b-b '[DIRECTION] = [audio]' '[DEPENDS] = [001-epic-x/3d/01]'
  direction audio </dev/null
  run "$DS" check "$PROJ"
  [ "$status" -eq 1 ]
  [ "$output" = 'Tasks/ACTIVE/001-epic-x/3d.step/01.step: cycle: cycle: 001/3d/01 → 002 → 001/3d/01' ] || { echo "$output"; return 1; }
}

@test "--task takes a nested step folder as the epic" {
  task ACTIVE 001-epic-x '[DIRECTION] = [audio]'
  step 001-epic-x 3d PENDING
  step 001-epic-x 3d/01 PENDING '[DEPENDS] = [009-gone-x]'
  task TODO 002-b-b
  direction audio </dev/null
  run "$DS" check "$PROJ" --task "$PROJ/Tasks/ACTIVE/001-epic-x/3d.step/01.step"
  [ "$status" -eq 1 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 2 ] || { echo "$output"; return 1; }
  has "$output" 'Tasks/ACTIVE/001-epic-x/3d.step/01.step: unknown-dependency: [DEPENDS] names 009-gone-x, which is no task'
  has "$output" '1 more findings elsewhere — run directions.sh check'
}

@test "generate exits 2 with the reason when the Tasks line is refused" {
  printf '## Project settings\n\n## Paths\n\n- Directions: /directions\n- Tasks: /directions\n' >"$PROJ/SPINE.md"
  run "$DS" generate "$PROJ"
  [ "$status" -eq 2 ]
  case "$output" in "## Paths: Tasks '/directions' "*) ;; *) echo "$output"; return 1 ;; esac
  ! grep -q 'Traceback' <<<"$output"
}

@test "check --task keeps the broken paths of the task's direction only" {
  mkdir -p "$PROJ/Sources"
  task ACTIVE 001-a-a '[DIRECTION] = [audio]'
  direction audio <<'EOF2'
### 1. First
Tasks: 001-a-a
Exit: `Sources/Gone.swift` is written
EOF2
  direction video <<'EOF2'
### 1. First
Exit: `Sources/Other.swift` is written
EOF2
  run "$DS" check "$PROJ" --task "$PROJ/Tasks/ACTIVE/001-a-a"
  [ "$status" -eq 1 ]
  has "$output" "directions/audio.md:$(grep -n 'Gone.swift' "$PROJ/directions/audio.md" | cut -d: -f1): broken-path: Sources/Gone.swift"
  case "$output" in *Other.swift*) echo "$output"; return 1 ;; esac
  has "$output" '1 more findings elsewhere — run directions.sh check'
}

@test "the icons of directions.py are the table of conventions/status-icons.md" {
  run python3 -I - "$ROOT" <<'PY'
import sys
root = sys.argv[1]
sys.path.insert(0, root + '/scripts/lib')
import directions
lines = open(root + '/conventions/status-icons.md', encoding='utf-8').read().split('\n')
start = lines.index('## Icons')
table = {}
for line in lines[start + 1:]:
    if line.startswith('## '):
        break
    if not line.startswith('|'):
        continue
    cells = [c.strip() for c in line.strip().strip('|').split('|')]
    if cells[0] == 'State' or set(cells[0]) <= set('-'):
        continue
    for status in cells[1].split(', '):
        table[status.strip('`')] = cells[2]
want = {k: v for k, v in directions.ICONS.items() if k != 'BLOCKED'}
got = {k: v for k, v in table.items() if k != 'BLOCKED'}
assert got == want, (got, want)
assert directions.BLOCKED_ICON == table['BLOCKED'], (directions.BLOCKED_ICON, table.get('BLOCKED'))
rows = []
for line in lines[start + 1:]:
    if line.startswith('## '):
        break
    if line.startswith('|'):
        cells = [c.strip() for c in line.strip().strip('|').split('|')]
        if cells[0] != 'State' and not set(cells[0]) <= set('-'):
            rows.append(([x.strip('`') for x in cells[1].split(', ')], cells[2]))
legend = directions.LEGEND
assert legend[-1][0] == directions.BLOCKED_ICON, legend[-1]
want_legend = [(icon, '/'.join(sts)) for sts, icon in rows if sts != ['BLOCKED']]
assert sorted(legend[:-1]) == sorted(want_legend), (legend[:-1], want_legend)
PY
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

# a checksum of a tree: every path, link target and file content
tree_sum() {
  (cd "$1" && find . | LC_ALL=C sort | while read -r p; do
    if [ -L "$p" ]; then printf '%s -> %s\n' "$p" "$(readlink "$p")"
    elif [ -f "$p" ]; then printf '%s %s\n' "$p" "$(cksum <"$p")"
    else printf '%s\n' "$p"; fi
  done) | cksum
}

# a project with no Tasks folder and the `## Paths` lines given, in a folder of its own
work_project() {
  PROJ="$BATS_TEST_TMPDIR/wproj"
  mkdir -p "$PROJ" "$BATS_TEST_TMPDIR/repo"
  { printf '## Project settings\n\n## Paths\n\n'; [ "$#" -eq 0 ] || printf '%s\n' "$@"; } >"$PROJ/SPINE.md"
}

@test "enable with a declared Work link missing refuses and creates nothing" {
  work_project '- Work: /Work -> ../repo'
  before="$(tree_sum "$BATS_TEST_TMPDIR")"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [[ "$output" == "refused: ## Paths: Work '/Work -> ../repo': there is no link "* ]] || { echo "$output"; return 1; }
  [ ! -e "$PROJ/Work" ]
  [ "$(tree_sum "$BATS_TEST_TMPDIR")" = "$before" ]
  ! grep -q 'Directions:' "$PROJ/SPINE.md"
}

@test "enable with a declared Work link that is a folder refuses and creates nothing" {
  work_project '- Work: /Work -> ../repo'
  mkdir "$PROJ/Work"
  before="$(tree_sum "$BATS_TEST_TMPDIR")"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [[ "$output" == "refused: "*"is a folder, not the declared link to ../repo"* ]] || { echo "$output"; return 1; }
  [ "$(tree_sum "$BATS_TEST_TMPDIR")" = "$before" ]
}

@test "enable of a path under a missing Work link refuses even beside an explicit Tasks line" {
  work_project '- Tasks: /Tasks' '- Work: /Work -> ../repo'
  mkdir "$PROJ/Tasks"
  before="$(tree_sum "$BATS_TEST_TMPDIR")"
  run "$DS" enable "$PROJ" /Work/directions
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [[ "$output" == "refused: ## Paths: Work '/Work -> ../repo': there is no link "* ]] || { echo "$output"; return 1; }
  [ "$(tree_sum "$BATS_TEST_TMPDIR")" = "$before" ]
}

@test "enable in a new project defaults to /Work/directions" {
  work_project
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -d "$PROJ/Work/directions" ]
  [ ! -e "$PROJ/Directions" ]
  grep -qx -- '- Directions: /Work/directions' "$PROJ/SPINE.md"
  run "$DS" dir "$PROJ"
  [ "$output" = "$(cd "$PROJ" && pwd -P)/Work/directions" ]
}

@test "enable in a new project keeps an explicit /Directions" {
  work_project
  run "$DS" enable "$PROJ" /Directions
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -d "$PROJ/Directions" ] || { echo "$output"; return 1; }
  [ ! -e "$PROJ/Work" ] || { echo "Work made: $output"; return 1; }
  grep -qx -- '- Directions: /Directions' "$PROJ/SPINE.md" || { cat "$PROJ/SPINE.md"; return 1; }
  run "$DS" dir "$PROJ"
  [ "$output" = "$(cd "$PROJ" && pwd -P)/Directions" ] || { echo "$output"; return 1; }
}

@test "enable with Work: /Work defaults to /Work/directions" {
  work_project '- Work: /Work'
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -d "$PROJ/Work/directions" ]
  grep -qx -- '- Directions: /Work/directions' "$PROJ/SPINE.md"
}

@test "enable with a Work link in place creates the folder in the tasks repository" {
  work_project '- Work: /Work -> ../repo'
  ln -s ../repo "$PROJ/Work"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -d "$BATS_TEST_TMPDIR/repo/directions" ]
  grep -qx -- '- Directions: /Work/directions' "$PROJ/SPINE.md"
}

@test "enable beside a Tasks folder keeps /Directions in the legacy layout" {
  work_project
  mkdir "$PROJ/Tasks"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -d "$PROJ/Directions" ]
  [ ! -e "$PROJ/Work" ]
  grep -qx -- '- Directions: /Directions' "$PROJ/SPINE.md"
}

@test "dir with Directions under a missing Work link exits 2 with the link message" {
  work_project '- Work: /Work -> ../repo' '- Directions: /Work/directions'
  run "$DS" dir "$PROJ"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  [[ "$output" == "## Paths: Work '/Work -> ../repo': there is no link "* ]] || { echo "$output"; return 1; }
}

@test "generate, check, tasks, new and assign with Directions under a missing Work link exit 2" {
  work_project '- Work: /Work -> ../repo' '- Directions: /Work/directions'
  run "$DS" generate "$PROJ"
  [ "$status" -eq 2 ] || { echo "generate: $status $output"; return 1; }
  [[ "$output" == "## Paths: Work '/Work -> ../repo': there is no link "* ]] || { echo "generate: $output"; return 1; }
  run "$DS" check "$PROJ"
  [ "$status" -eq 2 ] || { echo "check: $status $output"; return 1; }
  run "$DS" tasks "$PROJ"
  [ "$status" -eq 2 ] || { echo "tasks: $status $output"; return 1; }
  run "$DS" new "$PROJ" audio
  [ "$status" -eq 2 ] || { echo "new: $status $output"; return 1; }
  run "$DS" assign "$PROJ" audio 001-a-a
  [ "$status" -eq 2 ] || { echo "assign: $status $output"; return 1; }
  [[ "$output" == "## Paths: Work '/Work -> ../repo': there is no link "* ]] || { echo "assign: $output"; return 1; }
}

@test "enable with Tasks: /Tasks over a folder keeps /Directions" {
  work_project '- Tasks: /Tasks'
  mkdir "$PROJ/Tasks"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -d "$PROJ/Directions" ]
  [ ! -L "$PROJ/Directions" ]
  [ -z "$(ls "$PROJ" | grep -x directions)" ]  # the volume may fold case
  grep -qx -- '- Directions: /Directions' "$PROJ/SPINE.md"
}

@test "enable with Tasks: /Tasks over a link to a repository folder puts directions beside the target" {
  work_project '- Tasks: /Tasks'
  mkdir -p "$BATS_TEST_TMPDIR/repo/tasks"
  ln -s ../repo/tasks "$PROJ/Tasks"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -d "$BATS_TEST_TMPDIR/repo/directions" ]
  [ -L "$PROJ/Directions" ]
  [ "$(readlink "$PROJ/Directions")" = ../repo/directions ]
  [ -z "$(ls "$PROJ" | grep -x directions)" ]  # the volume may fold case
  grep -qx -- '- Directions: /Directions' "$PROJ/SPINE.md"
}

@test "enable with Tasks: /Tasks over a link to a repository root keeps the project's /Directions" {
  work_project '- Tasks: /Tasks'
  git -C "$BATS_TEST_TMPDIR/repo" init -q
  ln -s ../repo "$PROJ/Tasks"
  run "$DS" enable "$PROJ"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ -d "$PROJ/Directions" ]
  [ ! -L "$PROJ/Directions" ]
  [ ! -e "$BATS_TEST_TMPDIR/repo/directions" ]
  grep -qx -- '- Directions: /Directions' "$PROJ/SPINE.md"
}

# ── an empty task list never empties a table ─────────────────────────────────────────────────

# filled <name>: a direction whose table lists two tasks, then the task root taken away. With no
# Tasks folder and no Tasks line the task root is the default Work/tasks, so the refusal names it.
filled() {
  task TODO 001-a-a "[DIRECTION] = [$1]"
  task TODO 002-b-b "[DIRECTION] = [$1]"
  direction "$1" </dev/null
  gen
  rm -rf "$PROJ/Tasks"
}

@test "generate refuses to empty the tables when no task is found" {
  filled audio
  cp "$PROJ/directions/audio.md" "$BATS_TEST_TMPDIR/saved.md"
  run "$DS" generate "$PROJ"
  [ "$status" -eq 2 ] || { echo "status $status: $output"; return 1; }
  [ "$output" = "refused: no task found under Work/tasks; 1 direction tables list tasks" ] || { echo "$output"; return 1; }
  cmp "$PROJ/directions/audio.md" "$BATS_TEST_TMPDIR/saved.md"
}

@test "check refuses the same way" {
  filled audio
  run "$DS" check "$PROJ"
  [ "$status" -eq 2 ] || { echo "status $status: $output"; return 1; }
  [ "$output" = "refused: no task found under Work/tasks; 1 direction tables list tasks" ] || { echo "$output"; return 1; }
}

@test "check --task refuses before it looks for the task" {
  filled audio
  run "$DS" check "$PROJ" --task "$PROJ/Tasks/TODO/003-c-c"
  [ "$status" -eq 2 ] || { echo "status $status: $output"; return 1; }
  [ "$output" = "refused: no task found under Work/tasks; 1 direction tables list tasks" ] || { echo "$output"; return 1; }
}

@test "an empty task root and empty tables are a no-op" {
  direction audio </dev/null
  gen
  run "$DS" generate "$PROJ"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "generate $status: $output"; return 1; }
  run "$DS" check "$PROJ"
  [ "$status" -eq 0 ] || { echo "check $status: $output"; return 1; }
}

@test "a table of an epic and its steps still counts as listing tasks" {
  task TODO 001-e-e '[DIRECTION] = [audio]'
  step 001-e-e 01 TODO
  step 001-e-e 02 TODO
  direction audio </dev/null
  gen
  rm -rf "$PROJ/Tasks"
  run "$DS" generate "$PROJ"
  [ "$status" -eq 2 ] || { echo "status $status: $output"; return 1; }
}

@test "a table with broken markers is skipped by the guard" {
  filled audio
  printf '> Status: LIVE\n\n# video\n\n## Goal\n\nA goal.\n\n## Tasks\n\n| 1 | 001-a-a |\n' >"$PROJ/directions/video.md"
  run "$DS" generate "$PROJ"
  [ "$status" -eq 2 ] || { echo "status $status: $output"; return 1; }
  [ "$output" = "refused: no task found under Work/tasks; 1 direction tables list tasks" ] || { echo "$output"; return 1; }
  task TODO 001-a-a '[DIRECTION] = [audio]'
  run "$DS" generate "$PROJ"
  [ "$status" -eq 1 ] || { echo "status $status: $output"; return 1; }
  grep -qF 'refused directions/video.md: ' <<<"$output" || { echo "$output"; return 1; }
}

# ── a core older than the installed one does not write ───────────────────────────────────────

own_v() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$ROOT/.claude-plugin/plugin.json"; }
newer_v() { python3 -c 'import sys; v=sys.argv[1].split("."); print("%d.%s" % (int(v[0]) + 1, ".".join(v[1:])))' "$(own_v)"; }

# stale_registry <version>: a registry whose spine-toolkit is that version, installed at /inst
stale_registry() {
  export SPINE_PLUGIN_REGISTRY="$BATS_TEST_TMPDIR/reg.json"
  printf '{"version": 2, "plugins": {"spine-toolkit@m": [{"scope": "user", "installPath": "/inst", "version": "%s"}]}}\n' "$1" >"$SPINE_PLUGIN_REGISTRY"
}

stale_line() { printf 'this core is %s, the installed one is %s (/inst); run /inst/scripts/directions.sh' "$(own_v)" "$(newer_v)"; }

@test "a stale core refuses to generate in Claude Code" {
  task TODO 001-a-a '[DIRECTION] = [audio]'
  direction audio </dev/null
  gen
  cp "$PROJ/directions/audio.md" "$BATS_TEST_TMPDIR/saved.md"
  task TODO 002-b-b '[DIRECTION] = [audio]'
  stale_registry "$(newer_v)"
  CLAUDECODE=1 run "$DS" generate "$PROJ"
  [ "$status" -eq 2 ] || { echo "status $status: $output"; return 1; }
  [ "$output" = "refused: $(stale_line)" ] || { echo "$output"; return 1; }
  cmp "$PROJ/directions/audio.md" "$BATS_TEST_TMPDIR/saved.md"
}

@test "a stale core refuses enable, new and assign" {
  task TODO 001-a-a
  direction audio </dev/null
  stale_registry "$(newer_v)"
  cp "$PROJ/SPINE.md" "$BATS_TEST_TMPDIR/spine.md"
  CLAUDECODE=1 run "$DS" enable "$PROJ" /elsewhere
  [ "$status" -eq 2 ] && [ "$output" = "refused: $(stale_line)" ] || { echo "enable $status: $output"; return 1; }
  [ ! -e "$PROJ/elsewhere" ] && cmp "$PROJ/SPINE.md" "$BATS_TEST_TMPDIR/spine.md"
  CLAUDECODE=1 run "$DS" new "$PROJ" video
  [ "$status" -eq 2 ] && [ "$output" = "refused: $(stale_line)" ] || { echo "new $status: $output"; return 1; }
  [ ! -e "$PROJ/directions/video.md" ]
  CLAUDECODE=1 run "$DS" assign "$PROJ" audio 001-a-a
  [ "$status" -eq 2 ] && [ "$output" = "refused: $(stale_line)" ] || { echo "assign $status: $output"; return 1; }
  ! grep -q DIRECTION "$PROJ/Tasks/TODO/001-a-a/Task.md"
}

@test "a stale core only warns on dir, check and tasks" {
  task TODO 001-a-a '[DIRECTION] = [audio]'
  direction audio </dev/null
  gen
  stale_registry "$(newer_v)"
  CLAUDECODE=1 run --separate-stderr "$DS" dir "$PROJ"
  [ "$status" -eq 0 ] || { echo "dir $status: $output $stderr"; return 1; }
  [ "$output" = "$(cd "$PROJ/directions" && pwd -P)" ] || [ "$output" = "$PROJ/directions" ] || { echo "dir stdout: $output"; return 1; }
  [ "$stderr" = "warning: $(stale_line)" ] || { echo "dir stderr: $stderr"; return 1; }
  CLAUDECODE=1 run --separate-stderr "$DS" check "$PROJ"
  [ "$status" -eq 0 ] && [ "$stderr" = "warning: $(stale_line)" ] || { echo "check $status: $output $stderr"; return 1; }
  CLAUDECODE=1 run --separate-stderr "$DS" tasks "$PROJ"
  [ "$status" -eq 0 ] && [ "$stderr" = "warning: $(stale_line)" ] || { echo "tasks $status: $output $stderr"; return 1; }
  grep -qF '001-a-a' <<<"$output" || { echo "tasks stdout: $output"; return 1; }
}

@test "the core guard is off outside Claude Code, for an equal core and an unread registry" {
  task TODO 001-a-a '[DIRECTION] = [audio]'
  direction audio </dev/null
  stale_registry "$(newer_v)"
  run "$DS" generate "$PROJ"
  [ "$status" -eq 0 ] || { echo "no CLAUDECODE: $status $output"; return 1; }
  stale_registry "$(own_v)"
  CLAUDECODE=1 run "$DS" generate "$PROJ"
  [ "$status" -eq 0 ] || { echo "equal: $status $output"; return 1; }
  export SPINE_PLUGIN_REGISTRY="$BATS_TEST_TMPDIR/none.json"
  CLAUDECODE=1 run "$DS" generate "$PROJ"
  [ "$status" -eq 0 ] || { echo "no registry: $status $output"; return 1; }
}

@test "new refuses before it writes when no task is found under a filled table" {
  filled audio
  run "$DS" new "$PROJ" video
  [ "$status" -eq 2 ] || { echo "status $status: $output"; return 1; }
  [ "$output" = "refused: no task found under Work/tasks; 1 direction tables list tasks" ] || { echo "$output"; return 1; }
  [ ! -e "$PROJ/directions/video.md" ] || { echo "video.md was written"; return 1; }
}
