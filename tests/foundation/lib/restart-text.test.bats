#!/usr/bin/env bats
# changed: sweep skills
# What the orchestrator does before a `restart` or a `redo` runs a stage again. The old documents have to
# leave the task folder and the phases have to go back to waiting, once and only after the owner's yes:
# a document left in place, or a phase left done, makes the next `continue` skip the work asked for.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  S="$ROOT/skills/orchestrator/SKILL.md"
  R="$ROOT/skills/orchestrator/references/restart.md"
  L="$ROOT/skills/orchestrator/locales"
}

key() { awk -v h="## $2" '$0==h{f=1;next} f&&/^## /{exit} f' "$L/$1.md"; }
# One line, every run of whitespace one space: a phrase the tests look for survives a rewrap.
flat() { tr '\n' ' ' | tr -s ' '; }
has() { local text="$1"; shift; for t in "$@"; do grep -qF -- "$t" <<<"$text" || { echo "missing: $t"; return 1; }; done; }
hasnt() { local text="$1"; shift; for t in "$@"; do ! grep -qF -- "$t" <<<"$text" || { echo "still there: $t"; return 1; }; done; }
# The part of restart.md that opens with the bold title $1, up to the next bold title or heading.
part() { awk -v t="**$1**" 'index($0, t)==1{f=1;print;next} f&&(/^\*\*/||/^## /){exit} f' "$R" | flat; }
# Each text stands after the one before it.
in_order() {
  local rest="$1" t; shift
  for t in "$@"; do
    [[ "$rest" == *"$t"* ]] || { echo "missing or out of order: $t"; return 1; }
    rest="${rest#*"$t"}"
  done
}
row() { grep -F -- "| \`$1" "$R"; }
step() { awk -v a="$1" -v b="$2" 'index($0, a)==1{f=1} f&&index($0, b)==1{exit} f' "$S" | flat; }

@test "a restart asks, archives once, resets, then dispatches" {
  p="$(part 'The Plan of a restart.')"
  [ -n "$p" ] || { echo "no paragraph"; return 1; }
  in_order "$p" '**Before a code stage: the answers it waits for.**' 'reset <task dir>/Plan.md --dry-run' '`restart_confirm`' \
    '`confirm_dispatch_yes`' '`confirm_dispatch_cancel`' 'task-ranges.sh' 'restart-task.sh" archive <task dir> --profile <P> --from <stage>' \
    '`archive_paths`' 'restart-task.sh" reset <task dir>/Plan.md' 'dispatch'
  has "$p" 'once, before the first dispatch of the restart' 'never before a later stage of the same restart' 'exit 2' 'dispatch nothing' \
    '`restart_phases_note`' '`restart_rounds_note`' '`restart_epic_note`' 'QUICK' 'EPIC' 'In `auto`' 'no question' 'as they are'
}

@test "a stopped archive names what has moved, and a continue goes by the files" {
  p="$(part 'The Plan of a restart.')"
  has "$p" 'the paths it printed have moved' 'the plan is not reset'
  has "$(part 'After the first dispatch of a restart.')" 'carries its `action`' 'the same `archive_paths`' 'resets nothing' 'A `continue` after an interrupted restart archives nothing' 'the files that are there'
}

@test "a phase redo resets that phase" {
  p="$(part 'The Plan of a redo.')"
  has "$p" 'reset <task dir>/Plan.md --phase <id>' '`redo_phase_confirm`' '`fix-review`' '`R<n>`' 'State Detection item 8' 'resets nothing'
}

@test "a redo of a code stage resets the plan and keeps the rounds" {
  p="$(part 'The Plan of a redo.')"
  has "$p" 'reset <task dir>/Plan.md --keep-rounds' '`redo_stage_confirm`' 'Edit' "an epic's steps do not change" '`restart_epic_note`' 'nothing moves'
  v="$(awk '/^Command validation:/{f=1} f&&/^## /{exit} f' "$S" | flat)"
  has "$v" '`error_redo_no_artifact`' 'The artifact of a code stage' 'is `Plan.md`'
}

@test "restart moves and the other actions copy" {
  for a in 'restart <stage>' restart-full; do has "$(row "$a")" moved; done
  for a in 'redo <stage>' catch-up fix-review; do has "$(row "$a")" copied; hasnt "$(row "$a")" moved; done
  b="$(grep -F '**Backup before overwriting / removing an artifact:**' "$S")"
  has "$b" 'copy to' 'restart-task.sh' 'moves'
}

@test "the base is recorded only when nothing has landed" {
  p="$(step '5.6. ' '5.7. ')"
  in_order "$p" 'restart-task.sh" landed <task dir>' '`false`' 'task-ranges.sh" record <task dir>'
  hasnt "$p" 'no phase of its progress table is marked'
}

@test "one window confirms a restart or a redo" {
  p="$(step '6. Confirmation in manual mode:' '6.5. ')"
  has "$p" 'takes the place of `confirm_dispatch`' 'references/restart.md'
  has "$(step '6.5. ' '```')" 'references/restart.md'
  for s in task-redo task-restart; do
    hasnt "$(cat "$ROOT/skills/$s/SKILL.md")" 'an additional confirmation'
  done
}

@test "a task folder a restart has emptied is not a first run" {
  has "$(step '6. Confirmation in manual mode:' '6.5. ')" 'nor one in `_archive/`'
  has "$(flat <"$ROOT/conventions/task-scale.md")" 'nor one in `_archive/`'
}

@test "no text says a restart leaves the old plan in place" {
  hasnt "$(flat <"$R")" 'The backup is a copy' 'written anew'
}

@test "every key is in both locales" {
  for l in en ru; do
    while read -r k want; do
      t="$(key "$l" "$k")"
      [ -n "$(sed '/^$/d' <<<"$t")" ] || { echo "$l: no $k"; return 1; }
      got="$(grep -oE '\{[a-z_]+\}' <<<"$t" | sort -u | tr '\n' ' ' | sed 's/ $//' || true)"
      [ "$got" = "$want" ] || { echo "$l $k: '$got', expected '$want'"; return 1; }
    done <<'KEYS'
restart_confirm {documents} {stage} {task_id}
restart_phases_note {phases}
restart_rounds_note {rounds}
restart_epic_note
redo_stage_confirm {phases} {stage} {task_id}
redo_phase_confirm {phase} {task_id}
KEYS
    # The plan's R<n> phases hold follow-up work of more than one kind.
    has "$(key "$l" restart_rounds_note)" '`R<n>`'
  done
}
