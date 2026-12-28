# orchestrator — en

## error_no_task_id
Specify task number, e.g. `run 026` / `/spine-toolkit:task-run 026`.

## error_task_not_found
Task `{task_id}` not found under `{tasks}`. Check the id and the project; to create a new task, run `/task-new <description>`.

## error_task_ambiguous
More than one task matches `{task_id}`:
{matches}
Name it by its full folder name or path.

## dispatch_task_not_typed
The last task you typed was {typed}, not {task_id}. A workflow agent hears only typed text and would decline. To run {task_id}, type: `{command}`

## dispatch_task_not_named
Your messages named no task, and a workflow agent hears only typed text. To run {task_id}, type: `{command}`

## dispatch_depends_unmet
{task_id} waits for tasks that are not closed yet:
{deps}
"Yes" runs it anyway.

## dispatch_depends_unmet_stop
{task_id} waits for tasks that are not closed yet:
{deps}
In auto mode I do not run it. To run it anyway, with a question before it starts, type: `{command}`

## depends_line_open
- {ref} — {status}; to run it: `{command}`

## depends_line_closed
- {ref} — {status}: the dependency was never met

## depends_line_missing
- {ref} — no such task; check `[DEPENDS]`

## error_task_outside_tasks
`{path}` is not a task under `{tasks}`. Open the task through this project's task root.

## error_no_project_config
This project has no `SPINE.md`, so nothing says which platform serves it — and without a platform there is no agent to dispatch a stage to. Run `/setup` to attach the toolkit to this project (it also migrates a config left over from an earlier toolkit version), or the platform plugin's project-init entry point if the project itself does not exist yet. Then run the task again.

## error_no_platform_manifest
No platform manifest found. The project config names platform "{plugin}", but its manifest skill did not load. Install the platform plugin or fix ## Platform in the config.

## error_core_older_than_platform
`{platform}` {platform_version} needs spine-toolkit `{requires}`; this session runs {core}. Restart the session.

## fallback_profile_question
Which profile? (1) FEATURE (2) BUG (3) REFACTOR (4) TEST (5) REVIEW (6) EPIC (7) RESEARCH

## confirm_dispatch
Profile: `{profile}`, mode: `{mode}`, stack: `{stack}`, start: `{start_stage}`. Correct?

## error_research_required
Stage `{stage}` requires `Research.md` first. Run Research, or use `--skip-research`.

## error_redo_no_artifact
Cannot `redo` `{stage}` — its artifact does not exist. Use `run --from {from}` instead.

## restart_confirm
Restart {task_id} from {stage}? These documents move to _archive/: {documents}.

## restart_confirm_none
Restart {task_id} from {stage}? No document leaves the task folder.

## error_restart_no_plan
Cannot restart from `{stage}` — the task has no `Plan.md`. Start from Plan instead: `run --from Plan`.

## info_restart_archived
Archived before the restart:
{paths}

## restart_phases_note
{phases} phase(s) of the plan go back to waiting and run again over the code that is there. The code and its commits stay.

## restart_rounds_note
{rounds} follow-up phase(s) `R<n>` leave the plan: Review fixes, or work added after a manual check. Their code stays, and a new Review may raise again a finding you chose to leave.

## restart_skipped_note
{skipped} skipped phase(s) of the plan stay skipped and do not run. To run one, ask for a redo of that phase by its number.

## restart_findings_left_note
Round R{n} left findings that still wait for your decision. This run replaces `Review.md`, so they are recorded as left by you, not fixed:
{findings}

## restart_epic_note
Finished steps do not run again: restart each one by its own number.

## redo_stage_confirm
Redo {stage} of {task_id}? {phases} phase(s) of the plan run again over the code that is there. The code, its commits and the `R<n>` phases stay.

## redo_phase_confirm
Redo phase {phase} of {task_id}? Only this phase goes back to waiting. The code and its commits stay.

## redo_epic_confirm
Redo {stage} of epic {task_id}? Its plan, the code and its commits stay.

## stage_done_prompt
`{stage}` complete. Continue to next?

## stage_done_prompt_with_questions
`{stage}` complete, but the artifact still has open questions:

{questions}

What now?

## stage_done_prompt_unparsed_questions
`{stage}` complete, but the artifact holds what looks like open questions the gate could not read:

{warnings}

If you continue, they go on unresolved. To have them asked here, put them right under a heading that begins `Open Questions`, one list item `- Q1. …` per question, with no subheadings.

What now?

## stage_done_unparsed_note
The gate could not read some other questions:

{warnings}

## stage_done_option_continue
Continue to next stage

## stage_done_option_resolve
Resolve open questions now

## stage_done_option_edit
Edit artifact manually

## stage_done_option_stop
Stop the run

## stage_done_dialog_question
Question {n}/{total} — `{section}`: {text}

## stage_done_dialog_accept
Accept the recommendation

## stage_done_dialog_defer
Defer (DEFERRED)

## stage_done_dialog_skip
Skip (return later)

## stage_done_dialog_option
Option {n}

## stage_done_dialog_skip_word
skip

## stage_done_dialog_cancel_word
cancel

## stage_done_dialog_hidden_hint
To skip this question or stop the dialog, type "{skip_word}" or "{cancel_word}" in Other.

