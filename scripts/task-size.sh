#!/usr/bin/env bash
# Measures what a task folder takes in git against its [TASK_SIZE] limit, before a commit makes the size
# permanent: a file once committed stays in the history when it is deleted later. Keeps the files the owner
# leaves out of git on this disk. Says at the end of a run what the folder weighs, and what in it may go.
#
# Usage: scripts/task-size.sh plan <task dir> [--set task_size.git=<n>] [--exclude <path>]…
#          Reads only. Measures <task dir> and each of its *.step/ folders, any depth, each on its own files, the
#          steps below it left out, against its own `git` limit in MB (1 MB is 1 000 000 bytes; 0 turns the check
#          off; a step without a Task.md takes the limit of the folder above). --set is this run's own word: it
#          goes to resolve-settings.sh as its --set for the task folder and every step, and beats what any of them
#          says. --exclude names a file or a folder, from <task dir>, that the commit already leaves out.
#          The size of a folder is its history plus the addition. History: every version of its files that any ref
#          reaches, at the size git stores it, the folder looked up by its name wherever it lies in the repository,
#          a step by its epic's name and its own. A version whose content this copy of the repository lacks counts 0,
#          and stderr says how many; a clone that lacks the folder listings too (`--filter=tree:0`) has no history to
#          read, and the exit code is 2. Addition: the new and changed files a commit would take, at the size zlib
#          gives. A file whose content a ref already reaches weighs 0, and so does one that Git LFS keeps elsewhere:
#          it has the attribute filter=lfs, and the git config gives filter.lfs.clean or filter.lfs.process a command
#          (without one git commits the whole file). Run.json, a nested repository and a submodule are not counted. A
#          step git ignores whole is measured only when the commit would take a changed tracked file from it.
#          Prints, for each folder over its limit, in path order,
#          `over root=<folder> history=<bytes> add=<bytes> limit=<bytes> left=<bytes>`, `.` for <task dir> itself,
#          left the size without the files picked, then those files, biggest first, until the rest fits:
#          `pick bytes=<n> linked=<yes|no> tracked=<yes|no> path=<path>`, the path from <task dir>. linked=yes: a
#          .md file of the task, its epic or a step names the file or a folder it lies in, in any case, with Markdown's
#          backslashes or percent-encoding too; no other document is read. tracked=yes: the index holds the path, so a
#          .gitignore line would not hide it. Never picked: a .md file, kept.txt, .gitignore, a file under 100 000
#          compressed bytes, and a name with a control character or bytes that are not UTF-8, which stderr names.
#          Outside git, or with the task folder itself ignored, prints nothing.
#        scripts/task-size.sh hold <task dir> <path>…
#          Hides files from git for good, so that they stay on this disk only. Each <path> is one plan prints, from
#          <task dir>, taken as it is, a leading `--` too. It goes into the .gitignore of the task folder it belongs
#          to, <task dir> or the *.step/ it lies in, as a line of the block between `# spine task_size: begin` and
#          `# spine task_size: end`. The block always goes last in the file, after the owner's lines, which stay; without
#          such lines it hides the .gitignore too, unless the index holds it. The block is not built anew: the names
#          already in it stay, and a name whose file is gone goes. A line the owner wrote in the block stays too, in
#          its order, before the names. To commit a held file after all, raise the limit in Task.md and remove the
#          file's line from the block: with the line alone removed plan picks the file again. A file the index holds
#          is not written, since the line would not hide it. evidence.sh clean keeps the files of the block, and
#          evidence.sh local names them. All is decided before the first file is written. Outside git, or with the
#          task folder itself ignored, writes nothing.
#          Prints nothing.
#        scripts/task-size.sh exclude <task dir> <path>…
#          Reads only. Prints, for each <path>, from <task dir>, in the order given, one line: the git pathspec that keeps
#          the file out of `git -C <task dir> add` and `commit`, whether git ignores it, holds it or sees it as new:
#          `:(exclude,glob)\<path>`, with a backslash before the first character and before each `\`, `*`, `?`, `[` and
#          `]`. The leading backslash makes git read the path as a pattern: `git add` fails on an exclude without one
#          when the file is ignored or lies in an ignored folder. A path that ends in `/`, a folder holding a
#          repository of its own, keeps that `/`: without it `git add` takes the repository. The file need not be
#          there. When one path is refused nothing is printed.
#        scripts/task-size.sh report <task dir> [--set task_size.<git|disk>=<n>]…
#          Reads only. Measures the same folders, each on its own files, against both limits; --set as in plan. Disk:
#          the sizes of the files that lie there, raw/ and what git ignores too, a step git ignores whole as well; a
#          link counts as itself, and a repository is not entered. Git: the history as plan has it; a file not
#          committed yet is not in it. Prints, in this order:
#          `size disk=<bytes> git=<bytes>|none` for <task dir>, its steps left out; none outside git, or with the
#          task folder itself ignored: every file below is then git=no.
#          `git-over root=<folder> git=<bytes> limit=<bytes>` for each folder whose history is over its `git` limit,
#          a step git ignores whole left out. Deleting files does not make it smaller.
#          `disk-over root=<folder> disk=<bytes> limit=<bytes>` for each folder over its `disk` limit, and after each:
#          up to ten `big bytes=<n> git=<yes|no> linked=<yes|no> path=<path>`, the five biggest files, then the five
#          biggest folders, whose paths end in `/`; one of them may lie in another. git=yes: the index holds the
#          file, for a folder every file in it. linked=yes: as in plan, for a folder one file in it is enough.
#          `free files=<n> bytes=<n>` and the ten biggest as `free path=<path>`: the files the owner may delete, none
#          of them in the index, linked, or kept out of git by the block of hold; outside git that block is not read.
#          Never among them: a link, a file in an Attachments/ folder, a .md file, kept.txt, .gitignore, Run.json and
#          .DS_Store. Without such files there is no free line.
#          Paths are from <task dir>; one with a control character or bytes that are not UTF-8 is in git's quotes.
# Exit: 0: done, no file picked. 1: plan picked a file. 2: usage, a folder without Task.md, a --set the resolver
#       does not take, settings or a file that cannot be read, a git command that failed, a repository git does not
#       read, a path given to hold that is outside <task dir>, no file, below a link or a repository, of a kind plan
#       never picks or with a line break in its name, a .gitignore that is no regular file or cannot be written, a
#       path given to exclude that is outside <task dir> or has a control character or bytes that are not UTF-8, or
#       any other error.
set -uo pipefail

