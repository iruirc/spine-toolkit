# task-history-clean — en

## error_explicit_only
A cleanup rewrites the history of the task repository, so it starts only from its own command: `/spine-toolkit:task-history-clean`.

## error_no_task_root
The task folder was not found: {reason}

## error_report_failed
The task repository could not be read: {reason}

Nothing was changed.

## report_summary
The task repository takes {git} in its `.git` folder. Its history holds big versions of files, 100 KB or more each, that can leave it: {total} in all. A version is one content of a file, so a file that was changed twice counts three times. The chosen tasks are those in `DONE/` and the ones you add.

| What | Versions | Size |
|---|---|---|
| Old versions, no longer in any branch | {gone_n} | {gone} |
| Files of the chosen tasks that a document links to or names | {linked_n} | {linked} |
| Other files of the chosen tasks | {unlinked_n} | {unlinked} |

The tasks that take the most:

| Task | Status | Can leave |
|---|---|---|
{rows}

What a cleanup changes:
- The files of the tasks stay on this disk, but no other copy of the repository will have them.
- The old versions stay in the backup only. It is made before the cleanup and lies beside the repository.
- Commits get new ids: {changed_all} of them if all the big files go, {changed_some} if those that documents name stay. The server already has {pushed_all} and {pushed_some} of these, as of the last `git fetch`: {fetched}.
- The documents name commits by id in {mentions} places. The ids that change are corrected there.

## row_outside
outside the task folders

## fetched_never
never

## report_signed
Signed commits: {commits}, signed tags: {tags}. A cleanup drops their signatures.

## report_kept
These big versions of files stay in git, {n} of them, {size} in all:
{files}

## kept_skipped
you asked to keep it

## kept_other_task
a task that is not chosen needs it

## kept_outside_tasks
it lies outside the task folders

## kept_other_branch
another branch has this version, or has something else in its place

## kept_name
its name holds characters that `.gitignore` cannot take

## report_files
{group}, the biggest first:
{files}

## group_gone
Old versions

## group_linked
Files of the chosen tasks that documents link to or name

## group_unlinked
Other files of the chosen tasks

## file_documents
named in: {documents}

## report_leftover
Work folders of earlier cleanups are still beside the task repository, and each takes disk space:
{folders}

## leftover_yes
a copy that was made and never used; the repository does not depend on it

## leftover_no
I cannot tell what it is good for. Look inside: `backup.git` there may be the only copy of an old history. If you do not need it, delete the folder by hand.

## auq_leftover
Delete the folder `{folder}`? Its cleanup changed nothing in the task repository. If that cleanup is running now, or waits for your answer in another session, keep it.

## auq_leftover_options
Delete it | Keep it

## report_leftover_deleted
The folder `{folder}` is deleted.

## report_refused
The cleanup cannot start yet. Settle this first:

{items}

Nothing was changed. When it is settled, run `/spine-toolkit:task-history-clean` again.

## refusal_not_known
Git gave no answer to one of the checks (`{code}`), and without it a cleanup is not safe. Settle what the error says. Details: {text}

## refuse_no_git
The tasks are not in git: their folder lies outside a repository, or git ignores it. There is no history to clean.

## refuse_unfinished
An earlier cleanup of this repository has begun and not ended. Do not start this command anew: finish that cleanup first.

```
{command}
```

If the command stops again, it says what to do. Until it ends, make no commits in the task repository and do not run `git pull`: both can bring the old history back. When it has ended, tell me: I will say how to take it back and what to send to the server. Details: {text}

## refuse_with_code
The tasks lie in the same repository as the project. This command cleans only a separate task repository, so that the history of the code stays as it is. Details: {text}

## refuse_dirty
Some changes are not committed. Commit them or take them back. Where git was told to ignore changes in a file, turn that off: `git update-index --no-assume-unchanged <file>`, and for the flag skip-worktree `git update-index --no-skip-worktree <file>`. Details: {text}

## refuse_worktree
The repository has more than one working copy. Clean it from the main one, and remove the others with `git worktree remove <folder>`. Details: {text}

