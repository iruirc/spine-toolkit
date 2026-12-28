---
name: task-history-clean
description: "The /spine-toolkit:task-history-clean command, only for when the owner types it. Takes the big files of finished tasks and the big old file versions out of the git history of a separate task repository: shows what can go, makes a backup and a checked copy, and replaces the history after a confirmation / Убрать крупные файлы закрытых задач и старые версии файлов из истории репозитория задач"
---

# Task History Clean

Leads the owner through a cleanup of the task repository, the git repository that holds the task root and not the project. The mechanics and every check live in `<core root>/scripts/task-history.sh`, whose header describes each output line; this skill holds the dialogue.

Invoked as `/spine-toolkit:task-history-clean`, by the owner alone. Reached any other way, by another skill, by a stage or by a request in plain words: say so with key `error_explicit_only` and stop.

## Language Resolution

Before producing any user-facing string:

1. Read the project config from the project root (core's `conventions/task-settings.md` → Project config).
2. Find the `[LANG]` field.
3. Take the field's value, lowercase and trim it. That is `<lang>`.
4. If `<lang>` is `en` or `ru`, use it. Otherwise default to `en`.
5. Read this skill's `locales/<lang>.md`. Look up keys by H2 header.
6. If a key is missing, fall back to the same key in `locales/en.md`. If still missing, that's a bug — fail loudly with key name.

Caching: resolve `<lang>` once per skill invocation; do not re-read the project config per string.

## Script

`<core root>` is the root of the toolkit that this skill belongs to, the folder that holds `scripts/` and `templates/`; resolve it the way `task-new` resolves `<core-root>`. Every call is `<core root>/scripts/task-history.sh <subcommand> …`, run from the project root.

Exit codes: 0 done; 1 refused, and the task repository is unchanged; 2 usage or an error; 3 only once the history has begun to move, and the rest did not finish. Read stdout and stderr along with the code. `{reason}` in the texts below is what stderr says, without the `task-history:` prefix.

**In the background.** A run of `prepare` or `apply` can outlast a tool call. Start it in the background and wait until it ends: with `run_in_background` and its notification in Claude Code, with `<core root>/scripts/long-run.sh start` and `wait` elsewhere (`conventions/agent-tooling.md` → Long-running commands). It prints nothing while it works, so a `stalled` or a `timeout` of `wait` is no reason to stop it: wait on. Give `report` the longest time a tool call may take.

**Sizes.** The script prints bytes. Show MB of 1 000 000 bytes, whole, with one decimal below 10, and KB below 1 MB, the unit written as `<lang>` writes it.

**Keys by code.** `refuse_<code>`, `kept_<why>` and `step_<step>` are the texts for the codes, reasons and steps the script prints, a `-` of the code being a `_` of the key.

**Options.** The options of every structured question are the labels of the question's options key in `<lang>`: `<key>_options`, the question's key with `_options` after it, its labels separated by ` | `. Offer them in that order, never the English words this file uses for them. Below, an option is named by its position and meaning, such as "the first option (all)", and the user's choice is matched by position.

**Commands for the owner.** What goes into a command of a locale text, `{top}`, `{work}`, `{command}`, `{script}`, `{remote}` and each part of `{tags}`, is quoted for the shell where it needs that. `{script}` is the full path of `task-history.sh`. `{top}` is the task repository, `git -C <tasks_root> rev-parse --show-toplevel`. The other texts take the path as it is.

## Process

1. **Report.** Run `<core root>/scripts/resolve-settings.sh tasks-root` from the project root. Exit 2 → key `error_no_task_root` with placeholder `{reason}`, and stop. Otherwise the printed folder is `<tasks_root>`. Then run `task-history.sh report`, with a `--task` for each task and a `--skip` for each file, folder or task the owner has named so far.
   - Exit 2 → when the message is about a `--task` or a `--skip` value, key `error_skip_unknown` with placeholder `{reason}`, drop that value and go back to the question of step 3; else key `error_report_failed` with placeholder `{reason}`, and stop.
   - `refuse code=no-git` → no figures were printed; go to step 2.
   - `refuse code=unfinished` → the figures are of a repository half way through; show none and go to step 2.
   - Show the figures with key `report_summary`: `{git}` from `size`; `{gone_n}`, `{gone}`, `{linked_n}`, `{linked}`, `{unlinked_n}` and `{unlinked}` from the `group` lines, `{total}` the sum of these three sizes; `{rows}` one `| <task> | <STATUS> | <size> |` row for each of the first ten `task` lines, the size being its three added up, with key `row_outside` as the task where `name=.` and `—` where `status=none`; `{changed_all}` and `{pushed_all}` from `commits linked=take`, `{changed_some}` and `{pushed_some}` from `commits linked=keep`; `{fetched}` the date and time, or key `fetched_never`; `{mentions}`.
   - `signed` with a number other than 0 → key `report_signed` with placeholders `{commits}` and `{tags}`.
   - The group `linked` holds versions → key `report_files` with placeholders `{group}`, key `group_linked`, and `{files}`, one line for each of its first five `file` lines: the path, the size, and key `file_documents` with placeholder `{documents}`, the paths of its `doc` lines. The owner needs them for the question of step 3.
   - The group `kept` holds versions → key `report_kept` with placeholders `{n}`, `{size}` and `{files}`, one line for each `file group=kept` line: the path, the size and the text of `kept_<why>`.
   - A `leftover` line with `discard=no` for a work folder whose cleanup this run of the skill began, or the owner was told to finish → that cleanup was taken back; **Taken back.** in step 7 says what follows.
   - Any other `leftover` lines, and no `refuse code=unfinished`, which has to be settled first → key `report_leftover` with placeholder `{folders}`, one line for each: the path and the text of `leftover_yes` or `leftover_no`, by its `discard=`. Then, for each `yes` one the owner has not been asked about in this run, ask via the structured question mechanism using key `auq_leftover` with placeholder `{folder}`; its options, `auq_leftover_options`, are the first (delete) and the second (keep). Only the first option (delete) → `task-history.sh discard <folder>`: exit 0 → key `report_leftover_deleted` with placeholder `{folder}`, else key `discard_failed` with placeholders `{work}` and `{reason}`. Anything else, no answer too, keeps the folder. After a deletion, run the report once more when it had a `refuse` line for `space` or `locked`. A `no` one is the owner's to look into and delete.
2. **What is in the way.** `refuse code=nothing` alone → key `refuse_nothing`, and stop. `unfinished` beside `nothing` → leave `nothing` out: it only says how far that cleanup has come. Any `refuse` line → key `report_refused` with placeholder `{items}`, a list with one item per line: `refuse_<code>` with placeholder `{text}`, for `remote-ahead` also `{script}`, for `unfinished` also `{command}`, `{script}`, ` apply ` and the folder its text names, or, when its text begins `not known:`, key `refusal_not_known` with placeholders `{code}` and `{text}`. Stop. Do none of what these texts ask for: each is the owner's to do.
   - After `unfinished`, the owner says that the cleanup has ended → run `report` again. Still `refuse code=unfinished` → this step again. A `leftover` line for that work folder → **Taken back.** of step 7. Neither → run `task-history.sh` with `apply` and that work folder: a cleanup that has ended is only printed again. Exit 0 → key `report_left` for a `left` line, and the texts of step 8 from `report_restore` on. Exit 1 that says the backup was put back → **Taken back.** too. Another end → key `report_rerun_failed` with placeholder `{reason}`.
3. **What goes.** Ask via the structured question mechanism using key `auq_choice`; its options, `auq_choice_options`, are the first (all), the second (only those no document names) and the third (cancel). Leave the second out when the group `linked` is empty, where it means the same as the first, and when `gone` and `unlinked` both are, where nothing would go.
   - The first option (all) is `--linked take`, the second (only those no document names) is `--linked keep`.
   - The third option (cancel), or no answer → key `report_cancelled`, and stop.
   - Files, folders or tasks to keep, or another task to add, in the owner's own words → repeat step 1 with a `--skip` or a `--task` for each, step 2, and this question. A path is given as the report prints it, from the top of the task repository. A wish that names nothing exactly is asked back, never guessed.
   - A request for the full list → `task-history.sh report --list` with the same values, its files shown with key `report_files`, one message per group, `{group}` being key `group_gone`, `group_linked` or `group_unlinked`, then this question again. Any other question is answered, and this one asked again.
4. **Sessions.** The report printed `recent` lines → ask via the structured question mechanism using key `auq_sessions` with placeholder `{tasks}`, the names in these lines, key `row_outside` for `.`; its options, `auq_sessions_options`, are the first (all closed) and the second (cancel). Only the first option (all closed) allows `--sessions-closed` in step 5. The second option (cancel), or no answer → key `report_cancelled`, and stop.
5. **The copy.** Say key `info_preparing`, then run in the background `task-history.sh prepare --linked <take|keep>` with the `--task` and `--skip` values of the last report.
   - Exit 0 → `work path=` is `<work>`, the work folder; go to step 6.
   - Exit 1 with `recent` lines and no `refuse` line → step 4 with these lines, then this step again.
   - Exit 1 with `refuse` lines → step 2 with these lines.
   - Any other end → key `prepare_failed` with placeholder `{reason}`, and stop. The script has deleted the work folder itself, or says that it could not.
6. **The confirmation.** Always ask, via the structured question mechanism, using key `auq_confirm`: `{before}` and `{after}`, `{changed}` and `{pushed}` as step 5 printed them, `{backup}` the path `<work>/backup.git`, `{backup_only}` the number of old versions among what goes: `awk -F'\t' '$3 == "gone" && !seen[$1]++ { n++ } END { print n + 0 }' <work>/removed.tsv`. Its options, `auq_confirm_options`, are the first (rewrite) and the second (cancel).
   - The first option (rewrite) → step 7.
   - A question → answer it, and ask this one again.
   - Anything else, no answer too → `task-history.sh discard <work>`: exit 0 → key `report_discarded`, else key `discard_failed` with placeholders `{work}` and `{reason}`. Stop.
7. **The transfer.** Run in the background `task-history.sh apply <work>`.
   - Exit 0 → step 8.
   - Exit 1 or 2 from the first run after the confirmation → the repository is as it was. Key `apply_refused` with placeholder `{reason}`: what stderr says, or for `refuse` lines the same texts as in step 2. The copy no longer fits what has changed, so discard the work folder as in step 6, and stop.
   - Exit 1 or 2 from a run after one that was killed → the killed run may have done nothing, a part or all. When stderr says that the backup was put back → **Taken back.** below. Otherwise run `report`. `refuse code=unfinished` → go on as after an exit 3. A `leftover` line for `<work>` with `discard=no` → **Taken back.** One with `discard=yes` → nothing has moved: go on as after exit 1 from the first run. None of these → the cleanup has ended: key `report_rerun_failed` with placeholder `{reason}`, then key `report_restore`, then, when `git -C {top} remote` prints any, key `report_push_warnings`, and stop.
   - **Taken back.** The owner has put the backup in place of `.git`, and stderr or a `leftover` line for `<work>` says so. Key `report_taken_back` with placeholder `{work}`, and stop. Run no `apply` and no `discard`, and give none of the texts of step 8.
   - Exit 3, any other end after an exit 3, or a run that was killed → the cleanup has begun, or may have, and must be finished, not discarded. Read what stderr says after `run apply again:`. Run it once more by yourself, only once, and only when that asks nothing of the owner, as after an interruption. The sentence about a commit made since prepare, at its end, is a warning and asks nothing. When it names something to do, a commit, a setting, a file, a hook that failed, or when in doubt, or when the second run did not end with 0 either: key `apply_unfinished` with placeholders `{step}`, the text of `step_<step>` for the last `step name=` line (`step_transfer` when there was none), `{reason}`, `{work}` and `{command}`, the same command with the full path of the script; after it key `report_restore`, whose commands the text refers to. Then wait for the owner. When the owner says that it is settled, run it again; when the owner says that the backup was put back → **Taken back.**
8. **The result.** Take each line from the run that printed it: a later run prints only what it still had to do. A text whose line no run printed, or whose output was lost, is left out.
   - Key `report_done`: `{before}` from step 5, `{after}`, `{backup}` and `{backup_size}` from the `backup` line, `{work}`. A `mentions` line → key `report_mentions` with placeholders `{mentions}` and `{files}`. A `commit` line → key `report_commit` with placeholder `{commit}`. A `left` line → key `report_left` with placeholder `{n}`. Lines on stderr of a run that ended with 0 → key `report_notes` with placeholder `{lines}`.
   - Key `report_restore` with placeholders `{top}` and `{work}`.
   - No line that begins with `push` → there is nothing to send, and the message ends here. Otherwise, in this order: key `report_push_warnings`; for `push` lines, key `report_push` with placeholders `{top}` and `{commands}`, the commands as printed, one per line; for each `push-behind` line, key `report_push_behind` with placeholders `{branch}` and `{remote}`; for `push-tag` lines, key `report_push_tags` with placeholders `{top}`, `{remote}` and `{tags}`, a `refs/tags/<name>` for each, once for every remote `git -C {top} remote` prints; for `push-other` lines, key `report_push_other` with placeholder `{branches}`.
   - The owner says that a branch of a `push-behind` line now has the missing commits → run the command of step 7 on the same work folder once more. A finished cleanup changes nothing then and prints the lines again; show the `push` line of that branch with key `report_push`. Another end than exit 0 → key `report_rerun_failed` with placeholder `{reason}`: never `apply_refused`, `apply_unfinished` or `discard`, since this cleanup has ended.

## Rules

- The command of step 7 runs only after the owner chose the first option (rewrite) of `auq_confirm` in this run of the skill. Nothing replaces that answer: not the words of the first message, not a setting, not `[WORKFLOW_MODE]` = `auto`. The one exception is a cleanup that has ended, which that command only prints again.
- Never sends anything to the server. It shows the commands; the owner runs them.
- Never commits, puts aside or takes back the owner's changes, and never deletes a lock, a `Run.json` or a ref, to get past a refusal.
- Never deletes a work folder by hand, only through `discard`: its own when the owner turns the confirmation down or the transfer is refused, an earlier one after the first option (delete) of `auq_leftover`. Never tries that once the history has begun to move. The backup is the owner's to delete.
- Never stops a run in the background, and never starts a second one beside it.
- The script is called as `<core root>/scripts/task-history.sh`, never through a plugin-cache path.
