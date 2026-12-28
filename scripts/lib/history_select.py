"""What `task-history.sh` reads of a task repository: its history, the big file versions in it, and which of them may
leave git. Nothing here writes. Standard library only."""
import bisect
import collections
import functools
import os
import re
import subprocess
from dataclasses import dataclass, field

from task_git import (FLOOR, LOG_CONFIG, RESOLVER, SUBMODULE, git, ignored_whole, linked_docs, nfc, pickable, quoted,
                      readings, spelled, work_tree)
from tasks import find_config

TASK_DIR = os.path.join(os.path.dirname(RESOLVER), "task-dir.sh")
REGULAR = ("100644", "100755")
COMMIT_WORD = re.compile(rb"(?<![0-9A-Za-z_])[0-9a-f]{7,40}(?![0-9A-Za-z_])")


class Refused(Exception):
    """The command does not go on, and the task repository is unchanged: exit 1."""


class Failed(Exception):
    """A wrong call, or an answer git or a script did not give: exit 2."""


def asked(repo_dir, *args, stdin=None, env=None):
    """What git, run at repo_dir, prints; an answer git does not give raises Failed."""
    run = git("-C", repo_dir, *args, stdin=stdin, env=env)
    if run.returncode != 0:
        name = next(a for a in args if not a.startswith("-") and "=" not in a)
        raise Failed("git %s failed in %s: %s" % (name, repo_dir, run.stderr.decode("utf-8", "replace").strip()))
    return run.stdout


@dataclass
class History:
    """Every commit a ref or HEAD reaches."""
    parents: dict = field(default_factory=dict)  # commit -> its parents; a commit comes before its parents
    entries: list = field(default_factory=list)  # (commit, blob, path) a commit added or changed, in that order


@dataclass(eq=False)
class Repo:
    """A task repository. What is read of it is read once: after a change to it, open it anew."""
    project: str  # the folder of the project config
    top: str      # the top of the work tree; "" when no commit takes the task root: outside git, or ignored whole
    tasks: str    # the task root from top, "" when it is top
    git_dir: str  # the folder that holds the objects and the refs

    @functools.cached_property
    def history(self):
        out = asked(self.top, *LOG_CONFIG, "log", "--all", "--full-history", "-m", "--root", "--raw", "--no-abbrev",
                    "--no-renames", "--topo-order", "--format=tformat:commit %H %P", "-z")
        read, tokens, commit = History(), iter(out.split(b"\0")), None
        for token in tokens:
            head = token.strip(b"\n").decode("ascii")
            if head.startswith("commit "):
                # A merge comes once for each parent, with all of them every time.
                commit, *parents = head.split()[1:]
                read.parents[commit] = parents
            elif head:
                _old_mode, mode, _old_id, blob, _status = head[1:].split(" ")
                path = os.fsdecode(next(tokens))
                if mode != SUBMODULE and blob.strip("0"):
                    read.entries.append((commit, blob, path))
        return read

    @functools.cached_property
    def head_files(self):
        """{path: (mode, blob)} at HEAD, submodules left out; empty before the first commit."""
        if git("-C", self.top, "rev-parse", "--verify", "-q", "HEAD").returncode != 0:
            return {}
        return tree_files(self, "HEAD")

    @functools.cached_property
    def documents(self):
        """[(path, bytes)] of the .md files HEAD holds, links left out."""
        blobs = {p: blob for p, (mode, blob) in self.head_files.items()
                 if mode in REGULAR and p.lower().endswith(".md")}
        content = dict(contents(self, blobs.values()))
        return [(path, content[blob]) for path, blob in blobs.items() if blob in content]


def repository_above(folder):
    """The nearest folder with a .git, folder itself or one above it, whether git reads that repository or not; None
    when there is none."""
    here = os.path.realpath(folder)
    while not os.path.lexists(os.path.join(here, ".git")):
        if here == os.path.dirname(here):
            return None
        here = os.path.dirname(here)
    return here


