"""What stops `task-history.sh` from rewriting a task repository, who has worked in it lately, and the work folder: the
backup, the rewritten copy and its check. Nothing here writes into the repository or takes a lock in it, but for
drop_transfer, which deletes there what apply had made for itself. Standard library only."""
import bisect
import contextlib
import fcntl
import hashlib
import json
import os
import re
import shutil
import signal
import stat
import subprocess
import time
from dataclasses import dataclass

from history_select import (COMMIT_WORD, Failed, Refused, asked, folder_bytes, objects, repository_above, selection,
                            task_folders, task_of)
from task_git import LOG_CONFIG, SUBMODULE, files_below, git, is_repo, nfc, quoted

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
STATE_VERSION = 1
# What a work folder may hold, in the order discard deletes it; .DS_Store is the Finder's.
WORK_FOLDERS = ("rewritten.git", "backup.git")
# The index apply builds, and git's lock on it.
STAGED = ("new-index", "new-index.lock")
WORK_ENTRIES = (*WORK_FOLDERS, "commit-map.tsv", "removed.tsv", *STAGED, "state.tmp", ".DS_Store", "state")
# For what is no business of the owner's hooks.
NO_HOOKS = ("-c", "core.hooksPath=" + os.devnull)
# In the repository while a transfer has begun and not ended: made in one transaction with the moved refs.
MARK = "refs/spine-history/moved"
# In the git folder from before the history begins to move until the cleanup has ended: the name of the work folder and
# the id in its state. No backup has it, so a repository without it was put back.
RECORD = "spine-history"
INTERRUPTS = (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)
# What follows the name of the task repository in that of a work folder.
WORK_NAME = r"-history-\d{4}-\d{2}-\d{2}-\d{4}(-\d+)?"
# Run by git-filter-repo for each commit, in rewritten.git. Its own --strip-blobs-with-ids only passes over the change
# that brings such a version, so the file would stay with what it held before; here the file goes.
STRIP = """
if 'CHOSEN' not in globals():
    with open(os.path.join('..', 'removed.tsv'), 'rb') as fh:
        globals()['CHOSEN'] = {line.split(b'\\t')[0] for line in fh}
commit.file_changes = [FileChange(b'D', c.filename) if c.type == b'M' and c.blob_id in CHOSEN else c
                       for c in commit.file_changes]
"""
# The last setting wins, so no setting of the repository hides a ref from the clone.
UPLOAD_PACK = "git -c 'transfer.hideRefs=!refs/' upload-pack"
# git-filter-repo drops the signatures. mergetag is the signed tag a commit merged.
SIGNATURES = (b"gpgsig", b"gpgsig-sha256", b"mergetag")
SIGNATURE = re.compile(rb"-----BEGIN (PGP SIGNATURE|PGP MESSAGE|SSH SIGNATURE|SIGNED MESSAGE)-----")
TREE = b"40000"
BAD_FORM = re.compile(rb"notice: |(error|warning) in [a-z]+ [0-9a-f]+: \w+: ")


def shown(names):
    """The first SHOWN of names, and how many more there are."""
    more = len(names) - SHOWN
    return ", ".join(quoted(n) for n in names[:SHOWN]) + (" and %d more" % more if more > 0 else "")


def own_git_dir(top):
    """The folder with HEAD and the index of the work tree top; of a linked one it is not that of the objects."""
    return os.fsdecode(asked(top, "rev-parse", "--absolute-git-dir")).rstrip("\n")


def setting(repo, *args):
    """What `git config` prints for args, "" when it is not set."""
    run = git("-C", repo.top, "config", *args)
    if run.returncode not in (0, 1):
        raise Failed("git config failed in %s: %s" % (repo.top, run.stderr.decode("utf-8", "replace").strip()))
    return os.fsdecode(run.stdout).strip()


# Each check gives the text of its refusal, or None. An answer git does not give raises Failed.

def work_folders(repo):
    """(path, its state, None when that cannot be read) of each work folder beside the repository that is named after it
    and is not one of another repository."""
    above, base = os.path.split(repo.top)
    for name in sorted(os.listdir(above)):
        work = os.path.join(above, name)
        if not re.fullmatch(re.escape(nfc(base)) + WORK_NAME, nfc(name)) or not os.path.isdir(work):
            continue
        try:
            state = load_state(work)
            ours = os.path.samefile(state["top"], repo.top)
        except (Failed, OSError):
            yield work, None
            continue
        if ours:
            yield work, state


