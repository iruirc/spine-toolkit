# Orchestrator — redo, restart, catch-up

Read when `action` is `redo`, `restart`, `restart-full`, `catch-up` or `fix-review`, and for a `run` or `continue` that
finds a paused fix round on its way to Review (`SKILL.md` → **References**).
`SKILL.md` keeps a line `→ references/restart.md, **<heading>**` where each paragraph below stood, and
each `##` heading here names the section of `SKILL.md` it stood in. A word such as "below" or "step 6"
points into that section of `SKILL.md`.

## Stage Management

Action and archival semantics:

| Action | Semantics | What gets archived in `_archive/` | Where it starts |
|---|---|---|---|
| `run --from <stage>` | Skip previous stages | nothing | from `<stage>` |
| `redo <stage>` | Redo one stage | copied: the `<stage>` artifact; for a code stage or one phase, `Plan.md` | from `<stage>`, after = untouched |
| `restart <stage>` | Reset and rerun from stage to end | moved: the documents of `<stage>` and every later stage; from a code stage `Plan.md` is copied and reset | from `<stage>` to end of profile |
| `restart-full` | Full reset | moved: the document of every stage (a RESEARCH task's `experiment/` stays in place) | from the profile's first stage |
| `catch-up` | Validate, review and close the commits after Done | copied: `Review.md`, `Done.md` | from `Validation` to the end |
| `fix-review` | Fix Review's findings as one plan phase, then validate, review and close — after `CHANGES_REQUESTED`, or after `APPROVED` with the findings the owner chose | copied: `Review.md`, `Done.md`, `Validation.md` — so each round leaves in `_archive/` the `Validation.md` that stood before it | from the code-changing stage to the end |

Moved: `restart-task.sh archive` takes the file out of the task folder, so State Detection no longer finds it. Copied:
the file stays, by `SKILL.md` → **Backup before overwriting / removing an artifact**. A code stage below is Execute,
Fix, Refactor or Write. A `redo` counts QUICK's Edit as one too; a restart does not, since there the old plan moves away
and Edit writes a new one.

**The Plan of a restart.** A `restart` and a `restart-full` move the old documents away, and a start at a code stage
puts the phases of `Plan.md` back to waiting. Take these steps in this order, once, before the first dispatch of the
restart and never before a later stage of the same restart. `<P>` is the profile in capitals, `<stage>` the stage the
restart starts from.
1. In `manual` and in `auto`, before Execute, Fix, Refactor or Write: `SKILL.md` → Gating, **Before a code stage: the
   answers it waits for.** QUICK's Edit has no such check. A Plan that check repeats is not the first dispatch of the
   restart: these steps wait for the code stage that is held. Right after `info_plan_again`, or `info_auto_plan_first`
   in `auto`, print `info_restart_ask_again` with `{stage}` that code stage: the plan is not reset yet, so a `continue`
   after a stop before it would pass over the ✅ phases.
2. At a code stage with no `Plan.md` in the task folder there is nothing to run again: error using key
   `error_restart_no_plan` with `{stage}`, and dispatch nothing. At a code stage of any profile but EPIC, count what the
   reset will change: `bash "<core root>/scripts/restart-task.sh" reset <task dir>/Plan.md --dry-run`. It writes nothing
   and prints `phases=<n> rounds=<n> skipped=<n>`; `{phases}`, `{rounds}` and `{skipped}` below are these three.
   Any other stage has no reset: an old plan moves away with the rest.
3. In `manual` one AUQ. Its question is `restart_confirm`: `{documents}` the files of the table below that belong to
   `<stage>` and the later stages of the profile and are in the task folder, joined by `, `. With none of them there,
   the question at a code stage is `restart_confirm_none`, and at any other stage it is `confirm_dispatch`, as the
   closing section, **All redo / restart operations**, says. The notes that apply follow it, each on a line of its own:
   when step 2 ran, `restart_phases_note`, `restart_skipped_note` when `{skipped}` is above 0, and `restart_rounds_note`
   when `{rounds}` is above 0; from Validation or Review the note of **A paused round before a new Review.**
   below, when it holds; from an epic's Research, Plan or Execute `restart_epic_note` alone. Options:
   `confirm_dispatch_yes`, which goes on, and `confirm_dispatch_cancel`, which returns
   `{status: cancelled, reason: status_cancelled_user_no}` with nothing moved. In `auto` the same notes are printed, with
   no question.
4. The window of `SKILL.md` → Gating, **An owner gate before a dispatch.**, when a gate concerns the dispatch and no
   stop has just asked it: a "no" that leaves nothing to dispatch leaves the folder as it was.
5. A task whose own folder lies in `<tasks_root>/DONE/` moves back to `ACTIVE/` the way `/task-move` does, as **Catch-up
   from `DONE/`** says: State Detection takes a task in `DONE/` for a finished one, so a `continue` after an interrupted
   restart would not go on. `<task dir>` in every path below is the new one, in the contract too, and `archive_paths`
   name files under `ACTIVE/`. A cancel leaves the task in `DONE/`. A move that fails is a stop: nothing is archived and
   nothing is dispatched. A step inside a finished epic does not move: `/task-move` never moves a step's folder,
   and State Detection judges it by its own `Done.md`, which the restart archives.
6. The first bullet of Resolution step 5.6, the one that ends in `task-ranges.sh record`: it reads the plan as it was.
7. The edits of **A paused round before a new Review.**, when it holds, while `Review.md` is still in the folder; then
   `bash "<core root>/scripts/restart-task.sh" archive <task dir> --profile <P> --from <stage>`. Each line it prints is
   the path of one archived document, and the lines are the contract's `archive_paths`. In `auto`, where no question
   named the documents, print `info_restart_archived` with `{paths}` those lines, when there are any.
8. When step 2 ran, the reset itself: `bash "<core root>/scripts/restart-task.sh" reset <task dir>/Plan.md`. An epic's
   step rows do not change.
9. The other bullets of step 5.6, which read the folder as it is now, then the grant and the dispatch.

| Stage | Its document |
|---|---|
| Reproduce | `Reproduce.md` |
| Diagnose, Research, Analyze | `Research.md` |
| Plan; QUICK's Edit | `Plan.md` |
| Validation; an epic's Acceptance | `Validation.md` |
| Review | `Review.md` |
| Done | `Done.md` |
| Execute, Fix, Refactor, Write | none of their own: `Plan.md` is copied and stays |

Notes a `reset` prints on stderr at exit 0 are passed on to the owner as they are, once: those of the dry run, before
the question, and not the same ones again after step 8. An exit 2 from any call is a stop: show its stderr and dispatch
nothing.
- From the dry run — no progress table, an ambiguous or missing phase: nothing has moved, and no question is asked.
- From `archive` after it printed paths: the paths it printed have moved; name them together with its stderr.
- From `archive` or `reset` at a code stage: say too that the plan is not reset, so once the cause is gone the owner
  asks for the same restart again; a `continue` would pass over its ✅ phases.
- From any call after step 5 moved the task out of `DONE/`: say too that the task now lies in `ACTIVE/`. The same
  restart asked for again finds it there and will not return it to `DONE/` by itself, so the owner moves it back once
  Done is completed.

**After the first dispatch of a restart.** Every later dispatch of the restart carries its `action`, since step 5.6
picks `review_since` and `validation_ranges` by it, and the same `archive_paths`, until a fix round makes a backup of
its own. It archives nothing, resets nothing and asks no `restart_confirm`: a later stage in `manual`, a Plan repeated
for the owner's answers in either mode, a stage run again after an owner gate, the second call of an EPIC range in
`auto`. A fix round goes by its own action. Whether Plan revises or writes a new `Plan.md` follows from the file being
there, not from the action; in an epic a step whose folder exists keeps its row in both cases, with the state its
`Task.md` gives. A `continue` after an interrupted restart archives nothing either: it goes by the files that are there,
and the documents of the stages still to run are no longer among them. A task step 5 took out of `DONE/` goes back into
`DONE/` once the run returns with Done completed, a Done after a fix round of that run included; a REVIEW is moved there
by its own AutoMove. A run that stops before that leaves it in `ACTIVE/`, and a `continue` in a new session finishes it
there like any task.

**A paused round before a new Review.** FEATURE, BUG, REFACTOR, TEST and QUICK, in `manual` and `auto`. A new
`Review.md` numbers its findings anew, so a round still paused on the old ones would open **The fix choice.** over
findings that are not its own. The owner who asks for a run that replaces `Review.md` has answered "go on" to the
findings the round left. It holds when both are true:
- the last `R<n>` row of the progress table is at `⏸️`, and its `Review fixes <n>` section has an unticked finding item
  with no line that starts with `→` or `⏭️`, as State Detection item 6 reads it;
- the run goes on to a new Review: a `restart` from Validation or Review, a `redo` of Review, a `catch-up`, a `run`
  whose range holds Review ("start from Validation", "only Review", "start from Execute"), a `continue` that finds no
  `Review.md`, or any dispatch a `replan` or a dispute sends to Plan, mid-run ones included (`SKILL.md` → Gating,
  **A `replan` holds every later stage.**). A `fix-review` is not one: Gating settles its round. Nor is a run whose
  `start_phase` names that `R<n>`: it runs the round. Nor is a `restart` from an earlier stage, which takes the rounds
  out of the plan or moves the plan away. A `restart` from Done and a `redo` of any stage but Review
  leave `Review.md` as it is, so the round keeps waiting and a later `continue` asks about it.

Then, once for the run, or for the dispatch sent to Plan:
1. Before the confirmation run `bash "<core root>/scripts/fix-choice.sh" list <task dir>/Review.md --plan
   <task dir>/Plan.md --round <n>` and take the mark of each undecided item from its `left=`, at exit 2 too: `list`
   prints there what it could read. For an item it does not print, and for every item when there is no `Review.md`,
   read the item's own `**Left:**` line in `Plan.md`; an item with none is `left=-`, its title taken from `Plan.md`.
2. The findings of the note are those with `left=owner` or `left=-`, and those with `left=validation` too when the run's
   range holds no Validation: nothing would close them. With any, the question that confirms the run ends with
   `restart_findings_left_note`, `{n}` the round's number and `{findings}` one line `<id> — <title>` each. When a stage
   picked in the picker of `confirm_dispatch` is what makes this paragraph hold, ask `confirm_dispatch` again with the
   note. When no confirmation of this run carried the note, as in `auto` or in a run sent back to Plan, it is printed
   right before step 3.
3. Make the `Plan.md` edits of "go on" in `SKILL.md` → Gating, **After Review fixes: findings left.**: the row `R<n>`
   goes to ✅, the findings of the note get `⏭️ left by owner, <date>`, and every other undecided item the line its mark
   gives it. They are committed with the task's documents. Only the edits are taken from there: the run goes on from its
   own first stage. They come after everything that can still end the run with nothing dispatched — the owner's yes, the
   calls of step 5.6 and its check that a `catch-up` has commits to take, the window of **An owner gate before a
   dispatch.** — and right before `Review.md` is moved or copied, or before the dispatch when it is neither. A run that
   ends earlier changes nothing. `validation_pending` of step 5.6 is read after them.

**The Plan of a redo.** A `redo` of a code stage or of one phase takes the steps of a restart in the same order, also
once, before its first dispatch — a dispatch of it again after an owner gate resets nothing —, with these differences:
nothing moves, and no document is named. `info_restart_ask_again` of step 1 is printed here too.
- With no `Plan.md` the error is `error_redo_no_artifact` (`SKILL.md` → **Command validation**), not
  `error_restart_no_plan` of step 2, and nothing is dispatched. Its `{from}` is Plan for Execute, Fix, Refactor and
  Write; for QUICK's Edit it is Edit, since QUICK has no Plan stage.
- The task folder stays where it is, in `DONE/` too, and step 5 is passed over. The move would not help: `Done.md`
  stays, and State Detection takes a task with a `Done.md` for a finished one in any folder. When a `redo` of such a
  task stops before its end, tell the owner to ask for the same `redo` again instead of a `continue`: a phase whose code
  is already committed then makes no second commit.
- **A code stage**, QUICK's Edit included. The count of step 2 is `reset <task dir>/Plan.md --keep-rounds --dry-run`,
  the question of step 3 is `redo_stage_confirm` with no note but `restart_skipped_note` when `{skipped}` is above 0, and
  the reset of step 8 is `reset <task dir>/Plan.md --keep-rounds`: the `R<n>` phases stay, since Review does not run
  again and the plan has to match the `Review.md` that stands.
- **One phase**, `start_phase` its id. The count is `reset <task dir>/Plan.md --phase <id> --dry-run`, the question is
  `redo_phase_confirm` with `{phase}` that id, and the reset is `reset <task dir>/Plan.md --phase <id>`. For `R<n>`
  while State Detection item 8 or 11 holds for it, the action is `fix-review` (the trigger table), with that round's own
  backup: it takes none of these steps and resets nothing.
- **EPIC's Execute**, a step named or not. There is no count and no reset: an epic's steps do not change. The question
  is `redo_epic_confirm`, `{stage}` followed by the step's id when one is named, and `restart_epic_note` follows it.
- In place of step 7 `Plan.md` is copied into `_archive/` by the backup rule, and that path is `archive_paths`.
- In `auto` print `restart_phases_note` with the count's `{phases}`, and `restart_skipped_note` when `{skipped}` is
  above 0; for EPIC's Execute `restart_epic_note` alone.

A `redo` of any other stage has no count and no reset: its artifact is copied after the owner's yes — for Review, after the
edits of **A paused round before a new Review.** —, and the stage is dispatched.

**Catch-up from `DONE/`.** A `catch-up` of a task whose own folder lies in `<tasks_root>/DONE/` first moves it back to `ACTIVE/` the way `/task-move` does — before any backup is taken, so `archive_paths` name files under `ACTIVE/` — and moves it back into `DONE/` once the run returns with `Done` completed. A catch-up stopped at `CHANGES_REQUESTED` goes on with `fix-review`: `after_done` gives its Done the catch-up phase, and the task moves back into `DONE/` the same way. An epic's step does not move, wherever the epic lies: `/task-move` never moves a step's folder, and State Detection judges the step by its own `Done.md`.

**All redo / restart operations in manual mode require a structured confirmation BEFORE archiving.** There is one
question, never two:
- `restart`, `restart-full` and a `redo` of a code stage, QUICK's Edit included, or of a phase ask the question of step
  3 above. It takes the place of `confirm_dispatch` (Resolution step 6), and comes after the check of step 6.5. It is
  asked too when the command named the profile and the mode, for a task in `DONE/`, and when `restart-full` was picked
  in the window of State Detection item 1, which does not say what moves.
- A restart that starts at no code stage and finds none of its documents in the task folder, as a `restart-full` of a
  task that never ran, moves nothing: `confirm_dispatch` is asked as for a `run`, and `restart_confirm` is not. After
  its yes the steps go on from step 4, the move out of `DONE/` included.
- A `redo` of any other stage is confirmed by `confirm_dispatch`, which is then never skipped. A code stage or QUICK's
  Edit picked in its picker gets the question of step 3 instead.
- A `redo` the owner has just picked in a window of Gating, as `review_not_approved_resolve`, is confirmed by that pick.