def open_repo(start):
    """The task repository of the project start lies in. No project config, a task root the config does not give, or a
    repository git does not read raises Failed."""
    run = subprocess.run([RESOLVER, "tasks-root", start], capture_output=True)
    if run.returncode != 0:
        raise Failed(run.stderr.decode("utf-8", "replace").strip())
    root = os.fsdecode(run.stdout).rstrip("\n")
    if not os.path.isdir(root):
        raise Failed("%s is not a folder" % root)
    project = os.path.dirname(find_config(start))
    found = work_tree(root)
    if found is None:
        here = repository_above(root)
        if here:
            said = git("-C", root, "rev-parse", "--show-toplevel").stderr.decode("utf-8", "replace").strip()
            raise Failed("git does not read the repository in %s: %s" % (here, said or "no work tree"))
    if found is None or ignored_whole(root):
        return Repo(project, "", "", "")
    top, prefix = found
    git_dir = os.fsdecode(asked(top, "rev-parse", "--git-common-dir")).rstrip("\n")
    return Repo(project, top, nfc(prefix), os.path.normpath(os.path.join(top, git_dir)))


def tree_files(repo, tree, submodules=False):
    """{path: (mode, blob)} of the files of tree; submodules, whose blob is a commit, only when asked for."""
    found = {}
    for entry in asked(repo.top, "ls-tree", "-r", "-z", "--full-tree", tree).split(b"\0"):
        if entry:
            head, path = entry.split(b"\t", 1)
            mode, _kind, blob = head.decode("ascii").split(" ")
            if submodules or mode != SUBMODULE:
                found[os.fsdecode(path)] = (mode, blob)
    return found


def objects(folder, ids, env=None):
    """(id, kind, bytes) of each of ids the repository in folder holds, each once."""
    ids = sorted(set(ids))
    out = asked(folder, "cat-file", "--batch", stdin="".join(i + "\n" for i in ids).encode(), env=env) if ids else b""
    at = 0
    while at < len(out):
        end = out.index(b"\n", at)
        name, *rest = out[at:end].decode("ascii").split(" ")
        at = end + 1
        if rest != ["missing"]:
            size = int(rest[1])
            yield name, rest[0], out[at:at + size]
            at += size + 1


def contents(repo, ids):
    """(id, bytes) of each of ids the repository holds, each once."""
    return ((name, content) for name, _kind, content in objects(repo.top, ids))


def folder_bytes(folder):
    """The bytes of all files below folder; one that goes away meanwhile, a lock of another process, counts 0."""
    size = 0
    for here, _dirs, names in os.walk(folder):
        for name in names:
            try:
                size += os.lstat(os.path.join(here, name)).st_size
            except FileNotFoundError:
                pass
    return size


@dataclass
class Version:
    """One content of a file, a blob, whatever the paths it has lain under."""
    id: str
    size: int  # as git stores it
    paths: set = field(default_factory=set)    # every path in the history
    current: set = field(default_factory=set)  # the paths at HEAD
    # At the tip of another branch, at a path where HEAD does not have it: the disk does not hold that file.
    elsewhere: bool = False
    # Its path at HEAD that another branch has something else at, above or below, "" when there is none. A checkout of
    # that branch would write over the file, which git ignores by then, and the checkout back would delete it.
    crossed: str = ""
    commits: set = field(default_factory=set)  # those that added a file with it or changed one to it
    last: str = ""                             # its last path in the history


