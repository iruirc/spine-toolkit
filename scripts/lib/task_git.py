"""What the scripts that read a task folder share about git and its ignore files. Standard library only."""
import functools
import json
import os
import re
import shutil
import subprocess
import unicodedata

RESOLVER = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "resolve-settings.sh")
GIT_VARIABLES = ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_PREFIX",
                 "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_NAMESPACE",
                 "GIT_CEILING_DIRECTORIES")
# The lines around the block `task-size.sh hold` writes into a task folder's .gitignore.
SIZE_BEGIN = "# spine task_size: begin"
SIZE_END = "# spine task_size: end"


def git(*args, stdin=None):
    """git with its arguments and stdin (bytes), run without the variables that point it at another repository
    and without fetching an object a partial clone lacks."""
    env = {k: v for k, v in os.environ.items() if k not in GIT_VARIABLES}
    env["GIT_NO_LAZY_FETCH"] = "1"
    return subprocess.run(["git", *args], input=stdin, capture_output=True, env=env)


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


def size_lines(text):
    """The lines between SIZE_BEGIN and SIZE_END in a .gitignore, of every such block: a merge may leave two."""
    out = []
    while True:
        _own, block, first, _last = split_block(text, SIZE_BEGIN, SIZE_END)
        if not first:
            return out
        out += block
        text = "".join(re.findall(r"[^\n]*\n", text)[:first - 1])


@functools.lru_cache(maxsize=None)
def held_names(root):
    """The paths, spelled, that the size limit's block in root's .gitignore names; read once per run."""
    names = map(line_name, size_lines(ignore_text(os.path.join(root, ".gitignore"))))
    return frozenset(spelled(n) for n in names if n not in (None, ".gitignore"))


def held(task, rel):
    """True when the size limit keeps rel, a file's path from task, on this disk: the block in the .gitignore of the
    task folder that owns the file, task or one of its steps, names it. A .gitignore that is there and cannot be read
    raises OSError: it may name the file."""
    own = "/".join(step_parts(rel))
    return spelled(own) in held_names(os.path.join(task, rel[:len(rel) - len(own)].rstrip("/")))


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
