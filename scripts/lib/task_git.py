"""What the scripts that read a task folder share about its files, git and its ignore files. Standard library
only."""
import functools
import json
import os
import re
import shutil
import subprocess
import unicodedata
import urllib.parse

RESOLVER = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "resolve-settings.sh")
GIT_VARIABLES = ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_PREFIX",
                 "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_NAMESPACE",
                 "GIT_CEILING_DIRECTORIES")
# The lines around the block `task-size.sh hold` writes into a task folder's .gitignore.
SIZE_BEGIN = "# spine task_size: begin"
SIZE_END = "# spine task_size: end"
# A file under this many compressed bytes is never big: with the limit used up by the history alone, the small excerpts
# and screenshots of a task are still committed.
FLOOR = 100000
SUBMODULE = "160000"
# Settings of the owner's git config that change what `git log --raw` prints.
LOG_CONFIG = ("-c", "log.diffMerges=separate", "-c", "log.showRoot=true", "-c", "log.showSignature=false")


def git(*args, stdin=None, env=None, index=None, inherit=False):
    """git with its arguments and stdin (bytes), run in env, this process's environment when not given, without the
    variables that point it at another repository and without fetching an object a partial clone lacks. index is a file
    to use in place of the repository's own index; with inherit git also gets the files this process has open and marked
    for that."""
    env = {k: v for k, v in (os.environ if env is None else env).items() if k not in GIT_VARIABLES}
    env["GIT_NO_LAZY_FETCH"] = "1"
    if index:
        env["GIT_INDEX_FILE"] = index
    with subprocess.Popen(["git", *args], stdin=None if stdin is None else subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, env=env, close_fds=not inherit) as run:
        try:
            out, err = run.communicate(stdin)
        except BaseException:
            # Killed at once, git would leave its locks in the repository.
            run.terminate()
            try:
                run.wait(timeout=5)
            except subprocess.TimeoutExpired:
                run.kill()
            raise
    return subprocess.CompletedProcess(run.args, run.returncode, out, err)


def spelled(path):
    """path with Unicode composed and case folded: two spellings a disk or a config may treat as one name."""
    fold = unicodedata.normalize("NFC", path).casefold()
    return unicodedata.normalize("NFC", fold)


def nfc(path):
    """path as git lists it: composed, where a disk may hold it decomposed."""
    return unicodedata.normalize("NFC", path)


def quoted(path):
    """path as one line: with a control character, or bytes that are not UTF-8, it is quoted as git quotes it. The
    same function is in stage-leftovers.sh."""
    if not any(c < " " or c == "\x7f" or "\udc80" <= c <= "\udcff" for c in path):
        return path
    esc = {"\n": "\\n", "\t": "\\t", "\r": "\\r", '"': '\\"', "\\": "\\\\"}
    out = []
    for c in path:
        if c in esc:
            out.append(esc[c])
        elif "\udc80" <= c <= "\udcff":
            out.append("\\%03o" % (ord(c) - 0xDC00))
        elif c < " " or c == "\x7f":
            out.append("\\%03o" % ord(c))
        else:
            out.append(c)
    return '"%s"' % "".join(out)


def is_repo(folder):
    """True when folder is a repository: it holds a .git, or it is bare (a HEAD file, objects/ and refs/)."""
    return (os.path.lexists(os.path.join(folder, ".git"))
            or (os.path.isfile(os.path.join(folder, "HEAD")) and os.path.isdir(os.path.join(folder, "objects"))
                and os.path.isdir(os.path.join(folder, "refs"))))


def ignored_whole(folder):
    """True unless git answers that folder is not ignored. Asks without the index: a tracked file inside does
    not make an ignored folder one that a commit holds."""
    return git("-C", folder, "check-ignore", "--no-index", "-q", ".").returncode != 1


def folder_ignored(folder):
    """True when git answers that folder itself is ignored. Asked by its name from the folder above: asked from
    inside, git also says yes to a line that names only what the folder holds (`<folder>/*`)."""
    return git("-C", os.path.dirname(folder), "check-ignore", "--no-index", "-q", "--",
               os.path.basename(folder)).returncode == 0


def work_tree(task):
    """(the top of the work tree task lies in, task's path from it), or None outside git."""
    inside = git("-C", task, "rev-parse", "--is-inside-work-tree", "--show-toplevel", "--show-prefix")
    out = os.fsdecode(inside.stdout).split("\n")
    if inside.returncode != 0 or out[0] != "true" or len(out) < 3:
        return None
    return out[1], out[2].rstrip("/")