## refuse_operation
A git operation is not finished. Finish it, or cancel it with `--abort`; a bisect ends with `git bisect reset`. Details: {text}

## refuse_detached
The repository is on no branch, or on one with no commits. Switch to a branch: `git switch <branch>`. Details: {text}

## refuse_locked
Another git command is at work in the repository. Wait until it ends. If none is running, delete the file `index.lock`. The exception is an earlier cleanup that did not finish: then leave the file alone and finish that cleanup. Details: {text}

## refuse_run_json
A task run has not ended. Continue that task to its end. If you gave the run up, delete its `Run.json`. Details: {text}

## refuse_refs
Git keeps more here than branches and tags, for example changes put aside with `git stash`. A cleanup would not carry that over. Commit what you need on a branch and delete the rest. `git stash list` shows what was put aside, and `git stash drop` deletes only the newest entry: repeat it for each, or delete them all with `git stash clear` once you have looked through them. Anything else goes with `git update-ref -d <name>`. Details: {text}

## refuse_incomplete
This copy of the repository is not whole. If it is only shallow, `git fetch --unshallow` completes it. If only a part of the files is checked out, `git sparse-checkout disable` brings the rest. Otherwise make a new full clone. Details: {text}

## refuse_remote_ahead
The server has commits that you do not have here. If you have cleaned this repository before and have not sent the result to the server yet, these are the old history: do not run `git pull`, send the new history instead. The commands for that are printed again by `{script} apply <folder>`, where the folder is the one beside the task repository whose name has `-history-` and the date of the cleanup in it.

If it was cleaned in another copy and sent to the server from there, do not run `git pull` either: clone this copy anew.

Otherwise a cleanup would lose these commits. Run `git pull` on that branch. If you have no such branch, create it: `git branch <branch> <server>/<branch>`. Details: {text}

## refuse_no_filter_repo
The program `git-filter-repo`, which rewrites the history, is not installed. Install it, for example with `brew install git-filter-repo`. Details: {text}

## refuse_space
There is not enough free disk space. A cleanup needs three times the size of the `.git` folder, for the backup and the new copy. Details: {text}

## refuse_work_folder
The backup is made beside the task repository, and that place does not fit: the folder cannot be written, or it lies in another git repository. Allow writing there, or move the task repository to another place. Details: {text}

## refuse_nothing
There is nothing to clean: no big file can leave the history. Nothing was changed.

## auq_choice
Which big files should leave the history? The old versions go either way. You can also answer in your own words: which file, folder or task to keep in git, which unfinished task to add, or ask for the full list.

## auq_choice_options
All big files (recommended) | Only those no document names | Cancel

## error_skip_unknown
Your choice was not applied: {reason}

## report_cancelled
The cleanup is cancelled. Nothing was changed.

## auq_sessions
Something changed here less than 30 minutes ago: {tasks}. Are all other sessions and programs that work with these tasks closed? If one of them writes during the cleanup, the cleanup has to start over.

## auq_sessions_options
Yes, all closed | Cancel

## info_preparing
I am making a backup and a cleaned copy, and checking the copy commit by commit. This can take several minutes. Until the cleanup ends, change nothing in the task repository.

## prepare_failed
The cleaned copy could not be made: {reason}

The task repository was not changed.

## auq_confirm
The copy is made and checked. Put the new history in place of the old one?

- Size: {before} now, {after} after.
- Commits that get a new id: {changed}, {pushed} of them already on the server.
- Versions of files that will be left in the backup only: {backup_only}.
- Backup: `{backup}`

Make no commits in the task repository until the cleanup ends. Nothing is sent to the server: you do that yourself afterwards.

## auq_confirm_options
Rewrite the history | Cancel

## report_discarded
The backup and the cleaned copy are deleted. The task repository is as it was.

## discard_failed
The work folder `{work}` was not deleted: {reason}

## apply_refused
The history was not replaced, and the task repository is as it was. The reason:

{reason}

When it is settled, run `/spine-toolkit:task-history-clean` again.

## apply_unfinished
The new history is moving in, but the cleanup has not ended. It stopped at this step: {step}.

