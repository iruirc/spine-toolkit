#!/usr/bin/env bash
# Takes the big files of closed tasks, and the big file versions that are long gone, out of the history of a task
# repository, so that a clone gets small again. The files of the tasks stay on this disk. [TASK_SIZE] stops the growth;
# this makes what is already committed smaller.
#
# Usage: scripts/task-history.sh report [--task <id>]… [--skip <path or task>]… [--list]
#          Reads only, and goes on whatever is in the way of a cleanup. Says what that is, and what the task repository
#          of the project in the current folder could lose. A version is one content of a file, whatever paths it has
#          lain under; a big one takes 100 000 bytes or more in git, and never was a .md file, kept.txt or .gitignore.
#          Every version is in one group:
#          gone      at the tip of no branch, whatever task it was of: after a cleanup only the backup holds it.
#          linked    files of the chosen tasks that a document names: one of the task, its epic or a step as `linked`
#                    of task-size.sh, any other .md file at HEAD by the task folder's name, a `/` and the file's path
#                    from there, or its name with no whitespace and no `)` before it.
#          unlinked  the other files of the chosen tasks.
#          kept      what stays in git, and why: `skipped`; `other-task`, a task not chosen has it at HEAD;
#                    `outside-tasks`, a path at HEAD in no task folder; `other-branch`, the tip of another branch has it
#                    where HEAD does not, so the disk does not hold that file, or has something else at its path, above
#                    or below it, in any case of the letters: a checkout of that branch would write over the hidden file;
#                    `name`, a control character or bytes that are not UTF-8, which no .gitignore line could hide.
#          Chosen are the tasks directly in DONE/, their steps too, and each --task, an id as task-dir.sh takes it.
#          --skip keeps files in git, gone ones too: with a `/` a file or a folder, its path from the top of the task
#          repository; without one a task, by the name of its folder or the id before its first `-`. It counts for
#          every path a version has had. A path that is a task folder or lies in one counts under every status folder
#          the task has been in: `--skip tasks/DONE/041-a` also keeps a gone version of tasks/ACTIVE/041-a/old.png. A
#          value that names nothing in the history is an error.
#          Prints, in this order:
#          `refuse code=<code> text=<what is in the way>` for each thing prepare would refuse for, and
#          `recent task=<folder>` for each task it would ask about, as under prepare. No line follows `code=no-git`.
#          `leftover path=<folder> discard=<yes|no>` for each work folder beside the task repository, named after it,
#          that no apply goes on with and that is not of a cleanup that has ended. yes: the history has not begun to move
#          with it, and discard takes it. no: its state cannot be read, it holds something else too, or the backup was
#          put back in place of .git. A prepare that is at work makes one too.
#          `size git=<bytes>`: the .git folder.
#          `group name=<gone|linked|unlinked|kept> versions=<n> bytes=<bytes>`: the four, sizes as git stores them.
#          `task name=<folder> status=<STATUS> gone=<bytes> linked=<bytes> unlinked=<bytes>`: the same by task, the
#          biggest first; `name=. status=none` for gone versions of no task folder, `status=none` also for a task
#          directly in the task root.
#          `file group=<name> bytes=<bytes> [why=<reason>] path=<path>`: the ten biggest of each group, with --list all.
#          A version with several paths has one line; the path of a gone one is its last. After a linked one,
#          `doc of=<path> path=<document>` for each document that names it.
#          `commits linked=<take|keep> changed=<n> pushed=<n>`: how many commits get another id when the linked files go
#          (take) or stay (keep), and how many of them the server has, as far as this repository knows.
#          `signed commits=<n> tags=<n>`: the signatures a cleanup drops.
#          `fetched at=<ISO time|never>`: the last git fetch.
#          `mentions n=<n>`: the places in .md files that name one commit of this repository, by 7 to 40 digits.
#          Paths are from the top of the task repository; one with a control character or bytes that are not UTF-8 is
#          in git's quotes.
#          `refuse code=nothing text=<…>`: the last line, when no version may go, linked or not.
#        scripts/task-history.sh prepare --linked take|keep [--task <id>]… [--skip <path or task>]… [--sessions-closed]
#          Makes a backup and a rewritten copy in a new work folder beside the task repository, checks the copy commit
#          by commit, and says what it saves. The task repository stays as it is, and after a refusal, an error or an
#          interruption no work folder is left. In it, `<name of the task repository>-history-<YYYY-MM-DD-HHMM>`:
#          backup.git      the .git folder as it was, hooks and settings too; only core.bare and core.worktree differ,
#                          and spine-history of an earlier cleanup is left out.
#          rewritten.git   the branches and the tags without the versions that go. Every commit is there, one that held
#                          nothing else too, with its author, dates and message; an id of a commit in a message is
#                          the new one, unless that commit was written later. Signatures are gone.
#          commit-map.tsv  `<old id>\t<new id>` for every commit.
#          removed.tsv     `<id>\t<bytes>\t<gone|linked|unlinked>\t<path>` for every path of every version that goes.
#          state           what apply needs to know.
#          Prints `work path=<folder>`; `before bytes=<n>` and `after bytes=<n>`, the .git folder and the rewritten one;
#          `commits changed=<n> pushed=<n>`, those with another id and how many of them the server has, as far as this
#          repository knows; `removed versions=<n> bytes=<n>`, sizes as git stores them.
#          --linked, needed, says whether the linked files go (take) or stay in git (keep); --task and --skip are those
#          of report.
#          Refuses, exit 1, with a `refuse code=<code> text=<what is in the way>` line for each of these:
#          no-git          no commit takes the task root: it is outside git, or ignored whole. No other is looked for.
#          unfinished      a work folder beside the task repository whose apply has begun to move the history and has not
#                          ended, the backup not being put back since: run apply with it. dirty, locked, refs and
#                          remote-ahead are then not told, since such a cleanup causes them itself.
#          with-code       the project config lies in the task repository.
#          dirty           changes not committed, new files too, and files flagged assume-unchanged or skip-worktree,
#                          changed or not: git does not show their changes.
#          worktree        another working copy of the repository, or its .git is a file.
#          operation       a merge, rebase, cherry-pick, revert or bisect not finished.
#          detached        HEAD is on no branch, or on one with no commit.
#          locked          an index.lock.
#          run-json        a Run.json in the task root: a run has not ended.
#          refs            a ref other than a branch, a tag and a remote-tracking one: a stash, notes, a replacement.
#          incomplete      a shallow, partial or sparse copy, or one that borrows objects of another.
#          remote-ahead    a remote-tracking ref has a commit that no local branch or tag has.
#          no-filter-repo  git-filter-repo is not in PATH.
#          space           less is free on the disk than three times the .git folder.
#          work-folder     the folder above the task repository cannot be written, or lies in another git repository.
#          nothing         no version may go.
#          A check git gives no answer to refuses with its code too, its text beginning `not known:`.
#          Also refuses, with a `recent task=<folder>` line for each, when a commit of any branch or a file in the task
#          root is less than 30 minutes old: somebody may be at work on that task. `.` is a change outside every
#          task, or a folder or a history that cannot be read.
#          --sessions-closed says that nobody is, and leaves out these lines and no other.
#          All but `space` is looked at again when the backup is made; a commit made meanwhile is a refusal too.
#          A damaged object, one that no commit reaches too, is exit 2: git fsck has to pass before anything is moved.
#        scripts/task-history.sh apply <work folder>
#          Moves the rewritten history into the task repository: all branches and tags in one transaction, and the
#          index with them. The files on the disk stay as they are, and task-size.sh hold hides those that left git, so
#          that no commit takes them again; one that is gone from the disk is named on stderr. May be run from any
#          folder. While it moves the history it holds index.lock, so nobody can commit. Then, in this order:
#          mentions  In the .md files in git a word of 7 to 40 digits that begins the id of just one old commit gets the
#                    new id, cut to the same length, or longer when another object begins like that.
#          commit    One commit, `docs: point task documents at the rewritten history`, of those files and of each
#                    .gitignore in git that got lines; none when nothing changed. The hooks of the repository run, and
#                    whatever else is staged stays staged.
#          free      When backup.git passes a full git fsck and still has all that goes, it deletes the remote-tracking
#                    refs, ORIG_HEAD, FETCH_HEAD and the reflogs of HEAD, the branches and the tags, and runs git gc
#                    --prune=now. A ref made since the move stays, a stash too, and so does a remote-tracking ref that
#                    has changed since prepare. A commit made since prepare and dropped, by a reset or an amend, is in
#                    no backup, and goes.
#          finish    Checks the repository with git fsck and deletes rewritten.git. The rest of the work folder stays.
#          Prints `mentions replaced=<n> files=<n>`; `commit id=<id>`, when there is one; `after bytes=<n>`, the .git
#          folder now; `left versions=<n>`, only when versions that had to go are still in git: a pack with a .keep,
#          a ref made since, or a new commit holds them; `backup path=<backup.git> bytes=<n>`. With a remote also:
#          `push branch=<name> command=<command>` for each branch that is here and, as far as this repository knows, on
#          the server, and differs; run in the task repository, the command overwrites it there unless somebody has
#          pushed since, or is a plain git push when the history of the branch has not changed.
#          `push-behind branch=<name> remote=<remote>` instead, when the branch here lacks a commit the server had: to
#          push it would take that commit away there.
#          `push-tag name=<tag>` for each tag with another id than before; `push-other ref=<remote>/<branch>` for each
#          branch that only the server has. A second run prints only what it still had to do; one after the end
#          changes nothing, and prints the lines from `after` on again.
#          Refuses, exit 1, when anything changed since prepare: a branch, a tag or another ref, HEAD, or one of the
#          `refuse` lines of prepare, all but no-filter-repo, space and nothing; also when a hook of the
#          repository turns the transaction down, or another apply or discard is at work with the folder.
#          Once the history has moved, whatever stops it is exit 3, with the line `step name=<step>` and the reason on
#          stderr. Run it again then: it goes on where it stopped. So it does after it was killed. If that was while
#          the history moved, index.lock stays and git refuses to commit: do not delete it, apply knows its own. Then
#          refs/spine-history/moved is there too, until the transfer has ended. From before the move until the cleanup
#          has ended the file spine-history in the .git folder names the work folder. When it is gone, the backup was put
#          back in place of .git: apply then refuses, exit 1, and changes nothing. A branch or a tag that got commits on
#          the old history meanwhile, a new one there, what was staged meanwhile, a file that is in git again, and a
#          document or a .gitignore to commit that the owner has changed too are named, with what to do about them.
#        scripts/task-history.sh discard <work folder>
#          Deletes a work folder of prepare, the backup too, and what an apply that was cut off early left in the task
#          repository, its index.lock too; any other lock stays. Once apply has begun to move the history it refuses,
#          exit 1. Nothing is deleted and it is exit 2 when the folder was moved or renamed, its state is not whole, or
#          it holds anything else than the above; a .DS_Store goes with it.
# No subcommand uses the network or pushes.
# Exit: 0: done. 1: refused, the reason is named and the task repository is unchanged. 2: usage, no project config, a
#       task or a --skip value that names nothing, a git command that failed, a copy that did not pass its check, an
#       interruption, or any other error. 3: only from apply: the history was moved and the rest did not finish.
set -uo pipefail

