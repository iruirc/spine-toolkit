"""What stops `task-history.sh` from rewriting a task repository, and who has worked in it lately. Nothing here writes
into the repository or takes a lock in it. Standard library only."""
import os
import shutil

from history_select import (Failed, asked, folder_bytes, repository_above, selection, task_folders, task_of)
from task_git import LOG_CONFIG, files_below, git, is_repo, nfc, quoted

RECENT = 30 * 60  # seconds
SHOWN = 10
OWN_REFS = ("refs/heads/", "refs/tags/", "refs/remotes/", "refs/spine-history/")
# What git keeps in its folder while a command waits for the owner.
OPERATIONS = (("MERGE_HEAD", "merge"), ("rebase-merge", "rebase"), ("rebase-apply", "rebase or am"),
              ("CHERRY_PICK_HEAD", "cherry-pick"), ("REVERT_HEAD", "revert"),
              ("sequencer", "cherry-pick or revert of several commits"), ("BISECT_LOG", "bisect"))
# Those of them that are refs: a repository that keeps its refs in a reftable has no file for them.
OPERATION_REFS = ("MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD")
# Neither starts the file monitor of the owner's config nor writes the index.
QUIET = ("-c", "core.fsmonitor=false", "--no-optional-locks")


def shown(names):
    """The first SHOWN of names, and how many more there are."""
    more = len(names) - SHOWN
    return ", ".join(quoted(n) for n in names[:SHOWN]) + (" and %d more" % more if more > 0 else "")


def own_git_dir(repo):
    """The folder with HEAD and the index of this work tree; of a linked one it is not repo.git_dir."""
    return os.fsdecode(asked(repo.top, "rev-parse", "--absolute-git-dir")).rstrip("\n")


def setting(repo, *args):
    """What `git config` prints for args, "" when it is not set."""
    run = git("-C", repo.top, "config", *args)
    if run.returncode not in (0, 1):
        raise Failed("git config failed in %s: %s" % (repo.top, run.stderr.decode("utf-8", "replace").strip()))
    return os.fsdecode(run.stdout).strip()


# Each check gives the text of its refusal, or None. An answer git does not give raises Failed.

def with_code(repo):
    run = git("-C", repo.project, "rev-parse", "--git-common-dir")
    if run.returncode != 0:
        if repository_above(repo.project):
            raise Failed("git does not read the repository of the project: "
                         + run.stderr.decode("utf-8", "replace").strip())
        return None
    common = os.path.join(repo.project, os.fsdecode(run.stdout).rstrip("\n"))
    if os.path.samefile(common, repo.git_dir):
        return "the project config lies in the same repository as the tasks: %s" % quoted(repo.top)
    return None


def dirty(repo):
    # What a submodule holds is not of this repository; the commit it is at is.
    out = asked(repo.top, *QUIET, "status", "--porcelain", "-z", "--no-renames",
                "--untracked-files=all", "--ignore-submodules=dirty")
    paths = [os.fsdecode(entry[3:]) for entry in out.split(b"\0") if entry]
    found = ["%d not committed: %s" % (len(paths), shown(paths))] if paths else []
    # Status says nothing about these, changed or not.
    entries = [os.fsdecode(entry) for entry in asked(repo.top, *QUIET, "ls-files", "-v", "-z").split(b"\0")]
    hidden = [entry[2:] for entry in entries if entry and (entry[0].islower() or entry[0] == "S")]
    if hidden:
        found.append("%d whose changes git does not show, flagged assume-unchanged or skip-worktree: %s"
                     % (len(hidden), shown(hidden)))
    return "; ".join(found) or None


def worktree(repo):
    if os.path.isfile(os.path.join(repo.top, ".git")):
        return "the .git of %s is a file: its repository lies in %s" % (quoted(repo.top), quoted(repo.git_dir))
    out = os.fsdecode(asked(repo.top, "worktree", "list", "--porcelain"))
    # The first one is the main working copy, this one.
    others = [line[len("worktree "):] for line in out.split("\n") if line.startswith("worktree ")][1:]
    return "other working copies, see git worktree: %s" % shown(others) if others else None


