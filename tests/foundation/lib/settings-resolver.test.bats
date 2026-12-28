#!/usr/bin/env bats
# Every setting a task runs with comes from one chain and one reader (scripts/resolve-settings.sh).
# The chain is what a project's choice travels along; a chain resolved in prose cannot be tested,
# which is why five surfaces used to resolve it five ways.

load "$(dirname "$BATS_TEST_FILENAME")/../helpers/config-doc"

setup() {
  export SPINE_PLUGIN_REGISTRY="$BATS_TEST_TMPDIR/no-registry.json"  # what is installed here never shows
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  RESOLVE="$ROOT/scripts/resolve-settings.sh"
  PROJ="$BATS_TEST_TMPDIR/proj"
  TASK="$PROJ/Tasks/ACTIVE/042-a-task"
  mkdir -p "$TASK"
  printf '# CLAUDE-spine-toolkit.md\n\n## Task defaults\n\n[WORKFLOW_MODE] = [manual]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[NEED_TEST] = [true]\n' >"$TASK/Task.md"
  ERR="$BATS_TEST_TMPDIR/err"
}

field() { python3 -c 'import json,sys; print(json.load(sys.stdin)[sys.argv[1]])' "$1"; }
source_of() { python3 -c 'import json,sys; print(json.load(sys.stdin)["sources"][sys.argv[1]])' "$1"; }
map_value() { python3 -c 'import json,sys; print(json.load(sys.stdin)[sys.argv[1]][sys.argv[2]])' "$1" "$2"; }

@test "a config field is read from either block, and the block heading is not what finds it" {
  printf '## Project settings\n\n[PROGRESS] = [live]\n\n## Task defaults\n\n[SCALE] = [lite]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field progress <<<"$output")" = live ] || { echo "$output"; return 1; }
  [ "$(field scale <<<"$output")" = lite ] || { echo "$output"; return 1; }
}

@test "a commented-out config line is documentation, not a value" {
  printf '## Task defaults\n\n# [SCALE] = [lite]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field scale <<<"$output")" = full ] || { echo "$output"; return 1; }
  [ "$(source_of scale <<<"$output")" = default ] || { echo "$output"; return 1; }
}

@test "a config in the old format is an error naming the file and the command" {
  printf '## Scale\n\nlite\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$status" -eq 2 ]
  case "$output" in *"CLAUDE-spine-toolkit.md"*"/setup"*) ;; *) echo "$output"; return 1 ;; esac
  # Every subcommand refuses alike, raw included: it is the only way docs-route.sh reaches here.
  run "$RESOLVE" raw "$PROJ" Paths
  [ "$status" -eq 2 ]
  run "$RESOLVE" show "$TASK"
  [ "$status" -eq 2 ]
}

@test "a project-only field is never read from a Task.md" {
  printf '[TASK_TYPE] = [BUG]\n[PROGRESS] = [live]\n[DOCS_STRICTNESS] = [blocking]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field progress <<<"$output")" = normal ] || { echo "$output"; return 1; }
  [ "$(source_of progress <<<"$output")" = default ] || { echo "$output"; return 1; }
  [ "$(field docs_strictness <<<"$output")" = advisory ] || { echo "$output"; return 1; }
  [ "$(source_of docs_strictness <<<"$output")" = default ] || { echo "$output"; return 1; }
}

@test "a config that names a scalar twice takes the first line, as a Task.md does" {
  printf '## Task defaults\n\n[SCALE] = [lite]\n[SCALE] = [full]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field scale <<<"$output")" = lite ] || { echo "$output"; return 1; }
  [ "$(source_of scale <<<"$output")" = project ] || { echo "$output"; return 1; }
}

@test "two config MODELS lines fold in file order, the last entry for a repeated key wins" {
  printf '## Task defaults\n\n[MODELS] = [reviewer: opus, architect: opus]\n[MODELS] = [tester: haiku, architect: sonnet]\n' \
    >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$status" -eq 0 ]
  [ "$(map_value models architect <<<"$output")" = sonnet ] || { echo "$output"; return 1; }
  [ "$(map_value models tester <<<"$output")" = haiku ] || { echo "$output"; return 1; }
  [ "$(map_value models reviewer <<<"$output")" = opus ] \
    || { echo "a key named only on the first line was dropped: $output"; return 1; }
}

@test "a block that is not a setting is left alone, and raw still reads it" {
  printf '## Task defaults\n\n[SCALE] = [lite]\n\n## Paths\n\n- External packages: Packages/*\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" raw "$PROJ" Paths
  [ "$status" -eq 0 ]
  [ "$output" = "- External packages: Packages/*" ] || { echo "$output"; return 1; }
}

@test "a project that says nothing resolves every field to its default" {
  run "$RESOLVE" json "$TASK"
  [ "$status" -eq 0 ]
  [ "$(field mode <<<"$output")" = manual ] || { echo "$output"; return 1; }
  [ "$(field scale <<<"$output")" = full ] || { echo "$output"; return 1; }
  [ "$(field walkthrough <<<"$output")" = deep ] || { echo "$output"; return 1; }
  [ "$(field walkthrough_check <<<"$output")" = once ] || { echo "$output"; return 1; }
  [ "$(field walkthrough_when <<<"$output")" = done ] || { echo "$output"; return 1; }
  [ "$(field plan_check <<<"$output")" = on ] || { echo "$output"; return 1; }
  [ "$(field done_check <<<"$output")" = on ] || { echo "$output"; return 1; }
  [ "$(field drive_app <<<"$output")" = auto ] || { echo "$output"; return 1; }
  [ "$(field manual_checks <<<"$output")" = auto ] || { echo "$output"; return 1; }
  [ "$(field driver <<<"$output")" = auto ] || { echo "$output"; return 1; }
  [ "$(field phase_verification <<<"$output")" = proportional ] || { echo "$output"; return 1; }
  [ "$(field security <<<"$output")" = auto ] || { echo "$output"; return 1; }
  [ "$(field docs_lever <<<"$output")" = on ] || { echo "$output"; return 1; }
  [ "$(field settings_report <<<"$output")" = diff ] || { echo "$output"; return 1; }
}

@test "the task beats the project, and the source says which won" {
  printf '[DRIVE_APP] = [auto]\n[PHASE_VERIFICATION] = [proportional]\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[DRIVE_APP] = [off]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field drive_app <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(source_of drive_app <<<"$output")" = task ] || { echo "$output"; return 1; }
  [ "$(source_of phase_verification <<<"$output")" = project ] || { echo "$output"; return 1; }
}

@test "a lite task writes no walkthrough, and the source names the field that decided" {
  printf '[WALKTHROUGH] = [deep]\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [lite]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field walkthrough <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(source_of walkthrough <<<"$output")" = scale ] || { echo "$output"; return 1; }
}

@test "a lite task that asks for a walkthrough gets one" {
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [lite]\n[WALKTHROUGH] = [brief]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field walkthrough <<<"$output")" = brief ] || { echo "$output"; return 1; }
  [ "$(source_of walkthrough <<<"$output")" = task ] || { echo "$output"; return 1; }
}

@test "a step inherits the epic and overrides it key by key" {
  EPIC="$PROJ/Tasks/ACTIVE/050-an-epic"
  STEP="$EPIC/1-first.step"
  mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n[DRIVE_APP] = [off]\n[MANUAL_CHECKS] = [always]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n[MANUAL_CHECKS] = [auto]\n' >"$STEP/Task.md"
  run "$RESOLVE" json "$STEP"
  [ "$(field drive_app <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(source_of drive_app <<<"$output")" = epic ] || { echo "$output"; return 1; }
  [ "$(field manual_checks <<<"$output")" = auto ] || { echo "$output"; return 1; }
  [ "$(source_of manual_checks <<<"$output")" = task ] || { echo "$output"; return 1; }
}

@test "an epic's [WALKTHROUGH] beats the lite gate for a step that names none of its own" {
  printf '[WALKTHROUGH] = [deep]\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  EPIC="$PROJ/Tasks/ACTIVE/054-an-epic"
  STEP="$EPIC/1-first.step"
  mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n[SCALE] = [lite]\n[WALKTHROUGH] = [brief]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n' >"$STEP/Task.md"
  run "$RESOLVE" json "$STEP"
  [ "$(field walkthrough <<<"$output")" = brief ] || { echo "$output"; return 1; }
  [ "$(source_of walkthrough <<<"$output")" = epic ] || { echo "$output"; return 1; }
}

@test "an unusable entry is reported, skipped, and the next source applies" {
  printf '[DRIVE_APP] = [off]\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[DRIVE_APP] = [maybe]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ "$(field drive_app <<<"$out")" = off ] || { echo "$out"; return 1; }
  grep -qF "Task.md [DRIVE_APP]: 'maybe' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
}

@test "on is the pre-depth spelling of deep, and says so in words a typo does not get" {
  printf '[TASK_TYPE] = [BUG]\n[WALKTHROUGH] = [on]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ "$(field walkthrough <<<"$out")" = deep ] || { echo "$out"; return 1; }
  [ "$(source_of walkthrough <<<"$out")" = task ] || { echo "$out"; return 1; }
  grep -qF "Task.md [WALKTHROUGH]: 'on' is the pre-depth spelling, read as 'deep'" "$ERR" \
    || { cat "$ERR"; return 1; }
  ! grep -qF 'not recognized' "$ERR" || { echo "a migration was reported as a typo:"; cat "$ERR"; return 1; }
}

@test "a walkthrough value that is neither a depth nor a pre-depth spelling is reported as unusable" {
  printf '## Task defaults\n\n[WALKTHROUGH] = [brief]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[WALKTHROUGH] = [deeep]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  grep -qF "Task.md [WALKTHROUGH]: 'deeep' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
  ! grep -qF 'pre-depth' "$ERR" || { echo "a typo was reported as a migration:"; cat "$ERR"; return 1; }
  [ "$(field walkthrough <<<"$out")" = brief ] || { echo "the chain did not continue: $out"; return 1; }
}

@test "on in the project's [WALKTHROUGH] reads as deep too" {
  printf '## Task defaults\n\n[WALKTHROUGH] = [on]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ "$(field walkthrough <<<"$out")" = deep ] || { echo "$out"; return 1; }
  [ "$(source_of walkthrough <<<"$out")" = project ] || { echo "$out"; return 1; }
  grep -qF "[WALKTHROUGH]: 'on' is the pre-depth spelling, read as 'deep'" "$ERR" || { cat "$ERR"; return 1; }
}

@test "a commented-out template line is documentation, not a value" {
  printf '[TASK_TYPE] = [BUG]\n# [DRIVE_APP] = [off]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field drive_app <<<"$output")" = auto ] || { echo "$output"; return 1; }
  [ "$(source_of drive_app <<<"$output")" = default ] || { echo "$output"; return 1; }
}

@test "show prints the fields that were chosen, in Task.md syntax, and counts the rest" {
  printf '## Task defaults\n\n[WORKFLOW_MODE] = [auto]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [lite]\n' >"$TASK/Task.md"
  run "$RESOLVE" show "$TASK"
  [ "$status" -eq 0 ]
  grep -qE '^\[SCALE\] += \[lite\] +# task$' <<<"$output" || { echo "$output"; return 1; }
  grep -qE '^\[WORKFLOW_MODE\] += \[auto\] +# project$' <<<"$output" || { echo "$output"; return 1; }
  grep -qE '^# [0-9]+ more at their default$' <<<"$output" || { echo "$output"; return 1; }
}

@test "show names a field only when the value chosen differs from the built-in default" {
  # The shipped template writes every field down explicitly, so a column keyed on "somebody
  # chose it" prints nineteen lines in a project that has changed nothing.
  cp "$ROOT/templates/spine-md/en.md" "$PROJ/CLAUDE-spine-toolkit.md"
  out="$("$RESOLVE" show "$TASK" 2>"$ERR")"
  [ ! -s "$ERR" ] || { echo "the template's guidance was read as entries:"; cat "$ERR"; return 1; }
  # scale is the one field the template ships away from the built-in default, and walkthrough
  # follows it; everything else the template writes is the default written down.
  grep -qE '^\[SCALE\] += \[lite\] +# project$' <<<"$out" || { echo "$out"; return 1; }
  grep -q '^\[WALKTHROUGH\]' <<<"$out" || { echo "$out"; return 1; }
  for f in WORKFLOW_MODE DOCS DRIVE_APP MANUAL_CHECKS DRIVER PHASE_VERIFICATION FIX_ROUNDS SECURITY LANG MODELS EFFORT; do
    ! grep -q "^\[$f\]" <<<"$out" || { echo "$f is the default written down, and printed: $out"; return 1; }
  done
  [ "$(grep -c '^\[' <<<"$out")" -eq 2 ] || { echo "$out"; return 1; }
  grep -qxF '# 34 more at their default' <<<"$out" || { echo "$out"; return 1; }
}

@test "a project words-per-sentence equal to the default is not a diff, and --all still names it" {
  printf '## Project settings\n\n[BUDGETS] = [words-per-sentence: 30]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" show "$TASK"
  ! grep -q '^\[BUDGETS\]' <<<"$output" || { echo "$output"; return 1; }
  run "$RESOLVE" show "$TASK" --all
  grep -qE '^\[BUDGETS\] += \[words-per-sentence: 30\]' <<<"$output" || { echo "$output"; return 1; }
}

@test "show annotates the scale-driven walkthrough with the value that decided and what it displaced" {
  printf '## Task defaults\n\n[WALKTHROUGH] = [deep]\n[SCALE] = [lite]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" show "$TASK"
  grep -qE '^\[WALKTHROUGH\] += \[off\] +# scale: lite \(project: deep\)$' <<<"$output" \
    || { echo "$output"; return 1; }
}

@test "show annotates a scale-driven walkthrough the project never named with the scale alone" {
  printf '## Task defaults\n\n[SCALE] = [lite]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" show "$TASK"
  grep -qE '^\[WALKTHROUGH\] += \[off\] +# scale: lite$' <<<"$output" || { echo "$output"; return 1; }
}

@test "show --all prints a field left at its default, and plain show does not" {
  run "$RESOLVE" show "$TASK"
  [ "$status" -eq 0 ]
  ! grep -q '\[SCALE\]' <<<"$output" || { echo "$output"; return 1; }
  run "$RESOLVE" show "$TASK" --all
  [ "$status" -eq 0 ]
  grep -qE '^\[SCALE\] += \[full\] +# default$' <<<"$output" || { echo "$output"; return 1; }
  ! grep -q 'more at their default' <<<"$output" || { echo "$output"; return 1; }
}

@test "raw prints a block's value lines and drops its guidance" {
  printf '## Paths\n\n- External packages: Packages/*\n\n(guidance\nover two lines)\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" raw "$PROJ" Paths
  [ "$status" -eq 0 ]
  [ "$output" = "- External packages: Packages/*" ] || { echo "$output"; return 1; }
}

@test "a usage error exits 2" {
  run "$RESOLVE" json
  [ "$status" -eq 2 ]
  run "$RESOLVE" json "$PROJ/no-such-dir"
  [ "$status" -eq 2 ]
}

@test "settings_report and progress are two fields, each read on its own" {
  printf '[PROGRESS] = [live]\n[SETTINGS_REPORT] = [full]\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field settings_report <<<"$output")" = full ] || { echo "$output"; return 1; }
  [ "$(source_of settings_report <<<"$output")" = project ] || { echo "$output"; return 1; }
  [ "$(field progress <<<"$output")" = live ] || { echo "$output"; return 1; }
}

@test "two Task.md MODELS lines fold in file order, the last entry for a repeated key wins" {
  printf '[TASK_TYPE] = [BUG]\n[MODELS] = [architect: opus]\n[MODELS] = [tester: haiku, architect: sonnet]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$status" -eq 0 ]
  [ "$(map_value models architect <<<"$output")" = sonnet ] || { echo "$output"; return 1; }
  [ "$(map_value models tester <<<"$output")" = haiku ] || { echo "$output"; return 1; }
}

@test "a task's model key beats the project's, and a key the task does not name keeps the project's value" {
  printf '## Task defaults\n\n[MODELS] = [architect: opus, reviewer: opus]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[MODELS] = [architect: sonnet]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(map_value models architect <<<"$output")" = sonnet ] || { echo "$output"; return 1; }
  [ "$(map_value models reviewer <<<"$output")" = opus ] || { echo "$output"; return 1; }
}

@test "a task's platform model entry is skipped silently, leaving the project's value in place" {
  printf '## Task defaults\n\n[MODELS] = [architect: opus]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[MODELS] = [architect: platform]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ ! -s "$ERR" ] || { cat "$ERR"; return 1; }
  [ "$(map_value models architect <<<"$out")" = opus ] || { echo "$out"; return 1; }
}

@test "a step's [MODELS] falls back to the epic's Task.md" {
  EPIC="$PROJ/Tasks/ACTIVE/050-an-epic"
  STEP="$EPIC/1-first.step"
  mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n[MODELS] = [architect: opus]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n' >"$STEP/Task.md"
  run "$RESOLVE" json "$STEP"
  [ "$(map_value models architect <<<"$output")" = opus ] || { echo "$output"; return 1; }
  [ "$(source_of models <<<"$output")" = epic ] || { echo "$output"; return 1; }
}

@test "a step's [MODELS] key overrides the epic's, and a key the step does not name still reaches it" {
  EPIC="$PROJ/Tasks/ACTIVE/053-an-epic"
  STEP="$EPIC/1-first.step"
  mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n[MODELS] = [architect: opus, reviewer: haiku]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n[MODELS] = [architect: sonnet]\n' >"$STEP/Task.md"
  run "$RESOLVE" json "$STEP"
  [ "$(map_value models architect <<<"$output")" = sonnet ] || { echo "the step's own key lost: $output"; return 1; }
  [ "$(map_value models reviewer <<<"$output")" = haiku ] || { echo "the epic's key did not reach the step: $output"; return 1; }
  [ "$(source_of models <<<"$output")" = task ] || { echo "$output"; return 1; }
}

@test "a project that says nothing resolves models and effort to their defaults, light and validator at fast, read as session" {
  run "$RESOLVE" json "$TASK"
  [ "$status" -eq 0 ]
  [ "$(map_value models light <<<"$output")" = session ] || { echo "$output"; return 1; }
  [ "$(map_value models validator <<<"$output")" = session ] || { echo "$output"; return 1; }
  [ "$(python3 -c 'import json,sys; print(json.load(sys.stdin)["model_tiers"]["light"]["source"])' <<<"$output")" = unset ] || { echo "$output"; return 1; }
  [ "$(map_value models architect <<<"$output")" = session ] || { echo "$output"; return 1; }
  [ "$(map_value effort architect <<<"$output")" = session ] || { echo "$output"; return 1; }
  [ "$(map_value effort validator <<<"$output")" = session ] || { echo "$output"; return 1; }
  [ "$(source_of models <<<"$output")" = default ] || { echo "$output"; return 1; }
  [ "$(source_of effort <<<"$output")" = default ] || { echo "$output"; return 1; }
}

