# Orchestrator — EPIC

Read when `profile` is EPIC, or the task is an epic's step (`SKILL.md` → **References**).
`SKILL.md` keeps a line `→ references/epic.md, **<heading>**` where each paragraph below stood, and
each `##` heading here names the section of `SKILL.md` it stood in. A word such as "below" or "step 6"
points into that section of `SKILL.md`.

## The run's own words

- **An epic's run** is the epic's file. The script resolves each step with `--set` and hands each
  step it runs the directives with their addresses, and no decisions: a step has its own
  `Review.md` and its own rounds. The `pending_steps` it returns are dispatched with this run's `run_settings`, and each dispatch of one reads `run-file.sh contract <step dir> --directives-from <epic dir>`: the directives, with their addresses, from the epic's file, the decisions from the step's own. A step handed back keeps in its own `Run.json` only its round's words — `init`, `add-decision`, `round`, `delete`, as Gating's `fix-review` paragraph says — and its directives stay in the epic's file: a directive typed at a step's stop goes to the epic's file with `add-directive`.
  The owner gates live in the epic's file too — a gate typed at a step's stop goes there with
  `add-gate`, and one the owner drops at a step's stop is removed there with
  `run-file.sh drop-gate <epic dir> --gate <n>`, `<n>` its number in `run-file.sh show <epic dir>` —
  while a step's grant is the step's own, because the allowance belongs to that step's
  dispatch: before each dispatch of a pending step, `run-file.sh grant <step dir> --gates-from <epic dir>`
  with a `--gate <n>` for each epic gate the owner allowed for it, none for an empty grant
  (`SKILL.md` → **Every dispatch.**, Gating → **An owner gate before a dispatch.**).
  That grant can leave a step's `Run.json` holding only `grant`. It is deleted as any step's file is,
  by `SKILL.md` → **Deleted**: with `run-file.sh delete <step dir>` once a return of that step has the
  last stage of its range as `last_completed_stage` — with no range in the file, the step profile's
  last stage — and never on a return whose `gate_needed` is not null. When the epic's own file is
  deleted, a step's file still left goes with it, by `run-file.sh delete <step dir>`.
  A step whose profile has no stage of an address does not get that directive. A step run on its
  own keeps its own file in its own folder, through the same `run-file.sh`, and its epic never sees it.

## State Detection

4. **EPIC after its steps.** When the epic's `Plan.md` has no step left open — every step is done, `manual_checks_pass` is `end` and the epic folder holds no `Validation.md` whose status line is `[VALIDATION_STATUS] = PASSED` or `[VALIDATION_STATUS] = PASSED_WITH_FLAKES` → `Acceptance`; otherwise → `Done`. The epic's `Validation.md` is what the `Acceptance` stage leaves, so an epic whose pass is written, or whose bug steps came after it, goes to `Done`, and a passed stage never runs twice; `PASSED_WITH_FLAKES` reads as `PASSED`, here and for a step: its only failures are flaky tests outside the task. A `FAILED` or `FLAKY` status means the pass did not complete, and the epic goes back to `Acceptance`.

## Resolution Algorithm

**The standing preference.** Step 3.5 runs once per run of an epic, on the settings the epic's own `resolve-settings.sh json` call resolved, not once per step. From the epic folder `auq_standing_preference_task` writes the epic's `Task.md`; from a `.step` folder `auq_standing_preference_epic` takes its place, with the same `--to task`, since `resolve-settings.sh write` from a step writes the epic's file too. Either way every step takes the value with source `epic`. A step whose own `Task.md` names the field — source `task` — keeps its value: the epic's window does not touch it, and a step run from its `.step` folder offers no `auq_standing_preference_epic` for that field, since the epic's file ranks below its own (step 3.5's ranking); with `auq_standing_preference_project` ranked below it too, the step gets no window at all.

**The step question.** Step 6, the branch for a dispatch that is an entry of an epic's `pending_steps`:

```
           AUQ using key `confirm_step_dispatch` with placeholders `{step_id}`, `{epic_id}`, `{profile}`, `{stack}`,
           `{start_stage}`; when suggest_lite, the text of key `scale_lite_suggest` is appended, as below
           options (in this order):
               1. locale key `confirm_step_dispatch_run` → dispatch as resolved
               2. locale key `auq_confirm_dispatch_pick_stage` → the picker of `confirm_dispatch` below; its Cancel →
                      as option 3 (status_step_postponed), not a cancel.
                  When suggest_lite: locale key `scale_lite_suggest_option` in place of `auq_confirm_dispatch_pick_stage`,
                  with the action it has in `confirm_dispatch` below
               3. locale key `confirm_step_dispatch_later` → dispatch no later entry, and the epic is not re-dispatched:
                      the step and every one after it keep their status. Announce `info_step_postponed`
                      (`{step_id}`, `{epic_id}`) and return {status: cancelled, reason: status_step_postponed} —
                      a reason code, not a locale key: what the user reads is `info_step_postponed`
               4. locale key `confirm_step_dispatch_skip` → close the step without a run: set it to SKIPPED by
                      `task-move`'s step process (`[STATUS]` in its Task.md, the ⏭️ row in the epic's Plan.md) and report
                      with `report_moved_step` from `skills/task-move/locales/<lang>.md`. The next entry of
                      `pending_steps` gets the same question; after the last, the epic is re-dispatched as the
                      `pending_steps` paragraph of the Return says
           The step question is asked once per entry, before its first stage: the stages after it are gated by
           `stage_done_prompt`, as for any task.
           Options 3 and 4, and the picker's Cancel, first delete the step's `Base.md` when step 5.6 wrote it in this
           dispatch: it holds today's tip, and a step run later must record its own
           # four options, and AUQ allows no more: lite takes the picker's place, because suggest_lite holds only at
           # the profile's first stage of a task nothing of which has run, where there is no stage to fix

   That rule does not apply to the step question (`confirm_step_dispatch`): the command named the epic, not its step, so in `manual` a step from `pending_steps` is always asked.
```

## Outbound Contract

**EPIC-only optional field — `epic_dispatch_mode`.** `epic_dispatch_mode=push|pull` forces that choice — omit it and the script decides. Omitted for every other profile.

## Dispatch

EPIC returns more: `branch`, `completed_steps`, `skipped_steps`, `failed_steps`, and `pending_steps`. A non-empty `pending_steps` is not a failure — it is the epic handing back the steps it could not run itself, in order. Dispatch each one as an ordinary task, with this run's `run_settings`, and `directives` and `decisions` as `run-file.sh contract <step dir> --directives-from <epic dir>` prints them right before that dispatch — the epic's directives, with their addresses, and the decisions of the step's own round, `[]` until a fix round of it records one (**The run's own words**, **Every dispatch.**); in `manual` each is first asked the step question, `confirm_step_dispatch` (Resolution Algorithm step 6); then, in both modes, before its first dispatch, the epic's `Plan.md` is checked for answers it waits for (`SKILL.md` → Gating → **Before a code stage: the answers it waits for.**). A `status_step_postponed` answer ends the walk: no later entry is dispatched and the epic is not re-dispatched. An entry closed as `SKIPPED` there moves on to the next. Once the last entry has run or been closed, check the step folders by **Before the epic closes.** below; when no step is open, re-dispatch the epic by State Detection item 4's rule, applied directly: `Acceptance` when `manual_checks_pass` is `end` and the epic folder holds no `Validation.md` whose status line is `[VALIDATION_STATUS] = PASSED` or `PASSED_WITH_FLAKES`, otherwise `Done`. Do not run the table's "first `⚪` phase" here: nobody ticks a pull-dispatched step's row in the epic's `Plan.md` — the Execute walk ticks only the steps it ran itself and skips a `DONE` step by its `Task.md` status — so the table would send the epic back to `Execute`.