exec python3 - "$(cd -- "$(dirname -- "$0")" && pwd)/$(basename -- "$0")" "$@" <<'PY'
import contextlib, datetime, os, sys, time

SCRIPT = sys.argv[1]
ARGS = sys.argv[2:]
SHOWN = 10


def usage_text():
    """The header's usage: from the `# Usage:` line to the end of the `# Exit:` block, without the `#`."""
    out, exit_seen = [], False
    with open(SCRIPT, encoding="utf-8") as fh:
        for line in fh:
            line = line.rstrip("\n")
            if not out and not line.startswith("# Usage:"):
                continue
            if exit_seen and not line.startswith("#  "):
                break
            exit_seen = exit_seen or line.startswith("# Exit:")
            out.append(line[2:])
    return "\n".join(out)


def stop(code, msg):
    print("task-history: %s" % msg, file=sys.stderr)
    sys.exit(code)


def usage(msg):
    stop(2, "%s\n%s" % (msg, usage_text()))


sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(os.path.dirname(SCRIPT), "lib"))
try:
    import history_apply as applying
    import history_prepare as preparing
    import history_select as history
    from task_git import quoted
except Exception as e:
    stop(2, "a module in scripts/lib cannot be loaded: %s: %s" % (type(e).__name__, e))


def options(args, valued, flags):
    """{option: its values, or True or False for a flag} of a subcommand that takes nothing else."""
    given = {**{o: [] for o in valued}, **{o: False for o in flags}}
    while args:
        a = args.pop(0)
        if a in flags:
            given[a] = True
        elif a in valued:
            if not args:
                usage(a + " needs a value")
            given[a].append(args.pop(0))
        else:
            usage("%s takes no %s" % (cmd, a))
    return given