@test "light: platform reads as absent, so light keeps its fast default" {
  printf '## Task defaults\n\n[MODELS] = [light: platform]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ ! -s "$ERR" ] || { cat "$ERR"; return 1; }
  [ "$(map_value models light <<<"$out")" = session ] || { echo "$out"; return 1; }
}

@test "a config still carrying 1.11.0's platform reads it as absent and reports nothing" {
  printf '## Task defaults\n\n[MODELS] = [light: sonnet' >"$PROJ/CLAUDE-spine-toolkit.md"
  for role in architect developer tester reviewer refactorer validator security diagnostics; do
    printf ', %s: platform' "$role" >>"$PROJ/CLAUDE-spine-toolkit.md"
  done
  printf ']\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ ! -s "$ERR" ] || { echo "platform was reported:"; cat "$ERR"; return 1; }
  [ "$(map_value models light <<<"$out")" = sonnet ] || { echo "$out"; return 1; }
  # validator: platform reads as absent, so it takes its default, fast, which is session with no
  # fast@claude-code line: 1.11.0 ran it on sonnet.
  [ "$(map_value models validator <<<"$out")" = session ] || { echo "$out"; return 1; }
  [ "$(python3 -c 'import json,sys; t = json.load(sys.stdin)["model_tiers"]["validator"]; print(t["tier"], t["source"])' <<<"$out")" \
    = "fast unset" ] || { echo "$out"; return 1; }
  for role in architect developer tester reviewer refactorer security diagnostics; do
    [ "$(map_value models "$role" <<<"$out")" = session ] || { echo "$role: $out"; return 1; }
  done
}

@test "keys and values are read case-insensitively" {
  printf '[TASK_TYPE] = [BUG]\n[MODELS] = [Architect: Opus]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(map_value models architect <<<"$output")" = opus ] || { echo "$output"; return 1; }
}

@test "a folder that is not a step never reads the Task.md above it" {
  printf '[TASK_TYPE] = [EPIC]\n[MODELS] = [architect: opus]\n' >"$PROJ/Tasks/ACTIVE/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(map_value models architect <<<"$output")" = session ] || { echo "$output"; return 1; }
}

@test "light is a model key and not an effort key" {
  printf '## Task defaults\n\n[EFFORT] = [light: low]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  "$RESOLVE" json "$TASK" 2>"$ERR" >/dev/null
  grep -qF "[EFFORT]: 'light: low' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
}

@test "two Task.md EFFORT lines fold in file order, the last entry for a repeated key wins" {
  printf '[TASK_TYPE] = [BUG]\n[EFFORT] = [reviewer: low, developer: medium]\n[EFFORT] = [reviewer: high]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(map_value effort reviewer <<<"$output")" = high ] || { echo "$output"; return 1; }
  [ "$(map_value effort developer <<<"$output")" = medium ] || { echo "the first line's other key was lost: $output"; return 1; }
}

@test "a step's [EFFORT] key overrides the epic's, and a key the step does not name still reaches it" {
  printf '## Task defaults\n\n[EFFORT] = [reviewer: max]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  EPIC="$PROJ/Tasks/ACTIVE/051-an-epic"
  STEP="$EPIC/1-first.step"
  mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n[EFFORT] = [reviewer: high, tester: low]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n[EFFORT] = [tester: medium]\n' >"$STEP/Task.md"
  run "$RESOLVE" json "$STEP"
  [ "$(map_value effort tester <<<"$output")" = medium ] || { echo "the step's own key lost: $output"; return 1; }
  [ "$(map_value effort reviewer <<<"$output")" = high ] || { echo "the epic's key did not reach the step: $output"; return 1; }
}

@test "platform is still reported under an unknown [MODELS] key, and in [EFFORT]" {
  printf '## Task defaults\n\n[MODELS] = [planner: platform]\n[EFFORT] = [reviewer: platform]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  "$RESOLVE" json "$TASK" 2>"$ERR" >/dev/null
  grep -qF "[MODELS]: 'planner: platform' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
  grep -qF "[EFFORT]: 'reviewer: platform' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
}

@test "a platform entry in the epic's Task.md reads as absent for its step" {
  printf '## Task defaults\n\n[MODELS] = [architect: opus]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  EPIC="$PROJ/Tasks/ACTIVE/052-an-epic"
  STEP="$EPIC/1-first.step"
  mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n[MODELS] = [architect: platform]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n' >"$STEP/Task.md"
  out="$("$RESOLVE" json "$STEP" 2>"$ERR")"
  [ ! -s "$ERR" ] || { cat "$ERR"; return 1; }
  [ "$(map_value models architect <<<"$out")" = opus ] || { echo "$out"; return 1; }
}

@test "init is not a key, because no profile dispatches it" {
  printf '## Task defaults\n\n[MODELS] = [init: opus]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  "$RESOLVE" json "$TASK" 2>"$ERR" >/dev/null
  grep -qF "[MODELS]: 'init: opus' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
}

@test "a task can name session over the project's model" {
  printf '## Task defaults\n\n[MODELS] = [validator: opus]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[MODELS] = [validator: session]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ ! -s "$ERR" ] || { cat "$ERR"; return 1; }
  [ "$(map_value models validator <<<"$out")" = session ] || { echo "$out"; return 1; }
}

@test "the config's last entry for a repeated key wins, not the first" {
  cp "$ROOT/templates/spine-md/en.md" "$PROJ/CLAUDE-spine-toolkit.md"
  awk '/^\[MODELS\]/{sub(/architect: session/, "architect: session, architect: opus")} {print}' \
    "$PROJ/CLAUDE-spine-toolkit.md" >"$PROJ/CLAUDE-spine-toolkit.md.new"
  mv "$PROJ/CLAUDE-spine-toolkit.md.new" "$PROJ/CLAUDE-spine-toolkit.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ ! -s "$ERR" ] || { echo "unexpected stderr:"; cat "$ERR"; return 1; }
  [ "$(map_value models architect <<<"$out")" = opus ] || { echo "$out"; return 1; }
}

@test "the shipped config template resolves to the defaults and reports nothing" {
  # The template is what a new project starts from, so what it ships is what a project that
  # changed nothing runs on. `scale` is the one deliberate exception: the template writes
  # `lite` where an absent field resolves to `full`, and `walkthrough` follows it down.
  cp "$ROOT/templates/spine-md/en.md" "$PROJ/CLAUDE-spine-toolkit.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ ! -s "$ERR" ] || { echo "the template's guidance was read as entries:"; cat "$ERR"; return 1; }
  while read -r name want; do
    [ "$(field "$name" <<<"$out")" = "$want" ] || { echo "$name: $out"; return 1; }
  done <<'FIELDS'
lang en
mode manual
progress normal
settings_report diff
scale lite
walkthrough off
walkthrough_check off
plan_check off
done_check off
drive_app auto
manual_checks auto
manual_checks_check on
manual_checks_style brief
manual_checks_pass per-step
report off
driver auto
phase_verification proportional
security auto
docs_lever on
docs_map DocsMap.md
docs_strictness advisory
docs_freshness on
FIELDS
  [ "$(source_of words_per_sentence <<<"$out")" = default ] || { echo "the empty [BUDGETS] field was read: $out"; return 1; }
  [ "$(python3 -c 'import json,sys; print(json.load(sys.stdin)["words_per_sentence"])' <<<"$out")" = 30 ] || { echo "$out"; return 1; }
  [ "$(map_value models light <<<"$out")" = sonnet ] || { echo "$out"; return 1; }
  [ "$(map_value models validator <<<"$out")" = sonnet ] || { echo "$out"; return 1; }
  [ "$(map_value models walkthrough <<<"$out")" = session ] || { echo "$out"; return 1; }
  [ "$(map_value effort walkthrough <<<"$out")" = session ] || { echo "$out"; return 1; }
  for role in architect developer tester reviewer refactorer security diagnostics; do
    [ "$(map_value models "$role" <<<"$out")" = session ] || { echo "$role: $out"; return 1; }
    [ "$(map_value effort "$role" <<<"$out")" = session ] || { echo "$role: $out"; return 1; }
  done
  [ "$(map_value effort validator <<<"$out")" = session ] || { echo "$out"; return 1; }
}



@test "a words-per-sentence override is recorded with its own source, and show prints it" {
  printf '## Project settings\n\n[BUDGETS] = [words-per-sentence: 25]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$status" -eq 0 ]
  [ "$(python3 -c 'import json,sys; print(json.load(sys.stdin)["words_per_sentence"])' <<<"$output")" = 25 ] || { echo "$output"; return 1; }
  [ "$(source_of words_per_sentence <<<"$output")" = project ] || { echo "$output"; return 1; }
  run "$RESOLVE" show "$TASK"
  grep -qE '^\[BUDGETS\] += \[words-per-sentence: 25\] +# project$' <<<"$output" || { echo "$output"; return 1; }
}

