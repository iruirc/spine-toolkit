"""What `task-history.sh apply` does: moves the rewritten history of a work folder into the task repository, and hides
the files that left git. The only module that changes the repository. Standard library only."""
import contextlib
import hashlib
import os
import shutil
import signal
import subprocess
import sys

from history_prepare import (INTERRUPTS, MARK, NO_HOOKS, QUIET, STAGED, UPLOAD_PACK, InTheWay, alone, drop_transfer,
                             has_moved, interruptible, load_state, locked, only_one, own_git_dir, own_index, refs_of,
                             refusals, save_state, settle, shown, snapshot)
from history_select import Failed, Refused, asked, open_repo, task_folders, task_of, tree_files
from task_git import RESOLVER, git, quoted, spelled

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
                    save_state(work, state)
    except (Exception, KeyboardInterrupt) as e:
        # transfer takes "moving" back when nothing has moved.
        if not state["done"] and state["moving"] is None:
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
    SHA-256 of what it holds is in the state before it is made, so a later run knows it. Whether a run that was cut off
    has moved a ref, has_moved says: then this one goes on, else it starts over."""
    new = rewritten_refs(work, state)
    if has_moved(repo.top, state):
        fetch(repo, work, new)
        with uninterrupted():
            move_refs(repo, work, state, new)
            end(repo, work, state)
    else:
        try:
            if MARK in refs_of(repo.top, MARK):
                raise Refused("another cleanup of this repository has begun and not ended, %s says: run apply with its "
                              "work folder; if that is gone, `git update-ref -d %s` takes the mark away" % (MARK, MARK))
            if own_lock(repo, state):
                os.unlink(lock_path(repo))
            if os.path.lexists(lock_path(repo)):
                raise InTheWay([("locked", locked(repo))])
            fetch(repo, work, new)
            build_index(repo, work, new[state["head"]])
            take_lock(repo, work, state)
            check(task_repository(state), state)
            with uninterrupted():
                move_refs(repo, work, state, new, first=True)
                end(repo, work, state)
        except BaseException:
            with uninterrupted():
                undo(repo, work, state)
            raise
    for path in (own_index(repo.top, work), *(os.path.join(work, name) for name in STAGED)):
        with contextlib.suppress(FileNotFoundError):
            os.unlink(path)


def undo(repo, work, state):
    """Takes back what transfer did, unless a ref has moved: then all stays, and the next run goes on from there."""
    if has_moved(repo.top, state):
        return
    ours = own_lock(repo, state)
    state["moving"] = None
    # What stops it is worth telling, not this: the next run, or discard, takes away what is left.
    with contextlib.suppress(OSError):
        save_state(work, state)
    if ours:
        os.unlink(lock_path(repo))
    state["lock"] = None
    with contextlib.suppress(Failed, OSError):
        drop_transfer(repo.top, work)
        save_state(work, state)


def rewritten_refs(work, state):
    """{ref: its new id} of the branches and tags in the snapshot."""
    new = refs_of(os.path.join(work, "rewritten.git"), "refs/heads/", "refs/tags/", env=alone())
    other = new.keys() ^ {name for name in state["refs"] if name.startswith(("refs/heads/", "refs/tags/"))}
    if other:
        raise Failed("rewritten.git is not as prepare left it: %s" % shown(sorted(other)))
    return new


def lock_path(repo):
    return os.path.join(own_git_dir(repo.top), "index.lock")


def own_lock(repo, state):
    """True when index.lock is the one the state tells of."""
    try:
        return content_id(lock_path(repo)) == state["lock"]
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
               for name, at in refs_of(repo.top, "refs/spine-history/heads/", "refs/spine-history/tags/").items()}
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


def move_refs(repo, work, state, new, first=False):
    """Gives the branches and tags their new ids and makes MARK, in one transaction that checks the old ids. The first
    time all of them are in it, so one that has changed stops it whole; later those that are still at the old id."""
    now = refs_of(repo.top, "refs/heads/", "refs/tags/", MARK)
    out = os.fsdecode(asked(repo.top, "for-each-ref", "--format=%(refname) %(symref)", "refs/heads/", "refs/tags/"))
    stands_for = dict(line.split(" ", 1) for line in out.split("\n") if line)
    if first:
        state["moving"] = new[state["head"]]
        save_state(work, state)
    # Without `commit` at the end git takes the transaction back, so half of these lines moves nothing.
    lines = ["start"]
    for name, at in new.items():
        old, target = state["refs"][name], stands_for.get(name, "")
        if at == old or not first and now.get(name) != old or target.startswith(("refs/heads/", "refs/tags/")):
            continue  # the last: it moves with the ref it stands for
        # One that stands for a remote-tracking ref, which does not move, becomes a branch of its own.
        lines += ["option no-deref"] if target else []
        lines.append("update %s %s %s" % (name, at, old))
    if now.get(MARK) != state["moving"]:
        lines.append("create %s %s" % (MARK, state["moving"]))
    if len(lines) == 1:
        return
    # A git command that outlives this process keeps the work folder taken until it ends.
    run = git("-C", repo.top, "-c", "core.fsync=all", "update-ref", "-m", "task-history: rewritten", "--stdin",
              stdin=os.fsencode("\n".join(lines + ["prepare", "commit", ""])), inherit=True)
    if run.returncode != 0:
        now = refs_of(repo.top, "refs/heads/", "refs/tags/", MARK)
        if first and MARK not in now and not any(at != state["refs"][n] and now.get(n) == at for n, at in new.items()):
            state["moving"] = None  # git has ended and moved nothing; what is changed the owner has changed
        raise Refused("git did not move the branches and tags: " + run.stderr.decode("utf-8", "replace").strip())


def end(repo, work, state):
    """Puts the index in place, and raises Refused while a branch or a tag is still on the old history. One that the
    owner has renamed, deleted or moved on from the new history is as good."""
    left = on_old_history(repo, work)
    if "HEAD" not in left:
        put_index(repo, work, state)
        if state["lock"] is not None:
            state["lock"] = None
            save_state(work, state)
    if left:
        raise Refused("still on the old history: %s. Put the commits made since onto the new one: git cherry-pick them "
                      "onto refs/spine-history/heads/<branch> in a separate git worktree, so that no file here is "
                      "touched, and git update-ref the branch to the result; delete a ref nobody needs, the backup has "
                      "the old history" % shown(left))


def on_old_history(repo, work):
    """The branches and tags that reach a commit whose rewritten one has another id, and "HEAD" first if it does."""
    with open(os.path.join(work, "commit-map.tsv"), encoding="ascii") as fh:
        old = {was for was, now in (line.split() for line in fh) if was != now}

    def reaches(*what):
        return not old.isdisjoint(asked(repo.top, "rev-list", *what, "--").decode("ascii").split())
    if not reaches("HEAD", "--branches", "--tags"):
        return []
    found = []
    for name in ("HEAD", *sorted(refs_of(repo.top, "refs/heads/", "refs/tags/"))):
        commit = git("-C", repo.top, "rev-parse", "--verify", "-q", name + "^{commit}")
        # A tag may be of something else than a commit.
        if commit.returncode == 0 and reaches(commit.stdout.decode("ascii").strip()):
            found.append(name)
    return found


def put_index(repo, work, state):
    """Puts the index of HEAD's commit in place of the one from before the transfer, unless that is done."""
    if own_lock(repo, state):
        if index_changes(repo, lock_path(repo)):  # HEAD has moved on since the lock was made
            os.unlink(lock_path(repo))
            renew_lock(repo, work, state)
    elif stale(repo, work):
        renew_lock(repo, work, state)  # somebody deleted the lock
    if own_lock(repo, state):
        swap_index(repo)