def task_repo(task):
    """work_tree's (top, prefix), or None where no commit takes the task folder: outside git, or ignored whole."""
    repo = work_tree(task)
    return None if repo is None or ignored_whole(task) else repo


def step_parts(rel):
    """The components of rel, a path from the task folder, with its *.step/ prefixes dropped."""
    parts = rel.split("/")
    while len(parts) > 1 and parts[0].endswith(".step"):
        parts = parts[1:]
    return parts


def split_block(text, begin, end):
    """(own_text, block_lines, first_line, last_line) of a .gitignore: the text without the block a script writes
    between the lines begin and end, the lines between those two, and the 1-based numbers of those two lines, 0 and 0
    without a block. A begin line with no end line after it is the owner's text, so that no line of theirs goes with
    it. Of several blocks none is own text, and the last one is described."""
    own, opened, block, first, last = [], None, [], 0, 0
    for n, line in enumerate(re.findall(r"[^\n]*\n|[^\n]+", text), 1):
        own.append(line)
        bare = line.rstrip("\r\n")
        if bare == begin:
            opened = (len(own) - 1, n)
        elif bare == end and opened:
            at, first = opened
            last = n
            block = [l.rstrip("\r\n") for l in own[at + 1:-1]]
            del own[at:]
            opened = None
    return "".join(own), block, first, last


def ignore_text(path):
    """The text of the .gitignore at path, its bytes and line ends kept; "" when there is none."""
    try:
        with open(path, encoding="utf-8", errors="surrogateescape", newline="") as fh:
            return fh.read()
    except FileNotFoundError:
        return ""


def ignore_line(name):
    """The .gitignore line that hides the path name, from the folder of the .gitignore, and no other."""
    bare = name.rstrip(" ")
    return "/" + re.sub(r"([\\*?\[])", r"\\\1", bare) + "\\ " * (len(name) - len(bare))


def line_name(line):
    """The path that line, one of ignore_line, hides; None for a line that is not tied to its folder by a `/`."""
    return re.sub(r"\\(.)", r"\1", line[1:]) if line.startswith("/") else None


def ignore_lines(root, rel):
    """The .gitignore lines that hide the file rel of root and no other. Git may compose a name the disk holds
    decomposed, so such a name gets a line in each spelling, unless the composed one is another file."""
    names = [rel]
    composed = unicodedata.normalize("NFC", rel)
    if composed != rel:
        there = os.path.join(root, composed)
        if not os.path.lexists(there) or os.path.samestat(os.lstat(there), os.lstat(os.path.join(root, rel))):
            names.append(composed)
    return [ignore_line(name) for name in names]


def size_lines(text, unclosed=True):
    """The lines between SIZE_BEGIN and SIZE_END in a .gitignore, of every such block: a merge may leave two. With
    unclosed also those after a SIZE_BEGIN whose SIZE_END is missing, up to the next SIZE_BEGIN or the end."""
    out, block = [], None
    for line in [l.rstrip("\r\n") for l in re.findall(r"[^\n]*\n|[^\n]+", text)] + [SIZE_BEGIN]:
        if line == SIZE_BEGIN:
            out += block if block and unclosed else []
            block = []
        elif line == SIZE_END and block is not None:
            out += block
            block = None
        elif block is not None:
            block.append(line)
    return out


def from_top(prefix, line):
    """line of the .gitignore in the folder prefix as a pattern read at the top of the work tree; None for a line that
    is no pattern."""
    kept = re.fullmatch(r"((?:\\.|[^\\])*?) *", line)  # git drops the spaces at the end that no backslash keeps
    line = kept.group(1) if kept else line
    sign, body = ("!", line[1:]) if line.startswith("!") else ("", line)
    if line.startswith("#") or not body.strip("/"):
        return None
    folder = ignore_line(prefix) + "/" if prefix else "/"
    return sign + folder + (body.lstrip("/") if "/" in body.rstrip("/") else "**/" + body)


@functools.lru_cache(maxsize=None)
def held_paths(root):
    """What the size limit's block in root's .gitignore keeps out of git, as spelled paths from root, a folder with a
    slash at its end; asked once per run. The names in the block, and what git finds with the lines of the block alone:
    the owner may have put a pattern there, and a line of another file may be the one git goes by."""
    lines = size_lines(ignore_text(os.path.join(root, ".gitignore")))
    found = {n for n in map(line_name, lines) if n}
    patterns = []
    if lines:
        repo = work_tree(root)
        if repo is None:
            raise OSError("git does not say where %s lies in a work tree" % root)
        patterns = [p for p in (from_top(repo[1], l) for l in lines) if p]
    for how in ([], ["--directory"]) if patterns else ():
        run = git("-C", root, "ls-files", "--others", "--ignored", "-z", *how, *("--exclude=" + p for p in patterns))
        if run.returncode != 0:
            raise OSError("git ls-files failed in %s: %s" % (root, run.stderr.decode("utf-8", "replace").strip()))
        found.update(os.fsdecode(run.stdout).split("\0"))
    return frozenset(spelled(p) for p in found if os.path.basename(p) != ".gitignore")