def begun(repo, state):
    """Whether the history has begun to move by the state of a work folder, the names being those of apply's steps."""
    return "transfer" in state["done"] or has_moved(repo.top, state)


def put_back(repo, state):
    """Whether the owner has put the backup in place of .git since the history began to move, or was about to, and
    before the cleanup had ended."""
    return state["moving"] is not None and "finish" not in state["done"] and not own_record(repo.top, state)


def unfinished(repo):
    begun_with = [work for work, state in work_folders(repo)
                  if state and "finish" not in state["done"] and begun(repo, state) and not put_back(repo, state)]
    return "a cleanup has begun and not ended, its work folder: %s" % shown(begun_with) if begun_with else None


def leftovers(repo):
    """[(path, whether discard would take it)] of the work folders that no apply has to go on with and that are not of a
    cleanup that has ended."""
    found = []
    for work, state in work_folders(repo):
        if state is None:
            found.append((work, False))
        elif "finish" not in state["done"]:
            if put_back(repo, state):
                found.append((work, False))
            elif not begun(repo, state):
                found.append((work, not foreign_entries(work)))
    return found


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


def not_committed(repo):
    """(the paths with changes no commit has, new files too, {path: its flags} of those whose changes git does not
    show)."""
    # What a submodule holds is not of this repository; the commit it is at is.
    out = asked(repo.top, *QUIET, "status", "--porcelain", "-z", "--no-renames",
                "--untracked-files=all", "--ignore-submodules=dirty")
    paths = [os.fsdecode(entry[3:]) for entry in out.split(b"\0") if entry]
    # Status says nothing about these, changed or not.
    entries = [os.fsdecode(entry) for entry in asked(repo.top, *QUIET, "ls-files", "-v", "-z").split(b"\0")]
    flags = {entry[2:]: [flag for flag, there in (("assume-unchanged", entry[0].islower()),
                                                  ("skip-worktree", entry[0] in "Ss")) if there]
             for entry in entries if entry}
    return paths, {path: there for path, there in flags.items() if there}


def dirty(repo):
    paths, hidden = not_committed(repo)
    found = ["%d not committed: %s" % (len(paths), shown(paths))] if paths else []
    if hidden:
        found.append("%d whose changes git does not show, flagged assume-unchanged or skip-worktree: %s"
                     % (len(hidden), shown(list(hidden))))
    return "; ".join(found) or None


def worktree(repo):
    if os.path.isfile(os.path.join(repo.top, ".git")):
        return "the .git of %s is a file: its repository lies in %s" % (quoted(repo.top), quoted(repo.git_dir))
    out = os.fsdecode(asked(repo.top, "worktree", "list", "--porcelain"))
    # The first one is the main working copy, this one.
    others = [line[len("worktree "):] for line in out.split("\n") if line.startswith("worktree ")][1:]
    return "other working copies, see git worktree: %s" % shown(others) if others else None


def operation(repo):
    folder = own_git_dir(repo.top)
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
    lock = os.path.join(own_git_dir(repo.top), "index.lock")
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
    "unfinished": unfinished,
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
# What a cleanup that has not ended leaves in the repository looks like these.
OF_UNFINISHED = ("dirty", "locked", "refs", "remote-ahead")


def refusals(repo, leave_out=()):
    """[(code, text)] of all that stops a cleanup, but for "nothing", which nothing_chosen gives; the codes of
    leave_out are not looked at, nor are those of OF_UNFINISHED once "unfinished" is found. A check that gets no answer
    refuses with its own code: it did not pass."""
    if not repo.top:
        return [("no-git", "no commit takes the task root: it lies outside git, or git ignores it whole")]
    found, begun = [], False
    for code, check in CHECKS.items():
        if code in leave_out or begun and code in OF_UNFINISHED:
            continue
        try:
            text = check(repo)
            begun = begun or code == "unfinished" and bool(text)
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


class InTheWay(Refused):
    """A refusal that came up after the first look, the backup or the lock being made; found is what refusals gives."""
    def __init__(self, found):
        super().__init__("; ".join("%s: %s" % refusal for refusal in found))
        self.found = found


def alone():
    """The environment for git and git-filter-repo in the copies: none of the owner's settings and variables of git
    counts there, so that no hook runs and nothing changes what is written."""
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_") or k == "GIT_EXEC_PATH"}
    return {**env, "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": os.devnull, "GIT_NO_LAZY_FETCH": "1"}