## stage_done_dialog_free_text_hint
No answer offered as a button — answer in your own words in Other.

## stage_done_dialog_many_options_hint
There are more than three options, too many for buttons — name the one you choose in Other.

## stage_done_options_note
These questions have no options, not exactly one marked recommended, or a proposal written in the question line; rule 5 asks for the options as sub-items, one of them marked (recommended):

{option_warnings}

## auq_stage_recovery_question
Stage `{invalid_stage}` is not part of profile `{profile}`. Allowed: {profile_stages_list}. Pick one:

## auq_stage_override_question
Pick a different starting stage for profile `{profile}`:

## auq_stage_recovery_recommended_suffix
(Recommended)

## auq_confirm_dispatch_pick_stage
Change the start stage

## error_stage_not_in_profile
`{invalid_stage}` is not a valid stage of profile `{profile}`. Allowed: {profile_stages_list}.

## confirm_dispatch_yes
Yes

## confirm_dispatch_cancel
Cancel

## confirm_step_dispatch
Step `{step_id}` of epic `{epic_id}`: profile `{profile}`, stack `{stack}`, start `{start_stage}`. Run it now?

## confirm_step_dispatch_run
Run

## confirm_step_dispatch_later
Not now: the step and the epic wait

## confirm_step_dispatch_skip
Close it without a run (SKIPPED)

## info_step_postponed
Step `{step_id}` is postponed — it and the later steps of epic `{epic_id}` wait, their status unchanged. To go on: `continue {epic_id}`.

## scale_lite_suggest
This looks like a small task: {reason}. It can run at `lite`, which writes shorter artifacts and keeps the same checks. The scale can still be raised to `full` later.

## scale_lite_suggest_option
Yes, run it at lite

## auq_axis_ui_question
Which UI framework does this task use?

## auq_axis_async_question
Which async approach does this task use?

## auq_axis_di_question
Which Dependency Injection approach does this task use?

## auq_axis_architecture_question
Which architecture does this task use?

## auq_axis_baseline_question
Which platform baseline does this task target?

## auq_axis_tests_question
Which test framework does this task use?

## auq_axis_generic_question
Which value of `{axis}` does this task use?

## auq_research_agent_question
Which agent should run the Research stage?

## auq_research_agent_architect
Architect — feasibility, comparative analysis, domain investigation

## auq_research_agent_diagnostics
Diagnostics — audit, inventory, pattern hunt

## auq_research_agent_security
Security — OWASP, vulnerability, certificate pinning

## research_agent_diagnostics_keywords
audit; inventory; grep all

## research_agent_security_keywords
security; OWASP; vulnerability; certificate pinning

## research_experiment_announce
Experiment: the Research agent may change code on branch `{branch}`, build it and run the app. The branch is never merged.

## stage_error_prompt
Stage {stage} returned an error: {reason}. The range stops here — a later stage would build on work that was never finished.

## stage_error_option_retry
Retry {stage}

## stage_error_option_stop
Stop and hand back control

## open_header
{profile} {task} · {start} → {end} · Progress: {progress} · {method}

## open_method_a
Method A

## open_method_b
Method B ({skill}): {why}

## open_stages
Stages:

## open_workflows
Watch it in /workflows: each dispatch is a row of its own, listed as {workflow}, newest on top.

## open_run_setting
For this run only: {field} {from} → {to}

## open_run_setting_kept
For this run only: {field} {to}, as it already was

## open_directive
Owner's directive, verbatim, to the {stage} stage: {directive}

## open_directive_all
Owner's directive, verbatim, to every stage: {directive}

## open_decision
Owner's decision on findings {ids}, verbatim: {text}

## open_gate
Owner gate, verbatim — asked before any stage that does it: {gate}

## warn_directive_stage_unknown
Warning: no stage of this run is called {stage}, so the directive above reaches no stage. To send it to one, type it again naming a stage listed above.

## open_live_a
Token panel: run `bash "{script}" --session {session}` in a second terminal pane.

## open_live_b
The host draws every agent call itself; the token panel adds the figures it does not show.

## open_settings
Settings:

## open_settings_rest
{n} more at their default.

## open_core_lag
core {core} (installed {installed}) · {platform} {platform_version} — restart the session to pick up the update

## open_core_incompatible
core {core} · {platform} {platform_version} needs spine-toolkit {requires} — restart the session

## progress_stage_metrics
{tuning} · {out} out · {ctx} ctx · {cacheWrite} cache-w · {cacheRead} cache-r · {tools} tools · {elapsed}

## progress_run_totals
{agents} agents · {out} out · {elapsed}

## progress_run_volume
{total} total · {cacheRead} cache-read · {cacheWrite} cache-write · {in} in

## dispatch_blocked_prompt
The Workflow tool is available and the {profile} profile has a workflow script, but {reason} stands in the way of starting it. Method B runs the same stages through the skill instead.

## dispatch_blocked_option_a
Run through the workflow (Method A)

## dispatch_blocked_option_b
Run through the skill (Method B)

## deviation_role_absent
No agent implements the `{role}` role on this platform, so stage {stage} runs here, in the main context.

## routing_project_init
Creating a project from scratch belongs to the platform plugin — run its project-init entry point (the agent it maps to the `init` role, usually behind its own slash command). The orchestrator drives tasks under the task root, not bootstrapping.

