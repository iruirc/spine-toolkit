"""What `task-history.sh apply` does: moves the rewritten history of a work folder into the task repository, hides the
files that left git, points the documents at the new commits, frees the space and says how to push. The only module that
changes the repository. Standard library only."""
import bisect
import contextlib
import hashlib
import os
import shlex
import shutil
import signal
import subprocess
import sys

from history_prepare import (INTERRUPTS, MARK, NO_HOOKS, QUIET, SHOWN, STAGED, UPLOAD_PACK, InTheWay, alone,
                             check_contents, check_sound, content_id, detached, drop_record, drop_transfer,
                             has_moved, interruptible, load_state, lock_path, locked, not_committed, only_one,
                             own_git_dir, own_index, own_lock, put_back, refs_of, refusals, remove, save_state, settle,
                             shown, snapshot, write_record)
from history_select import (Failed, Refused, asked, folder_bytes, folders_above, open_repo, task_folders, task_of,
                            tree_files)
from history_select import mentions as ids_in
from task_git import RESOLVER, SIZE_BEGIN, SIZE_END, git, ignore_line, ignore_text, quoted, spelled, split_block

# Each is a function of this module, fn(repo, work, state). One that was cut off is run again from its start.
STEPS = ["transfer", "hold", "mentions", "commit", "free", "finish"]
TASK_SIZE = os.path.join(os.path.dirname(RESOLVER), "task-size.sh")
HELD_AT_ONCE = 500  # paths in one call of task-size.sh
# What the owner's settings could change in a fetch from the folder next door.
FETCH = ("-c", "gc.auto=0", "-c", "maintenance.auto=false", "-c", "fetch.prune=false", "-c", "fetch.pruneTags=false",
         "-c", "fetch.fsckObjects=false", "-c", "transfer.fsckObjects=false", "-c", "core.fsync=all")
COMMIT_MESSAGE = "docs: point task documents at the rewritten history"


def apply(work):
    """Runs the steps that are not done yet, and gives the exit code. What stops it before the history has moved is
    raised, and the repository is as it was; after that it is told here, and the code is 3."""
    work = os.path.realpath(work)
    state = load_state(work)
    name = next((step for step in STEPS if step not in state["done"]), STEPS[-1])
    ended = "finish" in state["done"]
    restored = False
    try:
        with only_one(work), interruptible():
            state = load_state(work)  # another apply may just have ended
            if "finish" in state["done"]:
                ended = True
                repo = task_repository(state)
                drop_record(repo.top, state)  # when the run that ended it was cut off
                tell(repo, work, state)
                return 0
            restored = put_back(task_repository(state), state)
            if restored:
                raise Refused("the backup was put back in place of .git after this cleanup had begun, so there is "
                              "nothing to go on with; a new cleanup starts with the cleanup command itself, from its "
                              "report")
            for name in STEPS:
                if name not in state["done"]:
                    globals()[name](task_repository(state), work, state)
                    state["done"].append(name)
                    save_state(work, state)
                    if name == "finish":
                        # Before the size is taken: a later run would give another one without the record.
                        drop_record(state["top"], state)
                        tell(task_repository(state), work, state)
    except (Exception, KeyboardInterrupt) as e:
        # transfer takes "moving" back when nothing has moved.
        if ended or restored or not state["done"] and state["moving"] is None:
            raise
        said = str(e) if isinstance(e, (Failed, Refused, OSError)) else "%s: %s" % (type(e).__name__, e)
        with contextlib.suppress(OSError):
            print("step name=%s" % name, flush=True)
        with contextlib.suppress(OSError):
            lost = "" if "free" in state["done"] else (
                "\ntask-history: apply: a commit made since prepare and dropped by a reset or an amend is not in the "
                "backup, and goes when apply ends; give it a branch to keep it")
            print("task-history: apply: the history %s, the rest has not finished; run apply again: %s%s"
                  % ("has moved" if state["done"] else "has moved, or a part of it",
                     "interrupted" if isinstance(e, KeyboardInterrupt) else said, lost), file=sys.stderr, flush=True)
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
        if state["moving"] is not None:
            state["moving"] = None  # else a commit the owner makes from here on would read as a move
            save_state(work, state)
        try:
            if MARK in refs_of(repo.top, MARK):
                raise Refused("another cleanup of this repository has begun and not ended, %s says: run apply with its "
                              "work folder; if that is gone, `git update-ref -d %s` takes the mark away" % (MARK, MARK))
            if own_lock(repo.top, state):
                os.unlink(lock_path(repo.top))
            if os.path.lexists(lock_path(repo.top)):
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
    ours = own_lock(repo.top, state)
    state["moving"] = None
    # What stops it is worth telling, not this: the next run, or discard, takes away what is left.
    with contextlib.suppress(Failed, OSError):
        save_state(work, state)
        drop_record(repo.top, state)  # only once the state says that nothing moves
    if ours:
        os.unlink(lock_path(repo.top))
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
        os.link(own, lock_path(repo.top))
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
        write_record(repo.top, work, state)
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
        way = ""
        if "HEAD" in left and snapshot(repo.top)[0] not in state["refs"]:
            way = ("; to leave the old history with HEAD, `git symbolic-ref HEAD %s`, which touches no file, while git "
                   "checkout would delete those that left git"
                   % (shlex.quote(state["head"]) if state["head"] in refs_of(repo.top, "refs/heads/")
                      else "refs/heads/<branch>"))
        raise Refused("still on the old history: %s. Put the commits made since onto the new one: git cherry-pick them "
                      "onto refs/spine-history/heads/<branch> in a separate git worktree, so that no file here is "
                      "touched, and git update-ref the branch to the result; delete a ref nobody needs, the backup has "
                      "the old history%s" % (shown(left), way))