@test "no script but the resolver parses the config file" {
  n=0
  for f in "$ROOT"/scripts/*.sh; do
    case "$(basename "$f")" in resolve-settings.sh) continue ;; esac
    n=$((n + 1))
    ! grep -q "CLAUDE-spine-toolkit.md'" "$f" || { echo "$(basename "$f") parses the config itself"; return 1; }
  done
  [ "$n" -ge 10 ] || { echo "scanned $n script(s), expected at least 10"; return 1; }
}

@test "the epic forwards every field a step can override" {
  # driver stays off this list: it never rides the Outbound Contract
  # (tests/foundation/lib/orchestrator-contract.test.bats — "the driver does not travel").
  # The fallback is the prelude's guarded local (DRIVE_APP, …), not A.<field> directly — an
  # absent contract field must not push a bare `undefined` into the pushed step's args.
  E="$ROOT/workflows/profile-epic.js"
  for field in drive_app manual_checks manual_checks_check manual_checks_style manual_checks_pass phase_verification security long_run; do
    guarded="$(tr '[:lower:]' '[:upper:]' <<<"$field")"
    grep -qF "$field: st.$field === undefined ? $guarded : st.$field" "$E" \
      || { echo "profile-epic.js does not forward $field to a step"; return 1; }
  done
  # The depth and its check fall back along the chain, not to the epic's: quick-surfaces.test.bats.
  grep -qF 'walkthrough: stepWalkthrough(st),' "$E" && grep -qF 'walkthrough_check: stepWalkthroughCheck(st),' "$E" \
    || { echo "profile-epic.js does not forward walkthrough to a step"; return 1; }
  grep -qF 'return its drive_app, device, manual_checks, manual_checks_check, manual_checks_style, manual_checks_pass, phase_verification, security, walkthrough, walkthrough_check, walkthrough_when, plan_check, done_check, estimation, estimation_unit, report, long_run and words_per_sentence values' "$E" \
    || { echo "read-steps never asks for the step's own depth and check"; return 1; }
  grep -qF "device: st.device === undefined ? DEVICE || 'auto' : st.device," "$E" && grep -qF "device_source: DEVICE_SOURCE || '—'," "$E" \
    || { echo "profile-epic.js does not forward the device to a step"; return 1; }
  grep -qF "walkthrough_check: { type: 'string', enum: ['on', 'once', 'gist', 'off']" "$E" \
    || { echo "the step record has no walkthrough_check"; return 1; }
  grep -qF "walkthrough_when: { type: 'string', enum: ['stage', 'done'] }" "$E" \
    || { echo "the step record has no walkthrough_when"; return 1; }
  grep -qF 'walkthrough_when: st.walkthrough_when === undefined ? WALKTHROUGH_WHEN : st.walkthrough_when,' "$E" \
    || { echo "profile-epic.js does not forward walkthrough_when to a step"; return 1; }
  for f in plan_check done_check; do
    F="$(tr '[:lower:]' '[:upper:]' <<<"$f")"
    grep -qF "$f: { type: 'string', enum: ['on', 'off'] }" "$E" \
      || { echo "the step record has no $f"; return 1; }
    grep -qF "$f: st.$f === undefined ? $F : st.$f," "$E" \
      || { echo "profile-epic.js does not forward $f to a step"; return 1; }
  done
  # [RF 5] a step's own [ESTIMATION] wins over the epic's: the step folder's resolver run is asked, and its answer
  # (value, unit and where it was set) is forwarded before the epic's own.
  for f in estimation estimation_unit; do
    F="$(tr '[:lower:]' '[:upper:]' <<<"$f")"
    grep -qF "$f: st.$f === undefined ? $F : st.$f," "$E" \
      || { echo "profile-epic.js does not forward $f to a step"; return 1; }
  done
  # The origin rides with the value: a step that names its own estimation and no origin reads as explicit.
  grep -qF "estimation_from: st.estimation === undefined ? ESTIMATION_FROM : (st.estimation_from || 'task')," "$E" \
    || { echo "profile-epic.js does not key estimation_from on the step's own estimation"; return 1; }
  grep -qF "estimation_from: { type: 'string', enum: ['run', 'task', 'epic', 'project', 'default', 'scale'] }" "$E" \
    || { echo "the step record's estimation_from is not run, task, epic, project, default or scale"; return 1; }
  grep -qF "estimation: { type: 'string', enum: ['on', 'off'] }" "$E" \
    || { echo "the step record's estimation is not on or off"; return 1; }
  grep -qF "estimation_unit: { type: 'string', enum: ['agent-run', 'days', 'both'] }" "$E" \
    || { echo "the step record's estimation_unit is not agent-run, days or both"; return 1; }
  grep -qF "its sources.estimation as estimation_from" "$E" \
    || { echo "read-steps never asks for sources.estimation"; return 1; }
  ! grep -q 'artifact_check\|ARTIFACT_CHECK' "$E" || { echo "profile-epic.js still names artifact_check"; return 1; }
  grep -qF "report: { type: 'string', enum: ['auto', 'on', 'off'] }" "$E" \
    || { echo "the step record has no report"; return 1; }
  grep -qF "report: st.report === undefined ? REPORT : st.report," "$E" \
    || { echo "profile-epic.js does not forward report to a step"; return 1; }
  grep -qF "manual_checks_check: { type: 'string', enum: ['on', 'off']" "$E" \
    || { echo "the step record has no manual_checks_check"; return 1; }
  grep -qF "manual_checks_style: { type: 'string', enum: ['brief', 'full']" "$E" \
    || { echo "the step record has no manual_checks_style"; return 1; }
  grep -qF "manual_checks_pass: { type: 'string', enum: ['per-step', 'end']" "$E" \
    || { echo "the step record has no manual_checks_pass"; return 1; }
  grep -qF "security: { type: 'string', enum: ['auto', 'on', 'off']" "$E" \
    || { echo "the step record has no security"; return 1; }
  grep -qF 'plugin_root: A.plugin_root,' "$E" || { echo "profile-epic.js does not forward plugin_root"; return 1; }
  grep -qF 'roots: ROOTS,' "$E" || { echo "profile-epic.js does not forward roots"; return 1; }
  grep -qF "long_run: { type: 'object'" "$E" || { echo "the step record has no long_run"; return 1; }
}

@test "a pushed step takes its own words_per_sentence, the epic's only when it has none" {
  E="$ROOT/workflows/profile-epic.js"
  grep -qF "words_per_sentence: st.words_per_sentence === undefined ? WPS : st.words_per_sentence," "$E" \
    || { echo "profile-epic.js hands every step the epic's words_per_sentence"; return 1; }
  grep -qF "words_per_sentence: { type: 'integer'" "$E" || { echo "the step record has no words_per_sentence"; return 1; }
  grep -F 'execute:read-steps' -B12 "$E" | grep -qF 'long_run and words_per_sentence values' \
    || { echo "the step reader does not return words_per_sentence"; return 1; }
}

@test "manual_checks_check is on unless a task or the project turns it off, and auto is no value of it" {
  run "$RESOLVE" json "$TASK"
  [ "$(field manual_checks_check <<<"$output")" = on ] || { echo "$output"; return 1; }
  [ "$(source_of manual_checks_check <<<"$output")" = default ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[MANUAL_CHECKS_CHECK] = [off]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field manual_checks_check <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(source_of manual_checks_check <<<"$output")" = task ] || { echo "$output"; return 1; }
  printf '## Task defaults\n\n[MANUAL_CHECKS_CHECK] = [off]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[MANUAL_CHECKS_CHECK] = [auto]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  grep -qF "Task.md [MANUAL_CHECKS_CHECK]: 'auto' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
  [ "$(field manual_checks_check <<<"$out")" = off ] || { echo "$out"; return 1; }
  [ "$(source_of manual_checks_check <<<"$out")" = project ] || { echo "$out"; return 1; }
}

@test "manual_checks_check is documented wherever its neighbours are" {
  grep -qF '| `manual_checks_check` | `[MANUAL_CHECKS_CHECK]` | `[MANUAL_CHECKS_CHECK]` | `on` `off` | `on` |' \
    "$ROOT/conventions/task-settings.md" || { echo "task-settings.md has no row for the field"; return 1; }
  D="$ROOT/docs/configuration.md"
  grep -qxF '### [MANUAL_CHECKS_CHECK]' "$D" || { echo "docs/configuration.md has no section for the field"; return 1; }
  grep -qF '`[MANUAL_CHECKS_CHECK] = [on|off]`' "$D" || { echo "the override spelling is missing"; return 1; }
  grep -qF '`[MANUAL_CHECKS_CHECK] = [<on|off>]`' "$ROOT/skills/task-new/SKILL.md" \
    || { echo "task-new does not offer the field"; return 1; }
  config_doc_offers MANUAL_CHECKS_CHECK || { echo "the doc does not let a task override the field"; return 1; }
}

@test "manual_checks_style is brief unless a task or the project says full, and auto is no value of it" {
  run "$RESOLVE" json "$TASK"
  [ "$(field manual_checks_style <<<"$output")" = brief ] || { echo "$output"; return 1; }
  [ "$(source_of manual_checks_style <<<"$output")" = default ] || { echo "$output"; return 1; }
  printf '## Task defaults\n\n[MANUAL_CHECKS_STYLE] = [full]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field manual_checks_style <<<"$output")" = full ] || { echo "$output"; return 1; }
  [ "$(source_of manual_checks_style <<<"$output")" = project ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[MANUAL_CHECKS_STYLE] = [brief]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field manual_checks_style <<<"$output")" = brief ] || { echo "$output"; return 1; }
  [ "$(source_of manual_checks_style <<<"$output")" = task ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[MANUAL_CHECKS_STYLE] = [auto]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  grep -qF "Task.md [MANUAL_CHECKS_STYLE]: 'auto' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
  [ "$(field manual_checks_style <<<"$out")" = full ] || { echo "$out"; return 1; }
}

@test "manual_checks_style is documented wherever its neighbours are" {
  grep -qF '| `manual_checks_style` | `[MANUAL_CHECKS_STYLE]` | `[MANUAL_CHECKS_STYLE]` | `brief` `full` | `brief` |' \
    "$ROOT/conventions/task-settings.md" || { echo "task-settings.md has no row for the field"; return 1; }
  D="$ROOT/docs/configuration.md"
  grep -qxF '### [MANUAL_CHECKS_STYLE]' "$D" || { echo "docs/configuration.md has no section for the field"; return 1; }
  grep -qF '`[MANUAL_CHECKS_STYLE] = [brief|full]`' "$D" || { echo "the override spelling is missing"; return 1; }
  grep -qF '`[MANUAL_CHECKS_STYLE] = [<brief|full>]`' "$ROOT/skills/task-new/SKILL.md" \
    || { echo "task-new does not offer the field"; return 1; }
  grep -qF '[MANUAL_CHECKS_STYLE] = [brief]         # brief | full' "$ROOT/templates/spine-md/en.md" \
    || { echo "the config template does not ship the field"; return 1; }
  config_doc_offers MANUAL_CHECKS_STYLE || { echo "the doc does not let a task override the field"; return 1; }
}

@test "manual_checks_pass is per-step unless a task or the project says end, and auto is no value of it" {
  run "$RESOLVE" json "$TASK"
  [ "$(field manual_checks_pass <<<"$output")" = per-step ] || { echo "$output"; return 1; }
  [ "$(source_of manual_checks_pass <<<"$output")" = default ] || { echo "$output"; return 1; }
  printf '## Task defaults\n\n[MANUAL_CHECKS_PASS] = [end]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field manual_checks_pass <<<"$output")" = end ] || { echo "$output"; return 1; }
  [ "$(source_of manual_checks_pass <<<"$output")" = project ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[MANUAL_CHECKS_PASS] = [per-step]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field manual_checks_pass <<<"$output")" = per-step ] || { echo "$output"; return 1; }
  [ "$(source_of manual_checks_pass <<<"$output")" = task ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[MANUAL_CHECKS_PASS] = [auto]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  grep -qF "Task.md [MANUAL_CHECKS_PASS]: 'auto' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
  [ "$(field manual_checks_pass <<<"$out")" = end ] || { echo "$out"; return 1; }
}

@test "manual_checks_pass is documented wherever its neighbours are" {
  grep -qF '| `manual_checks_pass` | `[MANUAL_CHECKS_PASS]` | `[MANUAL_CHECKS_PASS]` | `per-step` `end` | `per-step` |' \
    "$ROOT/conventions/task-settings.md" || { echo "task-settings.md has no row for the field"; return 1; }
  D="$ROOT/docs/configuration.md"
  grep -qxF '### [MANUAL_CHECKS_PASS]' "$D" || { echo "docs/configuration.md has no section for the field"; return 1; }
  grep -qF '`[MANUAL_CHECKS_PASS] = [per-step|end]`' "$D" || { echo "the override spelling is missing"; return 1; }
  grep -qF '`[MANUAL_CHECKS_PASS] = [<per-step|end>]`' "$ROOT/skills/task-new/SKILL.md" \
    || { echo "task-new does not offer the field"; return 1; }
  grep -qF '[MANUAL_CHECKS_PASS] = [per-step]' "$ROOT/templates/spine-md/en.md" \
    || { echo "the config template does not ship the field"; return 1; }
  config_doc_offers MANUAL_CHECKS_PASS || { echo "the doc does not let a task override the field"; return 1; }
}

@test "walkthrough_check follows the depth when nobody chose it" {
  run "$RESOLVE" json "$TASK"
  [ "$(field walkthrough_check <<<"$output")" = once ] || { echo "$output"; return 1; }
  [ "$(source_of walkthrough_check <<<"$output")" = walkthrough ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[WALKTHROUGH] = [brief]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field walkthrough_check <<<"$output")" = off ] || { echo "$output"; return 1; }
}

@test "a task's [WALKTHROUGH_CHECK] = [once] resolves to once, even at brief" {
  printf '[TASK_TYPE] = [BUG]\n[WALKTHROUGH] = [brief]\n[WALKTHROUGH_CHECK] = [once]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field walkthrough_check <<<"$output")" = once ] || { echo "$output"; return 1; }
  [ "$(source_of walkthrough_check <<<"$output")" = task ] || { echo "$output"; return 1; }
}

@test "a task's [WALKTHROUGH_CHECK] = [gist] resolves to gist, at deep and at brief" {
  for depth in deep brief; do
    printf '[TASK_TYPE] = [BUG]\n[WALKTHROUGH] = [%s]\n[WALKTHROUGH_CHECK] = [gist]\n' "$depth" >"$TASK/Task.md"
    run "$RESOLVE" json "$TASK"
    [ "$status" -eq 0 ] || { echo "$output"; return 1; }
    [ "$(field walkthrough_check <<<"$output")" = gist ] || { echo "at $depth: $output"; return 1; }
    [ "$(source_of walkthrough_check <<<"$output")" = task ] || { echo "at $depth: $output"; return 1; }
  done
}

@test "a run's walkthrough_check=once does not bring back a walkthrough that is off" {
  printf '[TASK_TYPE] = [BUG]\n[WALKTHROUGH] = [off]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK" --set walkthrough_check=once
  [ "$(field walkthrough <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(field walkthrough_check <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(source_of walkthrough_check <<<"$output")" = walkthrough ] || { echo "$output"; return 1; }
}

@test "a chosen walkthrough_check beats the depth" {
  printf '[TASK_TYPE] = [BUG]\n[WALKTHROUGH] = [brief]\n[WALKTHROUGH_CHECK] = [on]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field walkthrough_check <<<"$output")" = on ] || { echo "$output"; return 1; }
  [ "$(source_of walkthrough_check <<<"$output")" = task ] || { echo "$output"; return 1; }
  printf '## Task defaults\n\n[WALKTHROUGH_CHECK] = [off]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field walkthrough_check <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(source_of walkthrough_check <<<"$output")" = project ] || { echo "$output"; return 1; }
}

@test "nothing is checked where nothing is written, and show names what that displaced" {
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [lite]\n[WALKTHROUGH_CHECK] = [on]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field walkthrough <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(field walkthrough_check <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(source_of walkthrough_check <<<"$output")" = walkthrough ] || { echo "$output"; return 1; }
  run "$RESOLVE" show "$TASK"
  grep -qE '^\[WALKTHROUGH_CHECK\] += \[off\] +# walkthrough: off \(task: on\)$' <<<"$output" \
    || { echo "$output"; return 1; }
}

@test "show leaves an auto walkthrough_check out, and --all names what it became" {
  printf '## Task defaults\n\n[WALKTHROUGH_CHECK] = [auto]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" show "$TASK"
  ! grep -q '^\[WALKTHROUGH_CHECK\]' <<<"$output" || { echo "$output"; return 1; }
  run "$RESOLVE" show "$TASK" --all
  grep -qE '^\[WALKTHROUGH_CHECK\] += \[once\] +# walkthrough: deep$' <<<"$output" || { echo "$output"; return 1; }
}

@test "a step inherits the epic's walkthrough_check" {
  EPIC="$PROJ/Tasks/ACTIVE/050-an-epic"
  STEP="$EPIC/01-first.step"
  mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n[WALKTHROUGH_CHECK] = [off]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n' >"$STEP/Task.md"
  run "$RESOLVE" json "$STEP"
  [ "$(field walkthrough_check <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(source_of walkthrough_check <<<"$output")" = epic ] || { echo "$output"; return 1; }
}

@test "walkthrough_when is done unless a task, an epic or the project says stage" {
  run "$RESOLVE" json "$TASK"
  [ "$(field walkthrough_when <<<"$output")" = done ] || { echo "$output"; return 1; }
  [ "$(source_of walkthrough_when <<<"$output")" = default ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[WALKTHROUGH_WHEN] = [stage]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field walkthrough_when <<<"$output")" = stage ] || { echo "$output"; return 1; }
  [ "$(source_of walkthrough_when <<<"$output")" = task ] || { echo "$output"; return 1; }
}

@test "a step inherits the epic's walkthrough_when" {
  EPIC="$PROJ/Tasks/ACTIVE/050-an-epic"
  STEP="$EPIC/01-first.step"
  mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n[WALKTHROUGH_WHEN] = [stage]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n' >"$STEP/Task.md"
  run "$RESOLVE" json "$STEP"
  [ "$(field walkthrough_when <<<"$output")" = stage ] || { echo "$output"; return 1; }
  [ "$(source_of walkthrough_when <<<"$output")" = epic ] || { echo "$output"; return 1; }
}

@test "an unusable walkthrough_when is reported and lands on done" {
  printf '[TASK_TYPE] = [BUG]\n[WALKTHROUGH_WHEN] = [always]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  grep -qF "Task.md [WALKTHROUGH_WHEN]: 'always' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
  [ "$(field walkthrough_when <<<"$out")" = done ] || { echo "$out"; return 1; }
  [ "$(source_of walkthrough_when <<<"$out")" = default ] || { echo "$out"; return 1; }
}

@test "walkthrough_when is documented wherever its neighbours are" {
  grep -qF '| `walkthrough_when` | `[WALKTHROUGH_WHEN]` | `[WALKTHROUGH_WHEN]` | `stage` `done` | `done` |' \
    "$ROOT/conventions/task-settings.md" || { echo "task-settings.md has no row for the field"; return 1; }
  D="$ROOT/docs/configuration.md"
  grep -qxF '### [WALKTHROUGH_WHEN]' "$D" || { echo "docs/configuration.md has no section for the field"; return 1; }
  grep -qF '`[WALKTHROUGH_WHEN] = [stage|done]`' "$D" || { echo "the override spelling is missing"; return 1; }
  grep -qF '`[WALKTHROUGH_WHEN] = [<stage|done>]`' "$ROOT/skills/task-new/SKILL.md" \
    || { echo "task-new does not offer the field"; return 1; }
  grep -qF '[WALKTHROUGH_WHEN] = [done]            # stage | done' "$ROOT/templates/spine-md/en.md" \
    || { echo "the config template does not ship the field"; return 1; }
  config_doc_offers WALKTHROUGH_WHEN || { echo "the doc does not let a task override the field"; return 1; }
}

@test "an unusable walkthrough_check is reported, and the next source applies" {
  printf '## Task defaults\n\n[WALKTHROUGH_CHECK] = [off]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[WALKTHROUGH_CHECK] = [maybe]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  grep -qF "Task.md [WALKTHROUGH_CHECK]: 'maybe' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
  [ "$(field walkthrough_check <<<"$out")" = off ] || { echo "$out"; return 1; }
  [ "$(source_of walkthrough_check <<<"$out")" = project ] || { echo "$out"; return 1; }
}

@test "plan_check and done_check are on at full and off at lite when nobody chose them" {
  run "$RESOLVE" json "$TASK"
  for f in plan_check done_check; do
    [ "$(field $f <<<"$output")" = on ] || { echo "$f: $output"; return 1; }
    [ "$(source_of $f <<<"$output")" = scale ] || { echo "$f: $output"; return 1; }
  done
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [lite]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  for f in plan_check done_check; do
    [ "$(field $f <<<"$output")" = off ] || { echo "$f: $output"; return 1; }
    [ "$(source_of $f <<<"$output")" = scale ] || { echo "$f: $output"; return 1; }
  done
}

@test "a QUICK task is lite, so its plan_check and done_check are off" {
  printf '[TASK_TYPE] = [QUICK]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field scale <<<"$output")" = lite ] || { echo "$output"; return 1; }
  [ "$(field plan_check <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(field done_check <<<"$output")" = off ] || { echo "$output"; return 1; }
}

@test "a raised scale turns plan_check and done_check on again" {
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [lite]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK" --set scale=full
  [ "$(field plan_check <<<"$output")" = on ] || { echo "$output"; return 1; }
  [ "$(field done_check <<<"$output")" = on ] || { echo "$output"; return 1; }
}

@test "plan_check and done_check are chosen apart" {
  printf '## Task defaults\n\n[PLAN_CHECK] = [on]\n[DONE_CHECK] = [off]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ "$(field plan_check <<<"$out")" = on ] || { echo "$out"; return 1; }
  [ "$(field done_check <<<"$out")" = off ] || { echo "$out"; return 1; }
  [ "$(source_of done_check <<<"$out")" = project ] || { echo "$out"; return 1; }
  [ ! -s "$ERR" ] || { cat "$ERR"; return 1; }
}

@test "a task check off stands at full, and an on stands at lite" {
  printf '[TASK_TYPE] = [BUG]\n[DONE_CHECK] = [off]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field done_check <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(source_of done_check <<<"$output")" = task ] || { echo "$output"; return 1; }
  [ "$(field plan_check <<<"$output")" = on ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [lite]\n[PLAN_CHECK] = [on]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field plan_check <<<"$output")" = on ] || { echo "$output"; return 1; }
  [ "$(source_of plan_check <<<"$output")" = task ] || { echo "$output"; return 1; }
  [ "$(field done_check <<<"$output")" = off ] || { echo "$output"; return 1; }
}

@test "a project [ARTIFACT_CHECK] is read as both checks, and says so once" {
  printf '## Task defaults\n\n[ARTIFACT_CHECK] = [off]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  for f in plan_check done_check; do
    [ "$(field $f <<<"$out")" = off ] || { echo "$f: $out"; return 1; }
    [ "$(source_of $f <<<"$out")" = project ] || { echo "$f: $out"; return 1; }
  done
  [ "$(grep -c 'pre-split spelling' "$ERR")" -eq 1 ] || { cat "$ERR"; return 1; }
  grep -qxF "$PROJ/CLAUDE-spine-toolkit.md: '[ARTIFACT_CHECK]' is the pre-split spelling, read as [PLAN_CHECK] and [DONE_CHECK]" "$ERR" \
    || { cat "$ERR"; return 1; }
  ! grep -q '"artifact_check"' <<<"$out" || { echo "the json still has artifact_check: $out"; return 1; }
}

@test "an [ARTIFACT_CHECK] auto says nothing and follows the scale, at every link and from --set" {
  # The 2.42.0 template wrote [ARTIFACT_CHECK] = [auto] into every config: an auto there is what the
  # split fields say by default, so a warning for it would be noise on every run.
  printf '## Task defaults\n\n[ARTIFACT_CHECK] = [Auto]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  for f in plan_check done_check; do
    [ "$(field $f <<<"$out")" = on ] || { echo "$f: $out"; return 1; }
  done
  ! grep -q 'pre-split spelling' "$ERR" || { cat "$ERR"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [lite]\n[ARTIFACT_CHECK] = [auto]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" --set artifact_check=auto 2>"$ERR")"
  for f in plan_check done_check; do
    [ "$(field $f <<<"$out")" = off ] || { echo "$f: $out"; return 1; }
  done
  ! grep -q 'pre-split spelling' "$ERR" || { cat "$ERR"; return 1; }
  run "$RESOLVE" show "$TASK"
  ! grep -q 'pre-split spelling' <<<"$output" || { echo "$output"; return 1; }
}

@test "[RF 3] a project [ARTIFACT_CHECK] off and a task [PLAN_CHECK] on check the plan, not the report, with one warning" {
  printf '## Task defaults\n\n[ARTIFACT_CHECK] = [off]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [FEATURE]\n[PLAN_CHECK] = [on]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ "$(field plan_check <<<"$out")" = on ] || { echo "$out"; return 1; }
  [ "$(source_of plan_check <<<"$out")" = task ] || { echo "$out"; return 1; }
  [ "$(field done_check <<<"$out")" = off ] || { echo "$out"; return 1; }
  [ "$(source_of done_check <<<"$out")" = project ] || { echo "$out"; return 1; }
  [ "$(grep -c 'pre-split spelling' "$ERR")" -eq 1 ] || { cat "$ERR"; return 1; }
}

@test "a task [ARTIFACT_CHECK] is nearer than a project [DONE_CHECK]" {
  printf '## Task defaults\n\n[DONE_CHECK] = [off]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[ARTIFACT_CHECK] = [on]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  for f in plan_check done_check; do
    [ "$(field $f <<<"$out")" = on ] || { echo "$f: $out"; return 1; }
    [ "$(source_of $f <<<"$out")" = task ] || { echo "$f: $out"; return 1; }
  done
  grep -qxF "Task.md: '[ARTIFACT_CHECK]' is the pre-split spelling, read as [PLAN_CHECK] and [DONE_CHECK]" "$ERR" \
    || { cat "$ERR"; return 1; }
  [ "$(grep -c 'pre-split spelling' "$ERR")" -eq 1 ] || { cat "$ERR"; return 1; }
}

@test "a run can set plan_check and done_check, and artifact_check sets both" {
  run "$RESOLVE" json "$TASK" --set done_check=off
  [ "$(field done_check <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(source_of done_check <<<"$output")" = run ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [lite]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" --set artifact_check=on 2>"$ERR")"
  for f in plan_check done_check; do
    [ "$(field $f <<<"$out")" = on ] || { echo "$f: $out"; return 1; }
    [ "$(source_of $f <<<"$out")" = run ] || { echo "$f: $out"; return 1; }
  done
  ! grep -q 'not a field a run can set' "$ERR" || { cat "$ERR"; return 1; }
  ! grep -q '"artifact_check"' <<<"$out" || { echo "$out"; return 1; }
  # A field's own --set beats the pre-split one, whichever comes first.
  out="$("$RESOLVE" json "$TASK" --set plan_check=off --set artifact_check=on 2>"$ERR")"
  [ "$(field plan_check <<<"$out")" = off ] || { echo "$out"; return 1; }
  [ "$(field done_check <<<"$out")" = on ] || { echo "$out"; return 1; }
}

@test "an unusable check is reported, and the next source applies" {
  printf '## Task defaults\n\n[PLAN_CHECK] = [off]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[PLAN_CHECK] = [maybe]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  grep -qF "Task.md [PLAN_CHECK]: 'maybe' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
  [ "$(field plan_check <<<"$out")" = off ] || { echo "$out"; return 1; }
  [ "$(source_of plan_check <<<"$out")" = project ] || { echo "$out"; return 1; }
}

@test "show leaves derived checks out, and --all names the scale they follow" {
  run "$RESOLVE" show "$TASK"
  ! grep -q '^\[\(PLAN\|DONE\|ARTIFACT\)_CHECK\]' <<<"$output" || { echo "$output"; return 1; }
  run "$RESOLVE" show "$TASK" --all
  grep -qE '^\[PLAN_CHECK\] += \[on\] +# scale: full$' <<<"$output" || { echo "$output"; return 1; }
  grep -qE '^\[DONE_CHECK\] += \[on\] +# scale: full$' <<<"$output" || { echo "$output"; return 1; }
  ! grep -q '^\[ARTIFACT_CHECK\]' <<<"$output" || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [lite]\n' >"$TASK/Task.md"
  run "$RESOLVE" show "$TASK" --all
  grep -qE '^\[DONE_CHECK\] += \[off\] +# scale: lite$' <<<"$output" || { echo "$output"; return 1; }
}

@test "show names a check the task turned off, marks one read from [ARTIFACT_CHECK], and hides an auto one" {
  printf '[TASK_TYPE] = [BUG]\n[DONE_CHECK] = [off]\n' >"$TASK/Task.md"
  run "$RESOLVE" show "$TASK"
  grep -qE '^\[DONE_CHECK\] += \[off\] +# task$' <<<"$output" || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[ARTIFACT_CHECK] = [off]\n' >"$TASK/Task.md"
  run "$RESOLVE" show "$TASK"
  grep -qE '^\[PLAN_CHECK\] += \[off\] +# task: artifact_check$' <<<"$output" || { echo "$output"; return 1; }
  grep -qE '^\[DONE_CHECK\] += \[off\] +# task: artifact_check$' <<<"$output" || { echo "$output"; return 1; }
  printf '## Task defaults\n\n[PLAN_CHECK] = [auto]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n' >"$TASK/Task.md"
  run "$RESOLVE" show "$TASK"
  ! grep -q '^\[PLAN_CHECK\]' <<<"$output" || { echo "$output"; return 1; }
}

@test "a step inherits the epic's checks, the pre-split spelling too" {
  EPIC="$PROJ/Tasks/ACTIVE/050-an-epic"
  STEP="$EPIC/01-first.step"
  mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n[ARTIFACT_CHECK] = [off]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n[PLAN_CHECK] = [on]\n' >"$STEP/Task.md"
  out="$("$RESOLVE" json "$STEP" 2>"$ERR")"
  [ "$(field plan_check <<<"$out")" = on ] || { echo "$out"; return 1; }
  [ "$(source_of plan_check <<<"$out")" = task ] || { echo "$out"; return 1; }
  [ "$(field done_check <<<"$out")" = off ] || { echo "$out"; return 1; }
  [ "$(source_of done_check <<<"$out")" = epic ] || { echo "$out"; return 1; }
  [ "$(grep -c 'pre-split spelling' "$ERR")" -eq 1 ] || { cat "$ERR"; return 1; }
}

@test "estimation is on at full and off at lite when nobody chose it" {
  run "$RESOLVE" json "$TASK"
  [ "$(field estimation <<<"$output")" = on ] || { echo "$output"; return 1; }
  [ "$(source_of estimation <<<"$output")" = scale ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [lite]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field estimation <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(source_of estimation <<<"$output")" = scale ] || { echo "$output"; return 1; }
}

@test "an explicit estimation on stands at lite" {
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [lite]\n[ESTIMATION] = [on]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field estimation <<<"$output")" = on ] || { echo "$output"; return 1; }
  [ "$(source_of estimation <<<"$output")" = task ] || { echo "$output"; return 1; }
}

@test "a raised scale turns estimation on again" {
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [lite]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK" --set scale=full
  [ "$(field estimation <<<"$output")" = on ] || { echo "$output"; return 1; }
  [ "$(source_of estimation <<<"$output")" = scale ] || { echo "$output"; return 1; }
}

@test "a task estimation off stands at full, and a project one is read from the config" {
  printf '[TASK_TYPE] = [BUG]\n[ESTIMATION] = [off]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field estimation <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(source_of estimation <<<"$output")" = task ] || { echo "$output"; return 1; }
  printf '## Task defaults\n\n[ESTIMATION] = [off]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field estimation <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(source_of estimation <<<"$output")" = project ] || { echo "$output"; return 1; }
}

@test "a step reads estimation and estimation_unit from its epic" {
  EPIC="$PROJ/Tasks/ACTIVE/050-an-epic"
  STEP="$EPIC/01-first.step"
  mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n[ESTIMATION] = [off]\n[ESTIMATION_UNIT] = [both]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n' >"$STEP/Task.md"
  out="$("$RESOLVE" json "$STEP" 2>"$ERR")"
  [ "$(field estimation <<<"$out")" = off ] || { echo "$out"; return 1; }
  [ "$(source_of estimation <<<"$out")" = epic ] || { echo "$out"; return 1; }
  [ "$(field estimation_unit <<<"$out")" = both ] || { echo "$out"; return 1; }
  [ "$(source_of estimation_unit <<<"$out")" = epic ] || { echo "$out"; return 1; }
  # The step's own word beats the epic's.
  printf '[TASK_TYPE] = [FEATURE]\n[ESTIMATION] = [on]\n' >"$STEP/Task.md"
  out="$("$RESOLVE" json "$STEP" 2>"$ERR")"
  [ "$(field estimation <<<"$out")" = on ] || { echo "$out"; return 1; }
  [ "$(source_of estimation <<<"$out")" = task ] || { echo "$out"; return 1; }
}

@test "[RF 3] estimation_unit defaults to agent-run whatever DeliveryMode says" {
  printf '## Task defaults\n\n[WORKFLOW_MODE] = [manual]\n\n## DeliveryMode\n\nmanual\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ "$(field estimation_unit <<<"$out")" = agent-run ] || { echo "$out"; return 1; }
  [ "$(source_of estimation_unit <<<"$out")" = default ] || { echo "$out"; return 1; }
  [ ! -s "$ERR" ] || { cat "$ERR"; return 1; }
}

@test "estimation_unit is chosen by a task, the project or a run" {
  printf '## Task defaults\n\n[ESTIMATION_UNIT] = [days]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field estimation_unit <<<"$output")" = days ] || { echo "$output"; return 1; }
  [ "$(source_of estimation_unit <<<"$output")" = project ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[ESTIMATION_UNIT] = [both]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field estimation_unit <<<"$output")" = both ] || { echo "$output"; return 1; }
  [ "$(source_of estimation_unit <<<"$output")" = task ] || { echo "$output"; return 1; }
  run "$RESOLVE" json "$TASK" --set estimation_unit=agent-run
  [ "$(field estimation_unit <<<"$output")" = agent-run ] || { echo "$output"; return 1; }
  [ "$(source_of estimation_unit <<<"$output")" = run ] || { echo "$output"; return 1; }
}

@test "a bad estimation_unit is refused the way a neighbour's bad value is, and the next source applies" {
  printf '## Task defaults\n\n[ESTIMATION_UNIT] = [days]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[ESTIMATION_UNIT] = [hours]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  grep -qF "Task.md [ESTIMATION_UNIT]: 'hours' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
  [ "$(field estimation_unit <<<"$out")" = days ] || { echo "$out"; return 1; }
  [ "$(source_of estimation_unit <<<"$out")" = project ] || { echo "$out"; return 1; }
}

@test "show names an estimation the task turned off, and --all names the scale an auto one follows" {
  printf '[TASK_TYPE] = [BUG]\n[ESTIMATION] = [off]\n' >"$TASK/Task.md"
  run "$RESOLVE" show "$TASK"
  grep -qE '^\[ESTIMATION\] += \[off\] +# task$' <<<"$output" || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n' >"$TASK/Task.md"
  run "$RESOLVE" show "$TASK"
  ! grep -q '^\[ESTIMATION' <<<"$output" || { echo "$output"; return 1; }
  run "$RESOLVE" show "$TASK" --all
  grep -qE '^\[ESTIMATION\] += \[on\] +# scale: full$' <<<"$output" || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [lite]\n' >"$TASK/Task.md"
  run "$RESOLVE" show "$TASK" --all
  grep -qE '^\[ESTIMATION\] += \[off\] +# scale: lite$' <<<"$output" || { echo "$output"; return 1; }
}

@test "plan_check and done_check are documented wherever their neighbours are, and [ARTIFACT_CHECK] as their synonym" {
  D="$ROOT/docs/configuration.md"
  for F in PLAN_CHECK DONE_CHECK; do
    f="$(tr '[:upper:]' '[:lower:]' <<<"$F")"
    grep -qF "| \`$f\` | \`[$F]\` | \`[$F]\` | \`auto\` \`on\` \`off\` |" \
      "$ROOT/conventions/task-settings.md" || { echo "task-settings.md has no row for $F"; return 1; }
    grep -qxF "### [$F]" "$D" || { echo "docs/configuration.md has no section for $F"; return 1; }
    grep -qF "\`[$F] = [auto|on|off]\`" "$D" || { echo "the override spelling of $F is missing"; return 1; }
    grep -qF "\`[$F] = [<auto|on|off>]\`" "$ROOT/skills/task-new/SKILL.md" \
      || { echo "task-new does not offer $F"; return 1; }
    config_doc_offers "$F" || { echo "the doc does not let a task override $F"; return 1; }
  done
  grep -qxF '### [ARTIFACT_CHECK]' "$D" || { echo "docs/configuration.md does not keep the synonym"; return 1; }
  para="$(awk '/^### \[ARTIFACT_CHECK\]$/{f=1;next} f&&/^#/{exit} f{print}' "$D")"
  grep -qF 'pre-split spelling' <<<"$para" || { echo "the [ARTIFACT_CHECK] section does not call it the pre-split spelling"; return 1; }
  grep -qF '`[DONE_CHECK] = [off]`' "$D" || { echo "the doc has no [DONE_CHECK] = [off] example"; return 1; }
  ! grep -qF '[ARTIFACT_CHECK] = [<' "$ROOT/skills/task-new/SKILL.md" || { echo "task-new still offers the synonym"; return 1; }
}

@test "report is auto for TEST, FEATURE, RESEARCH and EPIC when nobody chose it" {
  for type in TEST FEATURE RESEARCH EPIC; do
    printf '[TASK_TYPE] = [%s]\n' "$type" >"$TASK/Task.md"
    out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
    [ "$(field report <<<"$out")" = auto ] || { echo "$type: $out"; return 1; }
    [ "$(source_of report <<<"$out")" = default ] || { echo "$type: $out"; return 1; }
  done
}

@test "report auto is off for QUICK, BUG and REFACTOR, and show names the type" {
  for type in QUICK BUG REFACTOR; do
    printf '[TASK_TYPE] = [%s]\n' "$type" >"$TASK/Task.md"
    out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
    [ "$(field report <<<"$out")" = off ] || { echo "$type: $out"; return 1; }
    [ "$(source_of report <<<"$out")" = type ] || { echo "$type: $out"; return 1; }
    run "$RESOLVE" show "$TASK" --all
    grep -qE "^\[REPORT\] += \[off\] +# type: $type\$" <<<"$output" || { echo "$type: $output"; return 1; }
  done
}

@test "an explicit report on stands for BUG" {
  printf '[TASK_TYPE] = [BUG]\n[REPORT] = [on]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ ! -s "$ERR" ] || { cat "$ERR"; return 1; }
  [ "$(field report <<<"$out")" = on ] || { echo "$out"; return 1; }
  [ "$(source_of report <<<"$out")" = task ] || { echo "$out"; return 1; }
}

@test "report on is off for REVIEW, with one stderr line" {
  printf '[TASK_TYPE] = [REVIEW]\n[REPORT] = [on]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$status" -eq 0 ]
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ "$(field report <<<"$out")" = off ] || { echo "$out"; return 1; }
  [ "$(source_of report <<<"$out")" = type ] || { echo "$out"; return 1; }
  [ "$(wc -l <"$ERR" | tr -d ' ')" = 1 ] || { cat "$ERR"; return 1; }
  grep -qF 'a REVIEW task has no Plan' "$ERR" || { cat "$ERR"; return 1; }
}

@test "a REVIEW task is off for report and silent when nobody asked for on" {
  printf '[TASK_TYPE] = [REVIEW]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ ! -s "$ERR" ] || { cat "$ERR"; return 1; }
  [ "$(field report <<<"$out")" = off ] || { echo "$out"; return 1; }
}

@test "a run can set report" {
  out="$("$RESOLVE" json "$TASK" --set report=on 2>"$ERR")"
  [ ! -s "$ERR" ] || { cat "$ERR"; return 1; }
  [ "$(field report <<<"$out")" = on ] || { echo "$out"; return 1; }
  [ "$(source_of report <<<"$out")" = run ] || { echo "$out"; return 1; }
}

@test "a step inherits the epic's report, and its own field wins" {
  EPIC="$PROJ/Tasks/ACTIVE/050-an-epic"
  STEP="$EPIC/01-first.step"
  mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n[REPORT] = [on]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n' >"$STEP/Task.md"
  run "$RESOLVE" json "$STEP"
  [ "$(field report <<<"$output")" = on ] || { echo "$output"; return 1; }
  [ "$(source_of report <<<"$output")" = epic ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [FEATURE]\n[REPORT] = [off]\n' >"$STEP/Task.md"
  run "$RESOLVE" json "$STEP"
  [ "$(field report <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(source_of report <<<"$output")" = task ] || { echo "$output"; return 1; }
}

@test "walkthrough is a key of both maps, at session until somebody names it" {
  run "$RESOLVE" json "$TASK"
  [ "$(map_value models walkthrough <<<"$output")" = session ] || { echo "$output"; return 1; }
  [ "$(map_value effort walkthrough <<<"$output")" = session ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[MODELS] = [walkthrough: opus]\n[EFFORT] = [walkthrough: high]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ ! -s "$ERR" ] || { cat "$ERR"; return 1; }
  [ "$(map_value models walkthrough <<<"$out")" = opus ] || { echo "$out"; return 1; }
  [ "$(map_value effort walkthrough <<<"$out")" = high ] || { echo "$out"; return 1; }
}

@test "done is a key of both maps, at session until somebody names it" {
  run "$RESOLVE" json "$TASK"
  [ "$(map_value models done <<<"$output")" = session ] || { echo "$output"; return 1; }
  [ "$(map_value effort done <<<"$output")" = session ] || { echo "$output"; return 1; }
  printf '## Task defaults\n\n[MODELS] = [done: haiku]\n[EFFORT] = [done: low]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[MODELS] = [done: sonnet]\n[EFFORT] = [done: medium]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ ! -s "$ERR" ] || { cat "$ERR"; return 1; }
  [ "$(map_value models done <<<"$out")" = sonnet ] || { echo "$out"; return 1; }
  [ "$(map_value effort done <<<"$out")" = medium ] || { echo "$out"; return 1; }
  [ "$(source_of models.done <<<"$out")" = task ] || { echo "$out"; return 1; }
}

@test "security resolves along the ordinary chain, and scale does not move it" {
  run "$RESOLVE" json "$TASK"
  [ "$(field security <<<"$output")" = auto ] || { echo "$output"; return 1; }
  [ "$(source_of security <<<"$output")" = default ] || { echo "$output"; return 1; }
  printf '## Task defaults\n\n[SECURITY] = [off]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [FEATURE]\n[SCALE] = [lite]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field security <<<"$output")" = off ] || { echo "$output"; return 1; }
  [ "$(source_of security <<<"$output")" = project ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [FEATURE]\n[SCALE] = [lite]\n[SECURITY] = [on]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field security <<<"$output")" = on ] || { echo "$output"; return 1; }
  [ "$(source_of security <<<"$output")" = task ] || { echo "$output"; return 1; }
}

@test "a step inherits the epic's security" {
  EPIC="$PROJ/Tasks/ACTIVE/050-an-epic"
  STEP="$EPIC/01-first.step"
  mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n[SECURITY] = [on]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n' >"$STEP/Task.md"
  run "$RESOLVE" json "$STEP"
  [ "$(field security <<<"$output")" = on ] || { echo "$output"; return 1; }
  [ "$(source_of security <<<"$output")" = epic ] || { echo "$output"; return 1; }
}

@test "an unusable security value is reported, and the next source applies" {
  printf '## Task defaults\n\n[SECURITY] = [on]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[SECURITY] = [maybe]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  grep -qF "Task.md [SECURITY]: 'maybe' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
  [ "$(field security <<<"$out")" = on ] || { echo "$out"; return 1; }
  [ "$(source_of security <<<"$out")" = project ] || { echo "$out"; return 1; }
}

@test "show names a chosen security and leaves auto out" {
  printf '[TASK_TYPE] = [BUG]\n[SECURITY] = [off]\n' >"$TASK/Task.md"
  run "$RESOLVE" show "$TASK"
  grep -qE '^\[SECURITY\] += \[off\] +# task$' <<<"$output" || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[SECURITY] = [auto]\n' >"$TASK/Task.md"
  run "$RESOLVE" show "$TASK"
  ! grep -q '^\[SECURITY\]' <<<"$output" || { echo "$output"; return 1; }
}

@test "long_run defaults to stall 5 and max 30 minutes" {
  run "$RESOLVE" json "$TASK"
  [ "$(map_value long_run stall <<<"$output")" = 5 ] || { echo "$output"; return 1; }
  [ "$(map_value long_run max <<<"$output")" = 30 ] || { echo "$output"; return 1; }
  [ "$(source_of long_run <<<"$output")" = default ] || { echo "$output"; return 1; }
}

@test "a task's long_run key beats the project's, and the other key still comes from the project" {
  printf '## Task defaults\n\n[LONG_RUN] = [max: 60]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[LONG_RUN] = [stall: 10]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(map_value long_run stall <<<"$output")" = 10 ] || { echo "$output"; return 1; }
  [ "$(map_value long_run max <<<"$output")" = 60 ] || { echo "$output"; return 1; }
  [ "$(source_of long_run.stall <<<"$output")" = task ] || { echo "$output"; return 1; }
  [ "$(source_of long_run.max <<<"$output")" = project ] || { echo "$output"; return 1; }
}

@test "a step inherits the epic's long_run key" {
  EPIC="$PROJ/Tasks/ACTIVE/060-an-epic"
  STEP="$EPIC/1-first.step"
  mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n[LONG_RUN] = [max: 90]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n' >"$STEP/Task.md"
  run "$RESOLVE" json "$STEP"
  [ "$(map_value long_run max <<<"$output")" = 90 ] || { echo "$output"; return 1; }
  [ "$(source_of long_run <<<"$output")" = epic ] || { echo "$output"; return 1; }
}

@test "a long_run entry that is not whole minutes is skipped with a warning" {
  printf '[TASK_TYPE] = [BUG]\n[LONG_RUN] = [max: 0, stall: 1h, foo: 3]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ "$(map_value long_run max <<<"$out")" = 30 ] || { echo "$out"; return 1; }
  [ "$(map_value long_run stall <<<"$out")" = 5 ] || { echo "$out"; return 1; }
  for e in 'max: 0' 'stall: 1h' 'foo: 3'; do
    grep -qF "'$e' not recognized, skipped" "$ERR" || { echo "no warning for $e: $(cat "$ERR")"; return 1; }
  done
}

@test "a stall not below max is warned and applied as written" {
  printf '[TASK_TYPE] = [BUG]\n[LONG_RUN] = [stall: 40, max: 30]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ "$(map_value long_run stall <<<"$out")" = 40 ] || { echo "$out"; return 1; }
  grep -qF 'long_run: stall 40 is not below max 30' "$ERR" || { cat "$ERR"; return 1; }
}

@test "json names the core root the script runs from, and show does not list it" {
  run "$RESOLVE" json "$TASK"
  [ "$(field plugin_root <<<"$output")" = "$ROOT" ] || { echo "$output"; return 1; }
  run "$RESOLVE" show "$TASK" --all
  ! grep -qi 'plugin_root' <<<"$output" || { echo "$output"; return 1; }
}

roots() { python3 -c 'import json,sys; print("\n".join(json.load(sys.stdin)["roots"]))'; }

@test "roots is the project root alone when ## Paths names nothing" {
  run "$RESOLVE" json "$TASK"
  [ "$(roots <<<"$output")" = "$PROJ" ] || { echo "$output"; return 1; }
  run "$RESOLVE" show "$TASK" --all
  ! grep -qi 'roots' <<<"$output" || { echo "$output"; return 1; }
}

@test "roots adds every checkout and Roots folder, skips the nested and names the missing" {
  mkdir -p "$PROJ/Packages/Net" "$BATS_TEST_TMPDIR/shared/a" "$BATS_TEST_TMPDIR/assets"
  printf '## Paths\n\n(optional: guidance)\n- Sources: /Sources\n- External packages: /Packages/*\n- External packages: ../shared/*\n- Roots: ../assets\n- Roots: %s\n- Roots: ../nowhere\n' \
    "$BATS_TEST_TMPDIR/assets" >>"$PROJ/CLAUDE-spine-toolkit.md"
  "$RESOLVE" json "$TASK" >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  expected="$PROJ
$BATS_TEST_TMPDIR/shared/a
$BATS_TEST_TMPDIR/assets"
  [ "$(roots <"$BATS_TEST_TMPDIR/out")" = "$expected" ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  grep -qF "Roots '../nowhere' names no folder" "$ERR" || { cat "$ERR"; return 1; }
  [ "$(wc -l <"$ERR")" -eq 1 ] || { cat "$ERR"; return 1; }
}

@test "known_failures defaults to the Tasks folder of the project root" {
  run "$RESOLVE" json "$TASK"
  [ "$(field known_failures <<<"$output")" = "$PROJ/Tasks/KnownFailures.md" ] || { echo "$output"; return 1; }
  run "$RESOLVE" show "$TASK" --all
  ! grep -qi 'known_failures' <<<"$output" || { echo "$output"; return 1; }
}

@test "known_failures follows ## Paths from the project root, a leading slash included, or from ~" {
  printf '## Paths\n\n- Known failures: Docs/Failing.md\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field known_failures <<<"$output")" = "$PROJ/Docs/Failing.md" ] || { echo "$output"; return 1; }
  printf '# CLAUDE-spine-toolkit.md\n\n## Task defaults\n\n[WORKFLOW_MODE] = [manual]\n\n## Paths\n\n- External packages: /Packages/*\n- Known failures: /Tasks/KnownFailures.md\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field known_failures <<<"$output")" = "$PROJ/Tasks/KnownFailures.md" ] || { echo "a leading slash is not the project root: $output"; return 1; }
  printf '# CLAUDE-spine-toolkit.md\n\n## Task defaults\n\n[WORKFLOW_MODE] = [manual]\n\n## Paths\n\n- Known failures: ../shared/Failing.md\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field known_failures <<<"$output")" = "$(dirname "$PROJ")/shared/Failing.md" ] || { echo "$output"; return 1; }
  printf '# CLAUDE-spine-toolkit.md\n\n## Task defaults\n\n[WORKFLOW_MODE] = [manual]\n\n## Paths\n\n- Known failures: ~/Failing.md\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  HOME="$BATS_TEST_TMPDIR/home" run "$RESOLVE" json "$TASK"
  [ "$(field known_failures <<<"$output")" = "$BATS_TEST_TMPDIR/home/Failing.md" ] || { echo "$output"; return 1; }
}

@test "scene_data follows ## Paths from the project root, a leading slash included, or from ~" {
  printf '## Paths\n\n- Scene data: /Docs/S.md\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field scene_data <<<"$output")" = "$PROJ/Docs/S.md" ] || { echo "$output"; return 1; }
  printf '# CLAUDE-spine-toolkit.md\n\n## Task defaults\n\n[WORKFLOW_MODE] = [manual]\n\n## Paths\n\n- Scene data: Docs/S.md\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field scene_data <<<"$output")" = "$PROJ/Docs/S.md" ] || { echo "$output"; return 1; }
  printf '# CLAUDE-spine-toolkit.md\n\n## Task defaults\n\n[WORKFLOW_MODE] = [manual]\n\n## Paths\n\n- Scene data: ~/S.md\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  HOME="$BATS_TEST_TMPDIR/home" run "$RESOLVE" json "$TASK"
  [ "$(field scene_data <<<"$output")" = "$BATS_TEST_TMPDIR/home/S.md" ] || { echo "$output"; return 1; }
}

# The key must be there and be "": a missing key also prints nothing through field().
empty_scene_data() { python3 -c 'import json,sys; d=json.load(sys.stdin); sys.exit(0 if d.get("scene_data", None) == "" else 1)'; }

@test "scene_data is empty with no line, an empty line or no config, and is not a setting" {
  run "$RESOLVE" json "$TASK"
  empty_scene_data <<<"$output" || { echo "no line: $output"; return 1; }
  printf '## Paths\n\n- Scene data:\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  empty_scene_data <<<"$output" || { echo "empty line: $output"; return 1; }
  printf '# CLAUDE-spine-toolkit.md\n\n## Task defaults\n\n[WORKFLOW_MODE] = [manual]\n\n## Paths\n\n- Scene data:   \n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  empty_scene_data <<<"$output" || { echo "blank value: $output"; return 1; }
  run "$RESOLVE" show "$TASK" --all
  ! grep -qi 'scene_data' <<<"$output" || { echo "$output"; return 1; }
  rm "$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$PROJ"   # a task folder with no config is an error; a plain folder resolves
  empty_scene_data <<<"$output" || { echo "no config: $output"; return 1; }
}

# The declared modules as one canonical JSON line.
scopes() { python3 -c 'import json,sys; print(json.dumps(json.load(sys.stdin)["test_scopes"], sort_keys=True))'; }

@test "test_scopes is an empty list with no block or an empty block" {
  run "$RESOLVE" json "$TASK"
  [ "$(scopes <<<"$output")" = '[]' ] || { echo "$output"; return 1; }
  printf '\n## TestScopes\n\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$(scopes <<<"$output")" = '[]' ] || { echo "$output"; return 1; }
}

@test "test_scopes reads the table, header and separator aside, cells stripped" {
  printf '\n## TestScopes\n\n| Module | Parts below | Always |\n|---|---|---|\n| :engine | com/example/engine | architecture,  smoke |\n|  :cli  |  com/example/cli  |  |\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(scopes <<<"$output")" = '[{"always": ["architecture", "smoke"], "module": ":engine", "parts_below": "com/example/engine"}, {"always": [], "module": ":cli", "parts_below": "com/example/cli"}]' ] || { echo "$output"; return 1; }
}

@test "a test_scopes line the reader cannot take stops the run and names the block" {
  for bad in 'just prose' '| :a | com/x |' '|  | com/x | a |' '| :a |  | a |' '| :a | /com/x | a |' '| :a | com/x/ | a |' '| :a | com/../x | a |' '| :a | ~/x | a |' '| :a | com//x | a |' '| :a | com/./x | a |' '| :a | com/~y | a |'; do
    printf '# CLAUDE-spine-toolkit.md\n\n## Task defaults\n\n[WORKFLOW_MODE] = [manual]\n\n## TestScopes\n\n| Module | Parts below | Always |\n|---|---|---|\n%s\n' "$bad" >"$PROJ/CLAUDE-spine-toolkit.md"
    run "$RESOLVE" json "$TASK"
    [ "$status" -eq 2 ] || { echo "accepted: $bad"; return 1; }
    grep -qF 'TestScopes' <<<"$output" || { echo "no block named for: $bad: $output"; return 1; }
  done
  printf '# CLAUDE-spine-toolkit.md\n\n## TestScopes\n\n| :a | com/x | |\n| :a | com/y | |\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$status" -eq 2 ] || { echo "a repeated module was accepted"; return 1; }
}

@test "the row above the separator is the header, whatever its words" {
  printf '\n## TestScopes\n\n| Module | Parts | Always |\n|---|---|---|\n| :engine | com/example/engine | |\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(scopes <<<"$output")" = '[{"always": [], "module": ":engine", "parts_below": "com/example/engine"}]' ] || { echo "$output"; return 1; }
}

@test "a test_scopes row without the outer pipes is refused with what to fix" {
  printf '\n## TestScopes\n\n:engine | com/example/engine | a\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$status" -eq 2 ] || { echo "accepted: $output"; return 1; }
  grep -qF 'a row starts and ends with |' <<<"$output" || { echo "$output"; return 1; }
}

@test "a test_scopes module and path in backticks read as the names they quote" {
  printf '\n## TestScopes\n\n| `:engine` | `com/example/engine` | `architecture` |\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$(scopes <<<"$output")" = '[{"always": ["architecture"], "module": ":engine", "parts_below": "com/example/engine"}]' ] || { echo "$output"; return 1; }
}

@test "a note in parentheses above the table stops the run instead of hiding the rows" {
  printf '\n## TestScopes\n\n(Parts run per phase; see docs) for details.\n| :engine | com/example/engine | |\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$status" -eq 2 ] || { echo "the rows were swallowed: $output"; return 1; }
}

@test "test_scopes is not a setting, and is documented where its neighbours are" {
  printf '\n## TestScopes\n\n| :engine | com/example/engine | |\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" show "$TASK" --all
  ! grep -qi 'test_scopes\|TestScopes' <<<"$output" || { echo "$output"; return 1; }
  grep -F '| `test_scopes` |' "$ROOT/conventions/task-settings.md" | grep -qF '`## TestScopes`' || { echo "task-settings.md: no test_scopes row"; return 1; }
  grep -qx '## TestScopes' "$ROOT/docs/configuration.md" || { echo "docs/configuration.md: no section"; return 1; }
  grep -qF '`## TestScopes`' "$ROOT/templates/spine-md/en.md" || { echo "template: not among the hand-filled blocks"; return 1; }
}

@test "the Scene data line is documented where Known failures is" {
  grep -F '| `scene_data` |' "$ROOT/conventions/task-settings.md" | grep -qF '`- Scene data: <path>`' || { echo "task-settings.md: no scene_data row"; return 1; }
  grep -qF -- '- Scene data: ' "$ROOT/templates/spine-md/en.md" || { echo "template: no example"; return 1; }
  grep -qF '`scene_data`' "$ROOT/docs/configuration.md" || { echo "docs/configuration.md: no scene_data"; return 1; }
}

@test "profile-epic.js forwards known_failures" {
  E="$ROOT/workflows/profile-epic.js"
  grep -qF 'known_failures: KNOWN_FAILURES,' "$E" || { echo "profile-epic.js does not forward known_failures"; return 1; }
}

@test "known_failures is a path even when the file does not exist" {
  [ ! -e "$PROJ/Tasks/KnownFailures.md" ]
  run "$RESOLVE" json "$TASK"
  [ "$(field known_failures <<<"$output")" = "$PROJ/Tasks/KnownFailures.md" ] || { echo "$output"; return 1; }
  [ ! -e "$PROJ/Tasks/KnownFailures.md" ]
}

@test "fix_rounds resolves along the chain and defaults to 2" {
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ "$(field fix_rounds <<<"$out")" = 2 ] || { echo "$out"; return 1; }
  [ "$(source_of fix_rounds <<<"$out")" = default ] || { echo "$out"; return 1; }
  printf '## Task defaults\n\n[FIX_ROUNDS] = [3]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ "$(field fix_rounds <<<"$out")" = 3 ] || { echo "$out"; return 1; }
  [ "$(source_of fix_rounds <<<"$out")" = project ] || { echo "$out"; return 1; }
  printf '[FIX_ROUNDS] = [1]\n' >>"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ "$(field fix_rounds <<<"$out")" = 1 ] || { echo "$out"; return 1; }
  [ "$(source_of fix_rounds <<<"$out")" = task ] || { echo "$out"; return 1; }
}

@test "fix_rounds of 0 is a value, not a missing one" {
  printf '## Task defaults\n\n[FIX_ROUNDS] = [0]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ "$(field fix_rounds <<<"$out")" = 0 ] || { echo "$out"; return 1; }
  [ "$(source_of fix_rounds <<<"$out")" = project ] || { echo "$out"; return 1; }
}

@test "a fix_rounds that is not a whole number is reported and skipped" {
  printf '## Task defaults\n\n[FIX_ROUNDS] = [3]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[FIX_ROUNDS] = [two]\n' >>"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ "$(field fix_rounds <<<"$out")" = 3 ] || { echo "$out"; return 1; }
  grep -qF "'two' not recognized" "$ERR" || { cat "$ERR"; return 1; }
  printf '## Task defaults\n\n[FIX_ROUNDS] = [-1]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ "$(field fix_rounds <<<"$out")" = 2 ] || { echo "$out"; return 1; }
  grep -qF "'-1' not recognized" "$ERR" || { cat "$ERR"; return 1; }
}
@test "a QUICK task is lite whatever the project says, and says why" {
  printf '## Task defaults\n\n[SCALE] = [full]\n[WALKTHROUGH] = [deep]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [QUICK]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field scale <<<"$output")" = lite ] || { echo "$output"; return 1; }
  [ "$(source_of scale <<<"$output")" = type ] || { echo "$output"; return 1; }
  [ "$(field walkthrough <<<"$output")" = off ] || { echo "$output"; return 1; }
  run "$RESOLVE" show "$TASK"
  grep -qF '[SCALE]       = [lite]  # type: QUICK' <<<"$output" || { echo "$output"; return 1; }
}

@test "a QUICK task's own [SCALE] is reported and ignored, its own [WALKTHROUGH] is kept" {
  printf '[TASK_TYPE] = [QUICK]\n[SCALE] = [full]\n[WALKTHROUGH] = [brief]\n' >"$TASK/Task.md"
  "$RESOLVE" json "$TASK" >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  [ "$(field scale <"$BATS_TEST_TMPDIR/out")" = lite ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  [ "$(field walkthrough <"$BATS_TEST_TMPDIR/out")" = brief ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  grep -qxF "Task.md [SCALE]: 'full' ignored, a QUICK task is always lite" "$ERR" || { cat "$ERR"; return 1; }
}

@test "only a QUICK task is forced to lite" {
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [full]\n' >"$TASK/Task.md"
  "$RESOLVE" json "$TASK" >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  [ "$(field scale <"$BATS_TEST_TMPDIR/out")" = full ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  [ ! -s "$ERR" ] || { cat "$ERR"; return 1; }
}

@test "a lower-case quick is QUICK too" {
  printf '[TASK_TYPE] = [quick]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field scale <<<"$output")" = lite ] || { echo "$output"; return 1; }
}

@test "a run value beats the task's own, and the source says run" {
  printf '[TASK_TYPE] = [BUG]\n[DRIVE_APP] = [auto]\n' >"$TASK/Task.md"
  "$RESOLVE" json "$TASK" --set drive_app=off >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  [ "$(field drive_app <"$BATS_TEST_TMPDIR/out")" = off ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  [ "$(source_of drive_app <"$BATS_TEST_TMPDIR/out")" = run ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  [ ! -s "$ERR" ] || { cat "$ERR"; return 1; }
}

@test "a run key beats the task's key in a map, and a key it does not name keeps its chain" {
  printf '[TASK_TYPE] = [BUG]\n[MODELS] = [reviewer: sonnet, architect: haiku]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK" --set models.reviewer=opus --set long_run.max=60
  [ "$(map_value models reviewer <<<"$output")" = opus ] || { echo "$output"; return 1; }
  [ "$(source_of models.reviewer <<<"$output")" = run ] || { echo "$output"; return 1; }
  [ "$(map_value models architect <<<"$output")" = haiku ] || { echo "$output"; return 1; }
  [ "$(map_value long_run max <<<"$output")" = 60 ] || { echo "$output"; return 1; }
  [ "$(map_value long_run stall <<<"$output")" = 5 ] || { echo "$output"; return 1; }
}

@test "an unusable run value is reported, and the task's own applies" {
  printf '[TASK_TYPE] = [BUG]\n[DRIVE_APP] = [off]\n' >"$TASK/Task.md"
  "$RESOLVE" json "$TASK" --set drive_app=maybe --set models.reviewer=gpt >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  [ "$(field drive_app <"$BATS_TEST_TMPDIR/out")" = off ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  [ "$(source_of drive_app <"$BATS_TEST_TMPDIR/out")" = task ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  grep -qxF -- "--set drive_app: 'maybe' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
  grep -qxF -- "--set models: 'reviewer: gpt' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
}

@test "a run cannot set what a task cannot" {
  "$RESOLVE" json "$TASK" --set progress=live --set nope=1 --set models=opus >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  [ "$(field progress <"$BATS_TEST_TMPDIR/out")" = normal ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  for f in progress nope models; do
    grep -qxF -- "--set $f: not a field a run can set, skipped" "$ERR" || { echo "$f"; cat "$ERR"; return 1; }
  done
}

@test "a run lite does not lower a full the task or its epic wrote down, and says so" {
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [full]\n' >"$TASK/Task.md"
  "$RESOLVE" json "$TASK" --set scale=lite >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  [ "$(field scale <"$BATS_TEST_TMPDIR/out")" = full ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  [ "$(source_of scale <"$BATS_TEST_TMPDIR/out")" = task ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  grep -qxF -- "--set scale: 'lite' does not lower Task.md [SCALE] = [full], kept" "$ERR" || { cat "$ERR"; return 1; }
  EPIC="$PROJ/Tasks/ACTIVE/060-an-epic"; STEP="$EPIC/1-first.step"; mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n[SCALE] = [full]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n' >"$STEP/Task.md"
  "$RESOLVE" json "$STEP" --set scale=lite >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  [ "$(field scale <"$BATS_TEST_TMPDIR/out")" = full ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  [ "$(source_of scale <"$BATS_TEST_TMPDIR/out")" = epic ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  grep -qxF -- "--set scale: 'lite' does not lower the epic's Task.md [SCALE] = [full], kept" "$ERR" || { cat "$ERR"; return 1; }
}

@test "a run lite beats a full the project or the default gave, and drags the walkthrough with it" {
  printf '## Task defaults\n\n[SCALE] = [full]\n[WALKTHROUGH] = [deep]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  "$RESOLVE" json "$TASK" --set scale=lite >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  [ "$(field scale <"$BATS_TEST_TMPDIR/out")" = lite ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  [ "$(source_of scale <"$BATS_TEST_TMPDIR/out")" = run ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  [ "$(field walkthrough <"$BATS_TEST_TMPDIR/out")" = off ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  [ ! -s "$ERR" ] || { cat "$ERR"; return 1; }
  # A step's own lite is below the epic's full already: nothing is lowered, so nothing is kept.
  EPIC="$PROJ/Tasks/ACTIVE/061-an-epic"; STEP="$EPIC/1-first.step"; mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n[SCALE] = [full]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n[SCALE] = [lite]\n' >"$STEP/Task.md"
  "$RESOLVE" json "$STEP" --set scale=lite >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  [ "$(field scale <"$BATS_TEST_TMPDIR/out")" = lite ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  [ ! -s "$ERR" ] || { cat "$ERR"; return 1; }
}

@test "a run full raises a task's lite" {
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [lite]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK" --set scale=full
  [ "$(field scale <<<"$output")" = full ] || { echo "$output"; return 1; }
  [ "$(field walkthrough <<<"$output")" = deep ] || { echo "$output"; return 1; }
}

@test "a run walkthrough is an explicit word and beats the lite gate" {
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [lite]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK" --set walkthrough=deep
  [ "$(field walkthrough <<<"$output")" = deep ] || { echo "$output"; return 1; }
  [ "$(source_of walkthrough <<<"$output")" = run ] || { echo "$output"; return 1; }
  [ "$(field walkthrough_check <<<"$output")" = once ] || { echo "$output"; return 1; }
}

@test "a QUICK task stays lite whatever the run says, and says why" {
  printf '[TASK_TYPE] = [QUICK]\n' >"$TASK/Task.md"
  "$RESOLVE" json "$TASK" --set scale=full >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  [ "$(field scale <"$BATS_TEST_TMPDIR/out")" = lite ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  grep -qxF -- "--set scale: 'full' ignored, a QUICK task is always lite" "$ERR" || { cat "$ERR"; return 1; }
}

@test "show names a run value with its source, --all included" {
  run "$RESOLVE" show "$TASK" --set drive_app=off
  [ "$status" -eq 0 ]
  grep -qE '^\[DRIVE_APP\] += \[off\] +# run$' <<<"$output" || { echo "$output"; return 1; }
  run "$RESOLVE" show "$TASK" --set drive_app=off --all
  grep -qE '^\[DRIVE_APP\] += \[off\] +# run$' <<<"$output" || { echo "$output"; return 1; }
}

@test "show names a run value equal to the built-in default, while the task's own stays out" {
  printf '[TASK_TYPE] = [BUG]\n[FIX_ROUNDS] = [2]\n' >"$TASK/Task.md"
  run "$RESOLVE" show "$TASK" --set drive_app=auto --set models.validator=sonnet
  grep -qE '^\[DRIVE_APP\] += \[auto\] +# run$' <<<"$output" || { echo "$output"; return 1; }
  # light is the shipped fast default with no line for the runtime, so the column names it too.
  grep -qE '^\[MODELS\] += \[validator: sonnet, light: fast → session, no fast@claude-code\] +# run$' <<<"$output" || { echo "$output"; return 1; }
  ! grep -q '^\[FIX_ROUNDS\]' <<<"$output" || { echo "$output"; return 1; }
}

@test "a malformed --set is a usage error" {
  run "$RESOLVE" json "$TASK" --set drive_app
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
  run "$RESOLVE" json "$TASK" --set
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
  run "$RESOLVE" json "$TASK" --all
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
  run "$RESOLVE" show "$TASK" --bogus
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
}

@test "the device is open, auto by default, and a task's is taken whole" {
  run "$RESOLVE" json "$TASK"
  [ "$(field device <<<"$output")" = auto ] || { echo "$output"; return 1; }
  [ "$(source_of device <<<"$output")" = default ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[DEVICE] = [kind=Handset,id=AB-12]\n' >"$TASK/Task.md"
  "$RESOLVE" json "$TASK" >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  [ "$(field device <"$BATS_TEST_TMPDIR/out")" = 'kind=Handset,id=AB-12' ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  [ "$(source_of device <"$BATS_TEST_TMPDIR/out")" = task ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  [ ! -s "$ERR" ] || { cat "$ERR"; return 1; }
}

@test "a run sets a device with spaces and commas in it" {
  printf '[TASK_TYPE] = [BUG]\n[DEVICE] = [Phone A]\n' >"$TASK/Task.md"
  "$RESOLVE" json "$TASK" --set 'device=kind=Handset,name=Phone B' >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  [ "$(field device <"$BATS_TEST_TMPDIR/out")" = 'kind=Handset,name=Phone B' ] || { cat "$BATS_TEST_TMPDIR/out" "$ERR"; return 1; }
  [ "$(source_of device <"$BATS_TEST_TMPDIR/out")" = run ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  run "$RESOLVE" show "$TASK" --set 'device=kind=Handset,name=Phone B'
  grep -qxF '[DEVICE] = [kind=Handset,name=Phone B]  # run' <<<"$output" || { echo "$output"; return 1; }
}

@test "a run device of blanks alone is refused" {
  run "$RESOLVE" json "$TASK" --set 'device= '
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
}

@test "the device source is the project's alone" {
  printf '## Project settings\n\n[DEVICE_SOURCE] = [scripts/device.sh get]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[DEVICE_SOURCE] = [other.sh]\n' >"$TASK/Task.md"
  "$RESOLVE" json "$TASK" --set device_source=x.sh >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  [ "$(field device_source <"$BATS_TEST_TMPDIR/out")" = 'scripts/device.sh get' ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  [ "$(source_of device_source <"$BATS_TEST_TMPDIR/out")" = project ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  grep -qxF -- '--set device_source: not a field a run can set, skipped' "$ERR" || { cat "$ERR"; return 1; }
}

@test "no device source is an em dash" {
  run "$RESOLVE" json "$TASK"
  [ "$(field device_source <<<"$output")" = '—' ] || { echo "$output"; return 1; }
}

@test "auto is auto in any case, and a hyphen is no device source" {
  printf '## Project settings\n\n[DEVICE_SOURCE] = [-]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[DEVICE] = [Auto]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field device <<<"$output")" = auto ] || { echo "$output"; return 1; }
  [ "$(field device_source <<<"$output")" = '—' ] || { echo "$output"; return 1; }
  run "$RESOLVE" json "$TASK" --set device=AUTO
  [ "$(field device <<<"$output")" = auto ] || { echo "$output"; return 1; }
}

@test "a driver is one word, so a run's driver with a space is refused" {
  "$RESOLVE" json "$TASK" --set 'driver=foo bar' >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  [ "$(field driver <"$BATS_TEST_TMPDIR/out")" = auto ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  grep -qF "'foo bar' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
}

# open: the run's opening block, which the orchestrator shows as it is (SKILL.md → Progress reporting).
body_of() { awk -v k="## $2" '$0==k{p=1;next} /^## /{p=0} p&&NF' "$ROOT/skills/orchestrator/locales/$1.md"; }

@test "open heads the block with profile, task, range, Progress and method, then the range's stages" {
  run "$RESOLVE" open "$TASK" --method A --range Plan:Validation
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "${lines[0]}" = "BUG 042 · Plan → Validation · Progress: normal · Method A" ] || { echo "$output"; return 1; }
  grep -qxF '  Plan — architect' <<<"$output" || { echo "$output"; return 1; }
  grep -qxF '  Validation — validator' <<<"$output" || { echo "$output"; return 1; }
  ! grep -qE '^  (Reproduce|Review) — ' <<<"$output" || { echo "a stage outside the range: $output"; return 1; }
  grep -qxF "$(body_of en open_workflows | sed 's/{workflow}/profile-bug/')" <<<"$output" || { echo "$output"; return 1; }
}

@test "open names Method B's skill and reason, and sends nobody to /workflows" {
  run "$RESOLVE" open "$TASK" --method B --why 'Workflow is not callable here' --range Reproduce:Done
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "${lines[0]}" = "BUG 042 · Reproduce → Done · Progress: normal · Method B (spine-toolkit:workflow-bug): Workflow is not callable here" ] \
    || { echo "$output"; return 1; }
  ! grep -qF '/workflows' <<<"$output" || { echo "$output"; return 1; }
}

@test "open refuses a method without its reason, a reason without Method B, and a range the profile lacks" {
  for args in '--method B --range Reproduce:Done' '--method A --why x --range Reproduce:Done' \
              '--method C --range Reproduce:Done' '--method A --range Done:Plan' '--method A --range Edit:Done' \
              '--method A'; do
    # shellcheck disable=SC2086
    run "$RESOLVE" open "$TASK" $args
    [ "$status" -eq 2 ] || { echo "accepted: $args"; return 1; }
  done
}

@test "open shows a run setting as from → to, the from being what json gives without --set" {
  printf '[TASK_TYPE] = [BUG]\n[SCALE] = [full]\n' >"$TASK/Task.md"
  [ "$("$RESOLVE" json "$TASK" | field drive_app)" = auto ]
  run "$RESOLVE" open "$TASK" --method A --range Reproduce:Done \
    --set drive_app=off --set models.reviewer=opus --set scale=lite
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  run_line() { body_of en open_run_setting | sed "s/{field}/$1/; s/{from}/$2/; s/{to}/$3/"; }
  grep -qxF "$(run_line drive_app auto off)" <<<"$output" || { echo "$output"; return 1; }
  grep -qxF "$(run_line models.reviewer session opus)" <<<"$output" || { echo "$output"; return 1; }
  # A value the resolver kept below the task's own is not what the run got.
  ! grep -qF "$(run_line scale full lite)" <<<"$output" || { echo "$output"; return 1; }
}

@test "open quotes the directives from Run.json verbatim, and not from a tracked one" {
  printf '{"directives": [{"stage": "*", "text": "leave the Net package alone\\nlook hard at the cache"}], "run_settings": {}}' >"$TASK/Run.json"
  run "$RESOLVE" open "$TASK" --method A --range Reproduce:Done
  grep -qxF "$(body_of en open_directive_all | sed 's/{directive}/leave the Net package alone/')" <<<"$output" \
    || { echo "$output"; return 1; }
  grep -qxF 'look hard at the cache' <<<"$output" || { echo "$output"; return 1; }
  git -C "$PROJ" init -q && git -C "$PROJ" add Tasks
  run "$RESOLVE" open "$TASK" --method A --range Reproduce:Done
  ! grep -qF 'leave the Net package alone' <<<"$output" || { echo "a tracked Run.json was read: $output"; return 1; }
}

@test "each directive is its own line, addressed ones name their stage" {
  printf '%s' '{"directives": [{"stage": "*", "text": "leave Net alone"}, {"stage": "Plan", "text": "split the work in two"}, {"stage": "Review", "text": "look at the cache"}]}' >"$TASK/Run.json"
  run "$RESOLVE" open "$TASK" --method A --range Reproduce:Done
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  a="$(body_of en open_directive_all | sed 's/{directive}/leave Net alone/')"
  b="$(body_of en open_directive | sed 's/{stage}/Plan/; s/{directive}/split the work in two/')"
  c="$(body_of en open_directive | sed 's/{stage}/Review/; s/{directive}/look at the cache/')"
  [ "$(grep -nxF -e "$a" -e "$b" -e "$c" <<<"$output" | cut -d: -f2- )" = "$a
$b
$c" ] || { echo "$output"; return 1; }
  ! grep -qF '{stage}' <<<"$output" || { echo "$output"; return 1; }
  [ "$(body_of ru open_directive | grep -c '{stage}')" = 1 ] || { echo "ru open_directive lacks {stage}"; return 1; }
  grep -qF '{directive}' <(body_of ru open_directive_all) || { echo "ru open_directive_all missing"; return 1; }
}

@test "a directive addressed to no stage of the profile is followed by a warning" {
  printf '%s' '{"directives": [{"stage": "Valdation", "text": "no build"}, {"stage": "Validation", "text": "skip the device"}, {"stage": "*", "text": "leave Net alone"}]}' >"$TASK/Run.json"
  run "$RESOLVE" open "$TASK" --method A --range Reproduce:Done
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  a="$(body_of en open_directive | sed 's/{stage}/Valdation/; s/{directive}/no build/')"
  w="$(body_of en warn_directive_stage_unknown | sed 's/{stage}/Valdation/')"
  [ "$(grep -A1 -xF "$a" <<<"$output")" = "$a
$w" ] || { echo "$output"; return 1; }
  [ "$(grep -cF "$(body_of en warn_directive_stage_unknown | sed 's/{stage}.*//')" <<<"$output")" = 1 ] || { echo "$output"; return 1; }
  grep -qF '{stage}' <(body_of ru warn_directive_stage_unknown) || { echo "ru warn_directive_stage_unknown lacks {stage}"; return 1; }
}

