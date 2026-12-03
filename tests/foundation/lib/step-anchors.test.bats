#!/usr/bin/env bats
# A not-yet-started step's Task.md holds the what-and-why layer under three anchors
# (skills/task-documents/SKILL.md). The anchors are the shape check; length is not measured
# (conventions/task-scale.md), so a long step with its anchors passes.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  LINT="$ROOT/scripts/lint-step-anchors.sh"
  PROJ="$BATS_TEST_TMPDIR/proj"
  TASK="$PROJ/Tasks/ACTIVE/050-epic"
  mkdir -p "$TASK"
  printf '## Task defaults\n\n[SCALE] = [lite]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [EPIC]\n' >"$TASK/Task.md"
}

# A step's Task.md with all three anchors, padded to $2 lines.
step_task() { # $1 = step dir, $2 = total lines (>= 15)
  mkdir -p "$1"
  printf '[TASK_TYPE] = [FEATURE]\n\n## 3. [Task]\n\n### Expected behaviour\n\n| a | b |\n\n### Questions for Research\n\nwhere\n\n### Acceptance\n\ndone\n' >"$1/Task.md"
  python3 -c 'import sys; p,n=sys.argv[1],int(sys.argv[2]); c=open(p).read().count("\n"); open(p,"a").write("x\n"*max(0,n-c))' "$1/Task.md" "$2"
}

@test "passes a step with all three anchors" {
  step_task "$TASK/1.step" 20
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [[ "$output" == *"step anchors passed"* ]] || { echo "$output"; return 1; }
}

@test "passes a 150-line step with all three anchors" {
  step_task "$TASK/1.step" 150
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "names a missing anchor" {
  step_task "$TASK/1.step" 20
  sed -i.bak '/^### Acceptance$/d' "$TASK/1.step/Task.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ]
  case "$output" in *'1.step/Task.md: anchor "### Acceptance" missing'*) ;; *) echo "$output"; return 1 ;; esac
  case "$output" in *'step anchors failed: 1 finding(s)'*) ;; *) echo "$output"; return 1 ;; esac
}

@test "an empty anchor and a bare dash fail, a dash with a reason passes" {
  mkdir -p "$TASK/1.step"
  printf '[TASK_TYPE] = [RESEARCH]\n\n## 3. [Task]\n\n### Expected behaviour\n\n—\n\n### Questions for Research\n\n### Acceptance\n\ndone\n' >"$TASK/1.step/Task.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ]
  case "$output" in *'"### Expected behaviour" is a bare dash'*) ;; *) echo "$output"; return 1 ;; esac
  case "$output" in *'"### Questions for Research" has no text'*) ;; *) echo "$output"; return 1 ;; esac
  printf '[TASK_TYPE] = [RESEARCH]\n\n## 3. [Task]\n\n### Expected behaviour\n\n— a research step delivers findings, not behaviour\n\n### Questions for Research\n\nwhere\n\n### Acceptance\n\ndone\n' >"$TASK/1.step/Task.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "a lone hyphen or en dash under an anchor is reported as a bare dash" {
  mkdir -p "$TASK/1.step"
  printf '[TASK_TYPE] = [FEATURE]\n\n## 3. [Task]\n\n### Expected behaviour\n\n-\n\n### Questions for Research\n\nwhere\n\n### Acceptance\n\n–\n' >"$TASK/1.step/Task.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ]
  case "$output" in *'"### Expected behaviour" is a bare dash'*) ;; *) echo "$output"; return 1 ;; esac
  case "$output" in *'"### Acceptance" is a bare dash'*) ;; *) echo "$output"; return 1 ;; esac
}

@test "an anchor under ## 2. [Description] instead of ## 3. [Task] is reported missing" {
  mkdir -p "$TASK/1.step"
  printf '[TASK_TYPE] = [FEATURE]\n\n## 2. [Description]\n\n### Expected behaviour\n\n| a | b |\n\n### Questions for Research\n\nwhere\n\n### Acceptance\n\ndone\n' >"$TASK/1.step/Task.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ]
  for a in 'Expected behaviour' 'Questions for Research' 'Acceptance'; do
    [[ "$output" == *"anchor \"### $a\" missing"* ]] || { echo "$output"; return 1; }
  done
}

@test "skips a step with [STATUS] = [DONE] even with no anchors" {
  mkdir -p "$TASK/1.step"
  printf '[TASK_TYPE] = [FEATURE]\n[STATUS] = [DONE]\n' >"$TASK/1.step/Task.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "checks a step with [STATUS] = [PENDING] or [TODO]" {
  for s in PENDING TODO; do
    mkdir -p "$TASK/1.step"
    printf '[TASK_TYPE] = [FEATURE]\n[STATUS] = [%s]\n' "$s" >"$TASK/1.step/Task.md"
    run "$LINT" "$TASK"
    [ "$status" -eq 1 ] || { echo "$s: $output"; return 1; }
  done
}

@test "leaves the epic's own root Task.md alone" {
  step_task "$TASK/1.step" 50
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "skips _archive/" {
  mkdir -p "$TASK/_archive/1.step"
  printf '[TASK_TYPE] = [FEATURE]\n' >"$TASK/_archive/1.step/Task.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "does not look at a lite task's 300-line Plan.md" {
  T="$PROJ/Tasks/ACTIVE/042-a-task"; mkdir -p "$T"
  printf '[TASK_TYPE] = [BUG]\n' >"$T/Task.md"
  python3 -c 'import sys; open(sys.argv[1],"w").write("x\n"*300)' "$T/Plan.md"
  run "$LINT" "$T"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [[ "$output" == *"step anchors passed"* ]] || { echo "$output"; return 1; }
}

@test "any flag is a usage error" {
  for f in --task-docs --budgets; do
    run "$LINT" "$f" "$TASK"
    [ "$status" -eq 2 ] || { echo "$f: $status $output"; return 1; }
  done
  run "$LINT"
  [ "$status" -eq 2 ]
}

@test "a path that is not a directory is a usage error" {
  run "$LINT" "$BATS_TEST_TMPDIR/missing"
  [ "$status" -eq 2 ]
}

@test "needs no config" {
  rm "$PROJ/CLAUDE-spine-toolkit.md"
  step_task "$TASK/1.step" 20
  run "$LINT" "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  sed -i.bak '/^### Acceptance$/d' "$TASK/1.step/Task.md"
  run "$LINT" "$TASK"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
}