def renew_lock(repo, work, state):
    """Builds the index of HEAD's commit and takes the lock with it. Raises Refused for what the owner has staged since:
    it would be lost."""
    index = os.path.join(own_git_dir(repo.top), "index")
    before = content_id(index)
    staged = staged_since(repo, work, state)
    if staged:
        raise Refused("staged since the transfer began: %s; unstage it with git restore --staged, the files stay"
                      % shown(staged))
    build_index(repo, work, "HEAD")
    take_lock(repo, work, state)
    if content_id(index) != before:
        os.unlink(lock_path(repo))
        raise Refused("the index changed meanwhile")


def content_id(path):
    with open(path, "rb") as fh:
        return hashlib.sha256(fh.read()).hexdigest()


def index_changes(repo, index=None):
    """{path: (mode, id) in the index, None when it is not there} where the index differs from HEAD's commit."""
    run = git("-C", repo.top, *QUIET, "diff-index", "--cached", "--raw", "--no-abbrev", "--no-renames", "-z", "HEAD",
              "--", index=index)
    if run.returncode != 0:
        raise Failed("git diff-index failed: " + run.stderr.decode("utf-8", "replace").strip())
    tokens = iter(run.stdout.split(b"\0")[:-1])
    found = {}
    for meta in tokens:
        _old_mode, mode, _old_id, at, status = meta.decode("ascii")[1:].split(" ")
        found[os.fsdecode(next(tokens))] = None if status == "D" else (mode, at)
    return found