def refs_of(folder, *prefixes, env=None):
    """{ref: id} of the repository in folder, all or those below prefixes."""
    out = os.fsdecode(asked(folder, "for-each-ref", "--format=%(objectname) %(refname)", *prefixes, env=env))
    return {name: at for at, name in (line.split(" ", 1) for line in out.split("\n") if line)}


def snapshot(folder, env=None):
    """(the ref HEAD stands for, "" when it is on no branch, {ref: id}) of the repository in folder."""
    head = git("-C", folder, "symbolic-ref", "-q", "HEAD", env=env)
    return os.fsdecode(head.stdout).rstrip("\n"), refs_of(folder, env=env)


def remove(folder):
    """Deletes folder; False when some of it stays. What was started in it may still write for a moment."""
    for _try in range(30):
        shutil.rmtree(folder, ignore_errors=True)
        if not os.path.lexists(folder):
            return True
        time.sleep(0.1)
    return False


@contextlib.contextmanager
def interruptible():
    """SIGINT, SIGTERM and SIGHUP come as KeyboardInterrupt; gives those that do. One that is ignored, as SIGHUP is
    under nohup, stays so; a shell's background job ignores SIGINT."""
    def interrupted(_number, _frame):
        raise KeyboardInterrupt
    before = {s: signal.signal(s, interrupted) for s in INTERRUPTS if signal.getsignal(s) != signal.SIG_IGN}
    try:
        yield tuple(before)
    finally:
        for s, handler in before.items():
            signal.signal(s, handler)


@contextlib.contextmanager
def new_work_folder(repo):
    """Makes the work folder beside the task repository and gives its path. Any exception, and SIGINT, SIGTERM and
    SIGHUP, which come as KeyboardInterrupt, delete it."""
    name = "%s-history-%s" % (repo.top, time.strftime("%Y-%m-%d-%H%M"))
    work, n = None, 1
    with interruptible() as signals:
        try:
            while not work:
                path = name if n == 1 else "%s-%d" % (name, n)
                n += 1
                with contextlib.suppress(FileExistsError):
                    os.mkdir(path)
                    work = path
            yield work
        except BaseException as e:
            for s in signals:
                signal.signal(s, signal.SIG_IGN)
            if work and not remove(work):
                raise Failed("%s; %s could not be deleted whole" % (e or type(e).__name__, quoted(work))) from e
            raise


@dataclass
class Made:
    """What the rewriting saves and changes."""
    before: int    # bytes of the .git folder
    after: int     # bytes of rewritten.git
    changed: int   # commits with another id
    pushed: int    # those of them a remote-tracking ref reaches
    versions: int
    bytes: int     # of the versions, as git stores them


def build(repo, work, before, groups, linked):
    """Fills the work folder and gives the Made; before is the snapshot taken before the history was read."""
    backup = os.path.join(work, "backup.git")
    copy = os.path.join(work, "rewritten.git")
    chosen = selection(groups, linked)
    ids = {version.id for version in chosen}
    size = folder_bytes(repo.git_dir)
    check_taggers(repo, before[1])
    back_up(repo, backup, before)
    with open(os.path.join(work, "removed.tsv"), "w", encoding="utf-8", newline="\n") as fh:
        for name in ("gone", "linked", "unlinked"):
            for version in getattr(groups, name):
                for path in sorted(version.paths) if version.id in ids else ():
                    fh.write("%s\t%d\t%s\t%s\n" % (version.id, version.size, name, quoted(path)))
    commit_map = rewrite(backup, copy)
    verify(backup, copy, commit_map, ids)
    with open(os.path.join(work, "commit-map.tsv"), "w", encoding="ascii", newline="\n") as fh:
        fh.writelines("%s\t%s\n" % pair for pair in commit_map.items())
    save_state(work, {
        "version": STATE_VERSION, "id": os.urandom(16).hex(), "top": repo.top, "project": repo.project,
        "head": before[0], "refs": before[1], "hold": sorted({path for version in chosen for path in version.current}),
        "lock": None, "moving": None, "written": {}, "commit_base": None, "committing": [],
        "commit": None, "done": []})
    changed = {old for old, new in commit_map.items() if old != new}
    pushed = asked(backup, "rev-list", "--remotes", env=alone()).decode("ascii").split()
    return Made(size, folder_bytes(copy), len(changed), len(changed.intersection(pushed)),
                len(chosen), sum(version.size for version in chosen))