def read_versions(repo):
    """{id: Version} of the versions that take FLOOR bytes or more in git, under any name."""
    ids = sorted({blob for _commit, blob, _path in repo.history.entries})
    if not ids:
        return {}
    out = asked(repo.top, "cat-file", "--batch-check=%(objectname) %(objecttype) %(objectsize:disk)",
                stdin="".join(i + "\n" for i in ids).encode())
    found = {}
    for line in out.decode("ascii").splitlines():
        name, *rest = line.split(" ")
        if rest[0] == "blob" and int(rest[1]) >= FLOOR:
            found[name] = Version(name, int(rest[1]))
    for commit, blob, path in repo.history.entries:
        if blob in found:
            version = found[blob]
            version.last = version.last or path
            version.paths.add(path)
            version.commits.add(commit)
    for path, (_mode, blob) in repo.head_files.items():
        if blob in found:
            found[blob].current.add(path)
    # As a disk may spell them: {the path of a file: [(its version, its path)]}, {a folder: those of the files below it}.
    here, below = collections.defaultdict(list), collections.defaultdict(list)
    for version in found.values():
        for path in version.current:
            here[spelled(path)].append((version, path))
            for folder in folders_above(spelled(path)):
                below[folder].append((version, path))
    tips = asked(repo.top, "for-each-ref", "--format=%(tree)", "refs/heads/").decode("ascii").split()
    for tree in sorted(set(tips)):
        for path, (mode, blob) in tree_files(repo, tree, submodules=True).items():
            if blob in found and path not in found[blob].current:
                found[blob].elsewhere = True
            if repo.head_files.get(path) == (mode, blob):
                continue  # it lies beside the files of HEAD
            name = spelled(path)
            at = [(version, p) for version, p in here.get(name, ()) if version.id != blob] + below.get(name, [])
            for folder in folders_above(name):
                at += here.get(folder, ())
            for version, p in at:
                version.crossed = min(version.crossed or p, p)
    return found


@dataclass
class Groups:
    """The versions that could leave git, biggest first, and those that stay."""
    gone: list = field(default_factory=list)      # at the tip of no branch
    linked: list = field(default_factory=list)    # files of the chosen tasks that a document names
    unlinked: list = field(default_factory=list)  # the other files of the chosen tasks
    kept: list = field(default_factory=list)
    docs: dict = field(default_factory=dict)      # id of a linked version -> the documents that name it, from top
    why: dict = field(default_factory=dict)       # id of a kept version -> (the reason, the path it is about)


def folders_above(path):
    """The folders path lies in, from the topmost down."""
    parts = path.split("/")
    return ["/".join(parts[:n]) for n in range(1, len(parts))]


def task_folders(repo, paths):
    """The folders with a Task.md among paths, the task root and those above it left out."""
    above = {"", repo.tasks, *folders_above(repo.tasks)}
    return {os.path.dirname(nfc(p)) for p in paths if os.path.basename(p) == "Task.md"} - above


def head_tasks(repo):
    """The task folders at HEAD, those of the epics' steps among them."""
    lead = repo.tasks + "/" if repo.tasks else ""
    return {f for f in task_folders(repo, repo.head_files) if f.startswith(lead)}


def task_of(path, folders):
    """The topmost of folders that path lies in, or None."""
    return next((f for f in folders_above(nfc(path)) if f in folders), None)


def named_folder(repo, task):
    """The folder, from top, of the task the owner named; any answer but one task folder raises Failed."""
    run = subprocess.run([TASK_DIR, task, "--from", repo.project], capture_output=True)
    out = os.fsdecode(run.stdout).rstrip("\n")
    if run.returncode == 4:
        raise Failed("--task %s: more than one task:\n%s" % (task, out))
    if run.returncode != 0:
        raise Failed("--task %s: %s" % (task, run.stderr.decode("utf-8", "replace").strip()))
    if not os.path.isfile(os.path.join(out, "Task.md")):
        raise Failed("--task %s: no Task.md in %s" % (task, out))
    found = work_tree(out)
    if found is None or found[0] != repo.top:
        raise Failed("--task %s: %s is not in the task repository" % (task, out))
    return nfc(found[1])