def removed_ids(work):
    with open(os.path.join(work, "removed.tsv"), encoding="utf-8", errors="replace") as fh:
        return {line.split("\t", 1)[0] for line in fh}


def stale(repo, work):
    """True when the index holds a version that left HEAD: it is the one from before the transfer."""
    gone = removed_ids(work)
    return any(there and there[1] in gone for there in index_changes(repo).values())


def staged_since(repo, work, state):
    """The paths where the index is neither as HEAD nor as it was before the transfer."""
    gone, then = removed_ids(work), tree_files(repo, state["refs"][state["head"]])
    return sorted(path for path, there in index_changes(repo).items()
                  if there != then.get(path) and not (there and there[1] in gone))


def swap_index(repo):
    """Puts index.lock in place of the index."""
    folder = own_git_dir(repo.top)
    os.replace(lock_path(repo), os.path.join(folder, "index"))
    settle(folder)
    # Only saves the next git status some work.
    git("-C", repo.top, *NO_HOOKS, "-c", "core.fsmonitor=false", "update-index", "-q", "--refresh")


# --- hold

def hold(repo, _work, state):
    """Hides the files that left git, so that they stay on the disk and no commit takes them again."""
    # The transfer is recorded as done, so nothing asks for the mark any more.
    if refs_of(repo.top, MARK).get(MARK) == state["moving"]:
        asked(repo.top, *NO_HOOKS, "update-ref", "-d", MARK, state["moving"])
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
        name_unfinished(repo, folder, paths)
        for at in range(0, len(paths), HELD_AT_ONCE):
            run = subprocess.run([TASK_SIZE, "hold", folder, *paths[at:at + HELD_AT_ONCE]], capture_output=True)
            if run.returncode != 0:
                raise Failed("task-size.sh hold failed: " + run.stderr.decode("utf-8", "replace").strip())
    index = {spelled(os.fsdecode(p)) for p in asked(repo.top, *QUIET, "ls-files", "-z").split(b"\0")}
    again = [path for path in state["hold"] if spelled(path) in index]
    if again:
        raise Refused("git holds these again, so nothing hides them: %s; take them out with git rm --cached, which "
                      "leaves the files, and commit" % shown(again))


def name_unfinished(repo, folder, paths):
    """Names on stderr what a hold that was cut off may have left beside a .gitignore; it may be somebody else's."""
    for below in sorted({"", *("/".join(p.split("/")[:n]) for p in paths for n in range(1, p.count("/") + 1))}):
        for name in sorted(os.listdir(os.path.join(folder, below))):
            if name.startswith(".gitignore.") and name.endswith(".tmp"):
                print("task-history: maybe left by a run that was cut off, delete it if it is not yours: %s"
                      % quoted(os.path.relpath(os.path.join(folder, below, name), repo.top)), file=sys.stderr)


def mentions(_repo, _work, _state):
    pass


def commit(_repo, _work, _state):
    pass


def free(_repo, _work, _state):
    pass


def finish(_repo, _work, _state):
    pass