def check_taggers(repo, refs):
    """Raises Failed for an annotated tag with no tagger: git-filter-repo would make one up."""
    tags = {at: name for name, at in refs.items() if name.startswith("refs/tags/")}
    while tags:
        below = {}
        for found, kind, content in objects(repo.top, tags):
            if kind == "tag":
                headers = dict(parsed(content)[0])
                if b"tagger" not in headers:
                    raise Failed("%s is an annotated tag with no tagger, and git-filter-repo would make one up; "
                                 "tag that commit anew or delete the tag" % quoted(tags[found]))
                below[headers[b"object"].decode("ascii")] = tags[found]
        tags = below


def back_up(repo, backup, before):
    """Copies the .git folder to backup, whole and sound, or raises: Refused when the repository is not as it was
    before, InTheWay when a check of refusals does not pass any more."""
    def special(folder, names):
        """The sockets and pipes, such as that of git's file monitor: they hold nothing and cannot be copied. The record
        of an earlier cleanup is not of the history."""
        modes = {n: os.lstat(os.path.join(folder, n)).st_mode for n in names if os.path.lexists(os.path.join(folder, n))}
        records = {RECORD, RECORD + ".tmp"} if folder == repo.git_dir else ()
        return [n for n, m in modes.items()
                if n in records or not (stat.S_ISREG(m) or stat.S_ISDIR(m) or stat.S_ISLNK(m))]
    try:
        shutil.copytree(repo.git_dir, backup, symlinks=True, ignore=special)
    except shutil.Error as e:
        raise Failed("%s was not copied whole: %s"
                     % (quoted(repo.git_dir), "; ".join(str(why) for _from, _to, why in e.args[0][:3])))
    # Such a file would be one with the repository's: what is written there would be written here too.
    inside = os.path.realpath(backup) + os.sep
    for here, folders, names in os.walk(backup):
        for path in (os.path.join(here, name) for name in folders + names):
            rel = os.path.relpath(path, backup)
            if (os.path.islink(path) and not os.path.realpath(path).startswith(inside)
                    and rel.split(os.sep)[0] not in ("hooks", "info")):
                raise Failed("%s in the .git folder is a link to somewhere else, so no copy of it is whole" % quoted(rel))
    for name, keys in (("config", ("core.worktree",)), ("config.worktree", ("core.worktree", "core.bare"))):
        for key in keys if os.path.exists(os.path.join(backup, name)) else ():
            run = git("config", "--file", os.path.join(backup, name), "--unset-all", key, env=alone())
            if run.returncode not in (0, 5):  # 5: it is not set
                raise Failed("git config failed: " + run.stderr.decode("utf-8", "replace").strip())
    asked(backup, "config", "--file", "config", "--replace-all", "core.bare", "true", env=alone())
    if snapshot(repo.top) != before or snapshot(backup, alone()) != before:
        raise Refused("a branch, a tag or another ref changed while the backup was made; run prepare again")
    # The copy has taken its part of the space that was needed.
    found = refusals(repo, leave_out=("space",))
    if found:
        raise InTheWay(found)
    # As apply looks at it before it destroys the old history: what would stop it there has to stop here.
    try:
        check_contents(backup)
    except Failed:
        try:
            check_contents(repo.git_dir)
        except Failed as e:
            raise Failed("the repository %s itself is damaged, and has to be repaired first: %s"
                         % (quoted(repo.top), e))
        raise


def last_lines(*outputs):
    """The end of what a command printed, as one line."""
    lines = b"\n".join(outputs).decode("utf-8", "replace").splitlines()
    return "; ".join([line.strip() for line in lines if line.strip()][-3:])


def check_contents(folder):
    """As check_sound, and every object holds what its id says. One that is only badly formed, as an old git may have
    left it, passes: a copy of it is whole."""
    run = git("-C", folder, "fsck", "--no-dangling", "--no-progress", env={**alone(), "LC_ALL": "C"})
    said = b"\n".join((run.stdout, run.stderr)).splitlines()
    # 1 is an object with an error; the form of one is told with a name for what is wrong.
    if run.returncode != 0 and not (run.returncode == 1 and all(BAD_FORM.match(line) for line in said if line)):
        raise Failed("git fsck does not pass in %s: %s"
                     % (quoted(folder), last_lines(*(line for line in said if not BAD_FORM.match(line)))))


def check_sound(folder, env=None):
    run = git("-C", folder, "fsck", "--connectivity-only", "--no-dangling", env=env or alone())
    if run.returncode != 0:
        raise Failed("git fsck does not pass in %s: %s" % (quoted(folder), last_lines(run.stdout, run.stderr)))