@test "under an epic a stage of any step's profile is no unknown address" {
  printf '[TASK_TYPE] = [EPIC]\n' >"$TASK/Task.md"
  printf '%s' '{"directives": [{"stage": "Validation", "text": "no build"}, {"stage": "Nowhere", "text": "x"}]}' >"$TASK/Run.json"
  run "$RESOLVE" open "$TASK" --method A --range Research:Done
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  ! grep -qxF "$(body_of en warn_directive_stage_unknown | sed 's/{stage}/Validation/')" <<<"$output" || { echo "$output"; return 1; }
  grep -qxF "$(body_of en warn_directive_stage_unknown | sed 's/{stage}/Nowhere/')" <<<"$output" || { echo "$output"; return 1; }
}

@test "a step handed back shows the epic's directives and its own round's decisions" {
  mkdir -p "$PROJ/epic" && printf '{"directives": [{"stage": "*", "text": "leave the Net package alone"}]}' >"$PROJ/epic/Run.json"
  printf '%s' '{"round": {"n": 1, "findings": ["m1"]}, "decisions": [{"ids": ["m1"], "text": "take it"}], "directives": [{"stage": "*", "text": "not the run"}]}' >"$TASK/Run.json"
  run "$RESOLVE" open "$TASK" --method A --range Reproduce:Done --run-file "$PROJ/epic/Run.json"
  grep -qxF "$(body_of en open_directive_all | sed 's/{directive}/leave the Net package alone/')" <<<"$output" \
    || { echo "$output"; return 1; }
  grep -qxF "$(body_of en open_decision | sed 's/{ids}/m1/; s/{text}/take it/')" <<<"$output" || { echo "$output"; return 1; }
  ! grep -qF 'not the run' <<<"$output" || { echo "$output"; return 1; }
}