def skipped_paths(repo, skip):
    """The paths of the history that the values of --skip name. With a `/` a value is a file or a folder, from top,
    and one that is or lies in a task folder is meant under every folder that task has lain in; without one it is a
    task, by its folder's name or the id that begins it. One that names none raises Failed."""
    paths = {path for _commit, _blob, path in repo.history.entries}
    then = task_folders(repo, paths)
    found = set()

    def in_task(path):
        """(the name of path's task folder, path from it), or None for a path in no task folder."""
        folder = task_of(path, then)
        return (os.path.basename(folder), nfc(path)[len(folder) + 1:]) if folder else None

    for value in skip:
        if "/" in value:
            name = nfc(os.path.normpath(value))
            hit = {p for p in paths if (nfc(p) + "/").startswith(name + "/")}
            # With a name below it the task folder itself is found too; the slash that is left then ends the path.
            task, below = in_task(name + "/") or (None, "")
            if task:
                hit |= {p for p, (t, rel) in ((p, in_task(p) or (None, "")) for p in paths)
                        if t == task and (rel + "/").startswith(below)}
        else:
            name = nfc(value)
            hit = {p for p in paths if name and any(c == name or c.startswith(name + "-") for c in nfc(p).split("/"))}
        if not hit:
            raise Failed("--skip %s: nothing in the history of the task repository has that name" % (value or "''"))
        found |= hit
    return found


def kept_reason(version, chosen, folders, skipped):
    """(why version, one that is at the tip of a branch or skipped, stays in git, the path that keeps it), or None."""
    current = sorted(version.current)
    if version.paths & skipped:
        return "skipped", next((p for p in current if p in skipped), current[0] if current else version.last)
    outside = [p for p in current if not chosen.intersection(folders_above(nfc(p)))]
    for path in outside:
        if task_of(path, folders):
            return "other-task", path
    if outside:
        return "outside-tasks", outside[0]
    if version.crossed:
        return "other-branch", version.crossed
    if version.elsewhere:
        return "other-branch", current[0] if current else version.last
    # task-size.sh hold could not hide such a file.
    unnamed = [p for p in current if quoted(p) != p]
    return ("name", unnamed[0]) if unnamed else None


def outside_docs(repo, wanted):
    """{path: the documents of the repository that name it by its task folder} for wanted, {task folder: its files, from
    top}: the folder's name, a `/`, and either the file's path from that folder, whatever is in it, or the file's name
    with no whitespace and no `)` before it."""
    files = collections.defaultdict(list)
    for folder, paths in wanted.items():
        files[spelled(os.path.basename(folder))] += [
            (spelled(os.path.basename(p)), spelled(nfc(p)[len(folder) + 1:]), p) for p in paths]
    found = collections.defaultdict(set)
    if not files:
        return found
    # A path may go through one task folder into another, so what follows a name is looked at and not passed.
    names = re.compile("(%s)/(?=([^\\s)]*))" % "|".join(re.escape(n) for n in sorted(files, key=len, reverse=True)))
    for doc, content in repo.documents:
        text = readings(content.decode("utf-8", "surrogateescape"))
        for folder, start, end in {(m.group(1), m.start(2), m.end(2)) for m in names.finditer(text)}:
            for name, rel, path in files[folder]:
                if text.find(name, start, end + len(name)) != -1 or text.startswith(rel, start):
                    found[path].add(nfc(doc))
    return found


def documents_of(repo, paths, folders):
    """{path: the sorted documents, from top, that name it} for paths, files of tasks at HEAD; a path no document names
    is left out."""
    wanted = collections.defaultdict(list)
    for path in paths:
        wanted[task_of(path, folders)].append(path)
    found = outside_docs(repo, wanted)
    for folder, files in wanted.items():
        root = os.path.join(repo.top, folder)
        # A task folder deleted from the disk and not yet from git has no documents there.
        docs_of = linked_docs(root) if os.path.isdir(root) else lambda path: []
        for path in files:
            found[path].update(nfc(os.path.relpath(doc, repo.top)) for doc in docs_of(nfc(path)[len(folder) + 1:]))
    return {path: sorted(docs) for path, docs in found.items() if docs}