exec python3 - "$(cd -- "$(dirname -- "$0")" && pwd)/$(basename -- "$0")" "$@" <<'PY'
import os, re, stat, sys, urllib.parse, zlib

SCRIPT = sys.argv[1]
ARGS = sys.argv[2:]
MB = 1000000
# A file under this many compressed bytes is never picked: with the limit used up by the history alone, the small
# excerpts and screenshots of a task are still committed.
FLOOR = 100000
CHUNK = 1 << 20
SUBMODULE = "160000"
# Settings of the owner's git config that change what `git log --raw` prints.
LOG_CONFIG = ("-c", "log.diffMerges=separate", "-c", "log.showRoot=true", "-c", "log.showSignature=false")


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


def warn(msg):
    print("task-size: " + msg, file=sys.stderr)


def usage(msg, full=False):
    warn(msg)
    if full:
        print(usage_text(), file=sys.stderr)
    sys.exit(2)


sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(os.path.dirname(SCRIPT), "lib"))
try:
    from task_git import (SIZE_BEGIN, SIZE_END, folder_ignored, git, held, ignore_line, ignore_lines, ignore_text,
                          ignored_whole, is_repo, line_name, nfc, quoted, settings_of, size_lines, spelled,
                          split_block, step_parts, work_tree, write_ignore)
except Exception as e:
    # Python's own exit 1 would read as a picked file.
    usage("scripts/lib/task_git.py cannot be loaded: %s: %s" % (type(e).__name__, e))


def asked(top, *args, stdin=None):
    """What git, run at top, prints; an answer git does not give stops the run."""
    run = git("--no-literal-pathspecs", "-C", top, *args, stdin=stdin)
    if run.returncode != 0:
        name = next(a for a in args if not a.startswith("-") and "=" not in a)
        usage("git %s failed in %s: %s" % (name, top, run.stderr.decode("utf-8", "replace").strip()))
    return run.stdout