@test "a decision shows its ids and text" {
  printf '%s' '{"round": {"n": 1, "findings": ["m1", "m2", "b1"]}, "decisions": [{"ids": ["m1", "m2"], "text": "take m1 as it is, drop m2"}, {"ids": ["b1"], "text": "fix b1 in the parser"}]}' >"$TASK/Run.json"
  run "$RESOLVE" open "$TASK" --method A --range Reproduce:Done
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  a="$(body_of en open_decision | sed 's/{ids}/m1, m2/; s/{text}/take m1 as it is, drop m2/')"
  b="$(body_of en open_decision | sed 's/{ids}/b1/; s/{text}/fix b1 in the parser/')"
  [ "$(grep -nxF -e "$a" -e "$b" <<<"$output" | cut -d: -f2-)" = "$a
$b" ] || { echo "$output"; return 1; }
  [ "$(body_of ru open_decision | grep -c '{ids}.*{text}')" = 1 ] || { echo "ru open_decision lacks its fields"; return 1; }
}

@test "open quotes the gates from Run.json" {
  printf '%s' '{"gates": [{"text": "ask me before the phone"}]}' >"$TASK/Run.json"
  run "$RESOLVE" open "$TASK" --method A --range Reproduce:Done
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  grep -qxF "$(body_of en open_gate | sed 's/{gate}/ask me before the phone/')" <<<"$output" || { echo "$output"; return 1; }
  [ "$(body_of ru open_gate | grep -c '{gate}')" = 1 ] || { echo "ru open_gate lacks {gate}"; return 1; }
}

@test "an old Run.json string shows as one directive for every stage" {
  printf '{"user_directive": "leave the Net package alone", "run_settings": {}}' >"$TASK/Run.json"
  run "$RESOLVE" open "$TASK" --method A --range Reproduce:Done
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  grep -qxF "$(body_of en open_directive_all | sed 's/{directive}/leave the Net package alone/')" <<<"$output" \
    || { echo "$output"; return 1; }
}

@test "settings_report sizes open's settings, and the count at default is in the run's language" {
  printf '## Task defaults\n\n[SCALE] = [lite]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" open "$TASK" --method A --range Reproduce:Done
  grep -qE '^  \[SCALE\] += \[lite\]  # project$' <<<"$output" || { echo "$output"; return 1; }
  grep -qE '^  [0-9]+ more at their default\.$' <<<"$output" || { echo "$output"; return 1; }
  ! grep -qE '^# [0-9]+ more' <<<"$output" || { echo "show's own tail leaked: $output"; return 1; }

  printf '## Project settings\n\n[SETTINGS_REPORT] = [full]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" open "$TASK" --method A --range Reproduce:Done
  grep -qE '^  \[FIX_ROUNDS\] += \[2\]  # default$' <<<"$output" || { echo "$output"; return 1; }
  ! grep -qF 'more at their default' <<<"$output" || { echo "$output"; return 1; }

  printf '## Project settings\n\n[SETTINGS_REPORT] = [off]\n\n## Task defaults\n\n[SCALE] = [lite]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" open "$TASK" --method A --range Reproduce:Done
  ! grep -qF "$(body_of en open_settings)" <<<"$output" || { echo "$output"; return 1; }
  ! grep -qF '[SCALE]' <<<"$output" || { echo "$output"; return 1; }

  printf '## Project settings\n\n[LANG] = [ru]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" open "$TASK" --method A --range Reproduce:Done
  grep -qxF "$(body_of ru open_stages)" <<<"$output" || { echo "$output"; return 1; }
  [ "$(tail -1 <<<"$output" | sed -E 's/[0-9]+/{n}/')" = "  $(body_of ru open_settings_rest)" ] \
    || { echo "$output"; return 1; }
}

@test "open adds the effort warning under Method B only" {
  printf '## Task defaults\n\n[EFFORT] = [reviewer: high]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  warn="$(body_of en warn_effort_method_b | sed 's/{roles}/reviewer/')"
  run "$RESOLVE" open "$TASK" --method B --why x --range Reproduce:Done
  grep -qxF "$warn" <<<"$output" || { echo "$output"; return 1; }
  run "$RESOLVE" open "$TASK" --method A --range Reproduce:Done
  ! grep -qxF "$warn" <<<"$output" || { echo "$output"; return 1; }
}

@test "at live open gives Method A the panel's command when the session is known, and Method B the host's note" {
  run env CLAUDE_CODE_SESSION_ID=s-1 "$RESOLVE" open "$TASK" --method A --range Reproduce:Done --progress live
  [ "${lines[0]}" = "BUG 042 · Reproduce → Done · Progress: live · Method A" ] || { echo "$output"; return 1; }
  grep -qF "bash \"$ROOT/scripts/agent-monitor.sh\" --session s-1" <<<"$output" || { echo "$output"; return 1; }
  run env -u CLAUDE_CODE_SESSION_ID "$RESOLVE" open "$TASK" --method A --range Reproduce:Done --progress live
  ! grep -qF 'agent-monitor.sh' <<<"$output" || { echo "$output"; return 1; }
  run env -u CLAUDE_CODE_SESSION_ID "$RESOLVE" open "$TASK" --method B --why x --range Reproduce:Done --progress live
  grep -qxF "$(body_of en open_live_b)" <<<"$output" || { echo "$output"; return 1; }
  run env CLAUDE_CODE_SESSION_ID=s-1 "$RESOLVE" open "$TASK" --method A --range Reproduce:Done
  ! grep -qF 'agent-monitor.sh' <<<"$output" || { echo "the panel at normal: $output"; return 1; }
}

@test "open prints nothing at quiet" {
  run "$RESOLVE" open "$TASK" --method A --range Reproduce:Done --progress quiet
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
  printf '## Project settings\n\n[PROGRESS] = [quiet]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" open "$TASK" --method A --range Reproduce:Done
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "open reads the directive from --run-file, the epic's file for a step it handed back" {
  mkdir -p "$PROJ/epic" && printf '{"directives": [{"stage": "*", "text": "leave the Net package alone"}]}' >"$PROJ/epic/Run.json"
  run "$RESOLVE" open "$TASK" --method A --range Reproduce:Done --run-file "$PROJ/epic/Run.json"
  grep -qxF "$(body_of en open_directive_all | sed 's/{directive}/leave the Net package alone/')" <<<"$output" \
    || { echo "$output"; return 1; }
  git -C "$PROJ" init -q && git -C "$PROJ" add epic
  run "$RESOLVE" open "$TASK" --method A --range Reproduce:Done --run-file "$PROJ/epic/Run.json"
  ! grep -qF 'leave the Net package alone' <<<"$output" || { echo "a tracked run file was read: $output"; return 1; }
}

@test "a run setting that changes nothing says so instead of showing a change" {
  printf '[TASK_TYPE] = [BUG]\n[MODELS] = [reviewer: opus]\n' >"$TASK/Task.md"
  run "$RESOLVE" open "$TASK" --method A --range Reproduce:Done --set models.reviewer=opus
  grep -qxF "$(body_of en open_run_setting_kept | sed 's/{field}/models.reviewer/; s/{to}/opus/')" <<<"$output" \
    || { echo "$output"; return 1; }
  ! grep -qF 'opus → opus' <<<"$output" || { echo "$output"; return 1; }
}

@test "open takes --profile when Task.md names no type, and refuses one that is not a profile" {
  printf '[NEED_TEST] = [true]\n' >"$TASK/Task.md"
  run "$RESOLVE" open "$TASK" --method A --range Edit:Done
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
  run "$RESOLVE" open "$TASK" --method A --range Edit:Done --profile QUICK
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "${lines[0]}" = "QUICK 042 · Edit → Done · Progress: normal · Method A" ] || { echo "$output"; return 1; }
  run "$RESOLVE" open "$TASK" --method A --range Edit:Done --profile ../../etc
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
}

@test "a nested epic step is labelled with every id above it" {
  STEP="$TASK/02-sub.step/01-leaf.step"; mkdir -p "$STEP"
  printf '[TASK_TYPE] = [QUICK]\n' >"$STEP/Task.md"
  run "$RESOLVE" open "$STEP" --method A --range Edit:Done
  [ "${lines[0]}" = "QUICK 042/02/01 · Edit → Done · Progress: normal · Method A" ] || { echo "$output"; return 1; }
}

@test "a Run.json open cannot read is said on stderr, and the block still goes out" {
  printf '["not", "an object"]' >"$TASK/Run.json"
  "$RESOLVE" open "$TASK" --method A --range Reproduce:Done >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  grep -qF 'BUG 042' "$BATS_TEST_TMPDIR/out" || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  grep -qF "open: $TASK/Run.json" "$ERR" || { cat "$ERR"; return 1; }
}

# open --contract: the same block from the dispatch's own args, which is all hooks/opening-block has.
contract_json() {
  python3 -c 'import json,sys; c={"task_id":"042","task_dir":sys.argv[1],"profile":"bug","start_stage":"Reproduce","end_stage":None,"stage_scope":"forward","lang":"en","progress":"normal","method_reason":"","directives":[],"decisions":[],"run_settings":{}}; c.update(json.loads(sys.argv[2]) or {}); print(json.dumps(c))' "$TASK" "${1:-null}"
}

@test "open --contract prints what the flags print for the same run" {
  printf '{"directives": [{"stage": "Plan", "text": "leave the Net package alone"}], "round": {"n": 1, "findings": ["m1"]}, "decisions": [{"ids": ["m1"], "text": "take it"}]}' >"$TASK/Run.json"
  flags="$("$RESOLVE" open "$TASK" --method A --range Reproduce:Done --set drive_app=off --set models.reviewer=opus)"
  contract_json '{"directives": [{"stage": "Plan", "text": "leave the Net package alone"}], "decisions": [{"ids": ["m1"], "text": "take it"}], "run_settings": {"drive_app": "off", "models.reviewer": "opus"}}' >"$BATS_TEST_TMPDIR/c.json"
  run "$RESOLVE" open --contract "$BATS_TEST_TMPDIR/c.json" --method A
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$flags" ] || { diff <(echo "$flags") <(echo "$output"); return 1; }
  run "$RESOLVE" open --contract - --method A <"$BATS_TEST_TMPDIR/c.json"
  [ "$output" = "$flags" ] || { diff <(echo "$flags") <(echo "$output"); return 1; }
}

@test "open --contract reads Method B's key=value lines" {
  flags="$("$RESOLVE" open "$TASK" --method B --why 'Workflow is not callable here' --range Reproduce:Done --set drive_app=off)"
  printf '%s\n' 'task_id=042' "task_dir=$TASK" 'profile=bug' 'start_stage=Reproduce' 'end_stage=null' \
    'stage_scope=forward' 'lang=en' 'progress=normal' 'agents={architect: x:y, developer: x:z}' \
    'method_reason="Workflow is not callable here"' 'directives=[]' 'decisions=[]' 'run_settings={drive_app: off}' \
    >"$BATS_TEST_TMPDIR/c.txt"
  run "$RESOLVE" open --contract "$BATS_TEST_TMPDIR/c.txt" --method B
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$flags" ] || { diff <(echo "$flags") <(echo "$output"); return 1; }
}

@test "open --contract takes the range from start_stage, end_stage and stage_scope" {
  for c in '{"stage_scope": "single", "start_stage": "Plan"}|Plan → Plan' \
           '{"end_stage": "Validation", "start_stage": "Plan"}|Plan → Validation' \
           '{"stage_scope": "all", "start_stage": "Plan"}|Reproduce → Done'; do
    contract_json "${c%%|*}" >"$BATS_TEST_TMPDIR/c.json"
    run "$RESOLVE" open --contract "$BATS_TEST_TMPDIR/c.json" --method A
    [ "${lines[0]}" = "BUG 042 · ${c##*|} · Progress: normal · Method A" ] || { echo "$c: $output"; return 1; }
  done
}

@test "open --contract takes progress, lang and the directive from the contract, not from the project" {
  printf '{"directives": [{"stage": "*", "text": "from the file"}]}' >"$TASK/Run.json"
  contract_json '{"progress": "quiet"}' >"$BATS_TEST_TMPDIR/c.json"
  run "$RESOLVE" open --contract "$BATS_TEST_TMPDIR/c.json" --method A
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
  contract_json '{"lang": "ru", "directives": [{"stage": "*", "text": "from the contract"}]}' >"$BATS_TEST_TMPDIR/c.json"
  run "$RESOLVE" open --contract "$BATS_TEST_TMPDIR/c.json" --method A
  grep -qxF "$(body_of ru open_stages)" <<<"$output" || { echo "$output"; return 1; }
  grep -qF 'from the contract' <<<"$output" || { echo "$output"; return 1; }
  ! grep -qF 'from the file' <<<"$output" || { echo "Run.json was read: $output"; return 1; }
}

@test "open --contract reads a legacy user_directive string as one directive for every stage" {
  python3 -c 'import json,sys; c=json.loads(sys.argv[1]); del c["directives"], c["decisions"]; c["user_directive"]="from an old contract"; print(json.dumps(c))' \
    "$(contract_json)" >"$BATS_TEST_TMPDIR/c.json"
  run "$RESOLVE" open --contract "$BATS_TEST_TMPDIR/c.json" --method A
  grep -qxF "$(body_of en open_directive_all | sed 's/{directive}/from an old contract/')" <<<"$output" \
    || { echo "$output"; return 1; }
}

@test "open --contract is the only source, and keeps the method's reason rule" {
  contract_json >"$BATS_TEST_TMPDIR/c.json"
  for args in "--method A --range Reproduce:Done" "--method A --set drive_app=off" "--method A --progress live" \
              "--method A --profile QUICK" "--method A --run-file $TASK/Run.json" "--method A --why x" "--method B"; do
    # shellcheck disable=SC2086
    run "$RESOLVE" open --contract "$BATS_TEST_TMPDIR/c.json" $args
    [ "$status" -eq 2 ] || { echo "accepted: $args"; return 1; }
  done
  run "$RESOLVE" open "$TASK" --contract "$BATS_TEST_TMPDIR/c.json" --method A
  [ "$status" -eq 2 ] || { echo "accepted a path beside the contract"; return 1; }
  contract_json '{"task_dir": "/no/such/dir"}' >"$BATS_TEST_TMPDIR/c.json"
  run "$RESOLVE" open --contract "$BATS_TEST_TMPDIR/c.json" --method A
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
  printf 'not a contract' >"$BATS_TEST_TMPDIR/c.json"
  run "$RESOLVE" open --contract "$BATS_TEST_TMPDIR/c.json" --method A
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
}

# [BUDGETS] holds one key, words-per-sentence. The line ceilings it once held are retired: an entry
# naming one is reported once per source as retired and changes nothing.
wps() { python3 -c 'import json,sys; print(json.load(sys.stdin)["words_per_sentence"])'; }

@test "words-per-sentence comes from the task's own Task.md" {
  printf '[TASK_TYPE] = [BUG]\n[BUDGETS] = [words-per-sentence: 12]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(wps <<<"$output")" = 12 ] || { echo "$output"; return 1; }
  [ "$(source_of words_per_sentence <<<"$output")" = task ] || { echo "$output"; return 1; }
}

@test "a step inherits words-per-sentence from its epic and its own Task.md overrides it" {
  EPIC="$PROJ/Tasks/ACTIVE/050-an-epic"
  STEP="$EPIC/1-first.step"
  mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n[BUDGETS] = [words-per-sentence: 20]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n' >"$STEP/Task.md"
  run "$RESOLVE" json "$STEP"
  [ "$(wps <<<"$output")" = 20 ] || { echo "the epic's key did not reach the step: $output"; return 1; }
  [ "$(source_of words_per_sentence <<<"$output")" = epic ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [FEATURE]\n[BUDGETS] = [words-per-sentence: 15]\n' >"$STEP/Task.md"
  run "$RESOLVE" json "$STEP"
  [ "$(wps <<<"$output")" = 15 ] || { echo "the step's key lost to the epic: $output"; return 1; }
  [ "$(source_of words_per_sentence <<<"$output")" = task ] || { echo "$output"; return 1; }
}

@test "words-per-sentence resolves across run, task, epic and project" {
  printf '## Project settings\n\n[BUDGETS] = [words-per-sentence: 22]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$(wps <<<"$output")" = 22 ] && [ "$(source_of words_per_sentence <<<"$output")" = project ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[BUDGETS] = [words-per-sentence: 12]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK" --set budgets.words-per-sentence=25
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(wps <<<"$output")" = 25 ] || { echo "$output"; return 1; }
  [ "$(source_of words_per_sentence <<<"$output")" = run ] || { echo "$output"; return 1; }
}

@test "the json carries words_per_sentence and no budgets map" {
  "$RESOLVE" json "$TASK" >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  [ "$(wps <"$BATS_TEST_TMPDIR/out")" = 30 ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  [ ! -s "$ERR" ] || { cat "$ERR"; return 1; }
  [ "$(source_of words_per_sentence <"$BATS_TEST_TMPDIR/out")" = default ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  python3 -c 'import json,sys; d=json.load(sys.stdin); sys.exit(1 if "budgets" in d or any(k.startswith("budgets") for k in d["sources"]) else 0)' <"$BATS_TEST_TMPDIR/out" \
    || { echo "a budgets key is still in the json"; cat "$BATS_TEST_TMPDIR/out"; return 1; }
}

@test "a retired ceiling is reported once per source and changes nothing" {
  printf '## Project settings\n\n[BUDGETS] = [Plan.md: 200, words-per-sentence: 25]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[BUDGETS] = [Done.md: 90, Task.md: 120]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  "$RESOLVE" json "$TASK" >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  [ "$(wps <"$BATS_TEST_TMPDIR/out")" = 25 ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  [ "$(grep -cxF "Task.md [BUDGETS]: 'Done.md: 90' is a line ceiling, no longer read; delete the entry" "$ERR")" -eq 1 ] || { cat "$ERR"; return 1; }
  [ "$(grep -cxF "Task.md [BUDGETS]: 'Task.md: 120' is a line ceiling, no longer read; delete the entry" "$ERR")" -eq 1 ] || { cat "$ERR"; return 1; }
  [ "$(grep -c "\[BUDGETS\]: 'Plan.md: 200' is a line ceiling, no longer read; delete the entry$" "$ERR")" -eq 1 ] || { cat "$ERR"; return 1; }
  ! grep -q 'not recognized' "$ERR" || { cat "$ERR"; return 1; }
}

@test "a retired key with a bad value is still retired, not unrecognized" {
  printf '[TASK_TYPE] = [BUG]\n[BUDGETS] = [Plan.md: abc, Review.md: 0]\n' >"$TASK/Task.md"
  "$RESOLVE" json "$TASK" >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  grep -qxF "Task.md [BUDGETS]: 'Plan.md: abc' is a line ceiling, no longer read; delete the entry" "$ERR" || { cat "$ERR"; return 1; }
  grep -qxF "Task.md [BUDGETS]: 'Review.md: 0' is a line ceiling, no longer read; delete the entry" "$ERR" || { cat "$ERR"; return 1; }
  ! grep -q 'not recognized' "$ERR" || { cat "$ERR"; return 1; }
}

@test "a retired key in the epic's Task.md is named as the epic's" {
  EPIC="$PROJ/Tasks/ACTIVE/052-an-epic"
  STEP="$EPIC/1-first.step"
  mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n[BUDGETS] = [Plan.md: 150]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n' >"$STEP/Task.md"
  "$RESOLVE" json "$STEP" >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  grep -qxF "epic Task.md [BUDGETS]: 'Plan.md: 150' is a line ceiling, no longer read; delete the entry" "$ERR" || { cat "$ERR"; return 1; }
}

@test "an unknown or bad words-per-sentence entry is reported and the chain goes on" {
  printf '## Project settings\n\n[BUDGETS] = [words-per-sentence: 22]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[BUDGETS] = [Foo.md: 3, plan.md: 9, words-per-sentence: 0, words-per-sentence: x, words-per-sentence: -5]\n' >"$TASK/Task.md"
  "$RESOLVE" json "$TASK" >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  [ "$(wps <"$BATS_TEST_TMPDIR/out")" = 22 ] || { echo "the chain stopped at the bad entry"; cat "$BATS_TEST_TMPDIR/out"; return 1; }
  [ "$(source_of words_per_sentence <"$BATS_TEST_TMPDIR/out")" = project ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
  for entry in 'Foo.md: 3' 'plan.md: 9' 'words-per-sentence: 0' 'words-per-sentence: x' 'words-per-sentence: -5'; do
    grep -qxF "Task.md [BUDGETS]: '$entry' not recognized, skipped" "$ERR" || { echo "$entry"; cat "$ERR"; return 1; }
  done
}

@test "--set budgets.Plan.md is retired under --set budgets" {
  "$RESOLVE" json "$TASK" --set budgets.Plan.md=150 --set budgets.Plan.txt=5 >"$BATS_TEST_TMPDIR/out" 2>"$ERR"
  grep -qxF -- "--set budgets: 'Plan.md: 150' is a line ceiling, no longer read; delete the entry" "$ERR" || { cat "$ERR"; return 1; }
  grep -qxF -- "--set budgets: 'Plan.txt: 5' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
  [ "$(wps <"$BATS_TEST_TMPDIR/out")" = 30 ] || { cat "$BATS_TEST_TMPDIR/out"; return 1; }
}

@test "show lists words-per-sentence when the run set it or it differs, and only then" {
  printf '[TASK_TYPE] = [BUG]\n[BUDGETS] = [words-per-sentence: 25]\n' >"$TASK/Task.md"
  run "$RESOLVE" show "$TASK"
  grep -qE '^\[BUDGETS\] += \[words-per-sentence: 25\] +# task$' <<<"$output" || { echo "$output"; return 1; }
  run "$RESOLVE" show "$TASK" --set budgets.words-per-sentence=30
  grep -qE '^\[BUDGETS\] += \[words-per-sentence: 30\] +# run$' <<<"$output" || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[BUDGETS] = [words-per-sentence: 30]\n' >"$TASK/Task.md"
  run "$RESOLVE" show "$TASK"
  ! grep -q '^\[BUDGETS\]' <<<"$output" || { echo "$output"; return 1; }
  run "$RESOLVE" show "$TASK" --all
  grep -qE '^\[BUDGETS\] += \[words-per-sentence: 30\] +# task$' <<<"$output" || { echo "$output"; return 1; }
}

@test "a budgets entry of the contract's run_settings decides the key, as run" {
  python3 - "$TASK" "$BATS_TEST_TMPDIR/c.json" <<'PY'
import json, sys
json.dump({'task_dir': sys.argv[1], 'profile': 'bug', 'run_settings': {'budgets.words-per-sentence': '25'}},
          open(sys.argv[2], 'w'))
PY
  run "$RESOLVE" open --contract "$BATS_TEST_TMPDIR/c.json" --method A
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  ! grep -q 'not a field a run can set' <<<"$output" || { echo "$output"; return 1; }
}

@test "a step opened by a relative path counts any profile's stage, as by its full path" {
  EPIC="$PROJ/Tasks/ACTIVE/050-an-epic"
  STEP="$EPIC/1-first.step"
  mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [QUICK]\n' >"$STEP/Task.md"
  printf '%s' '{"directives": [{"stage": "Diagnose", "text": "trace the cache"}]}' >"$STEP/Run.json"
  w="$(body_of en warn_directive_stage_unknown | sed 's/{stage}/Diagnose/')"
  run "$RESOLVE" open "$STEP" --method A --range Edit:Done
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  ! grep -qxF "$w" <<<"$output" || { echo "full path: $output"; return 1; }
  cd "$STEP"
  run "$RESOLVE" open . --method A --range Edit:Done
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  ! grep -qxF "$w" <<<"$output" || { echo "relative path: $output"; return 1; }
}

@test "open --contract reads Method B's key=value lines that carry words" {
  printf '{"directives": [{"stage": "Plan", "text": "leave the Net package alone"}], "round": {"n": 1, "findings": ["m1"]}, "decisions": [{"ids": ["m1"], "text": "take it"}]}' >"$TASK/Run.json"
  flags="$("$RESOLVE" open "$TASK" --method B --why 'Workflow is not callable here' --range Reproduce:Done)"
  printf '%s\n' 'task_id=042' "task_dir=$TASK" 'profile=bug' 'start_stage=Reproduce' 'end_stage=null' \
    'stage_scope=forward' 'lang=en' 'progress=normal' 'agents={architect: x:y, developer: x:z}' \
    'method_reason="Workflow is not callable here"' \
    'directives=[{"stage": "Plan", "text": "leave the Net package alone"}]' \
    'decisions=[{"ids": ["m1"], "text": "take it"}]' 'run_settings={}' >"$BATS_TEST_TMPDIR/c.txt"
  run "$RESOLVE" open --contract "$BATS_TEST_TMPDIR/c.txt" --method B
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "$flags" ] || { diff <(echo "$flags") <(echo "$output"); return 1; }
}

@test "a decision whose ids are not a list shows no line" {
  contract_json '{"decisions": [{"ids": "m1", "text": "take it"}]}' >"$BATS_TEST_TMPDIR/c.json"
  run "$RESOLVE" open --contract "$BATS_TEST_TMPDIR/c.json" --method A
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  ! grep -qF 'take it' <<<"$output" || { echo "$output"; return 1; }
}

@test "questions_dialog defaults to buttons" {
  run "$RESOLVE" json "$TASK"
  [ "$(field questions_dialog <<<"$output")" = buttons ] || { echo "$output"; return 1; }
  [ "$(source_of questions_dialog <<<"$output")" = default ] || { echo "$output"; return 1; }
}

@test "questions_dialog: the project sets it and a task overrides it" {
  printf '[QUESTIONS_DIALOG] = [discuss]\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field questions_dialog <<<"$output")" = discuss ] || { echo "$output"; return 1; }
  [ "$(source_of questions_dialog <<<"$output")" = project ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[QUESTIONS_DIALOG] = [buttons]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field questions_dialog <<<"$output")" = buttons ] || { echo "$output"; return 1; }
  [ "$(source_of questions_dialog <<<"$output")" = task ] || { echo "$output"; return 1; }
}

@test "a bad questions_dialog is refused and the next source applies" {
  printf '[QUESTIONS_DIALOG] = [discuss]\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[QUESTIONS_DIALOG] = [chat]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  grep -qF "Task.md [QUESTIONS_DIALOG]: 'chat' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
  [ "$(field questions_dialog <<<"$out")" = discuss ] || { echo "$out"; return 1; }
  [ "$(source_of questions_dialog <<<"$out")" = project ] || { echo "$out"; return 1; }
}

@test "questions_dialog in another case is the value, as every field's is" {
  printf '[TASK_TYPE] = [BUG]\n[QUESTIONS_DIALOG] = [Discuss]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field questions_dialog <<<"$output")" = discuss ] || { echo "$output"; return 1; }
  [ "$(source_of questions_dialog <<<"$output")" = task ] || { echo "$output"; return 1; }
}

@test "questions_dialog: explain is a value of its own" {
  printf '[TASK_TYPE] = [BUG]\n[QUESTIONS_DIALOG] = [explain]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field questions_dialog <<<"$output")" = explain ] || { echo "$output"; return 1; }
  [ "$(source_of questions_dialog <<<"$output")" = task ] || { echo "$output"; return 1; }
}

@test "questions_dialog in the template and the field table" {
  grep -qF '[QUESTIONS_DIALOG] = [buttons]         # buttons | discuss | explain' "$ROOT/templates/spine-md/en.md"
  grep -qF '| `questions_dialog` | `[QUESTIONS_DIALOG]` | `[QUESTIONS_DIALOG]` | `buttons` `discuss` `explain` | `buttons` |' "$ROOT/conventions/task-settings.md"
}

@test "the configuration doc lists explain" {
  local doc="$ROOT/docs/configuration.md" section
  grep -qF '**Values:** `buttons` `discuss` `explain`' "$doc"
  grep -qF '[QUESTIONS_DIALOG] = [buttons|discuss|explain]' "$doc"
  section="$(awk '/^### \[QUESTIONS_DIALOG\]/{f=1;next} f&&/^### /{exit} f' "$doc")"
  grep -qF '`explain` — the message' <<<"$section"
  grep -qF 'shown again' <<<"$section"
  grep -qF '**The discussion** and **Explain**' <<<"$(tr '\n' ' ' <<<"$section")"
  grep -qF 'findings of a Review that' <<<"$section"
  ! grep -qF 'three stops' <<<"$section"
}

@test "evidence_cleanup defaults to done" {
  run "$RESOLVE" json "$TASK"
  [ "$(field evidence_cleanup <<<"$output")" = done ] || { echo "$output"; return 1; }
  [ "$(source_of evidence_cleanup <<<"$output")" = default ] || { echo "$output"; return 1; }
}

@test "evidence_cleanup: the project sets it" {
  printf '[EVIDENCE_CLEANUP] = [keep]\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field evidence_cleanup <<<"$output")" = keep ] || { echo "$output"; return 1; }
  [ "$(source_of evidence_cleanup <<<"$output")" = project ] || { echo "$output"; return 1; }
}

@test "evidence_cleanup: a task's done wins over the project's keep" {
  printf '[EVIDENCE_CLEANUP] = [keep]\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[EVIDENCE_CLEANUP] = [done]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field evidence_cleanup <<<"$output")" = done ] || { echo "$output"; return 1; }
  [ "$(source_of evidence_cleanup <<<"$output")" = task ] || { echo "$output"; return 1; }
}

@test "a bad evidence_cleanup is refused and the next source applies" {
  printf '[EVIDENCE_CLEANUP] = [keep]\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[EVIDENCE_CLEANUP] = [never]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  grep -qF "Task.md [EVIDENCE_CLEANUP]: 'never' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
  [ "$(field evidence_cleanup <<<"$out")" = keep ] || { echo "$out"; return 1; }
  [ "$(source_of evidence_cleanup <<<"$out")" = project ] || { echo "$out"; return 1; }
}

@test "evidence_cleanup in the template, the field table and the configuration guide" {
  grep -qF '[EVIDENCE_CLEANUP] = [done]            # done | keep' "$ROOT/templates/spine-md/en.md"
  grep -qF '| `evidence_cleanup` | `[EVIDENCE_CLEANUP]` | `[EVIDENCE_CLEANUP]` | `done` `keep` | `done` |' "$ROOT/conventions/task-settings.md"
  grep -qF '`[EVIDENCE_CLEANUP] = [done|keep]`' "$ROOT/docs/configuration.md"
  sec="$(awk '$0=="### [EVIDENCE_CLEANUP]"{f=1; next} f&&/^###? /{exit} f' "$ROOT/docs/configuration.md" | tr '\n' ' ')"
  for t in 'such as `*.log`' '`kept.txt`' 'does not reach the commit' 'an attachment in `Attachments/` included'; do
    grep -qF -- "$t" <<<"$sec" || { echo "[EVIDENCE_CLEANUP] does not say: $t"; return 1; }
  done
}

@test "evidence_commit defaults to all, the project sets it, a task wins" {
  run "$RESOLVE" json "$TASK"
  [ "$(field evidence_commit <<<"$output")" = all ] && [ "$(source_of evidence_commit <<<"$output")" = default ] || { echo "$output"; return 1; }
  printf '[EVIDENCE_COMMIT] = [text]\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field evidence_commit <<<"$output")" = text ] && [ "$(source_of evidence_commit <<<"$output")" = project ] || { echo "$output"; return 1; }
  printf '[TASK_TYPE] = [BUG]\n[EVIDENCE_COMMIT] = [none]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(field evidence_commit <<<"$output")" = none ] && [ "$(source_of evidence_commit <<<"$output")" = task ] || { echo "$output"; return 1; }
}

@test "a bad evidence_commit is refused and all applies" {
  printf '[TASK_TYPE] = [BUG]\n[EVIDENCE_COMMIT] = [txt]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  grep -qF "Task.md [EVIDENCE_COMMIT]: 'txt' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
  [ "$(field evidence_commit <<<"$out")" = all ] || { echo "$out"; return 1; }
}

@test "the guide says what evidence_commit covers and how to move to it" {
  sec="$(awk '$0=="### [EVIDENCE_COMMIT]"{f=1; next} f&&/^###? /{exit} f' "$ROOT/docs/configuration.md" | tr '\n' ' ')"
  for t in '`[EVIDENCE_COMMIT] = [all|text|none]`' '`Attachments/`' '`_archive/`' '`experiment/`' '`raw/`' \
           'remove the line' 'already in git stays' 'another clone' '`auto`'; do
    grep -qF -- "$t" <<<"$sec" || { echo "[EVIDENCE_COMMIT] does not say: $t"; return 1; }
  done
  grep -qF 'says in words what the screenshot shows' "$ROOT/skills/task-documents/SKILL.md"
}

@test "the guide says a hidden file goes with the working copy, and what the report names" {
  sec="$(awk '$0=="### [EVIDENCE_COMMIT]"{f=1; next} f&&/^###? /{exit} f' "$ROOT/docs/configuration.md" | tr '\n' ' ')"
  for t in '`git worktree remove`' '`git clean -fdX`' 'only counts' 'not UTF-8' 'never deletes a file this setting hid'; do
    grep -qF -- "$t" <<<"$sec" || { echo "[EVIDENCE_COMMIT] does not say: $t"; return 1; }
  done
  ! grep -qF 'The one case where `auto` commits nothing' <<<"$sec"
}

@test "evidence_commit in the template, the field table and task-new" {
  grep -qF '[EVIDENCE_COMMIT] = [all]              # all | text | none' "$ROOT/templates/spine-md/en.md"
  grep -qF '| `evidence_commit` | `[EVIDENCE_COMMIT]` | `[EVIDENCE_COMMIT]` | `all` `text` `none` | `all` |' "$ROOT/conventions/task-settings.md"
  grep -qF '`[EVIDENCE_COMMIT] = [<all|text|none>]`' "$ROOT/skills/task-new/SKILL.md"
}

@test "task_size defaults to 10 and 200, and each key walks the chain on its own" {
  run "$RESOLVE" json "$TASK"
  [ "$(map_value task_size git <<<"$output")" = 10 ] && [ "$(map_value task_size disk <<<"$output")" = 200 ] || { echo "$output"; return 1; }
  printf '[TASK_SIZE] = [git: 20, disk: 50]\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[TASK_SIZE] = [git: 0]\n' >"$TASK/Task.md"
  run "$RESOLVE" json "$TASK"
  [ "$(map_value task_size git <<<"$output")" = 0 ] && [ "$(source_of task_size.git <<<"$output")" = task ] || { echo "$output"; return 1; }
  [ "$(map_value task_size disk <<<"$output")" = 50 ] && [ "$(source_of task_size.disk <<<"$output")" = project ] || { echo "$output"; return 1; }
  run "$RESOLVE" json "$TASK" --set task_size.git=7
  [ "$(map_value task_size git <<<"$output")" = 7 ] && [ "$(source_of task_size.git <<<"$output")" = run ] || { echo "$output"; return 1; }
}

@test "a bad task_size entry is refused and the next source applies" {
  printf '[TASK_SIZE] = [git: 20]\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [BUG]\n[TASK_SIZE] = [git: 1.5, disc: 9]\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  grep -qF "Task.md [TASK_SIZE]: 'git: 1.5' not recognized, skipped" "$ERR" && grep -qF "'disc: 9' not recognized, skipped" "$ERR" || { cat "$ERR"; return 1; }
  [ "$(map_value task_size git <<<"$out")" = 20 ] || { echo "$out"; return 1; }
}

@test "task_size in the template, the field table and task-new" {
  grep -qF '[TASK_SIZE] = [git: 10, disk: 200]     # MB a task folder may take: git | disk, 0 turns one off' "$ROOT/templates/spine-md/en.md"
  grep -qF '| `task_size` | `[TASK_SIZE]` | `[TASK_SIZE]`, entries `<key>: <MB>` |' "$ROOT/conventions/task-settings.md"
  grep -qF '`[TASK_SIZE] = [git: <MB>, disk: <MB>]`' "$ROOT/skills/task-new/SKILL.md"
}

@test "a step inherits the epic's task_size key" {
  EPIC="$PROJ/Tasks/ACTIVE/060-an-epic"
  STEP="$EPIC/1-first.step"
  mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n[TASK_SIZE] = [git: 30]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n' >"$STEP/Task.md"
  run "$RESOLVE" json "$STEP"
  [ "$(map_value task_size git <<<"$output")" = 30 ] || { echo "$output"; return 1; }
  [ "$(source_of task_size <<<"$output")" = epic ] || { echo "$output"; return 1; }
}

@test "show names a chosen task_size key and write puts one into Task.md" {
  run "$RESOLVE" show "$TASK"
  ! grep -qF '[TASK_SIZE]' <<<"$output" || { echo "$output"; return 1; }
  printf '[TASK_SIZE] = [git: 20]\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  run "$RESOLVE" show "$TASK"
  grep -qF '[TASK_SIZE] = [git: 20]' <<<"$output" || { echo "$output"; return 1; }
  run "$RESOLVE" write "$TASK" --to task --set task_size.git=20
  [ "$status" -eq 0 ] && grep -qxF '[TASK_SIZE] = [git: 20]' "$TASK/Task.md" || { echo "$output"; cat "$TASK/Task.md"; return 1; }
}

# A line that names a known field but is not in the form [FIELD] = [value] from the first column.
form_lines() { grep -c 'is not in the form the resolver reads, skipped' "$ERR" || true; }
form_line() {   # <file> <line number> <field> <value as written> <value to write>
  printf "%s:%s [%s]: '%s' is not in the form the resolver reads, skipped; write [%s] = [%s] at the start of the line" "$1" "$2" "$3" "$4" "$3" "$5"
}

@test "a known field without brackets or indented is reported once with its file and line, and the next source applies" {
  SPINE="$PROJ/CLAUDE-spine-toolkit.md"
  while IFS='|' read -r line field written value name default; do
    for where in project task; do
      printf '# config\n\n' >"$SPINE"; printf '[TASK_TYPE] = [BUG]\n\n' >"$TASK/Task.md"
      file="$SPINE"; [ "$where" = project ] || file="$TASK/Task.md"
      printf '%s\n' "$line" >>"$file"
      out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
      [ "$(cat "$ERR")" = "$(form_line "$file" 3 "$field" "$written" "$value")" ] || { echo "$where, $line:"; cat "$ERR"; return 1; }
      [ "$(field "$name" <<<"$out")" = "$default" ] && [ "$(source_of "$name" <<<"$out")" = default ] || { echo "$where, $line: $out"; return 1; }
    done
  done <<'EOF'
[EVIDENCE_COMMIT] = none|EVIDENCE_COMMIT|none|none|evidence_commit|all
  [EVIDENCE_COMMIT] = [none]|EVIDENCE_COMMIT|[none]|none|evidence_commit|all
[WORKFLOW_MODE] = auto   # manual, auto|WORKFLOW_MODE|auto|auto|mode|manual
[FIX_ROUNDS] = [5|FIX_ROUNDS|[5|5|fix_rounds|2
[FIX_ROUNDS] =|FIX_ROUNDS||<value>|fix_rounds|2
EOF
}

@test "a badly formed task line falls to the project, and maps, budgets and the pre-split name are covered" {
  printf '[SCALE] = [lite]\n[LANG] = ru\n[PROGRESS] = live\n[MODEL_TIERS] = fast@claude-code: sonnet\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[SCALE] = full\n[MODELS] = tester: opus\n[BUDGETS] = words-per-sentence: 20\n[ARTIFACT_CHECK] = on\n' >"$TASK/Task.md"
  out="$("$RESOLVE" json "$TASK" 2>"$ERR")"
  [ "$(field scale <<<"$out")" = lite ] && [ "$(source_of scale <<<"$out")" = project ] || { echo "$out"; return 1; }
  [ "$(form_lines)" -eq 7 ] || { cat "$ERR"; return 1; }
  for f in LANG PROGRESS MODEL_TIERS SCALE MODELS BUDGETS ARTIFACT_CHECK; do
    grep -qF " [$f]: '" "$ERR" || { echo "no line for $f"; cat "$ERR"; return 1; }
  done
}

@test "an unknown field, a comment, a code block and a field a task cannot set are not reported" {
  body='[MY_NOTE] = text\n# [SCALE] = lite\n<!-- [SCALE] = lite -->\n<!--\n[SCALE] = lite\n-->\n```\n[SCALE] = lite\n```\n~~~~ text\n```\n~~~\n[SCALE] = lite\n~~~~\n- [SCALE] = lite\n'
  printf "$body" >"$PROJ/CLAUDE-spine-toolkit.md"
  printf "[TASK_TYPE] = BUG\n[LANG] = ru\n[MODEL_TIERS] = x\n$body" >"$TASK/Task.md"
  "$RESOLVE" json "$TASK" >/dev/null 2>"$ERR"
  [ ! -s "$ERR" ] || { cat "$ERR"; return 1; }
  # The comment and the block end where they end: a line after them is reported again.
  printf '[SCALE] = lite\n' >>"$TASK/Task.md"
  "$RESOLVE" json "$TASK" >/dev/null 2>"$ERR"
  [ "$(form_lines)" -eq 1 ] || { cat "$ERR"; return 1; }
}

@test "the shipped templates give no form warning" {
  cp "$ROOT/templates/spine-md/en.md" "$PROJ/CLAUDE-spine-toolkit.md"
  cp "$ROOT/templates/task-md/task-root.md" "$TASK/Task.md"
  "$RESOLVE" json "$TASK" >/dev/null 2>"$ERR"
  [ "$(form_lines)" -eq 0 ] || { cat "$ERR"; return 1; }
  cp "$ROOT/templates/task-md/task-step.md" "$TASK/Task.md"
  "$RESOLVE" json "$TASK" >/dev/null 2>"$ERR"
  [ "$(form_lines)" -eq 0 ] || { cat "$ERR"; return 1; }
}

@test "a step reports its own bad line and its epic's, each under its own path" {
  mkdir "$TASK/1.step"
  printf '[SCALE] = lite\n' >"$TASK/Task.md"; printf '\n[SCALE] = lite\n' >"$TASK/1.step/Task.md"
  "$RESOLVE" json "$TASK/1.step" >/dev/null 2>"$ERR"
  [ "$(form_lines)" -eq 2 ] && grep -qF "$TASK/Task.md:1 [SCALE]" "$ERR" && grep -qF "$TASK/1.step/Task.md:2 [SCALE]" "$ERR" || { cat "$ERR"; return 1; }
}

@test "the orchestrator prints a resolver key as written and takes the ready line from the script" {
  section="$(awk '/^\*\*Announcing what the resolver could not use\.\*\*/{on=1} /^\*\*The dispatch line\*\*/{on=0} on' "$ROOT/skills/orchestrator/SKILL.md" | tr '\n' ' ')"
  for want in "Print the key's text word for word" \
    'the text between `write ` and ` at the start of the line`' \
    'warn_setting_form_now' \
    'Only a line that matches no row'; do
    [[ "$section" == *"$want"* ]] || { echo "missing: $want"; return 1; }
  done
}

@test "the badly formed line has a key in both locales and is in both documents" {
  grep -qF '| `is not in the form the resolver reads, skipped; write …` | any field |' "$ROOT/skills/orchestrator/SKILL.md"
  for l in en ru; do
    body="$(awk '/^## /{on=($0=="## warn_setting_form")} on' "$ROOT/skills/orchestrator/locales/$l.md")"
    [[ "$body" == *'`{place}`'* && "$body" == *'`{fix}`'* && "$body" != *'{line}'* ]] || { echo "$l: $body"; return 1; }
    body="$(awk '/^## /{on=($0=="## warn_setting_form_now")} on' "$ROOT/skills/orchestrator/locales/$l.md")"
    [[ "$body" == *'`[{field}] = [{value}]`'* && "$body" == *'`{source}`'* ]] || { echo "$l now: $body"; return 1; }
  done
  grep -qF 'is not in the form the resolver reads' "$ROOT/conventions/task-settings.md"
  grep -qF 'is not in the form the resolver reads' "$ROOT/docs/configuration.md"
}
