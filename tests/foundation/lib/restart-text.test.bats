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
    '`confirm_dispatch_yes`' '`confirm_dispatch_cancel`' '**An owner gate before a dispatch.**' 'moves back to `ACTIVE/`' \
    'task-ranges.sh record' 'restart-task.sh" archive <task dir> --profile <P> --from <stage>' \
    '`archive_paths`' 'restart-task.sh" reset <task dir>/Plan.md' \
    'The other bullets of step 5.6' 'then the grant and the dispatch'
  has "$p" 'once, before the first dispatch of the restart' 'never before a later stage of the same restart' 'exit 2' 'dispatch nothing' \
    '`restart_phases_note`' '`restart_rounds_note`' '`restart_epic_note`' 'QUICK' 'EPIC' 'In `auto`' 'no question' 'as they are'
}

@test "a stopped archive names what has moved, and a continue goes by the files" {
  p="$(part 'The Plan of a restart.')"
  has "$p" 'the paths it printed have moved' 'the plan is not reset'
  has "$(part 'After the first dispatch of a restart.')" 'carries its `action`' 'the same `archive_paths`' 'resets nothing' 'A `continue` after an interrupted restart archives nothing' 'the files that are there'
}

@test "a finished task leaves DONE/ before anything is archived, and goes back once Done is completed" {
  p="$(part 'The Plan of a restart.')"
  has "$p" '`<tasks_root>/DONE/`' 'the way `/task-move` does' 'every path below is the new one' 'A cancel leaves the task in `DONE/`'
  has "$(part 'After the first dispatch of a restart.')" 'back into `DONE/`' 'with Done completed'
  # A redo leaves Done.md in place, so no move would let a continue go on.
  has "$(part 'The Plan of a redo.')" 'in `DONE/` too' '`Done.md` stays' 'the same `redo` again'
  has "$(cat "$S")" "a catch-up's or a restart's task is back in \`DONE/\`" 'a catch-up and a restart move it out of `DONE/` and back'
}

@test "QUICK's Edit is a code stage for a redo alone" {
  has "$(flat <"$R")" 'A code stage below is Execute, Fix, Refactor or Write' "A \`redo\` counts QUICK's Edit as one too"
  hasnt "$(flat <"$R")" "Refactor, Write, and QUICK's Edit"
}

@test "auto names the documents a restart has archived" {
  p="$(part 'The Plan of a restart.')"
  in_order "$p" 'restart-task.sh" archive' 'In `auto`' '`info_restart_archived`' 'restart-task.sh" reset <task dir>/Plan.md'
}

@test "a restart that moves nothing, or has no plan, says so in words" {
  p="$(part 'The Plan of a restart.')"
  has "$p" '`restart_confirm_none`' '`error_restart_no_plan`'
  hasnt "$p" 'or `—` when there are none' 'With none of them there, as at a code stage'
  in_order "$p" 'With none of them there, the question at a code stage' '`restart_confirm_none`' 'at any other stage' '`confirm_dispatch`' 'the closing section'
}

@test "a restart held by a repeated Plan is asked for again after a stop" {
  first="$(part 'The Plan of a restart.' | grep -oE ' 1\. In .* 2\. ')"
  has "$first" '`info_plan_again`' '`info_restart_ask_again`' 'would pass over' 'Execute, Fix, Refactor or Write' "QUICK's Edit has no such check"
  has "$(part 'The Plan of a redo.')" '`info_restart_ask_again`'
  for l in en ru; do has "$(key "$l" info_restart_ask_again)" restart redo '`continue`'; done
}

@test "a redo with no plan names the stage that writes one" {
  p="$(part 'The Plan of a redo.')"
  has "$p" '`error_redo_no_artifact`' 'not `error_restart_no_plan`' '`{from}` is Plan' "for QUICK's Edit it is Edit"
  v="$(awk '/^Command validation:/{f=1} f&&/^## /{exit} f' "$S" | flat)"
  has "$v" '`{from}`' 'the stage to run instead: Plan for Execute, Fix, Refactor and Write'
  for l in en ru; do has "$(key "$l" error_redo_no_artifact)" '`run --from {from}`'; done
}

@test "a restart that fails after the move out of DONE/ says where the task lies" {
  p="$(part 'The Plan of a restart.')"
  has "$p" 'after step 5 moved the task out of `DONE/`' 'now lies in `ACTIVE/`' 'will not return it to `DONE/`' 'moves it back' 'once Done is completed'
}

@test "an epic is asked in its own words" {
  has "$(part 'The Plan of a restart.')" "from an epic's Research, Plan or Execute"
  p="$(part 'The Plan of a redo.')"
  has "$p" '`redo_epic_confirm`'
  hasnt "$p" '`{phases}` `0`'
}

@test "the texts name the phases as the plan does" {
  hasnt "$(key en redo_stage_confirm)" 'Review fixes'
  for l in en ru; do has "$(key "$l" redo_stage_confirm)" '`R<n>`'; done
  for k in restart_phases_note redo_phase_confirm; do
    hasnt "$(key en "$k")" 'back to do'
    has "$(key en "$k")" 'back to waiting'
  done
}