## scale_escalated
Scale raised to `full` at stage {stage}: {reason}. `[SCALE] = [full]` is now in `Task.md`; the remaining stages run at full depth.

## task_doc_anchor_missing
`{step}`: `{anchor}` in its `Task.md` is missing, empty or a bare dash. Sending it back to the architect to fill the anchor, or to write `— <reason>` where it does not apply.

## warn_budget_unrecognised
`{line}` in `[BUDGETS]` of a `Task.md` or the project config names no key the resolver knows, or its value is not a positive whole number, so the next source down decides. The one key is `words-per-sentence`, counted in words.

## warn_budget_retired
`{line}`: line ceilings are no longer read, so this entry changes nothing and can be deleted.

## lang_mismatch
`{artifact}` → `{section}`: the prose is not in the project language (`{lang}`). Sending the file back to its author to rewrite that prose in `{lang}`, structure untouched.

## lang_mismatch_persists
`{artifact}` → `{section}` is still not in the project language after one rewrite. Leaving it as it is; the run carries on.

## lang_mismatch_unowned
`{artifact}` → `{section}`: the prose is not in the project language (`{lang}`). No role of this run writes that file, so it is not sent back and stays as it is.

## lang_readers_disagree
The language check measured the prose against `{measured}`, while this run writes in `{lang}`: the two readings of `[LANG]` disagree, so no file is sent back to be rewritten.

## walkthrough_lint_finding
{line}. Sending `Walkthrough.md` back to its author to repair it.

## walkthrough_lint_style
{line}. A style finding: reported, and `Walkthrough.md` is not sent back for it, since its writer already had it once.

## walkthrough_lint_persists
{line}, still, after one pass. Leaving `Walkthrough.md` as it is; the run carries on.

## leftover_process
The stage left a process running: `{cmd}` (pid {pid}, {age}, parent {parent}).

## leftover_tree
The stage left `{path}` in `{root}` ({change}), and nothing in its report says why.

## leftovers_prompt
What to do with what the stage left behind?

## leftovers_prompt_several
You can pick several.

## leftovers_option_kill
Stop the processes listed

## leftovers_option_restore
Restore the modified and deleted files to their committed state

## leftovers_option_leave
Leave everything as it is

## leftovers_option_remove_added
Delete the files the stage added to the task folder

## leftover_tree_again
The stage rewrote `{path}` in `{root}` again, with the content the restore removed: the build or the environment writes it, and restoring it will not help until the task ends.

## leftovers_option_restore_again
the paths rewritten again will be rewritten by the next stage too

## leftovers_held
`{path}` in `{root}` changed during the task and is not committed: restore or commit it yourself before you merge.

## driver_session_open
While this task ran, a driver session `{session}` was opened on {device}. It carries no task's name: either this task opened it, or another chat did. If nobody else works with that device, write "close session {session}".

## driver_end_failed
The driver was not shut down after the stage: {what}. Reason: {reason}. It may still hold the device.

## stage_call_hung
Agent `{agent}` has waited {age} for `{tool}`, and the tool has not answered. The processes under it:

## stage_call_hung_option_kill
Stop one of these processes — the tool returns an error and the stage goes on

## stage_call_hung_option_wait
Keep waiting

## stage_call_hung_option_stop
Stop the stage

## stage_watch_failed
The hung-call watch exited with code {code}, so this stage is no longer watched for hung tool calls. Its last line:

## warn_walkthrough_pre_depth
`on` is the pre-depth value, so it is read as `deep`: a glossary, the commit order and a section per commit, where `on` produced a summary and a log of one bullet per commit. A project's `on` still ends at `off` when this task's `scale` is `lite`, the gate sitting below the task's own field and above the project's. To keep the older shape, write `brief` in `[WALKTHROUGH]`, in `Task.md` or in the project config.

## warn_artifact_check_pre_split
`[ARTIFACT_CHECK]` is the pre-split spelling of two fields, so it was read as both `[PLAN_CHECK]` and `[DONE_CHECK]`, each wherever no nearer line of its own decides. The run goes on as resolved. To say it in today's words, replace the `[ARTIFACT_CHECK] = [X]` line by hand, in `Task.md` or in the project config, with the two lines `[PLAN_CHECK] = [X]` and `[DONE_CHECK] = [X]`, the same `X`; where the file already holds those two lines, put `X` in them and delete the `[ARTIFACT_CHECK]` line.

## warn_walkthrough_unrecognised
`{value}` is not one of the three walkthrough depths, so it was skipped and the rest of the chain decides: `off` when this task's `scale` is `lite`, otherwise the project's `[WALKTHROUGH]` where it names one, and `deep` where nothing does. The depths are `brief`, `deep` and `off` — correct the value in `[WALKTHROUGH]`, in `Task.md` or in the project config. The settings above name the depth this run actually resolved to.

## warn_tuning_unrecognised
`{entry}` in {source} is not a key and value this run can use, so it was skipped and the next setting down applies. Model keys are `light`, `walkthrough`, `done` and the eight roles, with `opus`, `sonnet`, `haiku`, `fable`, `fast` or `session`; effort keys are `walkthrough`, `done` and the eight roles, with `low`, `medium`, `high`, `xhigh`, `max` or `session`.

