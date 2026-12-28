"""What `task-history.sh apply` does: moves the rewritten history of a work folder into the task repository, and hides
the files that left git. The only module that changes the repository. Standard library only."""
import contextlib
import hashlib
import os
import re
import shutil
import signal
import subprocess
import sys

from history_prepare import (INTERRUPTS, NO_HOOKS, QUIET, STAGED, UPLOAD_PACK, InTheWay, alone, drop_transfer,
                             interruptible, load_state, locked, only_one, own_git_dir, own_index, refs_of, refusals,
                             save_state, settle, shown, snapshot)
from history_select import Failed, Refused, asked, open_repo, task_folders, task_of, tree_files
from task_git import RESOLVER, git, quoted

# Each is a function of this module, fn(repo, work, state). One that was cut off is run again from its start.
STEPS = ["transfer", "hold", "mentions", "commit", "free", "finish"]
TASK_SIZE = os.path.join(os.path.dirname(RESOLVER), "task-size.sh")
HELD_AT_ONCE = 500  # paths in one call of task-size.sh
# What the owner's settings could change in a fetch from the folder next door.
FETCH = ("-c", "gc.auto=0", "-c", "maintenance.auto=false", "-c", "fetch.prune=false", "-c", "fetch.pruneTags=false",
         "-c", "fetch.fsckObjects=false", "-c", "transfer.fsckObjects=false", "-c", "core.fsync=all")


def apply(work):
    """Runs the steps that are not done yet, and gives the exit code. What stops it before the history has moved is
    raised, and the repository is as it was; after that it is told here, and the code is 3."""
    work = os.path.realpath(work)
    state = load_state(work)
    name = next((step for step in STEPS if step not in state["done"]), STEPS[-1])
    try:
        with only_one(work), interruptible():
            state = load_state(work)  # another apply may just have ended
            for name in STEPS:
                if name not in state["done"]:
                    globals()[name](task_repository(state), work, state)
                    state["done"].append(name)
                    state["lock"] = None  # only now: until then it says that the refs may have moved
                    save_state(work, state)
    except (Exception, KeyboardInterrupt) as e:
        # A lock that is still recorded: transfer takes it back when nothing has moved.
        if not state["done"] and state["lock"] is None:
            raise
        said = str(e) if isinstance(e, (Failed, Refused, OSError)) else "%s: %s" % (type(e).__name__, e)
        with contextlib.suppress(OSError):
            print("step name=%s" % name, flush=True)
        with contextlib.suppress(OSError):
            print("task-history: apply: the history %s, the rest has not finished; run apply again: %s"
                  % ("has moved" if state["done"] else "has moved, or a part of it",
                     "interrupted" if isinstance(e, KeyboardInterrupt) else said), file=sys.stderr, flush=True)
        return 3
    return 0


def task_repository(state):
    """The task repository of the work folder, read anew."""
    repo = open_repo(state["project"])
    if not repo.top:
        raise InTheWay(refusals(repo))
    if not os.path.samefile(repo.top, state["top"]):
        raise Failed("the tasks of %s now lie in %s, not in %s" % tuple(map(quoted, (state["project"], repo.top,
                                                                                    state["top"]))))
    return repo


# --- transfer

@contextlib.contextmanager
def uninterrupted():
    """SIGINT, SIGTERM and SIGHUP wait until the end, for the git commands started here too."""
    before = signal.pthread_sigmask(signal.SIG_BLOCK, INTERRUPTS)
    try:
        yield
    finally:
        signal.pthread_sigmask(signal.SIG_SETMASK, before)


def transfer(repo, work, state):
    """Puts the rewritten branches and tags, and the index that goes with them, in place of the old ones. No commit can
    get in between: index.lock is held from before the last look at the repository until it becomes the index. The
    SHA-256 of what it holds is in the state before it is made, so a later run knows it. Of a run that was cut off, that
    one finds either refs that have moved, and goes on, or none, and starts over."""
    new = rewritten_refs(work, state)
    resumed = state["lock"] is not None
    try:
        moved, waiting = where(repo, state, new) if resumed else ([], [])
        if not moved:
            if resumed and own_lock(repo, state):
                os.unlink(lock_path(repo))
            if os.path.lexists(lock_path(repo)):
                raise InTheWay([("locked", locked(repo))])
            fetch(repo, work, new)
            build_index(repo, work, new[state["head"]])
            take_lock(repo, work, state)
            # The git command of the run that was cut off may have lived on and moved them only now.
            if not (resumed and where(repo, state, new)[0]):
                check(task_repository(state), state)
        else:
            if waiting:
                fetch(repo, work, new)
            # Somebody deleted the lock, or it has become the index already.
            if not own_lock(repo, state) and (waiting or stale(repo, work)):
                build_index(repo, work, new[state["head"]] if state["head"] in waiting else "HEAD")
                take_lock(repo, work, state)
        with uninterrupted():
            move_refs(repo, state, new)
            if own_lock(repo, state):
                swap_index(repo)
    except BaseException:
        with uninterrupted():
            undo(repo, work, state, new)
        raise
    for path in (own_index(repo.top, work), *(os.path.join(work, name) for name in STAGED)):
        with contextlib.suppress(FileNotFoundError):
            os.unlink(path)