def operation(repo):
    folder = own_git_dir(repo)
    there = {entry for entry, _name in OPERATIONS if os.path.lexists(os.path.join(folder, entry))}
    for ref in OPERATION_REFS:
        run = git("-C", repo.top, "rev-parse", "--verify", "-q", ref)
        if run.returncode not in (0, 1):
            raise Failed("git rev-parse failed: " + run.stderr.decode("utf-8", "replace").strip())
        if run.returncode == 0:
            there.add(ref)
    found = [name for entry, name in OPERATIONS if entry in there]
    return "not finished: %s" % ", ".join(found) if found else None


def detached(repo):
    run = git("-C", repo.top, "symbolic-ref", "-q", "HEAD")
    if run.returncode not in (0, 1):
        raise Failed("git symbolic-ref failed: " + run.stderr.decode("utf-8", "replace").strip())
    branch = os.fsdecode(run.stdout).rstrip("\n")
    if not branch.startswith("refs/heads/"):
        return "HEAD is on no branch"
    if git("-C", repo.top, "rev-parse", "--verify", "-q", "HEAD").returncode != 0:
        return "HEAD is on a branch with no commit: %s" % quoted(branch[len("refs/heads/"):])
    return None


def locked(repo):
    lock = os.path.join(own_git_dir(repo), "index.lock")
    return "another git command holds %s, or one that was cut off left it" % quoted(lock) \
        if os.path.lexists(lock) else None


def run_json(repo):
    runs = [nfc(os.path.relpath(p, repo.top)) for p in files_below(os.path.join(repo.top, repo.tasks))
            if os.path.basename(p) == "Run.json"]
    return "a run has not ended: %s" % shown(runs) if runs else None


def refs(repo):
    names = os.fsdecode(asked(repo.top, "for-each-ref", "--format=%(refname)")).split("\n")
    other = [n for n in names if n and not n.startswith(OWN_REFS)]
    return "refs that are no branch and no tag: %s" % shown(other) if other else None


def incomplete(repo):
    found = []
    if asked(repo.top, "rev-parse", "--is-shallow-repository").strip() == b"true":
        found.append("shallow")
    promisors = setting(repo, "--type=bool", "--get-regexp", r"^remote\..*\.promisor$").split("\n")
    if setting(repo, "--get", "extensions.partialClone") or any(line.endswith(" true") for line in promisors):
        found.append("partial")
    if setting(repo, "--type=bool", "--get", "core.sparseCheckout") == "true":
        found.append("sparse")
    try:
        with open(os.path.join(repo.git_dir, "objects", "info", "alternates"), "rb") as fh:
            if fh.read().strip():
                found.append("objects of another repository, in objects/info/alternates")
    except FileNotFoundError:
        pass
    return "not a whole copy: %s" % ", ".join(found) if found else None


def remote_ahead(repo):
    ahead = set(asked(repo.top, "rev-list", "--remotes", "--not", "--branches", "--tags").decode("ascii").split())
    if not ahead:
        return None
    # A ref that reaches such a commit is at one: all that a local commit reaches is local.
    lines = os.fsdecode(asked(repo.top, "for-each-ref", "--format=%(objectname) %(symref) %(refname)",
                              "refs/remotes/")).split("\n")
    names = [name for tip, symref, name in (line.split(" ", 2) for line in lines if line)
             if tip in ahead and not symref]
    return "%d commits that no local branch or tag has: %s" % (len(ahead), shown(names))


def no_filter_repo(repo):
    return None if shutil.which("git-filter-repo") else (
        "git-filter-repo is not in PATH; install it with `brew install git-filter-repo`, "
        "`pip install git-filter-repo` or the package manager of the system")


def space(repo):
    need = 3 * folder_bytes(repo.git_dir)
    free = shutil.disk_usage(os.path.dirname(repo.top)).free
    return "%d bytes are free, %d are needed" % (free, need) if free < need else None


def work_folder(repo):
    above = os.path.dirname(repo.top)
    if git("-C", above, "rev-parse", "--git-dir").returncode == 0 or repository_above(above):
        return "%s lies in another git repository" % quoted(above)
    return None if os.access(above, os.W_OK | os.X_OK) else "%s cannot be written" % quoted(above)