def print_files(groups, name, whole):
    """Prints the file lines of one group, and after each the documents that name the file."""
    versions = getattr(groups, name)
    for version in versions if whole else versions[:SHOWN]:
        why, path = groups.why.get(version.id, ("", min(version.current) if version.current else version.last))
        print("file group=%s bytes=%d %spath=%s"
              % (name, version.size, "why=%s " % why if why else "", quoted(path)))
        for doc in groups.docs.get(version.id, ()):
            print("doc of=%s path=%s" % (quoted(path), quoted(doc)))


def fetched(repo):
    """The time of the last git fetch in this repository, or "never"."""
    try:
        at = os.stat(os.path.join(repo.git_dir, "FETCH_HEAD")).st_mtime
    except FileNotFoundError:
        return "never"
    return datetime.datetime.fromtimestamp(at).astimezone().isoformat(timespec="seconds")


def print_refusals(found):
    for code, text in found:
        print("refuse code=%s text=%s" % (code, text))
    return bool(found)


def print_recent(repo):
    tasks = preparing.recent(repo, time.time())
    for task in tasks:
        print("recent task=%s" % quoted(task))
    return bool(tasks)


def report(args):
    given = options(args, ("--task", "--skip"), ("--list",))
    repo = history.open_repo(os.getcwd())
    # First, so that they are printed even when git cannot read the history of such a repository.
    print_refusals(preparing.refusals(repo))
    if not repo.top:
        return 0
    print_recent(repo)
    # When it cannot be told, the check for "unfinished" has said so.
    with contextlib.suppress(history.Failed, OSError):
        for work, goes in preparing.leftovers(repo):
            print("leftover path=%s discard=%s" % (quoted(work), "yes" if goes else "no"))
    groups = history.group(repo, history.read_versions(repo), given["--task"], given["--skip"])
    names = ("gone", "linked", "unlinked", "kept")
    print("size git=%d" % history.folder_bytes(repo.git_dir))
    for name in names:
        versions = getattr(groups, name)
        print("group name=%s versions=%d bytes=%d" % (name, len(versions), sum(v.size for v in versions)))
    for task, status, sizes in history.task_sizes(repo, groups):
        print("task name=%s status=%s gone=%d linked=%d unlinked=%d"
              % (quoted(task), quoted(status), sizes["gone"], sizes["linked"], sizes["unlinked"]))
    for name in names:
        print_files(groups, name, given["--list"])
    signed = history.signed_commits(repo)
    for linked in ("take", "keep"):
        print("commits linked=%s changed=%d pushed=%d"
              % (linked, *history.changed_commits(repo, history.selection(groups, linked), signed)))
    print("signed commits=%d tags=%d" % (len(signed), history.signed_tags(repo)))
    print("fetched at=%s" % fetched(repo))
    commits = sorted(repo.history.parents)
    print("mentions n=%d" % sum(1 for _path, text in repo.documents for _m in history.mentions(text, commits)))
    print_refusals(preparing.nothing_chosen(groups, "take"))
    return 0


