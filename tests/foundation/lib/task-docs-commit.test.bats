#!/usr/bin/env bats
# changed: sweep skills conventions templates workflows commands
# The task's own documents are committed in one place, the orchestrator, after Done, or after REVIEW's Auto-move — never with Run.json.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SKILL="$ROOT/skills/orchestrator/SKILL.md"
}

S_OF() { awk -v h="## $1" '$0==h{f=1;next} f&&/^## /{exit} f' "$SKILL"; }

@test "the orchestrator commits the task folder after Done, once Run.json is gone, and never stages it" {
  w="$(S_OF "The run's own words")"
  for f in "**The task's documents.**" "once a return's \`last_completed_stage\` is \`Done\`" \
           "— after \`Run.json\`" "\`-- . ':(exclude,glob)**/Run.json'\`" "\`git -C <task dir> add -A X\`" \
           "\`git -C <task dir> commit -m '<message>' X\`" 'holding nothing else the index has' \
           '`check-ignore -q .`' 'info_task_docs_uncommitted'; do
    grep -qF -- "$f" <<<"$w" || { echo "the rule lost: $f"; return 1; }
  done
  deleted="$(grep -n -- '^- \*\*Deleted\*\* once' "$SKILL" | cut -d: -f1)"
  rule="$(grep -n -- "^\*\*The task's documents\.\*\*" "$SKILL" | cut -d: -f1)"
  [ -n "$deleted" ] || { echo "the Run.json deletion bullet is gone"; return 1; }
  [ -n "$rule" ] || return 1
  [ "$rule" -gt "$deleted" ] || { echo "the commit rule precedes the deletion of Run.json"; return 1; }
}

@test "both locales carry the line for a folder git does not keep" {
  for l in en ru; do
    grep -qx '## info_task_docs_uncommitted' "$ROOT/skills/orchestrator/locales/$l.md" \
      || { echo "$l lacks info_task_docs_uncommitted"; return 1; }
  done
}

# Acceptance of milestone 6 (545, 548): Tasks/ was a repository of its own, the project's .gitignore
# listed it, and the run concluded from the project root that the folder was ignored — nothing committed.
@test "the ignore check runs in the task folder, and a tasks repository of its own is committed" {
  w="$(S_OF "The run's own words")"
  for f in 'never from the project root' 'a repository of its own' 'No stage decides the folder is ignored'; do
    grep -qF -- "$f" <<<"$w" || { echo "the rule lost: $f"; return 1; }
  done
}

