#!/usr/bin/env bats
# A Method A agent hears the owner's last typed message as the only user voice; an answer picked in
# an AUQ is not in it. A task the owner did not type reaches the agent as a brief that contradicts
# that message, and the agent declines it after the run is spent. These hold the orchestrator to
# dispatching only the task the owner typed, and to asking for the command otherwise.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  S="$ROOT/skills/orchestrator/SKILL.md"
  L="$ROOT/skills/orchestrator/locales"
}

# A Russian string as \uXXXX escapes: no Cyrillic outside *.ru.md.
unescape() { python3 -c 'import sys; print(sys.argv[1].encode("ascii").decode("unicode_escape"))' "$1"; }
section() { awk -v h="## $2" '$0==h{f=1;next} f&&/^## /{exit} f' "$1"; }
key() { awk -v h="## $2" '$0==h{f=1;next} f&&/^## /{exit} f' "$L/$1.md"; }
step15() { section "$S" 'Resolution Algorithm' | awk '/^1\.5\. /{f=1} f&&/^2\. /{exit} f'; }
# One line, every run of whitespace one space: a phrase the tests look for survives a rewrap.
flat() { tr '\n' ' ' | tr -s ' '; }

@test "step 1.5 dispatches only the task the owner typed" {
  w="$(step15 | flat)"
  [ -n "$w" ] || { echo "no step 1.5 in Resolution Algorithm"; return 1; }
  for f in 'typed_task' 'the last such message' 'keeps the one before it' '"Other"' \
           'never becomes typed_task' 'own initiative' 'dependency' \
           '`Workflow` is callable now' '**Choosing the path.**' '`manual` and `auto` alike' \
           'before any AUQ' '"<typed_task>/"' '`pending_steps`' 'push dispatch' '`confirm_step_dispatch`' \
           'task-dir.sh printed' '`dispatch_task_not_typed`' '`{task_id}`' '`{typed}`' '`{command}`' \
           'keeping the action' 'dispatch nothing' 'write no Run.json' 'end the turn' 'Method B' \
           'resolved by task-dir.sh again at every check' 'the folder may have moved' \
           'typed_task is none' '`dispatch_task_not_named`' 'the folder name task-dir.sh printed'; do
    grep -qF -- "$f" <<<"$w" || { echo "step 1.5 lost: $f"; return 1; }
  done
}

@test "step 1.5 comes before step 2 and after step 1" {
  r="$(section "$S" 'Resolution Algorithm')"
  a="$(grep -n '^1\. Validate' <<<"$r" | cut -d: -f1)"; b="$(grep -n '^1\.5\. ' <<<"$r" | cut -d: -f1)"
  c="$(grep -n '^2\. Resolve TASK_TYPE' <<<"$r" | cut -d: -f1)"
  [ -n "$a" ] && [ -n "$b" ] && [ -n "$c" ] && [ "$a" -lt "$b" ] && [ "$b" -lt "$c" ]
}

@test "dispatch_task_not_typed is in both locales with its three placeholders" {
  for l in en ru; do
    k="$(key "$l" dispatch_task_not_typed)"
    [ -n "$k" ] || { echo "$l: no key"; return 1; }
    for p in '{task_id}' '{typed}' '{command}'; do
      grep -qF -- "$p" <<<"$k" || { echo "$l: lost $p"; return 1; }
    done
  done
  k="$(key en dispatch_task_not_named)"; [ -n "$k" ] || { echo "en: no dispatch_task_not_named"; return 1; }
  k="$(key ru dispatch_task_not_named)"; [ -n "$k" ] || { echo "ru: no dispatch_task_not_named"; return 1; }
  for l in en ru; do
    for p in '{task_id}' '{command}'; do
      grep -qF -- "$p" <<<"$(key "$l" dispatch_task_not_named)" || { echo "$l not_named: lost $p"; return 1; }
    done
  done
  ! grep -qF "$(unescape '\u043d\u0430\u0431\u0438\u0440\u0430\u043b')" <<<"$(key ru dispatch_task_not_typed; key ru dispatch_task_not_named)"
}

@test "an AUQ answer never contradicts the typed message" {
  w="$(section "$S" "The run's own words" | flat)"
  for f in '**An answer that contradicts the typed one.**' 'step 1.5' 'A different task' \
           'A profile or a stage range the typed message named' 'the stage picker' '`fallback_profile_question`' \
           'Only the task is checked'; do
    grep -qF -- "$f" <<<"$w" || { echo "run's own words lost: $f"; return 1; }
  done
}

@test "stage-dispatch points the task switch at step 1.5" {
  w="$(section "$ROOT/conventions/stage-dispatch.md" "Owner's directive" | flat)"
  for f in 'A different task picked in an AUQ' 'Resolution Algorithm, step 1.5'; do
    grep -qF -- "$f" <<<"$w" || { echo "stage-dispatch lost: $f"; return 1; }
  done
}