def repo_of(task):
    """work_tree's (top, prefix), or None outside git. A .git in the folder or above it that git gives no answer about,
    a repository of another owner for one, stops the run: taken for no repository, it would let a big file into a
    commit and offer a file git holds for deletion."""
    repo = work_tree(task)
    if repo is None:
        here = os.path.realpath(task)
        while not os.path.lexists(os.path.join(here, ".git")):
            if here == os.path.dirname(here):
                return None
            here = os.path.dirname(here)
        said = git("-C", task, "rev-parse", "--show-toplevel").stderr.decode("utf-8", "replace").strip()
        usage("git does not read the repository in %s: %s" % (here, said or "the task folder is not in its work tree"))
    return repo


def commit_repo(task):
    """repo_of's (top, prefix), or None where no commit takes the task folder: outside git, or ignored whole."""
    repo = repo_of(task)
    return None if repo is None or ignored_whole(task) else repo


def task_args(args, keys, options=()):
    """(the task folder, the resolver's --set arguments, {option: its values}) of a subcommand that takes
    <task dir>, --set for the keys of task_size named in keys, and options, each with a value."""
    pos, run_set, given = [], [], {o: [] for o in options}
    while args:
        a = args.pop(0)
        if a == "--set":
            pair = args.pop(0) if args else ""
            if not re.fullmatch(r"task_size\.(?:%s)=\S(.*\S)?" % "|".join(keys), pair):
                usage("--set %s: %s takes %s" % (pair, cmd, ", ".join("task_size.%s=<n>" % k for k in keys)))
            run_set += ["--set", pair]
        elif a in given:
            if not args:
                usage(a + " needs a value")
            given[a].append(args.pop(0))
        elif a.startswith("--"):
            usage("unknown option " + a)
        else:
            pos.append(a)
    if len(pos) != 1:
        usage(cmd + " takes <task dir>", full=True)
    task = os.path.abspath(pos[0])
    if not os.path.isfile(os.path.join(task, "Task.md")):
        usage("%s is not a task folder (no Task.md in it)" % pos[0])
    if run_set:
        answer, _said = settings_of(task, run_set)
        for pair in run_set[1::2]:
            # Unreadable settings stop folders().
            if answer is not None and answer["sources"].get(pair.split("=")[0]) != "run":
                usage("--set %s: not a value the resolver takes" % pair)
    return task, run_set, given


def folders(task, run_set, taken=(), ignored=False):
    """[(path from task, {"git": bytes, "disk": bytes})] for task, as ".", and its *.step/ folders, any depth, in path
    order; run_set is the --set of this run, for every one of them. Not entered: a link, a repository, a folder that
    is ignored itself, unless taken, composed paths from task, holds it: a commit takes a file from that one all the
    same. With ignored every ignored one is entered. Settings that cannot be read stop the run."""
    found, said_before = [], set()

    def visit(folder, rel, above):
        limits = above
        if above is None or os.path.lexists(os.path.join(folder, "Task.md")):
            answer, said = settings_of(folder, run_set)
            sizes = (answer or {}).get("task_size")
            if not isinstance(sizes, dict) or not all(isinstance(sizes.get(k), int) for k in ("git", "disk")):
                sys.stderr.write(said)
                usage("the settings of %s cannot be read" % folder)
            for line in said.splitlines():
                # A step's answer repeats what the files above it were told.
                if "TASK_SIZE" in line and line not in said_before:
                    said_before.add(line)
                    print(line, file=sys.stderr)
            limits = {k: sizes[k] * MB for k in ("git", "disk")}
        found.append((rel, limits))
        for entry in sorted(os.scandir(folder), key=lambda e: e.name):
            below = entry.name if rel == "." else rel + "/" + entry.name
            if (entry.name.endswith(".step") and entry.is_dir(follow_symlinks=False) and not is_repo(entry.path)
                    and (ignored or nfc(below) in taken or not folder_ignored(entry.path))):
                visit(entry.path, below, limits)

    visit(task, ".", None)
    return found