def rewrite(backup, copy):
    """Clones backup to copy, takes the versions named in removed.tsv beside it out of its branches and tags, and gives
    {old commit: new commit}."""
    run = git("clone", "--quiet", "--mirror", "--no-local", "--template=", "--upload-pack", UPLOAD_PACK, backup, copy,
              env=alone())
    if run.returncode != 0:
        raise Failed("git clone failed: %s" % last_lines(run.stderr))
    asked(copy, "config", "--remove-section", "remote.origin", env=alone())
    # git-filter-repo would make a local branch of each remote-tracking one. A local ref reaches all their commits.
    other = refs_of(copy, "refs/remotes/", "refs/spine-history/", env=alone())
    asked(copy, "update-ref", "--no-deref", "--stdin", env=alone(),
          stdin=b"".join(b"delete %s\n" % os.fsencode(name) for name in other))
    # A session of its own, so that git-filter-repo and all it has started can be stopped at once.
    run = subprocess.Popen(["git-filter-repo", "--force", "--commit-callback", STRIP, "--prune-empty", "never",
                            "--prune-degenerate", "never", "--preserve-commit-encoding"], cwd=copy, env=alone(),
                           stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                           start_new_session=True)
    try:
        said = run.communicate()[1]
    except BaseException:
        with contextlib.suppress(ProcessLookupError):
            os.killpg(run.pid, signal.SIGKILL)
        run.wait()
        raise
    if run.returncode != 0:
        raise Failed("git-filter-repo failed: %s" % (last_lines(said) or "exit %d" % run.returncode))
    notes = os.path.join(copy, "filter-repo")
    try:
        with open(os.path.join(notes, "commit-map"), encoding="ascii", errors="replace") as fh:
            pairs = [line.split() for line in list(fh)[1:]]  # the first line names the columns
    except FileNotFoundError:
        raise Failed("git-filter-repo left no list of the commits it wrote")
    commit_map = dict(pairs)
    if len(commit_map) != len(pairs):
        raise Failed("git-filter-repo wrote a commit twice")
    shutil.rmtree(notes)
    return commit_map


def verify(old_dir, new_dir, commit_map, chosen_ids):
    """Raises Failed with the first difference between the branches and tags of two repositories that is not the
    versions chosen_ids being gone; commit_map is {old commit: new commit}."""
    chosen = frozenset(chosen_ids)
    old_refs, new_refs = (refs_of(d, "refs/heads/", "refs/tags/", env=alone()) for d in (old_dir, new_dir))
    if old_refs.keys() != new_refs.keys():
        raise Failed("the copy has other branches or tags: %s" % shown(sorted(old_refs.keys() ^ new_refs.keys())))
    check_trees(old_dir, new_dir, check_commits(old_dir, new_dir, commit_map), chosen)
    check_refs(old_dir, new_dir, {(old_refs[name], new_refs[name]): name for name in old_refs}, commit_map)
    out = asked(new_dir, "cat-file", "--batch-check", env=alone(),
                stdin="".join(i + "\n" for i in sorted(chosen)).encode()).decode("ascii")
    left = [line.split(" ")[0] for line in out.splitlines() if not line.endswith(" missing")]
    if left:
        raise Failed("the copy still holds a version that had to go: %s" % shown(left))
    # Equal trees are not opened above; one that held a version that is gone would be broken.
    check_sound(new_dir)


def whole(folder, ids):
    """{id: (kind, bytes)} of ids; one the repository does not hold raises Failed."""
    ids = set(ids)
    found = {name: (kind, content) for name, kind, content in objects(folder, ids, env=alone())}
    if len(found) != len(ids):
        raise Failed("%s lacks %s" % (quoted(folder), shown(sorted(ids - found.keys()))))
    return found


def parsed(content):
    """([(name, value) of each header but the signatures], the message) of a commit or a tag."""
    head, _blank, message = content.partition(b"\n\n")
    headers = []
    for line in head.rstrip(b"\n").split(b"\n"):
        name, _space, value = line.partition(b" ")
        if name or not headers:
            headers.append((name, value))
        else:  # more of the one above
            headers[-1] = (headers[-1][0], headers[-1][1] + b"\n" + value)
    return [h for h in headers if h[0] not in SIGNATURES], message


