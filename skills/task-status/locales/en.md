# task-status — en

## error_task_not_found
Task `{task_id}` not found.

## error_no_active_tasks
No ACTIVE tasks.

## error_profile_undefined
Profile: undefined, structured question required.

## error_plan_unparseable
Progress: cannot parse (Plan.md is corrupted).

## resume_dash
—

## resume_first_stage_research
first stage of profile (Research)

## resume_plan_stage
Plan stage of profile

## resume_plan_being_created
Plan.md being created

## resume_ready_for_review
(ready for Review)

## card_active_template
Task {task_id}: ACTIVE
Profile: {profile} | Mode: {mode}
Progress: {done}/{total} phases ✅ | {in_progress} 🔵 | {pending} ⚪
Stage: {stage} → Phase {phase}
Resume: "{resume}"
Artifacts: {artifacts}

## card_todo_template
Task {task_id}: TODO
Profile: {profile} (from TASK_TYPE) | Mode: {mode} (default)
Progress: not started
Resume: {resume}
Artifacts: {artifacts}

## card_done_template
Task {task_id}: DONE
Profile: {profile} | Mode: {mode}
Completed: {date}
Artifacts: {artifacts}

## table_header_active
ACTIVE tasks:

## table_header_columns
| ID  | Title          | Stage          | Progress  | Resume                    |
|-----|----------------|----------------|-----------|---------------------------|

## warn_legacy_tasks_layout
⚠️ Old layout: the tasks live in `Tasks` in the project root. It keeps working; the move to the `Work` root is under "Older layouts" in spine-toolkit's `docs/configuration.md`.

## warn_walkthrough_stale
`Walkthrough.md` of {path} is older than the task's records ({files}). Refresh it with task-walkthrough → After Done, or ask to refresh the walkthrough.