def files_below(folder, enter=lambda entry: True):
    """The paths of the files below folder, a link being one of them. Enters no link, no repository, and no folder
    directly in folder that enter turns down. A folder that cannot be listed stops the run."""
    for entry in sorted(os.scandir(folder), key=lambda e: e.name):
        if not entry.is_dir(follow_symlinks=False):
            yield entry.path
        elif enter(entry) and not is_repo(entry.path):
            yield from files_below(entry.path)


def own_files(folder):
    """The paths of the files of a task folder without those of its steps, as files_below has them."""
    return files_below(folder, lambda entry: not entry.name.endswith(".step"))


def raw_entries(out):
    """(mode, object id, path as bytes) of the new side of each entry of git's `--raw -z` output."""
    tokens = iter(out.split(b"\0"))
    for token in tokens:
        head = token.strip(b"\n")
        if head.startswith(b":"):
            _old_mode, mode, _old_id, new_id, _status = head[1:].decode("ascii").split(" ")
            yield mode, new_id, next(tokens)


def objects(top, ids, fields):
    """{id: the fields cat-file gives for it} for those of ids the repository has as an object."""
    if not ids:
        return {}
    out = asked(top, "cat-file", "--batch-check=%(objectname) " + fields,
                stdin="".join(i + "\n" for i in sorted(ids)).encode())
    found = {}
    for line in out.decode("ascii").splitlines():
        name, *rest = line.split(" ")
        if rest != ["missing"]:
            found[name] = rest
    return found


def versions(top, chain):
    """The ids of every version of the files of a task folder that a ref reaches. chain is the folder's name, for a
    step the names from its topmost task folder down; it is looked up anywhere in the repository, so a move from
    one status folder to another keeps the count."""
    names = [re.sub(r"([\\*?\[])", r"\\\1", nfc(c)) for c in chain]
    out = asked(top, *LOG_CONFIG, "log", "--all", "--full-history", "-m", "--raw", "--no-abbrev", "--no-renames",
                "--format=", "-z", "--", ":(top,glob)" + "/".join(["**", *names, "**"]),
                ":(top,exclude,glob)" + "/".join(["**", *names, "*.step", "**"]))
    return {new_id for mode, new_id, _path in raw_entries(out) if mode != SUBMODULE and new_id.strip("0")}


def stored_size(top, ids):
    """The bytes git stores for the blobs ids; one this copy of the repository lacks counts 0."""
    found = objects(top, ids, "%(objecttype) %(objectsize:disk)")
    if len(found) < len(ids):
        warn("file versions this copy of the repository lacks, counted as 0: %d" % (len(ids) - len(found)))
    return sum(int(size) for kind, size in found.values() if kind == "blob")


def history(top, chain):
    """The bytes that every version of the files of a task folder takes in git; chain as versions has it."""
    return stored_size(top, versions(top, chain))


def chain_of(prefix, rel):
    """The names from the topmost task folder down to the task folder rel: prefix is the path of the task given on the
    command line from the top of the work tree, and rel is from that task. Empty when the work tree is the task."""
    parts = [c for c in prefix.split("/") if c]
    first = len(parts) - 1
    while first > 0 and parts[first].endswith(".step"):
        first -= 1
    return parts[max(first, 0):] + ([] if rel == "." else rel.split("/"))


def added_paths(top, prefix):
    """The paths, from top, of the files below prefix a commit would add or change, staged or not."""
    spec = ["--", *([":(top,literal)" + prefix] if prefix else [])]
    # A folder that is a repository is listed as `<folder>/`.
    paths = {os.fsdecode(p) for p in asked(top, "ls-files", "--others", "--exclude-standard", "-z", *spec).split(b"\0")
             if p and not p.endswith(b"/")}
    head = "HEAD"
    if git("-C", top, "rev-parse", "--verify", "-q", "HEAD").returncode != 0:
        # Before the first commit everything in the index is new: compared with the empty tree, whose id depends on
        # the repository's hash.
        head = asked(top, "hash-object", "-t", "tree", "--stdin", stdin=b"").decode("ascii").strip()
    out = asked(top, "diff-index", "--raw", "--no-abbrev", "--no-renames", "--diff-filter=AMT", "-z", head, *spec)
    paths.update(os.fsdecode(path) for mode, _id, path in raw_entries(out) if mode != SUBMODULE)
    return sorted(paths)