def commit_map(work):
    """{old commit: new commit} of all of them."""
    with open(os.path.join(work, "commit-map.tsv"), encoding="ascii") as fh:
        return dict(line.split() for line in fh)


def on_old_history(repo, work):
    """The branches and tags that reach a commit whose rewritten one has another id, and "HEAD" first if it does."""
    old = {was for was, now in commit_map(work).items() if was != now}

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
    if own_lock(repo.top, state):
        if index_changes(repo, lock_path(repo.top)):  # HEAD has moved on since the lock was made
            os.unlink(lock_path(repo.top))
            renew_lock(repo, work, state)
    elif stale(repo, work):
        renew_lock(repo, work, state)  # somebody deleted the lock
    if own_lock(repo.top, state):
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
        os.unlink(lock_path(repo.top))
        raise Refused("the index changed meanwhile")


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
    os.replace(lock_path(repo.top), os.path.join(folder, "index"))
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


# --- mentions

def mentions(repo, work, state):
    """Points the documents at the rewritten commits: a word that begins the id of one old commit gets as many digits of
    the new id, more when another object begins with them."""
    all_ids = commit_map(work)
    then = {old: new for old, new in all_ids.items() if old != new}
    named = {path: n for path, text in repo.documents
             for n in [sum(at in then for _word, at in ids_in(text, all_ids))] if n}
    rewrite_documents(repo, work, state, set(named), all_ids, then)
    print("mentions replaced=%d files=%d" % (sum(named.values()), len(named)), flush=True)


def rewrite_documents(repo, work, state, paths, ids, then):
    """Replaces in the files at paths each word that begins just one of ids by the id then has for it. Raises Refused,
    with nothing written, for one that has changes of the owner. What a file will hold is in the state before the first
    is written, so that a later run tells what was written here from what the owner changed. True when it wrote any."""
    # Read before git is asked, so that a change made in between is seen.
    now = {path: read_file(repo, path) for path in paths | state["written"].keys()}
    changed, flags = not_committed(repo)
    check_ours(state, now, changed, flags)
    todo = [path for path in sorted(paths) if path not in changed]
    used = object_ids(repo) if todo else []
    new = {path: pointed(now[path], ids, then, used) for path in todo}
    new = {path: text for path, text in new.items() if text != now[path]}
    if not new:
        return False
    state["written"].update({path: hashlib.sha256(text).hexdigest() for path, text in new.items()})
    save_state(work, state)
    for path, text in new.items():
        replace(repo, work, path, now[path], text)
    for folder in {os.path.dirname(os.path.join(repo.top, path)) for path in new}:
        settle(folder)
    return True


def read_file(repo, path):
    """The bytes of the file at path; None when no regular file is there."""
    full = os.path.join(repo.top, path)
    if os.path.islink(full) or not os.path.isfile(full):
        return None
    with open(full, "rb") as fh:
        return fh.read()