**The epic's plan ran again.** The check before a pending step can run the epic's Plan again, and the new plan can add a step, or skip one, the held step included. The `pending_steps` in hand are then out of date: they are dropped, and the held step is not dispatched. The continue at the stop of that Plan — in `auto`, where there is no stop, that Plan's return — dispatches the epic's `Execute` with `stage_scope=single`: in `manual` it runs no step, in `auto` the steps it can; it passes over the closed ones by the `[STATUS]` in their `Task.md` and returns new `pending_steps`. The walk goes on from their first entry. A step whose dispatch was held is asked the step question again, since the new plan may have changed it.

**Before the epic closes.** The walk went by a list made before its first step, so ask the folders before `Acceptance` or `Done`, in `manual` and `auto`: `bash "<core root>/scripts/epic-open-steps.sh" <epic dir>` prints each step still open and its status.
- exit 0 → no step is open: `Acceptance` or `Done`, as above.
- exit 1, and a printed step was not already dispatched in this walk → dispatch the epic's `Execute` with `stage_scope=single` once and walk the `pending_steps` it returns, then check again. When they do not hold that step, stop as in the next item. In `auto` that `Execute` may run the steps itself; the check follows it all the same.
- exit 1, and every printed step was already dispatched in this walk → stop, or the walk would go in circles: print `epic_steps_open` (`{epic_id}`, `{steps}`, one line `<step>: <status>` per printed step) and return `status: error` with the reason `epic_steps_open` and the printed text as its notes. Neither `Acceptance` nor `Done` is dispatched.
- exit 2 → report the script's own stderr; dispatch nothing.

## Gating

**Step anchors: an epic's step documents.** After the Plan stage of an EPIC that chose decomposition, at any scale, `lint-step-anchors.sh` checks the `Task.md` of every
step not yet started — `[STATUS]` PENDING, as that stage writes them — for its three anchors
(`skills/task-documents/SKILL.md`). A step that has started or closed is not checked: its `Task.md`
is already the record of what ran. Its length is not measured.

**Step anchors: a step's `Task.md` sent back.** For each anchor missing, empty or a bare dash,
report it with key `task_doc_anchor_missing` (`{step}`, `{anchor}`) and send the step's `Task.md`
back to the architect **once**, asking to fill the anchor or to write `— <reason>` where it does not
apply. A step whose requirements do not fit is too large and is split; a requirement is never
dropped. If a finding is still there after that one pass, report it and carry on.

**Step anchors: an EPIC range in `auto`.** An EPIC range holding both Plan and Execute is dispatched as two calls
instead — the first with `end_stage=Plan`, the second from Execute — and `lint-step-anchors.sh`
runs between them: checked after the range, a step would already have run on the `Task.md` the
check exists to fix. The second call continues the same run: `start_stage=Execute`,
`stage_scope=forward`, no new archiving. It goes out in the turn the Plan call's notification
opens, so the hook shows a block for it too, naming Execute onward.

Resolution step 6.5 also runs between the two calls, after the lint, on the epic's own `Plan.md`
(`SKILL.md` → Gating → **Before a code stage: the answers it waits for.**), whether or not the first
call came back with `waiting_questions`. When it sends the range to Plan, that is the first call
again, `end_stage=Plan`; the lint and the check follow it, and the second call goes out once
the check lets it.

A step that stops inside Execute because a phase of its own plan waits for an answer
stays in `failed_steps` with its note: the epic's run asks nothing for it. Its questions are asked
when the step is continued, by the same check on the step's own `Plan.md`.

**Artifact language: an epic's step folders.** After an EPIC Method A range, name in the same call the folder of every step the range ran, completed or failed:
`<task_dir>/<step_id>` for each entry of `completed_steps` and `failed_steps`, `step_id` being the
step folder's own name, `.step` suffix included.