def in_lfs(top, paths):
    """Those of paths, from top, whose content Git LFS keeps outside the repository: they have its attribute, and the
    config holds a command for it. Without one git ignores the attribute and stores the whole file."""
    if not paths:
        return set()
    run = git("-C", top, "config", "-z", "--get-regexp", r"^filter\.lfs\.(clean|process)$")
    if run.returncode not in (0, 1):
        usage("git config failed in %s: %s" % (top, run.stderr.decode("utf-8", "replace").strip()))
    # `<key>\n<value>` each; the last value of a key counts, and an empty one is no command.
    commands = dict(entry.partition(b"\n")[::2] for entry in run.stdout.split(b"\0") if entry)
    if not any(commands.values()):
        return set()
    out = asked(top, "check-attr", "-z", "--stdin", "filter", stdin=b"".join(os.fsencode(p) + b"\0" for p in paths))
    values = out.split(b"\0")[2::3]
    return {path for path, value in zip(paths, values) if value == b"lfs"}


def content_ids(top, paths):
    """The object id a commit would give the content of each of paths, in their order; nothing is written."""
    if not paths:
        return []
    # One path per line, each in the quotes git reads: a name may hold a line break or begin with a quote.
    escaped = {"\\": "\\\\", '"': '\\"', "\n": "\\n", "\r": "\\r"}
    lines = "".join('"%s"\n' % "".join(escaped.get(c, c) for c in p) for p in paths)
    return asked(top, "hash-object", "--stdin-paths", stdin=os.fsencode(lines)).decode("ascii").split()


def zlib_size(path):
    """The size of the file at path compressed as git compresses a new object."""
    packer, size = zlib.compressobj(), 0
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(CHUNK), b""):
            size += len(packer.compress(chunk))
    return size + len(packer.flush())


def weights(top, paths, known):
    """{path: the bytes a commit of it adds} for paths, from top; known holds the ids of the history already read."""
    modes = {p: os.lstat(os.path.join(top, p)).st_mode for p in paths}
    # Git stores a link as the few bytes of its target.
    out = {p: len(os.fsencode(os.readlink(os.path.join(top, p)))) for p in paths if stat.S_ISLNK(modes[p])}
    files = [p for p in paths if stat.S_ISREG(modes[p])]
    # An LFS file is not hashed: its filter would copy it into the LFS store.
    lfs = in_lfs(top, files)
    out.update((p, 0) for p in lfs)
    files = [p for p in files if p not in lfs]
    ids = content_ids(top, files)
    # An object that a `git add` left behind, taken back before a commit, is in the repository, but no ref reaches it:
    # the commit would make it permanent, so its content is weighed as new.
    held = set(known)
    unsure = objects(top, set(ids) - held, "%(objecttype)")
    if unsure:
        reached = asked(top, "rev-list", "--objects", "--no-object-names", "--missing=allow-any", "--all")
        held.update(unsure.keys() & set(reached.decode("ascii").split()))
    out.update((p, 0 if i in held else zlib_size(os.path.join(top, p))) for p, i in zip(files, ids))
    return out


def linked(task):
    """A function that says of a path from task whether a .md file below the topmost task folder names the file, or a
    folder above it by its path from the task folder the file belongs to. Percent-encoding and Markdown's backslash
    before punctuation are read too, and case does not count: on many a disk a link in another case opens."""
    root = task
    while root.endswith(".step"):
        root = os.path.dirname(root)
    texts = []
    for path in files_below(root):
        if path.lower().endswith(".md") and os.path.isfile(path):
            with open(path, encoding="utf-8", errors="surrogateescape") as fh:
                texts.append(fh.read())
    plain = "\n".join(texts)
    bare = re.sub(r"\\([!-/:-@\[-`{-~])", r"\1", plain)
    texts = {spelled(t) for p in (plain, bare) for t in (p, urllib.parse.unquote(p, errors="surrogateescape"))}
    named = {}

    def folder_named(folder):
        if folder not in named:
            link = re.compile(re.escape(folder) + r"/?(?:[)>#?\"'`\s]|\Z)")
            named[folder] = any(link.search(t) for t in texts)
        return named[folder]

    def is_linked(path):
        parts = [spelled(p) for p in step_parts(path)]
        return (any(parts[-1] in t for t in texts)
                or any(folder_named("/".join(parts[:n])) for n in range(1, len(parts))))
    return is_linked


