#!/usr/bin/env bats
# resolve-settings.sh write: one setting, or one key of a map, goes into the project config or a
# Task.md after the owner agreed. What the pair may be is what --set would apply, so the
# script asks its own json for that answer and keeps no rule of its own.

setup() {
  export SPINE_PLUGIN_REGISTRY="$BATS_TEST_TMPDIR/no-registry.json"
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  RESOLVE="$ROOT/scripts/resolve-settings.sh"
  PROJ="$BATS_TEST_TMPDIR/proj"
  CFG="$PROJ/CLAUDE-spine-toolkit.md"
  TASK="$PROJ/Tasks/ACTIVE/042-a-task"
  mkdir -p "$TASK"
  printf '# CLAUDE-spine-toolkit.md\n\n## Task defaults\n\n[WORKFLOW_MODE] = [manual]\n' >"$CFG"
  printf '[TASK_TYPE] = [BUG]\n[NEED_TEST] = [true]\n' >"$TASK/Task.md"
  ERR="$BATS_TEST_TMPDIR/err"
}

field() { python3 -c 'import json,sys; print(json.load(sys.stdin)[sys.argv[1]])' "$1"; }
source_of() { python3 -c 'import json,sys; print(json.load(sys.stdin)["sources"][sys.argv[1]])' "$1"; }

@test "write --to project replaces the field's value and keeps the line's comment" {
  printf '## Task defaults\n\n[DRIVE_APP] = [auto]                   # auto | off\n' >"$CFG"
  run "$RESOLVE" write "$TASK" --to project --set drive_app=off
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$CFG" ] || { echo "$output"; return 1; }
  grep -qxF '[DRIVE_APP] = [off]                   # auto | off' "$CFG" || { cat "$CFG"; return 1; }
  run "$RESOLVE" json "$TASK"
  [ "$(field drive_app <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(source_of drive_app <<<"$output")" = project ] || { echo "$output"; return 1; }
}

@test "write --to project adds a missing line after the last field line" {
  printf '## Task defaults\n\n[WORKFLOW_MODE] = [manual]\n\n## Persona\n' >"$CFG"
  run "$RESOLVE" write "$TASK" --to project --set drive_app=off
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(cat "$CFG")" = "$(printf '## Task defaults\n\n[WORKFLOW_MODE] = [manual]\n[DRIVE_APP] = [off]\n\n## Persona')" ] || { cat "$CFG"; return 1; }
}

@test "write --to task writes the task's Task.md" {
  run "$RESOLVE" write "$TASK" --to task --set drive_app=off
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$TASK/Task.md" ] || { echo "$output"; return 1; }
  grep -qxF '[DRIVE_APP] = [off]' "$TASK/Task.md" || { cat "$TASK/Task.md"; return 1; }
  run "$RESOLVE" json "$TASK"
  [ "$(field drive_app <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(source_of drive_app <<<"$output")" = task ] || { echo "$output"; return 1; }
}

@test "write --to task from a step writes the epic" {
  EPIC="$PROJ/Tasks/ACTIVE/050-an-epic"
  STEP="$EPIC/1-first.step"
  mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n' >"$STEP/Task.md"
  cp "$STEP/Task.md" "$BATS_TEST_TMPDIR/step-before"
  run "$RESOLVE" write "$STEP" --to task --set drive_app=off
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$EPIC/Task.md" ] || { echo "$output"; return 1; }
  grep -qxF '[DRIVE_APP] = [off]' "$EPIC/Task.md" || { cat "$EPIC/Task.md"; return 1; }
  cmp "$STEP/Task.md" "$BATS_TEST_TMPDIR/step-before"
  run "$RESOLVE" json "$STEP"
  [ "$(source_of drive_app <<<"$output")" = epic ] || { echo "$output"; return 1; }
}

@test "a commented-out line is left and a live one is added" {
  printf '[TASK_TYPE] = [BUG]\n# [DRIVE_APP] = [auto]\n' >"$TASK/Task.md"
  run "$RESOLVE" write "$TASK" --to task --set drive_app=off
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  grep -qxF '# [DRIVE_APP] = [auto]' "$TASK/Task.md" || { cat "$TASK/Task.md"; return 1; }
  grep -qxF '[DRIVE_APP] = [off]' "$TASK/Task.md" || { cat "$TASK/Task.md"; return 1; }
}

@test "a map key changes only its own entry" {
  printf '[TASK_TYPE] = [BUG]\n[MODELS] = [reviewer: sonnet, architect: haiku]\n' >"$TASK/Task.md"
  run "$RESOLVE" write "$TASK" --to task --set models.reviewer=opus
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  grep -qxF '[MODELS] = [reviewer: opus, architect: haiku]' "$TASK/Task.md" || { cat "$TASK/Task.md"; return 1; }
  run "$RESOLVE" write "$TASK" --to task --set models.tester=opus
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  grep -qxF '[MODELS] = [reviewer: opus, architect: haiku, tester: opus]' "$TASK/Task.md" || { cat "$TASK/Task.md"; return 1; }
  run "$RESOLVE" json "$TASK"
  [ "$(source_of models.tester <<<"$output")" = task ] || { echo "$output"; return 1; }
}