def prepare(args):
    given = options(args, ("--linked", "--task", "--skip"), ("--sessions-closed",))
    if given["--linked"] not in (["take"], ["keep"]):
        usage("prepare needs --linked take or --linked keep, once")
    repo = history.open_repo(os.getcwd())
    refused = print_refusals(preparing.refusals(repo))
    if not repo.top:
        return 1
    # Before the history is read, so that a commit made while it is read is seen as a change.
    before = preparing.snapshot(repo.top)
    if not given["--sessions-closed"]:
        refused |= print_recent(repo)
    groups = history.group(repo, history.read_versions(repo), given["--task"], given["--skip"])
    refused |= print_refusals(preparing.nothing_chosen(groups, given["--linked"][0]))
    if refused:
        return 1
    try:
        with preparing.new_work_folder(repo) as work:
            made = preparing.build(repo, work, before, groups, given["--linked"][0])
            print("work path=%s" % quoted(work))
            print("before bytes=%d\nafter bytes=%d" % (made.before, made.after))
            print("commits changed=%d pushed=%d" % (made.changed, made.pushed))
            print("removed versions=%d bytes=%d" % (made.versions, made.bytes))
            sys.stdout.flush()
    except preparing.InTheWay as e:
        print_refusals(e.found)
        return 1
    return 0


def apply(args):
    if len(args) != 1 or args[0].startswith("-"):
        usage("apply needs one work folder")
    try:
        code = applying.apply(args[0])
        if code == 3:
            os._exit(3)  # all is printed; a reader that went away must not make it another code
        return code
    except preparing.InTheWay as e:
        print_refusals(e.found)
        return 1


def discard(args):
    if len(args) != 1 or args[0].startswith("-"):
        usage("discard needs one work folder")
    preparing.discard(args[0])
    return 0


COMMANDS = {"report": report, "prepare": prepare, "apply": apply, "discard": discard}
cmd = ARGS[0] if ARGS else ""
if cmd not in COMMANDS:
    usage("unknown subcommand " + cmd if cmd else "a subcommand is needed")
try:
    code = COMMANDS[cmd](ARGS[1:])
    sys.stdout.flush()
except history.Refused as e:
    stop(1, e)
except (history.Failed, OSError) as e:
    stop(2, e)
except KeyboardInterrupt:
    stop(2, "%s: interrupted" % cmd)
except Exception as e:
    # Python's own exit 1 would read as a refusal.
    stop(2, "%s: unexpected %s: %s" % (cmd, type(e).__name__, e))
sys.exit(code)
PY