def pickable(path):
    """True when the file at path may be left out of a commit for its size; a document and the lists the evidence
    folders are read by go with every commit."""
    name = os.path.basename(path)
    return not name.lower().endswith(".md") and name not in ("kept.txt", ".gitignore")


def index_paths(top):
    """Every path the index holds, spelled, from the top of the work tree."""
    return {spelled(os.fsdecode(p)) for p in asked(top, "ls-files", "-z").split(b"\0") if p}


def plan(args):
    task, run_set, given = task_args(args, ("git",), ("--exclude",))
    repo = commit_repo(task)
    if repo is None:
        return 0
    top, prefix = repo
    out_of_commit = {nfc(os.path.normpath(p)) for p in given["--exclude"]}
    lead = len(prefix) + 1 if prefix else 0
    # Git prints a path composed, a disk may hold it decomposed: the folders are told apart in one spelling.
    added, taken = {}, set()
    for full in added_paths(top, prefix):
        path = full[lead:]
        parts = nfc(path).split("/")
        own = step_parts(nfc(path))
        steps = parts[:len(parts) - len(own)]
        if own == ["Run.json"] or any("/".join(parts[:n]) in out_of_commit for n in range(1, len(parts) + 1)):
            continue
        added.setdefault("/".join(steps) or ".", []).append(path)
        taken.update("/".join(steps[:n]) for n in range(1, len(steps) + 1))
    limits = {rel: sizes["git"] for rel, sizes in folders(task, run_set, taken) if sizes["git"]}
    if not limits:
        return 0
    added = {rel: added.get(nfc(rel), []) for rel in limits}
    past = {rel: versions(top, chain_of(prefix, rel)) for rel in limits}
    weight = weights(top, [os.path.join(prefix, p) for paths in added.values() for p in paths],
                     set().union(*past.values()))
    lines, picks, unnamed = [], [], []
    for rel, limit in limits.items():
        sizes = {p: weight.get(os.path.join(prefix, p), 0) for p in added[rel]}
        before, add = stored_size(top, past[rel]), sum(sizes.values())
        left, chosen = before + add, []
        if left <= limit:
            continue
        for path in sorted(sizes, key=lambda p: (-sizes[p], p)):
            if left <= limit or sizes[path] < FLOOR:
                break
            if not pickable(path):
                continue
            if quoted(path) != path:
                unnamed.append(path)
                continue
            chosen.append((path, sizes[path]))
            left -= sizes[path]
        lines.append(("over root=%s history=%d add=%d limit=%d left=%d" % (quoted(nfc(rel)), before, add, limit, left),
                      chosen))
        picks += chosen
    for path in unnamed:
        warn("%s is big, but a name with a control character or bytes that are not UTF-8 cannot be picked"
             % quoted(path))
    if picks:
        is_linked = linked(task)
        index = index_paths(top)
    for over, chosen in lines:
        print(over)
        for path, size in chosen:
            print("pick bytes=%d linked=%s tracked=%s path=%s"
                  % (size, "yes" if is_linked(path) else "no",
                     "yes" if spelled(os.path.join(prefix, path)) in index else "no", path))
    return 1 if picks else 0


def on_disk(root, rel):
    """rel, a path from root, in the spelling the disk holds, or None when no file lies there. Git prints a path
    composed, and a disk may hold it decomposed or, where case does not matter, in another case."""
    here, out = root, []
    for part in rel.split("/"):
        try:
            names = os.listdir(here)
        except (FileNotFoundError, NotADirectoryError):
            return None
        same = [n for n in names if n == part] or [n for n in names if nfc(n) == nfc(part)]
        if not same and os.path.lexists(os.path.join(here, part)):
            same = [n for n in names if spelled(n) == spelled(part)]
        if not same:
            return None
        out.append(same[0])
        here = os.path.join(here, same[0])
    return None if os.path.isdir(here) and not os.path.islink(here) else "/".join(out)