def group(repo, versions, tasks, skip):
    """versions, of read_versions, as Groups. A version is passed over unless every path it has had is pickable:
    what a document once held stays, though it had another name before. Files of the tasks in DONE/, and of tasks, the
    ids the owner named, may go; skip is what --skip gave."""
    folders = head_tasks(repo)
    done = os.path.join(repo.tasks, "DONE")
    chosen = {f for f in folders if os.path.dirname(f) == done} | {named_folder(repo, t) for t in tasks}
    # A task named with --task may have no Task.md in git yet.
    folders |= chosen
    skipped = skipped_paths(repo, skip)
    groups, stays_on_disk = Groups(), []
    for version in sorted(versions.values(), key=lambda v: (-v.size, v.last, v.id)):
        if not all(map(pickable, version.paths)):
            continue
        reason = kept_reason(version, chosen, folders, skipped)
        if reason:
            groups.kept.append(version)
            groups.why[version.id] = reason
        elif version.current:
            stays_on_disk.append(version)
        else:
            groups.gone.append(version)
    named = documents_of(repo, {p for v in stays_on_disk for p in v.current}, folders)
    for version in stays_on_disk:
        docs = sorted({doc for p in version.current for doc in named.get(p, ())})
        if docs:
            groups.docs[version.id] = docs
        (groups.linked if docs else groups.unlinked).append(version)
    return groups


def selection(groups, linked):
    """The versions that leave git when the owner takes the linked files too ("take") or keeps them ("keep")."""
    return groups.gone + groups.unlinked + (groups.linked if linked == "take" else [])


def signed_commits(repo):
    """The commits that carry a signature: their own, or the tag they merged, which git keeps for its signature."""
    return {name for name, content in contents(repo, repo.history.parents)
            if re.search(rb"^(gpgsig(-sha256)?|mergetag) ", content.partition(b"\n\n")[0], re.M)}


def signed_tags(repo):
    """The number of annotated tags that carry a signature."""
    out = asked(repo.top, "for-each-ref", "--format=%(objecttype) %(if)%(contents:signature)%(then)signed%(end)",
                "refs/tags/")
    return out.decode("ascii").splitlines().count("tag signed")


def changed_commits(repo, chosen, signed=None):
    """(how many commits get another id when the versions chosen leave git, how many of them a remote-tracking ref
    reaches). Those are the commits that brought one in, the signed ones, whose signature the rewriting drops, and all
    that come after either. signed is signed_commits's answer, when the caller has it."""
    if not chosen:
        return 0, 0
    parents = repo.history.parents
    changed = set().union(*(v.commits for v in chosen), signed_commits(repo) if signed is None else signed)
    for commit in reversed(list(parents)):
        if commit not in changed and any(p in changed for p in parents[commit]):
            changed.add(commit)
    pushed = asked(repo.top, "rev-list", "--remotes").decode("ascii").split()
    return len(changed), len(changed.intersection(pushed))


def mentions(text, commits):
    """(the match, the commit) for each word of text, bytes, that begins the id of exactly one of commits."""
    ids = sorted(commits)
    for match in COMMIT_WORD.finditer(text):
        word = match.group().decode("ascii")
        at = bisect.bisect_left(ids, word)
        if at < len(ids) and ids[at].startswith(word) and not (at + 1 < len(ids) and ids[at + 1].startswith(word)):
            yield match, ids[at]


def task_sizes(repo, groups):
    """[(folder name, status, {group name: bytes})] for the tasks the versions of gone, linked and unlinked belong to,
    the most bytes first; "." is what lies in no task folder. A task is known by the name of its folder, so that a gone
    file of one that moved since counts with it."""
    then = task_folders(repo, (path for _commit, _blob, path in repo.history.entries))
    status = {}
    for folder in sorted(head_tasks(repo)):
        status.setdefault(os.path.basename(folder), status_of(repo, folder))
    sizes = collections.defaultdict(lambda: dict.fromkeys(("gone", "linked", "unlinked"), 0))
    for name in ("gone", "linked", "unlinked"):
        for version in getattr(groups, name):
            folder = task_of(min(version.current) if version.current else version.last, then)
            task = os.path.basename(folder) if folder else "."
            status.setdefault(task, status_of(repo, folder) if folder else "none")
            sizes[task][name] += version.size
    return [(task, status[task], sizes[task])
            for task in sorted(sizes, key=lambda t: (-sum(sizes[t].values()), t))]


def status_of(repo, folder):
    """The name of the status folder a task folder lies in, "none" for one directly in the task root."""
    above = os.path.dirname(folder)
    return "none" if above in ("", repo.tasks) else os.path.basename(above)
