# direction-assign — en

## error_directions_off
Directions are off in this project. `/direction-new <name>` offers to turn them on and creates the first direction.

## error_no_directions
The directions folder holds no direction yet. `/direction-new <name>` creates the first one.

## auq_direction_pick
Which direction should the tasks go to? Directions: {directions}.

## auq_assign_now
Bind the open tasks to `{name}` now?

## auq_assign_now_options
Yes | Later

## report_later
No tasks were bound. Run `/direction-assign {name}` when you are ready.

## list_a_prompt
Open tasks with no direction:

| # | slug | status |
|---|------|--------|
{rows}

Which go to `{name}`? Numbers and ranges (`1-5, 8, 12`), `all` or `none`.

## auq_rest
{n} tasks are left with no direction. Mark them as belonging to none, or leave them for later?

## auq_rest_options
none | Leave for later

## auq_move_from_others
Move tasks from other directions into `{name}`?

## auq_move_from_others_options
No | Yes

## list_b_prompt
Tasks of other directions:

| # | slug | status | now in |
|---|------|--------|--------|
{rows}

Which move to `{name}`? Numbers and ranges (`1-5, 8, 12`), or `none`.

## error_bad_selection
Cannot use this answer: {problem}. Use numbers from the table, ranges such as `1-5`, `all` or `none`.

## summary
In `{name}`: {n} (moved {moved}), in none: {none}, left for later: {later}.

## auq_confirm
Write this?

## auq_confirm_options
Write | Correct | Cancel

## report_refused
Refused: {reason}. Nothing was written.

## report_refused_after_write
Refused: {reason}. The tasks reported above were written; this call wrote nothing.

## report_directions_refused
Directions not regenerated, a file was refused: {files}. The tasks are bound; fix the refused file and run `directions.sh generate` again.

## report_assigned
Bound:
{lines}

## report_stage_leftovers
These moved tasks are still listed in the `Tasks:` of a stage of their old direction. Remove them by hand: {findings}

## report_depends_hint
The order of work is set by a `[DEPENDS] = [<slug>, …]` line in the `Task.md` of the task that waits; run `directions.sh generate` after editing it.

## report_files_changed
Files changed, by repository (nothing is committed):
{files}