## warn_model_read_as_session
`{entry}` in {source} names a Claude Code model, which {runtime} does not have, so that role runs on the session's model. To choose a model for this runtime, set the value to `fast` there and add `fast@{runtime}: <model>` to the project config's `[MODEL_TIERS]`; `/setup` can add the `[MODEL_TIERS]` line.

## warn_model_tier_unset
`{entry}` in {source}: `[MODEL_TIERS]` has no `fast@{runtime}` line, so that role runs on the session's model. To choose a model, add `fast@{runtime}: <model>` to the project config's `[MODEL_TIERS]`: a `[MODEL_TIERS]` in a `Task.md` is not read.

## warn_effort_method_b
The effort set for {roles} does not apply on this run: the profile runs through its skill, and a dispatch from a skill cannot carry an effort, so every stage runs at this session's effort. The model choices still apply.

## warn_driver_plugin_missing
Driver `{driver}` is the driver resolved for this run, but its manifest does not resolve — the
plugin is not installed. The stage that drives the app — Validation, or a RESEARCH experiment —
will hand its UI checks to you instead. Install the plugin, or write `[DRIVER] = [—]` in
the project config to say so deliberately.

## warn_driver_server_missing
Driver `{driver}` is installed, but this session has no tool under any of the prefixes it
declares ({namespaces}) — its MCP server is not connected, or it is registered under a
different name. The stage that drives the app — Validation, or a RESEARCH experiment — will
hand its UI checks to you instead. Start the server, register it under one of those names, or
write `[DRIVER] = [—]` in the project config to say so deliberately.

## auq_catch_up_question
The task was finished, and commits have landed since its Done:
{counts}
What should happen?

## auq_catch_up_option
Catch up: validate, review and close only these commits

## warn_catch_up_whole_task
Done.md does not record where the repositories stood, so Review will read the whole task.

## warn_review_ranges_full
Review read {repos} from the task's base: their record of the previous review was rewritten or never written. Where there is no known base either, it reviewed the task's own commits there.

## error_catch_up_not_done
Cannot catch up `{task_id}` — it has no `Done.md`, so it was never finished. Use `run {task_id}` to carry on with it.

## info_catch_up_nothing
Nothing to catch up: no repository of `{task_id}` has commits after its Done.

## error_fix_review_nothing
Task `{task_id}` has nothing for fix-review to fix: Review.md is missing, its verdict is DISCUSSION, or it lists no finding.

## error_review_status_missing
Task `{task_id}` cannot go to Done: line 1 of `{path}` holds no `[REVIEW_STATUS]`, or one other than APPROVED, CHANGES_REQUESTED or DISCUSSION, so the verdict of its Review is unknown. Fix the line or redo Review.

## info_fix_incomplete
Review fixes {n} left findings unfixed: {findings}

## info_round_no_code
Round R{n} touched no code; skipped {skipped}. To run the full check, use redo Validation.

## validation_repeat_info
Validation did not pass, but these failures say nothing certain about the task's code: {failures}. {reason}

## validation_repeat_info_round
These failures say nothing certain about the task's code. {reason}

## validation_repeat_accept
Accept {entries} in this task and repeat Validation

## validation_repeat_rerun
Repeat Validation: {how}

## validation_repeat_both
Accept {entries} and repeat Validation: {how}

## info_validation_way_dropped
Module {module} could not be run the way you agreed to: {how}. That agreement is withdrawn, and the next Validation runs the module the ordinary way.

## round_validation_failed_info
Validation after round R{n} did not pass: {failures}. For a way of your own, pick Stop and type a redo of phase R{n} with that way.

## round_validation_failed_prompt
Validation after round R{n} did not pass. What next?

## round_validation_failed_redo
Redo R{n} with these failures

## round_validation_failed_revert
Revert R{n}, leave its findings

## round_validation_failed_stop
Stop

## round_revert_dirty
Revert not started: uncommitted changes, a rewritten history, or no [REVIEWED_COMMIT] line in Review.md for {repos}.

## round_revert_conflict
Revert cancelled, nothing changed: the reverse diff does not apply in {repo}.

## round_revert_rollback_failed
Revert failed and could not be undone: {repos} stay reverted. Check them before going on.

## info_round_reverted
Round R{n} reverted: {commits}. Its findings are left by the owner.

## fix_choice_prompt
{verdict}
{findings}
{recommendation}
{outcomes}
{line}

## fix_choice_outcomes_approved
Send the line as it is or your own; "all" fixes every finding but those Done closes and those the reviewer advises leaving as is; "go on" goes to Done; "stop" stops here:

## fix_choice_outcomes_blocking
Send the line as it is or your own; "all" fixes every finding but those Done closes and those the reviewer advises leaving as is; "stop" stops here. Review is not approved, so the task goes on to Done only after the fixes or through the option "Close with findings open"; a typed word does not close it:

## fix_choice_outcomes_incomplete
Send the line as it is or your own; "all" fixes all of them but those Done closes in a new round; "go on" leaves them and goes on to Validation; "stop" stops here:

## fix_choice_outcomes_rounds_spent
Send the line as it is or your own; "all" runs one more round on them, but not on those Done closes and those the reviewer advises leaving as is; "go on" leaves them for you to fix; "stop" stops here:

## fix_choice_blocking_needs_fix
Review is not approved, so the run does not go on to Done by itself: name the findings to fix, pick "Close with findings open" to close the task with them open, or send "stop".

## fix_choice_unknown
The review has no finding {tokens}. Nothing was started; send the line again with the ids from the list.

## warn_fix_choice_unreadable
Review.md could not be read in full, the reasons are below. A finding without an id, if there is one, can be taken only with "all". Findings that share an id go to the round together: a reply that names the id sends them all:
{warnings}

## fix_choice_auq_intro
{verdict}
{recommendation}

## fix_choice_reason_out_of_task
outside the task

## fix_choice_reason_needs_way
needs your decision on how to fix it

## fix_choice_reason_cosmetic
cosmetic

## fix_choice_reason_done_closes
the Done stage closes it

## fix_choice_reason_validation_closes
the Validation stage checks it

## fix_choice_reason_not_now
the reviewer advises not now; checked, the round does it now:

## fix_choice_auq_findings_header
Findings {n}/{total}

## fix_choice_auq_recommended
(recommended)

## fix_choice_auq_action_question
What do we do?

## fix_choice_auq_action_fix
Fix the checked findings

## fix_choice_auq_action_name_findings
Name the findings to fix

## fix_choice_auq_action_fix_desc
A fix round on the findings checked above

## fix_choice_auq_action_go_on_approved
Go on to Done

## fix_choice_auq_action_go_on_approved_desc
The findings stay as they are; the task goes on to Done

## fix_choice_auq_action_go_on_incomplete
Go on: leave them and go to Validation

## fix_choice_auq_action_go_on_incomplete_desc
The findings stay unfixed; the range goes on from Validation

## fix_choice_auq_action_go_on_rounds_spent
Go on: leave them to me

## fix_choice_auq_action_go_on_rounds_spent_desc
No more rounds; you fix the findings yourself

## fix_choice_auq_action_close_unresolved
Close with findings open

## fix_choice_auq_action_close_unresolved_desc
Done runs now, and Done.md records the findings left open: {ids}

## fix_choice_auq_action_stop
Stop

## fix_choice_auq_action_stop_desc
Stop the run here

## review_not_approved_prompt
Review returned {verdict}, so the task does not go on to Done as it is. Findings still open:
{findings}
What do we do?

## review_not_approved_resolve
Resolve the Review's questions and findings

## review_not_approved_resolve_desc
You decide each finding, then Research reworks its report and Review runs again

## warn_research_review_unreadable
Review.md could not be read in full, the reasons are below. A finding without an id, if there is one, and findings that share an id, each on its own line, are discussed by their title:
{warnings}

## review_not_approved_close
Close with findings open

## review_not_approved_close_desc
Done runs now, and Done.md records the findings left open: {ids}

## review_not_approved_close_unreadable_desc
Done runs now, and Done.md records the findings left open: {ids}. Findings without an id are not in this list, and Done.md will not record them

## warn_done_open_findings_missing
Done.md does not name every finding left open under ## Open review findings. The check found:
{missing}

## fix_choice_ways_prompt
Your decision is needed for {ids}: the round's agent takes a way only from your typed reply, a checkbox is not enough for it. Send the line below as it is, your own, or «<id>: leave» to leave a finding as it is.
{findings}
The reply you can send as it is:
{line}

## fix_choice_done_closes_hint
A finding the Done stage closes has no checkbox: Done does what is said above without a round. To have a fix round do more for it, or to give the confirmation or choice its item waits for, send a message instead of answering here: name every finding to fix, separated by `;`, and write what to do right after the id it is for, as `<id>; <id>: what to do`.

## fix_choice_other_way_hint
To fix a finding in a way other than the recommended one, send a message instead of answering here: name every finding to fix, separated by `;`, and write the way right after the id of the one that departs from its recommended way, as `<id>; <id>: the way`.

## fix_choice_own_way
{id}: the reviewer advised «{reviewer}»; I suggest «{mine}» instead, because {why}.

## fix_choice_own_way_none
{id}: the reviewer named no way; I suggest «{mine}», because {why}.

## fix_choice_not_now
The reviewer advises not now: «{not_now}».

## fix_choice_not_now_view
My view, not the reviewer's: {view}.

## fix_choice_reason_as_is
the reviewer advises leaving it as it is:

## fix_choice_as_is_hint
A finding the reviewer advises leaving as it is has no checkbox: no change is named for it. To have a round fix it, send a message instead of answering here: name every finding to fix, separated by `;`, and write what to do right after the id it is for, as `<id>; <id>: what to do`.

## info_fix_choice_as_is_only
The reviewer advises leaving these findings as they are, so there is nothing to choose; to have a round fix one, send `<id>: what to do` instead of answering here:
{findings}

## info_fix_choice_as_is_dropped
{ids}: the reviewer advises leaving as is, and the reply does not say what to do, so the round does not take them.

## fix_choice_as_is_only
No change is named for {ids}: the reviewer advises leaving as is. To send a finding to a round, send `<id>: what to do`. "stop" stops here. Any other reply takes you back to the findings.

## info_fix_choice_echo_dropped
These lines repeat my prompt and are not taken as your words:
{lines}

## fix_choice_ways_missing
The reply names no way or decision for {ids}. Nothing is dispatched; send the line again with every one of them.