# The orchestrator's commit of a task folder: foreign names what the folder may not hold, add -A takes
# the rest. An evidence folder holds only scrubbed excerpts, so no secret and no raw log reaches history.
@test "a task's commit holds no secret and no raw file" {
  FIX="$ROOT/tests/foundation/fixtures/evidence"
  P="$BATS_TEST_TMPDIR/Proj"; TASK="$P/Tasks/ACTIVE/042"
  mkdir -p "$TASK"; cp "$FIX/SPINE.md" "$P/SPINE.md"; printf '# Task\n' >"$TASK/Task.md"
  git -C "$P" init -q -b main
  "$ROOT/scripts/evidence.sh" keep "$FIX/secrets.log" "$TASK/validation-evidence/t" --name app
  "$ROOT/scripts/evidence.sh" keep "$FIX/secrets.log" "$TASK/phase-evidence/phase-1" --name build
  mkdir -p "$TASK/validation-evidence/t/raw"; printf 'png' >"$TASK/validation-evidence/t/raw/shot.png"
  [ -f "$TASK/validation-evidence/t/raw/app.log" ]
  run "$ROOT/scripts/stage-leftovers.sh" foreign "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
  # A raw copy made by hand is found, and excluded the way the orchestrator excludes it.
  cp "$FIX/secrets.log" "$TASK/validation-evidence/t/by-hand.log"
  run "$ROOT/scripts/stage-leftovers.sh" foreign "$TASK"
  [ "$status" -eq 1 ] && [ "$output" = "foreign path=validation-evidence/t/by-hand.log" ] || { echo "$status $output"; return 1; }
  X=(-- . ':(exclude,glob)**/Run.json')
  while IFS= read -r line; do X+=(":(exclude,literal)${line#foreign path=}"); done <<<"$output"
  git -C "$TASK" add -A "${X[@]}"
  git -C "$TASK" -c user.email=t@t -c user.name=t commit -qm docs "${X[@]}"
  run git -C "$P" grep FAKE HEAD
  [ "$status" -eq 1 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
  ! git -C "$P" ls-tree -r HEAD --name-only | grep -q '/raw/' || { git -C "$P" ls-tree -r HEAD --name-only; return 1; }
  git -C "$P" ls-tree -r HEAD --name-only | grep -qx 'Tasks/ACTIVE/042/validation-evidence/t/app.log'
}

# The second commit of a task: a file the first one took has a secret in its new version.
@test "a task's commit leaves out the new version of a committed file with a secret in it" {
  FIX="$ROOT/tests/foundation/fixtures/evidence"
  P="$BATS_TEST_TMPDIR/Again"; TASK="$P/Tasks/DONE/042"; G=(-c user.email=t@t -c user.name=t)
  mkdir -p "$TASK/Attachments"; cp "$FIX/SPINE.md" "$P/SPINE.md"; printf '# Task\n' >"$TASK/Task.md"
  "$ROOT/scripts/evidence.sh" keep "$FIX/secrets.log" "$TASK/validation-evidence/t" --name app
  printf 'fine\n' >"$TASK/Attachments/a.txt"
  git -C "$P" init -q -b main; git -C "$P" add -A; git -C "$P" "${G[@]}" commit -qm first
  printf 'password=FAKE123\n' >>"$TASK/validation-evidence/t/app.log"; printf 'token=FAKE9\n' >>"$TASK/Attachments/a.txt"
  printf 'done\n' >"$TASK/Done.md"
  run "$ROOT/scripts/stage-leftovers.sh" foreign "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  X=(-- . ':(exclude,glob)**/Run.json')
  while IFS= read -r line; do X+=(":(exclude,literal)${line#foreign tracked reason=* path=}"); done <<<"$output"
  git -C "$TASK" add -A "${X[@]}"
  git -C "$TASK" "${G[@]}" commit -qm docs "${X[@]}"
  run git -C "$P" grep FAKE HEAD
  [ "$status" -eq 1 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
  [ "$(git -C "$P" show HEAD:Tasks/DONE/042/Attachments/a.txt)" = fine ] && git -C "$P" cat-file -e HEAD:Tasks/DONE/042/Done.md
  grep -q FAKE9 "$TASK/Attachments/a.txt"
}

# git add -N puts only the name into the index, and neither the staged diff nor the list of new files shows it.
@test "the reset before the commit makes a file added with git add -N a new one again" {
  TASK="$BATS_TEST_TMPDIR/Named/Tasks/ACTIVE/042"; P="$BATS_TEST_TMPDIR/Named"
  mkdir -p "$TASK/Attachments"; cp "$ROOT/tests/foundation/fixtures/evidence/SPINE.md" "$P/SPINE.md"; printf '# Task\n' >"$TASK/Task.md"
  printf 'password=FAKE1\n' >"$TASK/Attachments/a.txt"
  git -C "$P" init -q -b main
  # Once in a repository with no commit yet, once with one; the reset has nothing to take back the first time.
  for n in 1 2; do
    git -C "$TASK" reset -q -- . || { echo "$n: reset with nothing staged failed"; return 1; }
    git -C "$TASK" add -N Attachments/a.txt
    git -C "$TASK" reset -q -- . || { echo "$n: reset failed"; return 1; }
    run "$ROOT/scripts/stage-leftovers.sh" foreign "$TASK"
    [ "$status" -eq 1 ] && [ "$output" = "foreign path=Attachments/a.txt" ] || { echo "$n: $status $output"; return 1; }
    git -C "$P" add SPINE.md; git -C "$P" -c user.email=t@t -c user.name=t commit -q --allow-empty -m "$n"
  done
}

@test "REVIEW and RESEARCH leave the commit to the orchestrator, REVIEW's after Auto-move whatever the verdict" {
  w="$(S_OF "The run's own words" | tr '\n' ' ' | tr -s ' ')"
  for f in "the task's documents are the orchestrator's in every profile" 'REVIEW has no Done' \
           '`last_completed_stage` is `AutoMove` or `Auto-move`' 'whatever the verdict' \
           'a REVIEW that stopped before that is not committed' \
           "task-moved.sh <task dir> -m '<message>'"; do
    grep -qF -- "$f" <<<"$w" || { echo "the rule lost: $f"; return 1; }
  done
  for s in review research; do
    ! grep -nE 'may commit' "$ROOT/skills/workflow-$s/SKILL.md" || { echo "workflow-$s still may commit"; return 1; }
    grep -qF 'the orchestrator commits the task' "$ROOT/skills/workflow-$s/SKILL.md" \
      || grep -qF 'the orchestrator does, after Done' "$ROOT/skills/workflow-$s/SKILL.md" \
      || { echo "workflow-$s does not say who commits"; return 1; }
  done
}

# The move itself is committed by scripts/task-moved.sh: tests/foundation/lib/task-moved.test.bats.
@test "the move is committed after the reset and before hide, and a failed one stops the commit" {
  docs="$(awk '/^\*\*The task.s documents\.\*\*/{f=1} /^\*\*The task.s evidence drafts\.\*\*/{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  at() { grep -bo -F -- "$1" <<<"$docs" | head -1 | cut -d: -f1; }
  reset="$(at 'git -C <task dir> reset -q -- .')"; moved="$(at 'scripts/task-moved.sh <task dir>')"; hide="$(at 'evidence.sh hide <task dir>')"
  [ -n "$reset" ] && [ -n "$moved" ] && [ -n "$hide" ] && [ "$reset" -lt "$moved" ] && [ "$moved" -lt "$hide" ] \
    || { echo "reset, task-moved, hide stand at: $reset, $moved, $hide"; return 1; }
  for t in 'Any other exit stops the documents commit' 'delete neither folder' "Never append the folder's old path to \`X\`"; do
    grep -qF -- "$t" <<<"$docs" || { echo "the documents paragraph does not say: $t"; return 1; }
  done
  ! grep -qF 'ls-files' <<<"$docs" || { echo "the old place is still looked for in the index"; return 1; }
  grep -qF 'when `task-moved.sh` exited with anything but 0' "$SKILL" || { echo "a refused move does not stop clean"; return 1; }
  for l in en ru; do
    grep -A1 -x '## task_docs_two_folders' "$ROOT/skills/orchestrator/locales/$l.md" | grep -F '{kept}' | grep -qF '{path}' || { echo "$l"; return 1; }
  done
}