def holdable(task, given):
    """given, a path from task, as the disk spells it. A path no line of the task's .gitignore files could hide, or a
    file that goes with every commit, stops the run."""
    path = os.path.normpath(given)
    if os.path.isabs(path) or path.split("/")[0] in (".", ".."):
        usage("hold: %s is not a path inside the task folder, nothing written" % (quoted(given) or "''"))
    rel = on_disk(task, path)
    if rel is None:
        usage("hold: no file at %s, nothing written" % quoted(given))
    if "\n" in rel or "\r" in rel:
        usage("hold: a name with a line break cannot be hidden: %s, nothing written" % quoted(given))
    if not pickable(rel):
        usage("hold: %s goes with every commit, nothing written" % quoted(given))
    folder = task
    for part in rel.split("/")[:-1]:
        folder = os.path.join(folder, part)
        if os.path.islink(folder) or is_repo(folder):
            usage("hold: %s lies below a link or a repository, nothing written" % quoted(given))
    return rel


def held_file(root, line):
    """(True when line, of the block in root's .gitignore, is one hold writes; True when it still counts). hold writes
    the name of a file, and the line goes with the file. A pattern, a comment or a folder's name is the owner's."""
    name = line_name(line)
    if name is None or name.endswith("/") or ignore_line(name) != line or os.path.isdir(os.path.join(root, name)):
        return False, True
    return True, on_disk(root, name) is not None


def hold(args):
    if len(args) < 2 or args[0].startswith("--"):
        usage("hold takes <task dir> and the paths to keep out of git", full=True)
    task = os.path.abspath(args[0])
    if not os.path.isfile(os.path.join(task, "Task.md")):
        usage("%s is not a task folder (no Task.md in it)" % args[0])
    paths = [holdable(task, p) for p in args[1:]]
    repo = commit_repo(task)
    if repo is None:
        return 0
    top, prefix = repo
    index = index_paths(top)
    new = {}
    for rel in paths:
        if spelled(os.path.join(prefix, rel)) not in index:
            own = "/".join(step_parts(rel))
            new.setdefault(rel[:len(rel) - len(own)], []).append(own)
    writes = []
    for step, files in new.items():
        root = os.path.join(task, step)
        ignore = os.path.join(root, ".gitignore")
        if os.path.islink(ignore) or (os.path.lexists(ignore) and not os.path.isfile(ignore)):
            usage("hold: %s is not a regular file, nothing written" % ignore)
        old = ignore_text(ignore)
        own, _block, _first, _last = split_block(old, SIZE_BEGIN, SIZE_END)
        # The order of the owner's patterns is their meaning: a later one may take back what an earlier one hides.
        theirs, lines = [], set()
        for line in size_lines(old, unclosed=False):
            ours, stays = held_file(root, line)
            if line == "/.gitignore" or not stays:
                continue
            if ours:
                lines.add(line)
            else:
                theirs.append(line)
        for rel in files:
            lines.update(ignore_lines(root, rel))
        if not own.strip():
            own = ""
        elif not own.endswith("\n"):
            own += "\n"
        # A .gitignore the owner committed is in git whatever it says.
        hides_itself = not own and spelled(os.path.join(prefix, step, ".gitignore")) not in index
        text = own + "\n".join([SIZE_BEGIN, *(["/.gitignore"] if hides_itself else []), *theirs, *sorted(lines),
                                SIZE_END]) + "\n"
        if text != old:
            writes.append((ignore, text))
    for ignore, text in writes:
        write_ignore(ignore, text)
    return 0


def exclude(args):
    if len(args) < 2 or args[0].startswith("--"):
        usage("exclude takes <task dir> and the paths to leave out of a commit", full=True)
    if not os.path.isfile(os.path.join(args[0], "Task.md")):
        usage("%s is not a task folder (no Task.md in it)" % args[0])
    out = []
    for given in args[1:]:
        path = os.path.normpath(given)
        if os.path.isabs(path) or path.split("/")[0] in (".", ".."):
            usage("exclude: %s is not a path inside the task folder" % (quoted(given) or "''"))
        if quoted(path) != path:
            usage("exclude: a name with a control character or bytes that are not UTF-8: %s" % quoted(given))
        if given.endswith("/"):
            path += "/"
        # The first character gets its backslash whatever it is, and only one.
        out.append(":(exclude,glob)" + re.sub(r"^.|[\\*?\[\]]", r"\\\g<0>", path))
    print("\n".join(out))
    return 0