def held(task, rel):
    """True when the size limit keeps rel, a path from task, on this disk: the block in the .gitignore of the task
    folder that owns it, or of one above that up to task, hides it. A .gitignore that is there and cannot be read,
    or a block that git gives no answer about, outside git too, raises OSError: it may hide the file."""
    parts = rel.split("/")
    steps = len(parts) - len(step_parts(rel))
    return any(spelled("/".join(parts[n:])) in held_paths(os.path.join(task, *parts[:n])) for n in range(steps + 1))


def write_ignore(path, text):
    """Puts text at path in one step, the mode of the file there kept."""
    temp = "%s.%d.tmp" % (path, os.getpid())
    try:
        with open(temp, "x", encoding="utf-8", errors="surrogateescape", newline="") as fh:
            fh.write(text)
        if os.path.exists(path):
            shutil.copymode(path, temp)
        os.replace(temp, path)
    except OSError:
        if os.path.lexists(temp):
            os.unlink(temp)
        raise


def files_below(folder, enter=lambda entry: True):
    """The paths of the files below folder, a link being one of them. Enters no link, no repository, and no folder
    directly in folder that enter turns down. A folder that cannot be listed stops the run."""
    for entry in sorted(os.scandir(folder), key=lambda e: e.name):
        if not entry.is_dir(follow_symlinks=False):
            yield entry.path
        elif enter(entry) and not is_repo(entry.path):
            yield from files_below(entry.path)


def readings(text):
    """text, of a document, spelled in the four ways a path in it may be read: as it is, without Markdown's backslash
    before punctuation, and each of the two percent-decoded; the ways that differ, joined by a line break."""
    bare = re.sub(r"\\([!-/:-@\[-`{-~])", r"\1", text)
    return "\n".join({spelled(t) for p in (text, bare) for t in (p, urllib.parse.unquote(p, errors="surrogateescape"))})


def linked_docs(task):
    """A function that gives, for a path from task, the sorted absolute paths of the .md files below the topmost task
    folder that name the file, or a folder above it by its path from the task folder the file belongs to; [] when none
    does. Percent-encoding and Markdown's backslash before punctuation are read too, and case does not count: on many
    a disk a link in another case opens."""
    root = os.path.abspath(task)
    while root.endswith(".step"):
        root = os.path.dirname(root)
    docs = []
    for path in files_below(root):
        if path.lower().endswith(".md") and os.path.isfile(path):
            with open(path, encoding="utf-8", errors="surrogateescape") as fh:
                docs.append((path, readings(fh.read())))

    @functools.lru_cache(maxsize=None)
    def folder_named(folder):
        link = re.compile(re.escape(folder) + r"/?(?:[)>#?\"'`\s]|\Z)")
        return [doc for doc, text in docs if link.search(text)]

    def docs_of(path):
        parts = [spelled(p) for p in step_parts(path)]
        found = {doc for doc, text in docs if parts[-1] in text}
        for n in range(1, len(parts)):
            found.update(folder_named("/".join(parts[:n])))
        return sorted(found)
    return docs_of


def pickable(path):
    """True when the file at path may be left out of a commit for its size; a document and the lists the evidence
    folders are read by go with every commit."""
    name = os.path.basename(path)
    return not name.lower().endswith(".md") and name not in ("kept.txt", ".gitignore")


def settings_of(folder, run_set=()):
    """(the resolver's answer for folder as a dict, its stderr); run_set holds the resolver's own --set
    arguments. The answer is None when the Task.md cannot be read or the resolver gives no usable answer."""
    task_md = os.path.join(folder, "Task.md")
    answer, said = None, ""
    if os.access(task_md, os.R_OK):
        run = subprocess.run([RESOLVER, "json", folder, *run_set], capture_output=True)
        said = run.stderr.decode("utf-8", errors="replace")
        if run.returncode == 0:
            try:
                answer = json.loads(run.stdout)
            except ValueError:
                pass
    if not isinstance(answer, dict) or not isinstance(answer.get("sources"), dict):
        answer = None
    return answer, said