def check_commits(old_dir, new_dir, commit_map):
    """Compares all of the commits but their files, and gives {(old tree, new tree): an old commit with that pair}."""
    for folder, named in ((old_dir, commit_map), (new_dir, set(commit_map.values()))):
        commits = set(asked(folder, "rev-list", "--branches", "--tags", env=alone()).decode("ascii").split())
        if commits != set(named):
            raise Failed("the list of rewritten commits is not that of %s: %s"
                         % (quoted(folder), shown(sorted(commits.symmetric_difference(named)))))
    if len(set(commit_map.values())) != len(commit_map):
        raise Failed("two commits became one: nothing but the versions that go told them apart")
    old, new = whole(old_dir, commit_map), whole(new_dir, commit_map.values())
    ids, trees = sorted(commit_map), {}
    for commit, successor in commit_map.items():
        was, message = parsed(old[commit][1])
        now, new_message = parsed(new[successor][1])
        rest = []
        for headers in was, now:
            rest.append([h for h in headers if h[0] not in (b"tree", b"parent")])
        parents = [commit_map.get(value.decode("ascii")) for name, value in was if name == b"parent"]
        if parents != [value.decode("ascii") for name, value in now if name == b"parent"]:
            raise Failed("commit %s has other parents in the copy" % commit)
        if rest[0] != rest[1]:
            raise Failed("commit %s differs in the copy: %s" % (commit, " and ".join(sorted(
                {name.decode("utf-8", "replace") for name, _value in set(rest[0]) ^ set(rest[1])})) or "header order"))
        if not same_message(message, new_message, commit_map, ids):
            raise Failed("commit %s has another message in the copy" % commit)
        trees.setdefault((dict(was)[b"tree"].decode("ascii"), dict(now)[b"tree"].decode("ascii")), commit)
    return trees


def same_message(old, new, commit_map, ids):
    """True when new is old with ids of commits replaced by as many digits of the new ones; ids is commit_map's old
    ones, sorted. An id may also have stayed: git-filter-repo knows only the commits it wrote before this one."""
    if len(old) != len(new):
        return False
    at = 0
    for match in COMMIT_WORD.finditer(old):
        if old[at:match.start()] != new[at:match.start()]:
            return False
        at = match.end()
        word, now = match.group().decode("ascii"), new[match.start():at].decode("ascii", "replace")
        if word != now:
            n = bisect.bisect_left(ids, word)
            while n < len(ids) and ids[n].startswith(word) and not commit_map[ids[n]].startswith(now):
                n += 1
            if n == len(ids) or not ids[n].startswith(word):
                return False
    return old[at:] == new[at:]


def entries(content, width):
    """{name: (mode, id)} of a tree, whose ids take width bytes."""
    found, at = {}, 0
    while at < len(content):
        space = content.index(b" ", at)
        end = content.index(b"\0", space)
        found[content[space + 1:end]] = (content[at:space].lstrip(b"0"), content[end + 1:end + 1 + width].hex())
        at = end + 1 + width
    return found