## fix_choice_done_only
The Done stage closes {ids}; a fix round cannot. To have a round do more than that, send the id with what to do. Any other reply takes you back to the findings.

## info_fix_round
Fix round {n} of {max}: {count} finding(s) from Review go into one plan phase.

## info_fix_done_only
Review's blocking findings {ids} are closed by the Done stage, not by a fix round: no round runs, and the task goes on to Done.

## info_fix_choice_done_only_approved
The Done stage closes {ids}; a fix round would leave them, so there is nothing to choose there.

## info_fix_choice_left_next_stage
The round left {ids} to the stage that closes each; they do not go to a fix round.

## info_for_done_restored
Review rewrote Review.md without these ## For Done items of the previous review: {ids}. They are restored word for word; Done closes them. Reworded without a **Dropped:** mark: {changed}.

## warn_for_done_restored_after_done
Done already ran, yet Review.md lacked these ## For Done items of the previous review: {ids}. They are restored word for word; they stay open until Done runs again.

## warn_for_done_reworded
Review reworded these ## For Done items of the previous review without a **Dropped:** mark: {changed}. Done closes them as Review.md now words them.

## info_fix_choice_left_by_owner
{ids} left as they are; no round takes them.

## info_fix_choice_reference_dropped
{ids} are named only inside another finding's way, and their advice is not to change them now, so no round takes them; to take one, name it on its own.

## fix_choice_leave_word
leave

## fix_choice_line_for_title
for «{title}» — {way}

## fix_choice_line_as_review
as the review recommends

## info_fix_choice_done_dropped
The Done stage closes {ids}; they do not go to the fix round.

## warn_fix_round_unrecorded
Fix round {n} left no `R{n}` row in Plan.md: the fix phase went unrecorded, so the automatic loop stops here.

## auq_fix_rounds_spent
The automatic fix rounds are spent and Review still asks for changes:
{findings}

## quick_escalation_stop
Task `{task_id}` is not a QUICK change: {reason}. Nothing was changed. Set `[TASK_TYPE]` in its `Task.md` to BUG, FEATURE or REFACTOR and run it again.

## out_of_profile_stop
Task `{task_id}` stopped at {stage}: {reason}. {notes}

## out_of_profile_prompt
What should happen with the work that stopped the run?

## out_of_profile_option_new_task
Create a {profile} task for it with task-new

## out_of_profile_option_stop
Stop and hand back control

## known_failures_outside
Failures outside the task:
{list}

## known_failures_add_flaky
Add the flaky ones to the known failures registry as `flaky`, then continue

## known_failures_add_permanent
Add the red ones to the known failures registry as `permanent`, then run Validation again

## known_failures_flaky_prompt
Validation of this round passed with the flaky tests outside the task listed above. Add them to the known failures registry?

## known_failures_skip
Do not add them

## known_failures_cleared
{ids} no longer fail. Move them to `## Removed` of the known failures registry?

## known_failures_remove
Move them to `## Removed`

## known_failures_keep
Keep them in the registry

## auq_run_resume_question
A previous run of this task ({started}) is not finished. It ran with settings: {settings}; the owner's words it kept:
{directive}
Apply them to this run?

## auq_run_resume_apply
Apply

## auq_run_resume_discard
Discard

## info_run_resumed
This run continues the previous one ({started}): settings {settings}; the owner's words it kept:
{directive}

## auq_standing_preference_question
{origin} says {field} should be {preference}. This run resolved it to {value}, from {source}. Write {preference} into a settings file so that later runs take it?

## auq_standing_preference_project
Write it to the project config

## auq_standing_preference_task
Write it to the task's Task.md

## auq_standing_preference_epic
Write it to the epic's Task.md

## auq_standing_preference_skip
Don't write it

## info_standing_preference_auto
{field} resolved to {value}, from {source}, while a standing preference says {preference}. Nothing was written; to apply the preference, set it {files}.

## info_standing_preference_in_project
in the project config

## info_standing_preference_in_task
in the task's Task.md

## info_standing_preference_in_epic
in the epic's Task.md

## info_standing_preference_or
or

## info_standing_preference_uncommitted
{file} had uncommitted changes of its own, so the setting was written but not committed.

## info_directive_declined
{stage} did not do part of the owner's directive: {what}

## info_plan_again
The plan does not take these answers in yet: {ids}. Plan runs again with them.

## info_restart_ask_again
If the run stops before {stage}, ask for the same restart or redo again: `continue` would pass over the phases already done.

## info_plan_due
The plan does not take these answers in yet: {ids}. If you continue, Plan runs again with them, not the next stage.

## info_auto_plan_first
`{stage}` does not start yet: Plan runs first, it has to take in {ids}.

## epic_steps_open
Epic `{epic_id}` is not closed: these steps were run but are not finished.

{steps}

Finish each one, or close it without a run, then: `continue {epic_id}`.

## answer_wait_intro
`{stage}` cannot start yet: the plan waits for your answers.

{waits}

## answer_wait_unknown
`{stage}` does not start: the plan waits for an answer, but these lines give no number that can be read, or name a question that neither the plan nor `Questions.md` holds. Leave only question numbers on the line, as in `Q1, Q3`, or run Plan again.