@test "a map with no line gets one, and an empty list takes the key without a comma" {
  run "$RESOLVE" write "$TASK" --to task --set models.reviewer=opus
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  grep -qxF '[MODELS] = [reviewer: opus]' "$TASK/Task.md" || { cat "$TASK/Task.md"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[MODELS] = []\n' >"$TASK/Task.md"
  run "$RESOLVE" write "$TASK" --to task --set models.reviewer=opus
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  grep -qxF '[MODELS] = [reviewer: opus]' "$TASK/Task.md" || { cat "$TASK/Task.md"; return 1; }
}

@test "the budgets key is written into [BUDGETS]" {
  run "$RESOLVE" write "$TASK" --to task --set budgets.words-per-sentence=20
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  grep -qxF '[BUDGETS] = [words-per-sentence: 20]' "$TASK/Task.md" || { cat "$TASK/Task.md"; return 1; }
  run "$RESOLVE" json "$TASK"
  [ "$(field words_per_sentence <<<"$output")" = 20 ] || { echo "$output"; return 1; }
  [ "$(source_of words_per_sentence <<<"$output")" = task ] || { echo "$output"; return 1; }
}

@test "a refused pair changes no file" {
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [full]\n' >"$TASK/Task.md"
  cp "$TASK/Task.md" "$BATS_TEST_TMPDIR/task-before"
  cp "$CFG" "$BATS_TEST_TMPDIR/cfg-before"
  for case in "project drive_app=maybe" "project progress=live" "project nope=1" "task scale=lite" "task models.nobody=opus"; do
    set -- $case
    run "$RESOLVE" write "$TASK" --to "$1" --set "$2"
    [ "$status" -eq 2 ] || { echo "$case: $status $output"; return 1; }
    [ -n "$output" ] || { echo "$case: no message"; return 1; }
    cmp "$TASK/Task.md" "$BATS_TEST_TMPDIR/task-before"
    cmp "$CFG" "$BATS_TEST_TMPDIR/cfg-before"
  done
}

@test "--runtime reaches the check: a model one runtime names is refused under the other" {
  run "$RESOLVE" write "$TASK" --to task --set models.reviewer=gpt-5.1
  [ "$status" -eq 2 ] || { echo "accepted without --runtime: $output"; return 1; }
  ! grep -qF 'reviewer' "$TASK/Task.md" || { cat "$TASK/Task.md"; return 1; }
  run "$RESOLVE" write "$TASK" --to task --runtime codex-cli --set models.reviewer=gpt-5.1
  [ "$status" -eq 0 ] || { echo "refused under codex-cli: $output"; return 1; }
  grep -qxF '[MODELS] = [reviewer: gpt-5.1]' "$TASK/Task.md" || { cat "$TASK/Task.md"; return 1; }
}

@test "a refused write prints only the lines about its own field" {
  printf '[TASK_TYPE] = [BUG]\n[SECURITY] = [sometimes]\n' >"$TASK/Task.md"
  run "$RESOLVE" write "$TASK" --to task --set drive_app=maybe
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  grep -qF -- "--set drive_app: 'maybe' not recognized" <<<"$output" || { echo "$output"; return 1; }
  grep -qF -- "write: 'drive_app=maybe' is not a value --set would apply" <<<"$output" || { echo "$output"; return 1; }
  ! grep -qiF 'security' <<<"$output" || { echo "another field's warning came through: $output"; return 1; }
}

@test "an enum scalar is written in its canonical spelling, an open field and a map value as given" {
  run "$RESOLVE" write "$TASK" --to task --set walkthrough=on
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  grep -qxF '[WALKTHROUGH] = [deep]' "$TASK/Task.md" || { cat "$TASK/Task.md"; return 1; }
  run "$RESOLVE" write "$TASK" --to task --set drive_app=OFF
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  grep -qxF '[DRIVE_APP] = [off]' "$TASK/Task.md" || { cat "$TASK/Task.md"; return 1; }
  run "$RESOLVE" write "$TASK" --to task --set models.reviewer=fast
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  grep -qxF '[MODELS] = [reviewer: fast]' "$TASK/Task.md" || { cat "$TASK/Task.md"; return 1; }
  run "$RESOLVE" write "$TASK" --to task --set driver=Some-Driver
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  grep -qxF '[DRIVER] = [Some-Driver]' "$TASK/Task.md" || { cat "$TASK/Task.md"; return 1; }
}

@test "usage errors" {
  run "$RESOLVE" write "$TASK" --set drive_app=off
  [ "$status" -eq 2 ]
  run "$RESOLVE" write "$TASK" --to elsewhere --set drive_app=off
  [ "$status" -eq 2 ]
  run "$RESOLVE" write "$TASK" --to task --set drive_app=off --set mode=auto
  [ "$status" -eq 2 ]
  run "$RESOLVE" write "$TASK" --to task
  [ "$status" -eq 2 ]
  run "$RESOLVE" write "$TASK" --to task --to project --set drive_app=off
  [ "$status" -eq 2 ]
  mkdir -p "$BATS_TEST_TMPDIR/bare"
  run "$RESOLVE" write "$BATS_TEST_TMPDIR/bare" --to project --set drive_app=off
  [ "$status" -eq 2 ]
}