def check_trees(old_dir, new_dir, pairs, chosen):
    """Compares the files of the commits, each pair of trees once: pairs is {(old tree, new tree): a commit}."""
    submodule = SUBMODULE.encode()
    level = {pair: (commit, "") for pair, commit in pairs.items() if pair[0] != pair[1]}
    seen = set(level)
    while level:
        old = whole(old_dir, (was for was, _now in level))
        new = whole(new_dir, (now for _was, now in level if now))
        below = {}
        for (was, now), (commit, folder) in level.items():
            def differs(name, how=""):
                return Failed("commit %s differs in the copy at %s%s"
                              % (commit, quoted(folder + os.fsdecode(name)), how))
            # A folder that is gone must have held nothing else than versions that go.
            there = entries(new[now][1], len(now) // 2) if now else {}
            for name, (mode, at) in entries(old[was][1], len(was) // 2).items():
                other = there.pop(name, None)
                if mode == TREE:
                    if other and other[0] != TREE:
                        raise differs(name)
                    pair = (at, other[1] if other else None)
                    if at != pair[1] and pair not in seen:
                        seen.add(pair)
                        below[pair] = (commit, folder + os.fsdecode(name) + "/")
                elif other != (None if mode != submodule and at in chosen else (mode, at)):
                    only_mode = other and other[1] == at and at not in chosen
                    raise differs(name, ": it has mode %s, and %s there"
                                  % (mode.decode("ascii"), other[0].decode("ascii")) if only_mode else "")
            for name in there:
                raise differs(name)
        level = below


def check_refs(old_dir, new_dir, pairs, commit_map):
    """Compares what the refs are at: pairs is {(old id, new id): a ref}."""
    while pairs:
        old, new = whole(old_dir, (was for was, _now in pairs)), whole(new_dir, (now for _was, now in pairs))
        below = {}
        for (was, now), ref in pairs.items():
            kind = old[was][0]
            if kind == "tag" and new[now][0] == "tag":
                target = compare_tag(old[was][1], new[now][1], ref)
                below[target] = ref
            elif now != (commit_map.get(was) if kind == "commit" else was):
                raise Failed("%s is at another object in the copy" % quoted(ref))
        pairs = below


def compare_tag(old, new, ref):
    """(the old, the new object) an annotated tag is of; any other difference but a signature raises Failed."""
    (was, message), (now, new_message) = parsed(old), parsed(new)
    was, now = dict(was), dict(now)
    target = was.pop(b"object").decode("ascii"), now.pop(b"object").decode("ascii")
    # git-filter-repo gives a tag whose ref was renamed the name of the ref.
    if now.get(b"tag") == os.fsencode(ref[len("refs/tags/"):]):
        was[b"tag"] = now[b"tag"]
    signature = message[len(new_message):]
    if was != now or not message.startswith(new_message) or signature and not SIGNATURE.match(signature):
        raise Failed("%s has another tagger or message in the copy" % quoted(ref))
    return target


def settle(folder):
    """Has the disk keep the names in folder as they are now."""
    fd = os.open(folder, os.O_RDONLY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def save_state(work, state):
    """Writes the state of the work folder in one step."""
    path = os.path.join(work, "state")
    with open(path + ".tmp", "w", encoding="ascii") as fh:
        json.dump(state, fh, indent=1)
        fh.flush()
        os.fsync(fh.fileno())
    os.replace(path + ".tmp", path)
    settle(work)


def strings(value):
    return isinstance(value, list) and all(isinstance(v, str) for v in value)


def named_strings(value):
    return isinstance(value, dict) and strings(list(value.values()))


# What save_state writes, and what each value must be.
STATE = {
    "version": lambda v: type(v) is int and v == STATE_VERSION,  # True is no version, though it equals 1
    "id": lambda v: isinstance(v, str),  # as RECORD has it
    "top": lambda v: isinstance(v, str),
    "project": lambda v: isinstance(v, str),
    "head": lambda v: isinstance(v, str),
    "refs": named_strings,
    "hold": strings,
    "lock": lambda v: v is None or isinstance(v, str),
    "moving": lambda v: v is None or isinstance(v, str),
    "written": named_strings,  # {a document apply rewrites: the SHA-256 of what it puts there}
    "commit_base": lambda v: v is None or isinstance(v, str),  # HEAD before the commit apply makes
    "committing": strings,  # the paths of that commit, from before it is made until its id is known
    "commit": lambda v: v is None or isinstance(v, str),
    "done": strings,
}


def load_state(work):
    """The state save_state wrote. A folder that prepare did not make raises Failed: one whose state is not whole, or
    that does not lie beside the task repository under the name prepare gives."""
    try:
        with open(os.path.join(work, "state"), encoding="ascii") as fh:
            state = json.load(fh)
    except (OSError, ValueError) as e:
        raise Failed("%s is no work folder of prepare: %s" % (quoted(work), e))
    wrong = [key for key, fits in STATE.items() if not (isinstance(state, dict) and key in state and fits(state[key]))]
    if wrong:
        raise Failed("%s is no work folder of this version of prepare: its state has no right %s"
                     % (quoted(work), ", ".join(wrong)))
    above, name = os.path.split(os.path.realpath(work))
    beside, top = os.path.split(os.path.realpath(state["top"]))
    try:
        there = os.path.samefile(above, beside)
    except OSError:
        there = False
    if not there or not re.fullmatch(re.escape(nfc(top)) + WORK_NAME, nfc(name)):
        raise Failed("%s is not where prepare made it, beside %s and under the name it gave"
                     % (quoted(work), quoted(state["top"])))
    return state


@contextlib.contextmanager
def only_one(work):
    """Refuses while another apply or discard has the work folder. The system lets go of it with the process, and with
    a git command that got it by inherit and lives on."""
    fd = os.open(work, os.O_RDONLY)
    try:
        os.set_inheritable(fd, True)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise Refused("another apply or discard is at work with %s" % quoted(work))
        yield
    finally:
        os.close(fd)


def content_id(path):
    with open(path, "rb") as fh:
        return hashlib.sha256(fh.read()).hexdigest()


def lock_path(top):
    return os.path.join(own_git_dir(top), "index.lock")


def own_lock(top, state):
    """True when index.lock is the one the state tells of."""
    try:
        return content_id(lock_path(top)) == state["lock"]
    except FileNotFoundError:
        return False


def record_path(top):
    return os.path.join(own_git_dir(top), RECORD)


def write_record(top, work, state):
    """Makes RECORD tell of the cleanup of work, in one step; one of another cleanup is replaced."""
    path = record_path(top)
    with open(path + ".tmp", "wb") as fh:
        fh.write(os.fsencode("%s\n%s\n" % (quoted(os.path.basename(work)), state["id"])))
        fh.flush()
        os.fsync(fh.fileno())
    os.replace(path + ".tmp", path)
    settle(os.path.dirname(path))


def own_record(top, state):
    """True when RECORD is there and has the id of state."""
    try:
        with open(record_path(top), "rb") as fh:
            return fh.read().splitlines()[1:] == [state["id"].encode()]
    except FileNotFoundError:
        return False


def drop_record(top, state):
    """Takes RECORD away when it tells of the cleanup of state."""
    if own_record(top, state):
        os.unlink(record_path(top))


def own_index(top, work):
    """Where apply writes its index.lock before it gives it that name."""
    return os.path.join(own_git_dir(top), "index." + os.path.basename(work))


def drop_transfer(top, work):
    """Deletes from the repository at top what an apply of work has made there for itself, refs and files. The lock,
    MARK and RECORD are not among it."""
    for path in own_index(top, work), record_path(top) + ".tmp":
        with contextlib.suppress(FileNotFoundError):
            os.unlink(path)
    # A git command that was cut off leaves its locks, and nobody else writes these refs.
    folder = os.path.join(own_git_dir(top), "refs", "spine-history")
    for path in list(files_below(folder)) if os.path.isdir(folder) else ():
        if path.endswith(".lock"):
            os.unlink(path)
    refs = refs_of(top, "refs/spine-history/").keys() - {MARK}
    if refs:
        asked(top, *NO_HOOKS, "update-ref", "--no-deref", "--stdin",
              stdin=b"".join(b"delete %s\n" % os.fsencode(name) for name in refs))


def has_moved(top, state):
    """Whether a transfer has moved a branch or a tag of the repository at top, or may have. state["moving"], the id MARK
    is put at, is there from before the transaction. A git command that was killed may have done any part of that, MARK
    or not, and the owner may have changed a ref since: only when all are where prepare saw them has nothing moved."""
    if state["moving"] is None:
        return False
    if refs_of(top, MARK).get(MARK) == state["moving"]:
        return True
    then = {name: at for name, at in state["refs"].items() if name.startswith(("refs/heads/", "refs/tags/"))}
    return refs_of(top, "refs/heads/", "refs/tags/") != then


def foreign_entries(work):
    """The names in a work folder that prepare and apply did not make, sorted."""
    return sorted(name for name in os.listdir(work) if name not in WORK_ENTRIES or name not in WORK_FOLDERS
                  and os.path.isdir(os.path.join(work, name)) and not os.path.islink(os.path.join(work, name)))


def discard(work):
    """Deletes a work folder of prepare, and what an apply that was cut off early left in the repository, its lock too;
    Refused once the history has begun to move. Something else in the folder raises Failed, and all of it stays."""
    work = os.path.realpath(work)
    load_state(work)
    with only_one(work):
        state = load_state(work)
        if state["done"] or has_moved(state["top"], state):
            raise Refused("apply has begun with %s: its backup is the only copy of the old history" % quoted(work))
        there, other = os.listdir(work), foreign_entries(work)
        if other:
            raise Failed("%s holds what prepare did not make, so nothing was deleted: %s"
                         % (quoted(work), shown(other)))
        if own_lock(state["top"], state):
            os.unlink(lock_path(state["top"]))
        if state["moving"] is not None:
            state["moving"] = None  # before the record goes: without it the repository would read as put back
            save_state(work, state)
        drop_record(state["top"], state)
        drop_transfer(state["top"], work)
        # The state goes last, so that a discard that was cut off can be repeated.
        for path in (os.path.join(work, name) for name in WORK_ENTRIES if name in there):
            if os.path.isdir(path) and not os.path.islink(path):
                if not remove(path):
                    raise Failed("%s could not be deleted whole" % quoted(path))
            else:
                os.unlink(path)
        os.rmdir(work)