def check_ours(state, now, changed, flags):
    """Raises Refused for the documents of now, {path: its bytes}, that are in changed and are not as written here, and
    for those with one of flags, {path: its flags}: what has changed there, git does not say."""
    check_flags({path: flags[path] for path in sorted(now) if path in flags})
    theirs = [path for path, text in sorted(now.items()) if path in changed
              and (text is None or hashlib.sha256(text).hexdigest() != state["written"].get(path))]
    if theirs:
        raise Refused("these documents have changes of yours, commit them or take them back: %s" % shown(theirs))


def check_flags(flags):
    """Raises Refused for the files of flags, {path: the flags that keep git from showing its changes}."""
    said = []
    for flag in ("assume-unchanged", "skip-worktree"):
        paths = [path for path, there in flags.items() if flag in there]
        if paths:
            said.append("flagged %s, so git does not say whether these have changed: %s; clear it with "
                        "`git update-index --no-%s -- %s`"
                        % (flag, shown(paths), flag, " ".join(map(shlex.quote, paths[:SHOWN]))))
    if said:
        raise Refused("; ".join(said))


def object_ids(repo):
    """The sorted ids of all objects that stay: what the refs reach, but for the remote-tracking ones."""
    return sorted(asked(repo.top, "rev-list", "--objects", "--no-object-names", "--exclude=refs/remotes/*", "--all",
                        "HEAD").decode("ascii").split())


def pointed(text, ids, then, used):
    """text with each word that begins just one of ids replaced by the id then has for it, cut to the word's length, or
    to the length at which it begins no other id of used, which is sorted. An id then does not have stays."""
    out, at = [], 0
    for word, found in ids_in(text, ids):
        if found in then:
            new = then[found]
            n = bisect.bisect_left(used, new)
            beside = used[max(n - 1, 0):n] + [other for other in used[n:n + 2] if other != new][:1]
            unique = max((len(os.path.commonprefix([new, other])) + 1 for other in beside), default=0)
            out += text[at:word.start()], new[:max(unique, word.end() - word.start())].encode("ascii")
            at = word.end()
    return b"".join(out) + text[at:]


def replace(repo, work, path, before, text):
    """Puts text in place of before, what the file at path held, in one step; its mode stays."""
    full, temp = os.path.join(repo.top, path), os.path.join(work, "document.tmp")
    with open(temp, "wb") as fh:
        fh.write(text)
        fh.flush()
        os.fsync(fh.fileno())
    shutil.copymode(full, temp)
    if read_file(repo, path) != before:
        raise Refused("%s changed meanwhile" % quoted(path))
    os.replace(temp, full)


# --- commit

def commit(repo, work, state):
    """Commits the documents rewritten here and each .gitignore in git that hold changed, and nothing else. A new object
    may begin as an id in a document does; that id is then lengthened, and committed too."""
    if state["committing"]:  # cut off, or git failed: the commit may be there all the same
        state["commit"] = commit_with(repo, state["commit_base"], state["committing"]) or state["commit"]
        state["committing"] = []
        save_state(work, state)
    ids = {new for old, new in commit_map(work).items() if old != new}
    while True:
        paths = to_commit(repo, state)
        if paths:
            state.update(commit_base=head_commit(repo), committing=paths)
            save_state(work, state)
            commit_paths(repo, paths)
            state.update(commit=head_commit(repo), committing=[])
            save_state(work, state)
            repo = task_repository(state)  # HEAD has moved
        documents = {path for path, _text in repo.documents if path in state["written"]}
        if not rewrite_documents(repo, work, state, documents, ids, {new: new for new in ids}):
            break
    if state["commit"]:
        print("commit id=%s" % state["commit"], flush=True)


def head_commit(repo):
    return asked(repo.top, "rev-parse", "HEAD").decode("ascii").strip()


def commit_with(repo, base, paths):
    """The first commit after base that changes all of paths, None when there is none. Its message does not count: a
    hook may have written another."""
    for made in asked(repo.top, "rev-list", "--reverse", base + "..HEAD").decode("ascii").split():
        out = asked(repo.top, "diff-tree", "-r", "-m", "--root", "--no-commit-id", "--no-renames", "--name-only", "-z",
                    made)
        if set(paths) <= {os.fsdecode(path) for path in out.split(b"\0")}:
            return made
    return None