@test "the owner hears of the phases left skipped" {
  p="$(part 'The Plan of a restart.')"
  has "$p" '`{skipped}`' '`restart_skipped_note` when `{skipped}` is above 0'
  p="$(part 'The Plan of a redo.')"
  has "$p" '`redo_stage_confirm` with no note but `restart_skipped_note` when `{skipped}` is above 0' \
    'In `auto` print `restart_phases_note` with the count'"'"'s `{phases}`, and `restart_skipped_note` when `{skipped}` is above 0'
}

state() { grep -F "$1" "$S"; }

@test "a paused round with no Review.md does not open the fix choice" {
  six="$(state '6. **A paused fix round.**')"
  in_order "$six" 'when `Review.md` is in the task folder and the task has a last `R<n>` row at `⏸️`' '**The fix choice.**' \
    'With no `Review.md` this item does not fire' 'an interrupted restart from Validation or Review' \
    'a `⏸️` `R<n>` row is no phase to run, for QUICK too' 'starts at Validation' 'on to Review'
}

@test "a paused round is settled before Review.md is replaced" {
  p="$(awk 'index($0, "**A paused round before a new Review.**")==1{f=1} index($0, "**The Plan of a redo.**")==1{exit} f' "$R" | flat)"
  has "$p" 'a `restart` from Validation or Review' 'a `redo` of Review' 'a `catch-up`' '"start from Validation"' '"only Review"' \
    'a `continue` that finds no `Review.md`' 'A `fix-review` is not one' 'A `restart` from Done' 'for every item when there is no `Review.md`'
  in_order "$p" 'Before the confirmation' '--plan <task dir>/Plan.md --round <n>' '`restart_findings_left_note`' \
    'ask `confirm_dispatch` again' 'goes to ✅' '`⏭️ left by owner, <date>`' 'its own first stage'
  # A named round runs; a run that ends before its dispatch settles nothing; a check left to Validation is not lost.
  has "$p" '`start_phase` names that `R<n>`: it runs the round' 'after everything that can still end the run' 'commits to take' \
    '**An owner gate before a dispatch.**' 'right before `Review.md` is moved or copied' 'A run that ends earlier changes nothing' \
    '`validation_pending` of step 5.6 is read after them' "\`left=validation\` too when the run's range holds no Validation" \
    'at exit 2 too' "the item's own \`**Left:**\` line"
  has "$(flat <"$R")" 'for Review, after the edits of **A paused round before a new Review.**'
  in_order "$(part 'The Plan of a restart.')" '`restart_rounds_note`' 'the note of **A paused round before a new Review.**' '`confirm_dispatch_yes`' \
    'The edits of **A paused round before a new Review.**' 'restart-task.sh" archive'
  has "$(state '6. **A paused fix round.**')" '`references/restart.md`, **A paused round before a new Review.**'
  has "$(step '6. Confirmation in manual mode:' '6.5. ')" '**A paused round before a new Review.** holds, its note is appended'
  has "$(step '6.5. ' '```')" 'a `redo` of Review and a catch-up included, a fix-review not' '`start_phase` does not name it' 'Its edits come after step 5.6 and the window of an owner gate'
  has "$(state '→ read `references/restart.md`')" 'a `run` or `continue` whose range holds Review'
}

@test "a skipped phase does not hold a plan open" {
  has "$(state '| QUICK | first phase')" '| QUICK | first phase neither `✅` nor `⏭️` |'
  has "$(flat <"$ROOT/skills/task-status/SKILL.md")" 'passing over an item of a `Review fixes <n>` section with a line that starts with `→` or `⏭️` under it'
}

@test "no Done bullet counts a restart among the runs that find a Done.md" {
  for p in bug epic feature quick refactor research test; do
    f="$(cat "$ROOT/skills/workflow-$p/SKILL.md")"
    has "$f" 'When `Done.md` already exists — a redo, a continue after a hand-back —' || { echo "$p"; return 1; }
    hasnt "$f" 'a redo, a restart, a continue' || { echo "$p"; return 1; }
  done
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
error_redo_no_artifact {from} {stage}
info_restart_ask_again {stage}
restart_confirm {documents} {stage} {task_id}
restart_confirm_none {stage} {task_id}
error_restart_no_plan {stage}
info_restart_archived {paths}
restart_phases_note {phases}
restart_rounds_note {rounds}
restart_skipped_note {skipped}
restart_findings_left_note {findings} {n}
restart_epic_note
redo_stage_confirm {phases} {stage} {task_id}
redo_phase_confirm {phase} {task_id}
redo_epic_confirm {stage} {task_id}
KEYS
    # The plan's R<n> phases hold follow-up work of more than one kind.
    has "$(key "$l" restart_rounds_note)" '`R<n>`'
  done
}

@test "a run a replan sends back to Plan settles a paused round too" {
  p="$(awk 'index($0, "**A paused round before a new Review.**")==1{f=1} index($0, "**The Plan of a redo.**")==1{exit} f' "$R" | flat)"
  has "$p" 'any dispatch a `replan` or a dispute sends to Plan, mid-run ones included' \
    'When no confirmation of this run carried the note' 'printed right before step 3'
  has "$(step '6.5. ' '```')" 'any dispatch a `replan` or a dispute sends to Plan'
}