def undo(repo, work, state, new):
    """Takes back what transfer did, unless a ref has moved or git does not say so: then the lock stays, in the state
    too, and the next run goes on from there."""
    if state["lock"] is not None:
        if where(repo, state, new)[0]:
            return
        if own_lock(repo, state):
            os.unlink(lock_path(repo))
        state["lock"] = None
    # What stops it is worth telling, not this: the next run, or discard, takes away what is left.
    with contextlib.suppress(Failed, OSError):
        save_state(work, state)
        drop_transfer(repo.top, work)


def rewritten_refs(work, state):
    """{ref: its new id} of the branches and tags in the snapshot."""
    new = refs_of(os.path.join(work, "rewritten.git"), "refs/heads/", "refs/tags/", env=alone())
    other = new.keys() ^ {name for name in state["refs"] if name.startswith(("refs/heads/", "refs/tags/"))}
    if other:
        raise Failed("rewritten.git is not as prepare left it: %s" % shown(sorted(other)))
    return new


def where(repo, state, new):
    """(the branches and tags that have moved, those that still wait), of the ones that get another id. One that has
    commits on top of the new id has moved; one at anything else is in neither list."""
    now, moved, waiting = refs_of(repo.top, "refs/heads/", "refs/tags/"), [], []
    for name, at in new.items():
        old, here = state["refs"][name], now.get(name)
        if at == old or here is None:
            continue
        if here == old:
            waiting.append(name)
        elif here == at or git("-C", repo.top, "merge-base", "--is-ancestor", at, here).returncode == 0:
            moved.append(name)
    return moved, waiting


def lock_path(repo):
    return os.path.join(own_git_dir(repo.top), "index.lock")


def own_lock(repo, state):
    """True when index.lock is the one the state tells of."""
    try:
        with open(lock_path(repo), "rb") as fh:
            return hashlib.sha256(fh.read()).hexdigest() == state["lock"]
    except FileNotFoundError:
        return False


def fetch(repo, work, new):
    """Brings the rewritten objects in, under refs/spine-history/. No hook of the owner runs for these refs."""
    drop_transfer(repo.top, work)
    run = git("-C", repo.top, *FETCH, *NO_HOOKS, "fetch", "--quiet", "--no-tags", "--no-write-fetch-head",
              "--no-recurse-submodules", "--upload-pack", UPLOAD_PACK, os.path.join(work, "rewritten.git"),
              "+refs/heads/*:refs/spine-history/heads/*", "+refs/tags/*:refs/spine-history/tags/*",
              env={**os.environ, "GIT_ALLOW_PROTOCOL": "file"})
    if run.returncode != 0:
        raise Failed("git fetch from the rewritten copy failed: " + run.stderr.decode("utf-8", "replace").strip())
    brought = {name.replace("refs/spine-history/", "refs/", 1): at
               for name, at in refs_of(repo.top, "refs/spine-history/").items()}
    if brought != new:
        raise Failed("git fetch did not bring all of the rewritten copy")


def build_index(repo, work, commit):
    """Makes in the work folder the index that goes with commit. An entry that stays keeps what git knows of its file,
    and no file is looked at."""
    made, lock = (os.path.join(work, name) for name in STAGED)
    with contextlib.suppress(FileNotFoundError):
        os.unlink(lock)  # of a git command that was cut off
    shutil.copyfile(os.path.join(own_git_dir(repo.top), "index"), made)
    run = git("-C", repo.top, *QUIET, *NO_HOOKS, "-c", "core.splitIndex=false", "read-tree", "--no-recurse-submodules",
              "-i", "-m", commit, index=made)
    if run.returncode != 0:
        raise Failed("git read-tree failed: " + run.stderr.decode("utf-8", "replace").strip())


def take_lock(repo, work, state):
    """Makes index.lock with the new index in it. It is linked into place, so it is there whole or not at all, and one
    that is there already is left alone."""
    own, folder = own_index(repo.top, work), own_git_dir(repo.top)
    with open(os.path.join(work, STAGED[0]), "rb") as fh:
        content = fh.read()
    state["lock"] = hashlib.sha256(content).hexdigest()
    save_state(work, state)
    with contextlib.suppress(FileNotFoundError):
        os.unlink(own)
    with open(own, "xb") as fh:
        fh.write(content)
        fh.flush()
        os.fsync(fh.fileno())
    shutil.copymode(os.path.join(folder, "index"), own)
    try:
        os.link(own, lock_path(repo))
    except FileExistsError:
        raise InTheWay([("locked", locked(repo) or "another git command had an index.lock")])
    finally:
        os.unlink(own)
    settle(folder)