def to_commit(repo, state):
    """The paths that differ from HEAD by what was done here. Raises Refused for one the owner has changed too."""
    now = {path: read_file(repo, path) for path in state["written"]}
    ignores = {path: ignore_text(os.path.join(repo.top, path)) for path in ignore_files(repo, state)}
    changed, flags = not_committed(repo)
    check_ours(state, now, changed, flags)
    paths = [path for path in now if path in changed]
    mixed, flagged = [], {}
    for path, text in ignores.items():
        ours = only_ours(repo, state, path, text) if path in changed or path in flags else None
        if ours is not None and path in flags:
            flagged[path] = flags[path]
        elif ours:
            paths.append(path)
        elif ours is False:
            mixed.append(path)
    check_flags(flagged)
    if mixed:
        raise Refused("apply has changed these, and so have you; commit them: %s" % shown(sorted(mixed)))
    return sorted(paths)


def ignore_files(repo, state):
    """The .gitignore files in git where task-size.sh hold may have put its lines."""
    above = {folder for path in state["hold"] for folder in folders_above(path)}
    return [path for path in (folder + "/.gitignore" for folder in sorted(above)) if path in repo.head_files]


# task-size.sh hold writes the block that this takes apart: what changes there changes here.
def only_ours(repo, state, path, text):
    """True when the .gitignore at path, which holds text, differs from HEAD only by the lines hold wrote for the files
    of this cleanup; False when something else changed too, None when nothing of it is ours."""
    # As git would write it to the disk, line ends too.
    was = os.fsdecode(asked(repo.top, "cat-file", "--filters", "HEAD:" + path))
    folder = os.path.dirname(path)
    lines = {spelled(ignore_line(p[len(folder) + 1:])) for p in state["hold"] if p.startswith(folder + "/")}
    (own_then, block_then, *_), (own, block, *_) = (split_block(t, SIZE_BEGIN, SIZE_END) for t in (was, text))
    added = {spelled(line) for line in set(block) - set(block_then)}
    if text == was:
        return None
    # hold ends the last line, and drops blank ones when there is nothing else.
    own_then = own_then + "\n" if own_then.strip() and not own_then.endswith("\n") else own_then
    if (own_then == own or not own_then.strip() and not own) and added <= lines:
        return True
    return False if added & lines else None


def commit_paths(repo, paths):
    """Commits the files at paths as they are on the disk; whatever else is staged stays so. The owner's hooks run."""
    where = detached(repo)
    if where:
        raise Refused("%s; go back to a branch with git symbolic-ref HEAD refs/heads/<branch>" % where)
    run = git("--literal-pathspecs", "-C", repo.top, "-c", "core.fsmonitor=false", "-c", "gc.auto=0", "-c",
              "maintenance.auto=false", "commit", "--quiet", "--only", "-m", COMMIT_MESSAGE, "--pathspec-from-file=-",
              "--pathspec-file-nul", stdin=b"".join(os.fsencode(path) + b"\0" for path in paths))
    if run.returncode != 0:
        said = b"\n".join((run.stdout, run.stderr)).decode("utf-8", "replace").strip()
        raise Failed("git commit failed: %s" % (said or "exit %d" % run.returncode))


# --- free

def free(repo, work, state):
    """Takes away what still holds the old history, and the history itself. No ref the owner has made since goes."""
    check_backup(work, state)
    drop_transfer(repo.top, work)
    at = refs_of(repo.top, "refs/remotes/")
    # One that is elsewhere now is newer than the backup.
    known = [name for name in at if state["refs"].get(name) == at[name]]
    asked(repo.top, "update-ref", "--no-deref", "--stdin",
          stdin=b"".join(b"delete %s %s\n" % (os.fsencode(name), at[name].encode("ascii")) for name in known))
    asked(repo.top, "update-ref", "-d", "ORIG_HEAD")
    with contextlib.suppress(FileNotFoundError):
        os.unlink(os.path.join(own_git_dir(repo.top), "FETCH_HEAD"))
    expire_reflogs(repo)
    # A graph of the commits that git did not write anew would name some that are gone.
    # What it starts and leaves running when it is cut off keeps the next apply out.
    run = git("-C", repo.top, "-c", "gc.bigPackThreshold=0", "-c", "gc.writeCommitGraph=true", "gc", "--prune=now",
              "--quiet", inherit=True)
    if run.returncode != 0:
        raise Failed("git gc failed: " + run.stderr.decode("utf-8", "replace").strip())