{lines}

## info_replan_dropped
The {action} of {task_id} does not start: the plan does not hold an answer of yours yet. The run goes on as a `continue`, from Plan. Findings chosen for a fix, and a way you typed for one, are not carried over: Review judges the code again.

## info_replan_findings_dropped
Not fixed in this run: {ids}. Ask for them again after the new Review if it does not name them.

## info_reopened_phases_left
{task_id} is not finished yet: these phases of the plan have not run: {phases}. Say "continue {task_id}" to run them.

## answer_wait_plan_kept
Plan has already run with these answers and still does not take them in, so `{stage}` does not start:

{lines}

Put the answers into `Plan.md` yourself and remove its `**Plan again:**` lines, or run Plan again.

## answer_wait_needs_decision
{phase} cannot start without this decision. Choose an answer, or cancel the run.

## answer_wait_discuss_hint
Answer in your own words: pick an option, propose another, or write "{cancel_word}" to stop the run.

## assumed_decisions
Decided without you, by the recommendation or with a reason in `Questions.md`. To change one, say so in your own words.

{lines}

## questions_left_open
Left without an answer:

{lines}

## info_decision_conflict
{stage} kept a decision you made in a question window, though your last typed message disputes it: {what}. If the message is the newer word, type it again as a directive for the next stage.

## warn_run_scale_kept
The task's `Task.md` already says `[SCALE] = [full]`, so "lite for this run" is not applied and the run goes at `full`. To run it lite, remove that line yourself.

## warn_setting_form
`{place}` — this line sets nothing: a setting is read only as `[FIELD] = [value]`, from the start of the line. Replace it with:
`{fix}`

## warn_setting_form_now
In force now: `[{field}] = [{value}]`, source: `{source}`.

## warn_run_setting_refused
`{line}` — this run's setting was not applied; the task files decide it.

## info_task_docs_uncommitted
`{path}` is outside git or ignored by it, so the task's documents were not committed.

## info_directions_uncommitted
Direction files changed, but they sit in another repository than the task, so they were not committed with its documents: {paths}.

## task_docs_two_folders
The task lies in two status folders: `{kept}` and `{path}`. The first is the one committed; the second stays as it is, on the disk and in git. Delete the one you do not need.

## task_docs_foreign_file
The task folder holds `{path}`, which is not a task document.

## task_docs_changed_file
`{path}` is already in git, and its new version must not be committed: {reason}.

## task_docs_attachment_secret
The attachment `{path}` holds what looks like a secret: a token, a password or a key.

## task_docs_foreign_prompt
How to commit the task's documents?

## task_docs_foreign_option_exclude
Commit without these files

## task_docs_foreign_option_remove
Delete those not in git yet

## task_docs_foreign_option_commit_all
Commit everything as it is

## task_docs_auto_blocked
The task's documents were not committed: the name of `{path}` holds a control character, so it cannot be left out safely. Rename the file, then commit the task folder by hand.

## task_docs_blocked_spelling
The task's documents were not committed: git holds the name of `{path}` in another spelling, so its new version cannot be left out safely, and it must not be committed: {reason}. Fix the file, then commit the task folder by hand.

## evidence_cleaned
Drafts of evidence removed from the task folder: {files} files, {size}. Committed files are in place.

## evidence_clean_failed
Drafts of evidence were not removed from the task folder: {reason}.

## evidence_local_setting
Evidence files left on this disk only, by `[EVIDENCE_COMMIT]`: {files}. Links to them do not open in another clone.

## evidence_local_rule
Evidence files left on this disk only, hidden by the rule `{rule}`: {files}. Links to them do not open in another clone.

## task_local_rule
On this disk only, hidden by the rule `{rule}`: {files} entries outside the evidence folders.

## task_local_path
On this disk only: `{path}`, hidden by the rule `{rule}`.

## task_local_uncommitted
Not committed, on this disk only: `{path}` ({reason}). Commit it by hand if the task needs it.

## task_local_changed
Git holds the older version of `{path}`; the new one is on this disk only: {reason}.

## task_size_over
`{root}` takes {git} in git, this commit adds {add}, and the limit is {limit}. A file that is committed stays in the history even when it is deleted later.

## task_size_pick
`{path}`, {size}{linked}

## task_size_pick_linked
, a document of the task links to it

## task_size_prompt
What to do with these big files? You can also name another way for some of them, or compress them yourself and ask to count again.

## task_size_option_hold
Keep them on this disk only

## task_size_option_remove
Delete those not in git yet: {files}, of them named in documents: {linked}

## task_size_option_commit
Commit them as they are

## task_size_held
Kept on this disk only, over the size limit: `{path}`. A link to it does not open in another clone.

## task_size_held_changed
Git holds the older version of `{path}`; the new one is over the size limit and is on this disk only.

## task_size_line
The task takes {disk} on disk and {git} in git.

## task_size_line_no_git
The task takes {disk} on disk; git does not hold its folder.

## task_size_git_over
`{root}` takes {git} in git, over the limit of {limit}. Deleting files frees the disk, not the repository: the history keeps them.

## task_size_disk_over
`{root}` takes {disk} on disk, over the limit of {limit}. The biggest in it:

## task_size_big
`{path}`, {size}