{reason}

Until it ends:
- Make no commits in the task repository, except one that the reason above asks for: a commit that is made and then dropped is lost for good.
- Do not run `git pull`: it brings the old history back.
- Do not start `/spine-toolkit:task-history-clean` anew: this cleanup has to end first.
- Do not delete, move or rename `{work}`: the only copy of the old history is there.

When the reason is settled, tell me and I will go on from this step. You can also run it yourself:

```
{command}
```

If you would rather go back, the commands below do that now too, as long as you have made no commits since the cleanup began.

## step_transfer
replacing the history

## step_hold
hiding from git the files that stay on the disk only

## step_mentions
correcting the commit ids in the documents

## step_commit
committing the corrected documents

## step_free
deleting the old history from the repository

## step_finish
the final check of the repository

## report_done
The history is cleaned: the `.git` folder took {before} and now takes {after}.

- The big files of the tasks are where they were on this disk, but git does not see them any more. `git clean -f` with `-x` or `-X` added deletes them without a question.
- The backup takes {backup_size}: `{backup}`. It is never deleted automatically. Delete the folder `{work}` yourself when you are sure that you do not need the old history.

## report_mentions
Commit ids corrected in the documents: {mentions}, in {files} files.

## report_taken_back
This cleanup was taken back: the old history is in the repository again. There is nothing to finish, and nothing to send to the server.

The work folder `{work}` is no longer needed for that. Commits made after the cleanup are in `after-cleanup.git` there, if you moved the `.git` folder to it. Look inside, and delete the folder by hand when you need nothing from it.

To clean the history anew, run `/spine-toolkit:task-history-clean`.

## report_rerun_failed
The cleanup itself has ended, and this run changed nothing. It could not print the result again: {reason}

## report_commit
The corrected documents are in the commit `{commit}`.

## report_notes
The cleanup also reported:
{lines}

## report_left
Not all of the space is free: {n} old versions are still in the repository. One of these holds them:
- A pack in `.git/objects/pack` with a `.keep` file beside it. Delete the `.keep` file if you do not need it.
- A stash made during the cleanup. Look at it with `git stash list`, and drop it when you do not need it.
- A record of a server's branch that has changed since the copy was made. It is renewed when you send the new history.
- A branch, a tag or a commit made during the cleanup. Do not delete it if it holds new work: the old versions then simply stay.

Once nothing holds them, free the space with `git gc --prune=now` in the task repository. It also deletes for good what git keeps so that you can undo things, such as commits you have dropped.

## report_restore
You can take the cleanup back until you send the new history to the server:

```
mv {top}/.git {work}/after-cleanup.git
cp -Rp {work}/backup.git {top}/.git
git -C {top} config core.bare false
```

The repository is then as it was before the cleanup. Commits made after it stay only in `after-cleanup.git`, and the documents and `.gitignore` files that it changed show up as uncommitted changes.

## report_push_warnings
The server still has the old history. What to keep in mind:
- Do not run `git pull` or `git fetch` in the task repository before you send the new history: they bring the old one back.
- Clone every other copy of the repository anew. A push from an old copy brings the old history back to the server.
- The server may keep the old data for some time, so the size there does not fall at once.

## report_push
Send the new history to the server:

```
cd {top}
{commands}
```

A command with `--force-with-lease` overwrites the branch only if nobody has sent anything there since your last `git fetch`.

## report_push_behind
The server's branch `{branch}` (`{remote}`) has commits that your branch here lacks, so there is no command for it: sending it would delete them on the server. They are in another local branch or under a tag. Merge that into `{branch}`, and tell me. I will then give you the command.

## report_push_tags
Some tags now point to other commits. See which of them the server has:

```
cd {top}
git ls-remote --tags {remote}
```

Overwrite those there, and leave out of the command any that the list does not show:

```
git push --force {remote} {tags}
```

## report_push_other
These branches are on the server only, and they go on holding the old history there: {branches}. As of the last `git fetch`, your local branches and tags have all their commits. If nobody needs these branches, delete them on the server.