def check_backup(work, state):
    """Raises Failed unless backup.git has the old refs, their commits and every version that has left git."""
    backup = os.path.join(work, "backup.git")
    if not os.path.isdir(backup):
        raise Failed("%s is not there, so the old history stays" % quoted(backup))
    # The last look before what it holds is destroyed here.
    check_contents(backup)
    if refs_of(backup, env=alone()) != state["refs"]:
        raise Failed("%s does not have the refs from before the cleanup, so the old history stays" % quoted(backup))
    lost = missing(backup, commit_map(work).keys() | removed_ids(work), env=alone())
    if lost:
        raise Failed("%s lacks %d objects, so the old history stays: %s" % (quoted(backup), len(lost), shown(lost)))


def missing(folder, ids, env=None):
    """Those of ids that the repository in folder does not hold, sorted."""
    out = asked(folder, "cat-file", "--batch-check", stdin="".join(i + "\n" for i in sorted(ids)).encode(), env=env)
    return [line.split(" ")[0] for line in out.decode("ascii").splitlines() if line.endswith(" missing")]


def expire_reflogs(repo):
    """Empties the reflogs of HEAD, the branches and the tags. The list of the stashes is a reflog too, and stays."""
    for name in ("HEAD", *refs_of(repo.top, "refs/heads/", "refs/tags/")):
        if git("-C", repo.top, "reflog", "exists", name).returncode == 0:
            asked(repo.top, "reflog", "expire", "--expire=now", "--expire-unreachable=now", name)


# --- finish

def finish(repo, work, state):
    """Checks the repository and deletes the rewritten copy."""
    check_sound(repo.top, env=os.environ)
    copy = os.path.join(work, "rewritten.git")
    if not remove(copy):
        raise Failed("%s could not be deleted whole" % quoted(copy))


def tell(repo, work, state):
    """Prints how the cleanup has ended. Changes nothing."""
    backup, ids = os.path.join(work, "backup.git"), removed_ids(work)
    left = len(ids) - len(missing(repo.top, ids))
    lines = ["after bytes=%d" % folder_bytes(repo.git_dir)]
    if left:
        lines.append("left versions=%d" % left)
    if os.path.isdir(backup):  # the owner may have deleted it since
        lines.append("backup path=%s bytes=%d" % (quoted(backup), folder_bytes(backup)))
    print(*lines, *push_lines(repo, work, state), sep="\n", flush=True)


def push_lines(repo, work, state):
    """The lines that say what to push: the branches the server had, each only over what it was at there, the tags that
    have another id now, and the branches that only the server has. A branch that lacks a commit the server had gets no
    command, since pushing it would take that commit away there. [] without a remote."""
    # The longest first: one may be called `a`, and another one `a/b`.
    remotes = sorted(os.fsdecode(asked(repo.top, "remote")).split("\n")[:-1], key=len, reverse=True)
    if not remotes:
        return []
    now, then = refs_of(repo.top, "refs/heads/", "refs/tags/", "refs/remotes/"), commit_map(work)
    pushes, others = [], []
    for name, old in sorted(state["refs"].items()):
        rest = name[len("refs/remotes/"):] if name.startswith("refs/remotes/") else ""
        remote = next((r for r in remotes if rest.startswith(r + "/")), None)
        branch = rest[len(remote) + 1:] if remote else ""
        if not remote or branch == "HEAD":
            continue
        here = now.get("refs/heads/" + branch)
        if here:
            if here in (old, now.get(name)):
                continue  # the server has it
            if then.get(old) not in asked(repo.top, "rev-list", here).decode("ascii").split():
                pushes.append("push-behind branch=%s remote=%s" % (quoted(branch), quoted(remote)))
                continue
            # Git does not push a name that is both a branch and a tag.
            what = "refs/heads/" + branch if "refs/tags/" + branch in now else branch
            lease = ["--force-with-lease=refs/heads/%s:%s" % (branch, old)] if then[old] != old else []
            command = ("git", "push", *lease, remote, what)
            pushes.append("push branch=%s command=%s" % (quoted(branch), quoted(" ".join(map(shlex.quote, command)))))
        else:
            others.append("push-other ref=%s" % quoted(rest))
    tags = ["push-tag name=%s" % quoted(name[len("refs/tags/"):]) for name, at in sorted(now.items())
            if name.startswith("refs/tags/") and at != state["refs"].get(name, at)]
    return pushes + tags + others