CHECKS = {
    "with-code": with_code,
    "dirty": dirty,
    "worktree": worktree,
    "operation": operation,
    "detached": detached,
    "locked": locked,
    "run-json": run_json,
    "refs": refs,
    "incomplete": incomplete,
    "remote-ahead": remote_ahead,
    "no-filter-repo": no_filter_repo,
    "space": space,
    "work-folder": work_folder,
}
CODES = ("no-git", *CHECKS, "nothing")


def refusals(repo, leave_out=()):
    """[(code, text)] of all that stops a cleanup, but for "nothing", which nothing_chosen gives; the codes of
    leave_out are not looked at. A check that gets no answer refuses with its own code: it did not pass."""
    if not repo.top:
        return [("no-git", "no commit takes the task root: it lies outside git, or git ignores it whole")]
    found = []
    for code, check in CHECKS.items():
        if code in leave_out:
            continue
        try:
            text = check(repo)
        except Exception as e:
            said = str(e) if isinstance(e, (Failed, OSError)) else "%s: %s" % (type(e).__name__, e)
            text = "not known: %s" % " ".join(said.split())
        if text:
            found.append((code, text))
    return found


def nothing_chosen(groups, linked):
    """[] when a cleanup with this answer about the linked files has a version to take, else its refusal."""
    return [] if selection(groups, linked) else [("nothing", "no big version may leave git")]


def fresh_commits(repo, since):
    """[the paths it changed] for each commit of any branch made at since or later. All dates are looked at: a commit
    with an old one may come after it."""
    stamps = [line.split() for line in asked(repo.top, "rev-list", "--branches", "--timestamp").splitlines()]
    fresh = [commit for at, commit in stamps if int(at) >= since]
    if not fresh:
        return []
    out = asked(repo.top, *LOG_CONFIG, "log", "--no-walk", "--stdin", "-m", "--root", "--raw", "--no-renames",
                "--format=tformat:commit %H", "-z", stdin=b"".join(c + b"\n" for c in fresh))
    touched, commit, tokens = {}, None, iter(out.split(b"\0"))  # commit -> its paths; a merge comes once per parent
    for token in tokens:
        head = token.strip(b"\n")
        if head.startswith(b"commit "):
            commit = touched.setdefault(head, set())
        elif head:
            commit.add(nfc(os.fsdecode(next(tokens))))
    return list(touched.values())


def disk_files(repo, since):
    """(the files in the task root, those changed at since or later, whether all of it could be read), paths from top.
    Enters no link and no repository, as files_below, and goes on past a folder that it cannot list."""
    files, fresh, lost = [], set(), []
    for here, folders, names in os.walk(os.path.join(repo.top, repo.tasks), onerror=lost.append):
        links = [f for f in folders if os.path.islink(os.path.join(here, f))]
        folders[:] = [f for f in folders if not is_repo(os.path.join(here, f))]
        for name in names + links:
            path = nfc(os.path.relpath(os.path.join(here, name), repo.top))
            files.append(path)
            try:
                if name != ".DS_Store" and os.lstat(os.path.join(here, name)).st_mtime >= since:
                    fresh.add(path)
            except OSError as e:
                lost.append(e)
    return files, fresh, not lost


def recent(repo, now):
    """The names of the task folders with a commit of any branch, or a file on the disk, from the last RECENT seconds
    before now, in order; "." for a change outside every task, and for what could not be read: it may have changed."""
    since = int(now - RECENT)
    files, changed, whole = disk_files(repo, since)
    outside = not whole
    # A task may have moved since the commit, or not be in git yet.
    paths = list(files)
    try:
        for touched in fresh_commits(repo, since):
            changed |= touched
            outside = outside or not touched  # an empty commit
        paths += [path for _commit, _blob, path in repo.history.entries]
    except Failed:
        outside = True
    folders = task_folders(repo, paths)
    tasks = {os.path.basename(task_of(path, folders) or ".") for path in changed}
    return sorted(tasks | {"."} if outside else tasks)