def may_go(parts):
    """True when the file, given as the components of its path from its task folder, may be offered for deletion once
    git does not hold it and no document of the task names it: it is not the owner's own and not a file the scripts
    read."""
    return (pickable(parts[-1]) and parts[-1] not in ("Run.json", ".DS_Store")
            and not any(p.casefold() == "attachments" for p in parts[:-1]))


def print_biggest(task, rel, sizes, committed, in_index, is_linked, is_held):
    """Prints the big and the free lines of rel, a task folder of task; sizes is {path from the task: bytes} of its files,
    committed is False where no commit takes the task folder."""
    lead = 0 if rel == "." else len(rel) + 1
    inside = {}
    for path in sizes:
        parts = path[lead:].split("/")
        for n in range(1, len(parts)):
            inside.setdefault(path[:lead] + "/".join(parts[:n]) + "/", []).append(path)
    totals = {folder: sum(sizes[p] for p in paths) for folder, paths in inside.items()}

    def biggest(weight, count):
        return sorted(weight, key=lambda p: (-weight[p], p))[:count]

    for weight in (sizes, totals):
        for path in biggest(weight, 5):
            files = inside[path] if weight is totals else [path]
            print("big bytes=%d git=%s linked=%s path=%s"
                  % (weight[path], "yes" if committed and all(map(in_index, files)) else "no",
                     "yes" if any(map(is_linked, files)) else "no", quoted(path)))
    free = {p: size for p, size in sizes.items()
            if may_go(p[lead:].split("/")) and not os.path.islink(os.path.join(task, p))
            and not in_index(p) and not is_linked(p) and not is_held(p)}
    if free:
        print("free files=%d bytes=%d" % (len(free), sum(free.values())))
        for path in biggest(free, 10):
            print("free path=" + quoted(path))


def report(args):
    task, run_set, _given = task_args(args, ("git", "disk"))
    repo = commit_repo(task)
    limits = dict(folders(task, run_set, ignored=True))
    sizes = {rel: {os.path.relpath(p, task): os.lstat(p).st_size for p in own_files(os.path.join(task, rel))}
             for rel in limits if rel == "." or limits[rel]["disk"]}
    disk = {rel: sum(files.values()) for rel, files in sizes.items()}
    past = {}
    if repo is not None:
        top, prefix = repo
        past = {rel: history(top, chain_of(prefix, rel)) for rel in limits
                if rel == "." or (limits[rel]["git"] and not folder_ignored(os.path.join(task, rel)))}
    print("size disk=%d git=%s" % (disk["."], past.get(".", "none")))
    for rel, size in past.items():
        if 0 < limits[rel]["git"] < size:
            print("git-over root=%s git=%d limit=%d" % (quoted(rel), size, limits[rel]["git"]))
    over = [rel for rel in disk if 0 < limits[rel]["disk"] < disk[rel]]
    if over:
        is_linked = linked(task)
        # An ignored task folder may still hold files the index has: those are not free to delete.
        tree = repo_of(task)
        index = index_paths(tree[0]) if tree else set()

        def in_index(path):
            return tree is not None and spelled(os.path.join(tree[1], path)) in index

        def is_held(path):
            return tree is not None and held(task, path)
    for rel in over:
        print("disk-over root=%s disk=%d limit=%d" % (quoted(rel), disk[rel], limits[rel]["disk"]))
        print_biggest(task, rel, sizes[rel], repo is not None, in_index, is_linked, is_held)
    return 0


if not ARGS:
    usage("a subcommand is needed", full=True)
cmd = ARGS.pop(0)
COMMANDS = {"plan": plan, "hold": hold, "exclude": exclude, "report": report}
if cmd not in COMMANDS:
    usage("unknown subcommand " + cmd, full=True)
try:
    code = COMMANDS[cmd](ARGS)
    sys.stdout.flush()
except OSError as e:
    usage("%s: %s" % (cmd, e))
except Exception as e:
    # Python's own exit 1 would read as a picked file.
    usage("%s: unexpected %s: %s" % (cmd, type(e).__name__, e))
sys.exit(code)
PY