def check(repo, state):
    """Refuses when the repository is not as it was at prepare."""
    found = refusals(repo, leave_out=("locked", "space", "no-filter-repo"))
    if found:
        raise InTheWay(found)
    head, now = snapshot(repo.top)
    if head != state["head"]:
        raise Refused("HEAD is on another branch than at prepare: %s; run prepare again" % quoted(head))
    now, then = ({n: i for n, i in refs.items() if not n.startswith("refs/spine-history/")}
                 for refs in (now, state["refs"]))
    changed = sorted(name for name in now.keys() | then.keys() if now.get(name) != then.get(name))
    if changed:
        raise Refused("changed since prepare: %s; run prepare again" % shown(changed))


def move_refs(repo, state, new):
    """Gives the branches and tags that wait their new ids, in one transaction that checks the old ones."""
    waiting = where(repo, state, new)[1]
    if not waiting:
        return
    out = os.fsdecode(asked(repo.top, "for-each-ref", "--format=%(refname) %(symref)", "refs/heads/", "refs/tags/"))
    stands_for = dict(line.split(" ", 1) for line in out.split("\n") if line)
    # Without `commit` at the end git takes the transaction back, so half of these lines moves nothing.
    lines = ["start"]
    for name in waiting:
        target = stands_for[name]
        if target.startswith(("refs/heads/", "refs/tags/")):
            continue  # it moves with that one
        # One that stands for a remote-tracking ref, which does not move, becomes a branch of its own.
        lines += ["option no-deref"] if target else []
        lines.append("update %s %s %s" % (name, new[name], state["refs"][name]))
    run = git("-C", repo.top, "-c", "core.fsync=all", "update-ref", "-m", "task-history: rewritten", "--stdin",
              stdin=os.fsencode("\n".join(lines + ["prepare", "commit", ""])))
    if run.returncode != 0:
        raise Refused("git did not move the branches and tags: " + run.stderr.decode("utf-8", "replace").strip())


def swap_index(repo):
    """Puts index.lock in place of the index."""
    folder = own_git_dir(repo.top)
    os.replace(lock_path(repo), os.path.join(folder, "index"))
    settle(folder)
    # Only saves the next git status some work.
    git("-C", repo.top, *NO_HOOKS, "-c", "core.fsmonitor=false", "update-index", "-q", "--refresh")


def stale(repo, work):
    """True when the index still holds a version that left HEAD: it is the one from before the transfer."""
    with open(os.path.join(work, "removed.tsv"), encoding="utf-8", errors="replace") as fh:
        gone = {line.split("\t", 1)[0] for line in fh}
    head = tree_files(repo, "HEAD")
    for entry in asked(repo.top, *QUIET, "ls-files", "-s", "-z").split(b"\0"):
        if entry:
            meta, path = entry.split(b"\t", 1)
            blob = meta.decode("ascii").split(" ")[1]
            if blob in gone and head.get(os.fsdecode(path), ("", ""))[1] != blob:
                return True
    return False


# --- hold

def hold(repo, _work, state):
    """Hides the files that left git, so that they stay on the disk and no commit takes them again."""
    there = []
    for path in state["hold"]:
        full = os.path.join(repo.top, path)
        if os.path.lexists(full) and (os.path.islink(full) or not os.path.isdir(full)):
            there.append(path)
        else:
            print("task-history: not on the disk any more, the backup has it: %s" % quoted(path), file=sys.stderr)
    folders, by_task = task_folders(repo, repo.head_files), {}
    for path in there:
        task = task_of(path, folders)
        if task is None:
            raise Failed("%s lies in no task folder" % quoted(path))
        # As git spells it: a disk may tell the two spellings of a letter apart.
        parts, depth = path.split("/"), len(task.split("/"))
        by_task.setdefault("/".join(parts[:depth]), []).append("/".join(parts[depth:]))
    for task, paths in by_task.items():
        folder = os.path.join(repo.top, task)
        drop_unfinished(folder, paths)
        for at in range(0, len(paths), HELD_AT_ONCE):
            run = subprocess.run([TASK_SIZE, "hold", folder, *paths[at:at + HELD_AT_ONCE]], capture_output=True)
            if run.returncode != 0:
                raise Failed("task-size.sh hold failed: " + run.stderr.decode("utf-8", "replace").strip())


def drop_unfinished(folder, paths):
    """Deletes what a hold that was cut off left beside a .gitignore: before the transfer git had no new file here."""
    for below in {"", *("/".join(p.split("/")[:n]) for p in paths for n in range(1, p.count("/") + 1))}:
        here = os.path.join(folder, below)
        for name in os.listdir(here):
            if re.fullmatch(r"\.gitignore\.\d+\.tmp", name):
                os.unlink(os.path.join(here, name))


def mentions(_repo, _work, _state):
    pass


def commit(_repo, _work, _state):
    pass


def free(_repo, _work, _state):
    pass


def finish(_repo, _work, _state):
    pass