## task_size_free
No document of this task names these files, so they can be deleted: {files} files, {size}. Other documents were not checked. Git does not hold them, so they cannot be restored: {paths}

## task_size_failed
The task's size was not checked: {reason}.

## task_size_hold_failed
The big files could not be written into `.gitignore`: {reason}. They were left out of this commit.

## local_reason_unmarked
the log was not scrubbed of secrets

## local_reason_secret
it holds what looks like a secret

## local_reason_unlisted
the screenshot was not reviewed and kept

## local_reason_changed
the screenshot changed after it was kept

## local_reason_other
not a task document

## warn_run_file_tracked
`{path}` is tracked by git, so it is not your word for this run but a file anyone could have written: it is ignored. Say the settings and the directive again if you meant them.

## permissions_outdated
Spine's {host} settings are incomplete. The check reads only Spine's own settings, not what this session was allowed otherwise, so a step an item names may still run without a question:
{items}
The task carries on. {hint}

## perm_hint_codex
To write the settings, run `$spine-toolkit:setup`.

## perm_hint_claude_code
To write them, run `/setup`; for this session only, `/add-dir <path>`.

## perm_setting_codex
`writable_roots` of the project's `.codex/config.toml`

## perm_setting_claude_code
`permissions.additionalDirectories` of `.claude/settings.local.json`

## codex_perm_rules
- `.codex/rules/{file}` is not in the project: Codex may ask before the commands it lets through — commits, builds, test runs.

## codex_perm_rules_outdated
- `.codex/rules/{file}` differs from the installed Spine's: Codex may ask before the commands only the new version lets through.

## codex_perm_menu
- The question menu flag is not set: Spine's questions come as numbered text. Nothing stops.

## codex_perm_mcp
- The MCP server `{server}` has no approval mode in the config: Codex may ask before its calls, unless this session already approves them.

## perm_root_missing
- `{path}`: a folder Spine writes to — tasks, external packages or documentation. {setting} does not cover it: a write to it may stop on a question.

## codex_perm_root_unlisted
- `{path}`: a folder Spine writes to — tasks, external packages or documentation. `writable_roots` does not cover it, but this session can write there: nothing changes in this run; in a session started from another folder Codex may ask.

## codex_perm_root_stale
- `{path}` is in Spine's `writable_roots` but is no longer a folder Spine writes to — tasks, external packages or documentation. Nothing stops.

## estimation_run_forecast
Run forecast: {best}–{worst}, gates {gates}, confidence {confidence}.

## warn_walkthrough_stale
`Walkthrough.md` of {path} is older than the task's records ({files}). Refresh it with task-walkthrough → After Done, or ask to refresh the walkthrough.

## discuss_answer_hint
Answer in your own words: pick an option, propose another, or write "{defer_word}", "{skip_word}" or "{cancel_word}".{extra}

## discuss_defer_word
defer

## discuss_question_header
Question {n}/{total} — `{section}`: {id}

## discuss_finding_header
Finding {n}/{total} — {id}: {title}

## discuss_fix_skipped
Not discussed, a later stage closes them: {ids}.

## discuss_fix_confirm
Outcome by finding:
{outcomes}

The line for the round: `{line}`
Send "{confirm_word}" to take it, or send a line of your own.

## info_discuss_fix_dispatch
Outcome by finding:
{outcomes}

Starting the fix round.

## discuss_confirm_word
yes

## discuss_rest_word
the rest as recommended

## discuss_rest_hint
"{rest_word}" decides every finding left by the recommendation.

## explain_answer_hint
Answer with a button in the window below; in Other, your own answer or a question about this item.

## explain_own_option_desc
(my own option, not in the artifact)

## explain_finding_question
Finding {n}/{total} — {id}: {title}. What do we do with it?

## explain_fix_bare
Fix

## explain_fix_recommended
Fix the recommended way

## explain_leave
Leave as is

## explain_fix_confirm
Outcome by finding:
{outcomes}

The line for the round: `{line}`

## explain_fix_confirm_question
Send this line to the fix round?

## explain_fix_confirm_send
Send

## explain_fix_confirm_review
Go over the findings again

## estimation_row_question
Plan condition {n}/{total}: {condition}. Owner: {owner}. Next action: {evidence}

## estimation_row_accept
Accept (accepted)

## estimation_row_defer
Defer (deferred)

## info_gate_recorded
Recorded an owner gate: before a stage that does it, I will ask you separately — «{gate}».

## info_gate_dropped
Owner gate removed: «{gate}».

## gate_prompt
{stages} may need: {gates}. Why I think so: {reason}. Allow it for this run of these stages?

## gate_allow
Allow

## gate_stop
Stop before them

## stage_done_option_continue_gated
Go on to {stage} and allow: {gates}

## stage_done_gate_reason
Why I think the next stage needs it: {reason}

## info_gate_refused
{stage} was not dispatched: it needs «{gate}», which you did not allow. The gate stays; allow it next time, drop it, or type how to do without it.

## report_attachment_not_saved
Not saved with the task: {what}. The chat gave no path to the file, so Task.md only describes it. Send the path and I will copy it to Attachments/.

## report_attachment_copy_failed
Not saved with the task: {what}. The copy to Attachments/ failed: {reason}. Task.md keeps the original path. Fix the cause or send the file again and I will copy it.
