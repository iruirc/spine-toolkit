#!/usr/bin/env bash
# Shows what a stage left behind — processes it started, files it changed — and a stalled MCP call.
# How the orchestrator uses it: skills/orchestrator/SKILL.md → Stage leftovers.
#
# Usage: scripts/stage-leftovers.sh snap --out <file> [--root <dir>]… [--exclude <dir>]… [--task-dir <glob>]
#                                       [--project <dir>] [--daemon <text>]…  (a text under 12 characters is skipped)
#        scripts/stage-leftovers.sh diff [--out] <file>
#        scripts/stage-leftovers.sh daemons <snap>   (own=1 only for the chat that took the snapshot)
#        scripts/stage-leftovers.sh session-name <task dir>
#        scripts/stage-leftovers.sh foreign <task dir>
#        scripts/stage-leftovers.sh kill <pid>:<start>…
#        scripts/stage-leftovers.sh watch --dir <transcript dir> --stall <s> --idle <s> [--since <epoch>]
#        scripts/stage-leftovers.sh origin <pid>…
#        scripts/stage-leftovers.sh restore <snap> <root> <path>…
#        scripts/stage-leftovers.sh leave <snap> <root> <path>…
#        scripts/stage-leftovers.sh held <snap>
# Exit: diff, foreign, held and daemons 0 nothing, 1 findings; kill, leave and session-name 0; restore 0 or
#       git restore's code; watch 4 stalled call, 5 idle, 6 session gone. 2: usage, any subcommand.
set -uo pipefail

[ $# -ge 1 ] || { sed -n '5,18p' "$0" >&2; exit 2; }
exec python3 - "$(cd -- "$(dirname -- "$0")" && pwd)/$(basename -- "$0")" "$@" <<'PY'
import fnmatch, glob, hashlib, json, os, re, signal, subprocess, sys, time, unicodedata
from datetime import datetime

# Test seams: a ps listing, the session's claude pid, this process's pid, the clock, the registry path,
# and "<pid> <origin>" lines read in place of the system's answer (a pid not listed has none).
PS_FILE = os.environ.get("STAGE_LEFTOVERS_PS")
ORIGIN_FILE = os.environ.get("STAGE_LEFTOVERS_ORIGIN")
NOW = float(os.environ.get("STAGE_LEFTOVERS_NOW") or time.time())
POLL = float(os.environ.get("STAGE_LEFTOVERS_POLL") or 15)
SELF = int(os.environ.get("STAGE_LEFTOVERS_SELF") or os.getpid())
SHELL = re.compile(r"^\S*/?(zsh|bash|sh) -\w*c ")
SNAPSHOT = re.compile(r"shell-snapshots/(snapshot-[\w.-]+?\.sh)")
WATCH = re.compile(r"(stage-leftovers\.sh|python\S*\s+-)\s+watch\s")
REGISTRY = os.environ.get("LONG_RUN_REGISTRY") or os.path.join(
    os.environ.get("TMPDIR") or "/tmp", "spine-long-run.registry")


def usage(msg):
    print("stage-leftovers: " + msg, file=sys.stderr)
    sys.exit(2)


def procs():
    # pid -> (ppid, start epoch, cpu, command, pgid, uid); lstart is five words: "Fri Sep 25 14:24:01 2026".
    if PS_FILE:
        text = open(PS_FILE, encoding="utf-8").read()
    else:
        # lstart follows LC_TIME: under ru_RU it is no longer five English words.
        ps = subprocess.run(["ps", "-axww", "-o", "pid=,ppid=,pgid=,uid=,pcpu=,lstart=,command="],
                            capture_output=True, text=True, errors="replace",
                            env=dict(os.environ, LC_ALL="C"))
        if ps.returncode != 0 and not ps.stdout.strip():
            # A sandboxed host (Codex CLI's workspace-write) refuses ps outright.
            usage("ps is not permitted here: " + (ps.stderr.strip() or "exit %d" % ps.returncode))
        text = ps.stdout
    table = {}
    for line in text.splitlines():
        f = line.split(None, 10)
        if len(f) < 11:
            continue
        try:
            start = time.mktime(time.strptime(" ".join(f[5:10]), "%a %b %d %H:%M:%S %Y"))
            table[int(f[0])] = (int(f[1]), start, f[4], f[10], int(f[2]), int(f[3]))
        except ValueError:
            continue
    return table


def find_session(table):
    # The claude or codex process this script runs under, or None.
    if os.environ.get("STAGE_LEFTOVERS_SESSION_PID"):
        return int(os.environ["STAGE_LEFTOVERS_SESSION_PID"])
    pid = table[SELF][0] if SELF in table else os.getppid()
    while pid in table and pid > 1:
        if os.path.basename(table[pid][3].split()[0]) in ("claude", "codex"):
            return pid
        pid = table[pid][0]
    return None


def session_pid(table):
    pid = find_session(table)
    if pid is None:
        usage("no claude or codex process above this one: run it from the session's shell tool")
    return pid


# The variables a session sets for the commands it runs; only those this script itself has are compared.
MARKERS = re.compile(r"^(CLAUDE_PID|CLAUDE_CODE_SESSION_ID|CODEX_\w+)$")


def origin(pid):
    # Who a process came from, or None when that cannot be read. On macOS, its responsible process: the
    # app that launched it, inherited across fork and reparenting — a terminal app for everything a
    # session runs, the app itself for its own helpers. Elsewhere, the session markers in its environment.
    if ORIGIN_FILE:
        for line in open(ORIGIN_FILE, encoding="utf-8").read().splitlines():
            f = line.split(None, 1)
            if len(f) == 2 and f[0] == str(pid):
                return f[1]
        return None
    if sys.platform == "darwin":
        try:
            import ctypes
            fn = ctypes.CDLL(None).responsibility_get_pid_responsible_for_pid
            fn.argtypes, fn.restype = [ctypes.c_int], ctypes.c_int
            who = fn(pid)
        except (AttributeError, OSError):
            return None
        return str(who) if who > 0 else None
    names = sorted(n for n in os.environ if MARKERS.match(n))
    if not names:
        return None
    try:
        raw = open("/proc/%d/environ" % pid, "rb").read().split(b"\0")
    except OSError:
        return None
    env = dict(e.decode(errors="replace").split("=", 1) for e in raw if b"=" in e)
    return " ".join("%s=%s" % (n, env.get(n, "")) for n in names)


def session_origin(sess):
    # On macOS the session process answers for itself; elsewhere the markers sit in what it passes down,
    # which this script was given too.
    if ORIGIN_FILE or sys.platform == "darwin":
        return origin(sess)
    names = sorted(n for n in os.environ if MARKERS.match(n))
    return " ".join("%s=%s" % (n, os.environ[n]) for n in names) or None


def descendants(table, root):
    kids = {}
    for pid, (ppid, *_rest) in table.items():
        kids.setdefault(ppid, []).append(pid)
    out, stack = [], list(kids.get(root, []))
    while stack:
        pid = stack.pop()
        out.append(pid)
        stack.extend(kids.get(pid, []))
    return set(out), kids


def own_chain(table, sess):
    # The Bash-tool shell that ran this script and everything under it — a pipe partner too.
    pid = SELF
    while pid in table and table[pid][0] not in (sess, 0, 1):
        pid = table[pid][0]
    return ({pid} | descendants(table, pid)[0]) if pid in table else set()


def literal(pattern):
    # A pattern is a path whose `*` components are wildcards; every other character is itself, so a
    # folder named "044 [x]" is not a character class that matches nothing.
    return os.sep.join(c if c == "*" else glob.escape(c) for c in pattern.split(os.sep))


def quoted(path):
    # One finding is one line: a name with a control character, or bytes that are not UTF-8, is
    # quoted as git quotes it, "a\nb", and the orchestrator shows it without acting on it.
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


def dirty(root, excludes):
    # Porcelain paths are relative to the repository's top; report them relative to the root.
    top = subprocess.run(["git", "-C", root, "rev-parse", "--show-toplevel"],
                         capture_output=True, text=True).stdout.strip() or root
    out = subprocess.run(["git", "-C", root, "status", "--porcelain", "-z", "--untracked-files=all",
                          "--", "."], capture_output=True, text=True, errors="surrogateescape").stdout
    state, parts, i = {}, out.split("\0"), 0
    while i < len(parts):
        entry = parts[i]
        i += 1
        if len(entry) < 4:
            continue
        xy, path = entry[:2], entry[3:]
        if "R" in xy or "C" in xy:
            i += 1  # a rename carries its source path as the next field
        full = os.path.join(top, path)
        path = os.path.relpath(full, os.path.realpath(root))
        if any(fnmatch.fnmatch(full, literal(os.path.realpath(e))) or
               fnmatch.fnmatch(full, literal(os.path.realpath(e)).rstrip(os.sep) + os.sep + "*")
               for e in excludes):
            continue
        try:
            digest = hashlib.sha1(open(full, "rb").read()).hexdigest()
        except OSError:
            digest = None
        state[path] = [xy, digest]
    return state


# What a task folder may hold (skills/orchestrator/SKILL.md → Stage leftovers): its documents at any
# depth, Run.json, _archive/, the evidence folders and Attachments/; a step folder holds the same.
# experiment/ is held whole. The ten evidence folders, one per stage (CHECKED, the list scripts/evidence.sh
# holds too), are held only as scripts/evidence.sh allows: a raw/ folder, and any other file that
# `evidence.sh check` does not name — an excerpt, a kept screenshot, a document. A raw log copied there
# by hand, an excerpt a secret is left in and a screenshot nobody approved are foreign. long-run.sh's
# sidecars are foreign in every evidence folder and in experiment/. Inside git a raw/ folder holds a
# .gitignore of `*`, so its files are never candidates: one that is lost its .gitignore, or was saved
# before `evidence.sh raw` made it, and the commit would take it — it is foreign there. Attachments/ is
# the owner's own: any file is lawful there unless `evidence.sh check` names it for a secret; the sidecar
# and raw/ rules do not apply to it.
CHECKED = (
    "reproduce-evidence",
    "diagnose-evidence",
    "research-evidence",
    "analyze-evidence",
    "plan-evidence",
    "review-evidence",
    "acceptance-evidence",
    "done-evidence",
    "phase-evidence",
    "validation-evidence",
)
EVIDENCE = CHECKED + ("experiment",)
ATTACHMENTS = "Attachments"
SIDECARS = (".pid", ".start", ".cwd", ".exit", ".exit.tmp")
FINDING = re.compile(r"^evidence path=(.*?) reason=(?:unmarked|secret|unlisted|changed|other)$", re.M | re.S)
CHANGED = re.compile(r"^changed path=(.*?) reason=(unmarked|secret|unlisted|changed)$", re.M | re.S)


def step_parts(rel):
    # The path's components with its *.step/ prefixes dropped.
    parts = rel.split("/")
    while len(parts) > 1 and parts[0].endswith(".step"):
        parts = parts[1:]
    return parts


def evidence_parts(rel):
    # The path inside its evidence folder's name, *.step/ prefixes dropped; None when it is in none.
    parts = step_parts(rel)
    return parts if len(parts) > 1 and parts[0] in EVIDENCE else None


def in_attachments(rel):
    # True when rel is a file under an Attachments/ folder, *.step/ prefixes dropped.
    parts = step_parts(rel)
    return len(parts) > 1 and parts[0] == ATTACHMENTS


def lawful(rel, flagged=None, committed=False):
    # flagged: the paths evidence.sh check named, or None where the evidence folders are not checked.
    # committed: rel is a file git would commit, not one of every file a walk outside git found.
    parts = step_parts(rel)
    if in_attachments(rel):
        return flagged is None or nfc(rel) not in flagged
    if len(parts) > 1 and parts[0] in EVIDENCE:
        if rel.endswith(SIDECARS):
            return False
        if parts[0] in CHECKED and "raw" in parts[1:-1]:
            return not committed
        if parts[0] in CHECKED and flagged is not None:
            return nfc(rel) not in flagged
        return True
    return rel.endswith(".md") or parts == ["Run.json"] or (len(parts) > 1 and parts[0] == "_archive")


def nfc(path):
    # git lists a path precomposed (core.precomposeunicode), check prints it as the disk holds it, which
    # may be decomposed: both are compared in NFC.
    return unicodedata.normalize("NFC", path)


def evidence_findings(task_dir, candidates):
    # What evidence.sh check names in task_dir, asked once and only when a file the commit would add sits
    # in an evidence folder outside raw/, or in Attachments/. Exit 2 of check — no config, an unreadable
    # ## Redact — is ours, and so is an evidence.sh that cannot run, or an exit 1 that names no file: no
    # answer passes nothing.
    needed = False
    for rel in candidates:
        parts = evidence_parts(rel)
        if parts and parts[0] in CHECKED and "raw" not in parts[1:-1]:
            needed = True
            break
        if in_attachments(rel):
            needed = True
            break
    if not needed:
        return set()
    try:
        run = subprocess.run([os.path.join(os.path.dirname(os.path.abspath(SCRIPT)), "evidence.sh"), "check",
                              task_dir], capture_output=True)
    except OSError as e:
        usage("cannot run evidence.sh check for %s: %s" % (task_dir, e))
    found = {nfc(m.group(1)) for m in FINDING.finditer(run.stdout.decode("utf-8", errors="surrogateescape"))}
    if run.returncode not in (0, 1) or (run.returncode == 1 and not found):
        sys.stderr.write(run.stderr.decode("utf-8", errors="replace"))
        usage("evidence.sh check exited %d%s for %s" % (run.returncode, " naming no file" if run.returncode == 1 else "",
                                                         task_dir))
    return found


def in_git(task_dir):
    # Whether a commit takes the folder's files: it is in a repository that does not ignore it whole.
    git = lambda *a: subprocess.run(["git", "-C", task_dir] + list(a), capture_output=True)
    return git("rev-parse").returncode == 0 and git("check-ignore", "-q", ".").returncode != 0


def task_candidates(task_dir):
    # The files a commit of the folder would add: untracked and not ignored. Outside git, or in a
    # repository that ignores the folder whole, every file: nothing commits them, but they still sit
    # beside the documents that cite them.
    if in_git(task_dir):
        out = subprocess.run(["git", "-C", task_dir, "ls-files", "--others", "--exclude-standard", "-z"],
                             capture_output=True, text=True, errors="surrogateescape").stdout
        return sorted(p for p in out.split("\0") if p)
    # A nested repository is one entry, "clone/", as git lists it.
    found = []
    for d, dirs, files in os.walk(task_dir):
        if d != task_dir and ".git" in dirs + files:
            found.append(os.path.relpath(d, task_dir) + "/")
            dirs[:] = []
            continue
        dirs[:] = [x for x in dirs if x != ".git"]
        found += [os.path.relpath(os.path.join(d, f), task_dir) for f in files if f != ".DS_Store"]
    return sorted(found)


def changed_findings(task_dir):
    # [(path, reason)] of the committed files whose new version must not be committed, as evidence.sh changed
    # names them. A script that cannot answer passes nothing.
    try:
        run = subprocess.run([os.path.join(os.path.dirname(os.path.abspath(SCRIPT)), "evidence.sh"), "changed",
                              task_dir], capture_output=True)
    except OSError as e:
        usage("cannot run evidence.sh changed for %s: %s" % (task_dir, e))
    if run.returncode != 0:
        sys.stderr.write(run.stderr.decode("utf-8", errors="replace"))
        usage("evidence.sh changed exited %d for %s" % (run.returncode, task_dir))
    return CHANGED.findall(run.stdout.decode("utf-8", errors="surrogateescape"))


def second_names(task_dir, candidates):
    # {candidate: the index's path of the same file}. After core.precomposeunicode or core.ignorecase changed, git
    # lists a file it holds as a new one too, under the name it now reads from the disk. It is not new: deleting it
    # deletes the committed file.
    run = subprocess.run(["git", "-C", task_dir, "ls-files", "-z"], capture_output=True)
    if run.returncode != 0:
        usage("git ls-files failed in %s: %s" % (task_dir, run.stderr.decode("utf-8", errors="replace").strip()))
    index = {}
    for path in os.fsdecode(run.stdout).split("\0"):
        if path:
            index.setdefault(nfc(nfc(path).casefold()), []).append(path)
    out = {}
    for name in candidates:
        for path in index.get(nfc(nfc(name).casefold()), []):
            try:
                if os.path.samestat(os.lstat(os.path.join(task_dir, name)), os.lstat(os.path.join(task_dir, path))):
                    out[name] = path
                    break
            except OSError:
                continue
    return out


def excludable(task_dir, path):
    # Whether git finds a path of the index by the name the index holds. With core.precomposeunicode on, git
    # composes the paths it is given, so a name held decomposed matches no pathspec, an exclude included.
    return subprocess.run(["git", "-C", task_dir, "ls-files", "--error-unmatch", "--", ":(literal)" + path],
                          capture_output=True).returncode == 0


def resolve_task_dirs(pattern):
    # Every folder the glob matches: a failed move can leave the task under two status directories.
    return sorted(h for h in glob.glob(literal(pattern)) if os.path.isdir(h))


def foreign(args):
    if len(args) != 1 or not os.path.isdir(args[0]):
        usage("foreign <task dir>")
    found = task_candidates(args[0])
    git = in_git(args[0])
    held = second_names(args[0], found) if git else {}
    found = [p for p in found if p not in held]
    flagged = evidence_findings(args[0], found)
    hits = ["foreign path=%s" % quoted(p) for p in found if not lawful(p, flagged, git)]
    if git:
        twice = set(held.values())
        hits += ["foreign %s reason=%s path=%s" % ("blocked" if p in twice or not excludable(args[0], p) else "tracked",
                                                   why, quoted(p)) for p, why in changed_findings(args[0])]
    if hits:
        print("\n".join(hits))
    sys.exit(1 if hits else 0)


def age(seconds):
    m = int(seconds) // 60
    return "%dh%02dm" % (m // 60, m % 60) if m >= 60 else "%dm" % m


# Files the environment rewrites (the `## EnvironmentWrites` block of the project config): a lockfile a
# local dependency mode rewrites on every build. Its content matters, so it is never excluded like a
# build trace; a change to it is left without a question, remembered, and named at Done by held.
def environment_writes(project):
    """The block's entries as path regexes. An entry is ``- `<path>` `` from the project root, a leading
    `/` being that root too; `*` stands for any run of characters inside one path component, and every
    other character for itself. A line that does not parse is reported and skipped: the worst it costs
    is the question it would have spared."""
    run = subprocess.run([os.path.join(os.path.dirname(SCRIPT), "resolve-settings.sh"), "raw", project,
                          "EnvironmentWrites"], capture_output=True, text=True)
    if run.returncode != 0:
        sys.stderr.write(run.stderr)
        print("stage-leftovers: ## EnvironmentWrites not read for %s" % project, file=sys.stderr)
        return []
    base = os.path.realpath(project)
    out = []
    for entry in run.stdout.splitlines():
        m = re.fullmatch(r"- `/?([^`]+)`", entry.strip())
        if not m or m.group(1).strip() in ("", ".", "*"):
            print("stage-leftovers: ## EnvironmentWrites: %s is not a - `<path>` line" % entry.strip(),
                  file=sys.stderr)
            continue
        full = os.path.normpath(os.path.join(base, m.group(1)))
        out.append("/".join("[^/]*".join(re.escape(p) for p in c.split("*")) for c in full.split("/")))
    return out


def env_written(root, path, writes):
    full = os.path.normpath(os.path.join(os.path.realpath(root), path))
    return any(re.fullmatch(w, full) for w in writes)


DAEMON_MIN = 12
SNAP_USAGE = ("snap --out <file> [--root <dir>]… [--exclude <dir>]… [--task-dir <glob>] [--project <dir>] "
              "[--daemon <text>]…")


def snap(args):
    out, roots, excludes, task_dir, project, daemons = None, [], [], None, None, []
    while args:
        flag = args.pop(0)
        if flag in ("--out", "--root", "--exclude", "--task-dir", "--project", "--daemon") and args:
            val = args.pop(0)  # whatever follows the flag is its value, a leading hyphen included
            if flag == "--daemon":
                # A short text, the empty one included, is in too many command lines: it would hide, and
                # later kill, what is not a daemon. Skipped with a line, as a bad ## EnvironmentWrites entry is.
                if len(val) < DAEMON_MIN or not val.strip():
                    print('stage-leftovers: --daemon "%s" is shorter than %d characters: skipped' % (val, DAEMON_MIN),
                          file=sys.stderr)
                else:
                    daemons.append(val)
            elif flag == "--out":
                out = val
            elif flag == "--task-dir":
                task_dir = os.path.abspath(val)
            elif flag == "--project":
                project = os.path.abspath(val)
            else:
                (roots if flag == "--root" else excludes).append(os.path.abspath(val))
        else:
            usage(SNAP_USAGE)
    if not out:
        usage("snap needs --out")
    table = procs()
    sess = session_pid(table)
    below, _ = descendants(table, sess)
    doc = {"taken": int(NOW),  # whole seconds, as long-run.sh writes the registry
           "session": sess, "excludes": excludes,
           "procs": {str(p): table[p][1] for p in below},
           "roots": {r: dirty(r, excludes) for r in roots},
           "task_dir": task_dir, "task_files": [], "daemons": daemons,
           "writes": environment_writes(project) if project else []}
    if task_dir:
        doc["task_files"] = sorted({p for d in resolve_task_dirs(task_dir) for p in task_candidates(d)})
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    json.dump(doc, open(out, "w", encoding="utf-8"))


def is_agent(table, pid):
    return os.path.basename(table[pid][3].split()[0]) in ("claude", "codex")


def holder(table, pid):
    # (the nearest claude or codex process above pid, the child of it on the way up), or (None, None)
    # where there is none: the process went to PID 1.
    child, cur, seen = pid, table[pid][0], set()
    while cur in table and cur > 1 and cur not in seen:
        if is_agent(table, cur):
            return cur, child
        seen.add(cur)
        child, cur = cur, table[cur][0]
    return None, None


def daemon_tops(table, patterns, sess, skip):
    # The topmost processes whose command line holds a pattern, as plain text, that a server started:
    # not the session's own process, an ancestor of it or any claude/codex process (their command line
    # holds what the owner typed), not what hangs below a Bash-tool shell (the text of a command that
    # named the pattern, a build the stage ran itself), not a direct child of a claude/codex process (a
    # driver's daemon sits below a server; a command the host runs with no shell is the stage's), and not
    # `skip`, the chain that ran this script.
    up, cur = set(), sess
    while cur in table and cur not in up:
        up.add(cur)
        cur = table[cur][0]
    hits = set()
    for pid, row in table.items():
        if pid in skip or pid in up or is_agent(table, pid) or not any(p in row[3] for p in patterns):
            continue
        above, child = holder(table, pid)
        # A direct child of the session is the host's own: a shell given one command replaces itself with it.
        if above is None or (child != pid and not SHELL.match(table[child][3])):
            hits.add(pid)
    tops = []
    for pid in hits:
        up_pid, seen = table[pid][0], set()
        while up_pid in table and up_pid not in seen and up_pid not in hits:
            seen.add(up_pid)
            up_pid = table[up_pid][0]
        if up_pid not in hits:
            tops.append(pid)
    return sorted(tops)


def daemon_pids(table, patterns, sess, skip=frozenset()):
    # What a driver's server keeps between calls: its processes and everything under them.
    found = set()
    for pid in daemon_tops(table, patterns, sess, skip):
        found |= {pid} | descendants(table, pid)[0]
    return found


def new_roots(doc, table):
    # The topmost process of each subtree the stage started and left: one line per build, not per child.
    # Claude Code's own children are not the stage's: MCP servers, and the Bash-tool shells — but what
    # a shell started is, so the search goes one level into a shell and no further into a server.
    sess = doc["session"]
    below, _ = descendants(table, sess)
    skip = own_chain(table, sess)
    for pid in below:
        if WATCH.search(table[pid][3]):
            skip |= {pid} | descendants(table, pid)[0]
    old = {int(p): s for p, s in doc["procs"].items()}

    def is_new(pid):
        return pid in below and abs(old.get(pid, -1) - table[pid][1]) > 1

    def shell(pid):
        return table[pid][0] == sess and SHELL.match(table[pid][3])

    found = []
    for pid in sorted(below - skip):
        ppid = table[pid][0]
        if ppid == sess or not is_new(pid) or (is_new(ppid) and not shell(ppid)):
            continue
        found.append(pid)
    return found


def shell_orphans(doc, table):
    # A Bash-tool shell leads its own process group, and what it sent to the background keeps the
    # group when the shell exits and the process goes to PID 1. So the stage's orphan is a process
    # under PID 1 whose group's leader is gone, of this user, started after the snapshot. A launchd
    # job leads its own group. An app's helper that double-forks, a crashpad handler, has the same
    # shape as the stage's orphan, so one whose origin differs from the session's is the app's; when
    # either cannot be read, it is shown. The helpers of the app the session itself runs in share its
    # origin and are still shown. A group whose shell names another session's snapshot file is that
    # session's; one with no name at all is shown, the user decides.
    mine = {SNAPSHOT.search(table[p][3]).group(1) for p in own_chain(table, doc["session"])
            if SNAPSHOT.search(table[p][3])}
    groups = {}
    for pid, row in table.items():
        groups.setdefault(row[4], []).append(pid)

    def foreign(pgid):
        names = {m.group(1) for p in groups[pgid] for m in [SNAPSHOT.search(table[p][3])] if m}
        return bool(names) and bool(mine) and not names & mine

    # A watch is the orchestrator's own, not the stage's, wherever it ended up.
    watches = set()
    for pid in table:
        if WATCH.search(table[pid][3]):
            watches |= {pid} | descendants(table, pid)[0]
    mark = session_origin(doc["session"])

    def elsewhere(pid):
        theirs = origin(pid) if mark else None
        return theirs is not None and theirs != mark

    found = []
    for pid in sorted(set(table) - watches):
        ppid, start, _cpu, _cmd, pgid, uid = table[pid]
        if (ppid == 1 and pgid != pid and pgid not in table and uid == os.getuid()
                and start >= doc["taken"] and not foreign(pgid) and not elsewhere(pid)):
            found.append(pid)
    return found


def registry_orphans(doc, table, seen):
    # long-run.sh detaches its job to launchd, out of the claude subtree: its registry names it.
    found = []
    try:
        lines = open(REGISTRY, encoding="utf-8").read().splitlines()
    except OSError:
        return found
    for line in lines:
        # <pid> <epoch> <claude pid> <log>: a line from another session, or older than the session
        # field, is not this stage's; a pid whose process started elsewhen was recycled.
        f = line.split(" ", 3)
        if len(f) < 4 or not (f[0].isdigit() and f[2].isdigit()):
            continue
        pid, when, owner, log = int(f[0]), float(f[1]), int(f[2]), f[3]
        if (owner != doc["session"] or when < doc["taken"] or pid in seen or pid not in table
                or abs(table[pid][1] - when) > 5 or os.path.exists(log + ".exit")):
            continue
        found.append(pid)
    return found


# The task's memory beside its snapshot: what restore put back, with the content it removed, and what
# the user chose to leave. A file restored that comes back with that same content is rewritten by the
# build or the environment, not by the stage's work: diff marks it, so the restore is not offered again
# as the way out. Lost or unreadable, it is an empty memory, and the worst case is one plain question.
def memo_path(snap):
    return os.path.splitext(snap)[0] + ".memo"


def load_memo(snap):
    try:
        memo = json.load(open(memo_path(snap), encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    # A hand-edited memo can be JSON of another shape: what is not root -> path -> entry is dropped.
    if not isinstance(memo, dict):
        return {}
    return {root: {p: e for p, e in entries.items() if isinstance(e, dict)}
            for root, entries in memo.items() if isinstance(entries, dict)}


def save_memo(snap, memo):
    path = memo_path(snap)
    tmp = path + ".tmp"
    json.dump(memo, open(tmp, "w", encoding="utf-8"))
    os.replace(tmp, path)


def checkable(path):
    # A quoted name holds a control character and a trailing / is a nested repository: shown, never acted on.
    return not (path.startswith('"') and path.endswith('"')) and not path.endswith("/")


def path_args(args, name):
    if len(args) < 2:
        usage("%s <snap> <root> <path>…" % name)
    snap, root, paths = args[0], os.path.abspath(args[1]), args[2:]
    for p in paths:
        if not checkable(p):
            usage("%s does not act on %s" % (name, p))
    return snap, root, paths


def sha1_of(path):
    try:
        return hashlib.sha1(open(path, "rb").read()).hexdigest()
    except OSError:
        return None


def restore(args):
    snap, root, paths = path_args(args, "restore")
    # One git call per path, the path taken literally: a path git cannot restore, an untracked file, fails
    # alone, and "a[1].txt" never reverts a1.txt. Only what was restored is remembered.
    memo, code = load_memo(snap), 0
    for p in paths:
        digest = sha1_of(os.path.join(root, p))
        rc = subprocess.run(["git", "-C", root, "restore", "--", ":(literal)" + p]).returncode
        if rc != 0:
            code = code or rc
            continue
        entry = memo.setdefault(root, {}).setdefault(p, {})
        entry["restored"] = digest
        entry.pop("left", None)
    if memo:
        save_memo(snap, memo)
    sys.exit(code)


def leave(args):
    snap, root, paths = path_args(args, "leave")
    if not paths:
        return
    memo = load_memo(snap)
    for p in paths:
        memo.setdefault(root, {}).setdefault(p, {})["left"] = True
    save_memo(snap, memo)


def held(args):
    # What the user left that still differs from HEAD: the orchestrator names it at Done.
    if len(args) != 1:
        usage("held <snap>")
    lines = []
    for root, entries in sorted(load_memo(args[0]).items()):
        for path, entry in sorted((entries or {}).items()):
            if not (isinstance(entry, dict) and entry.get("left")):
                continue
            out = subprocess.run(["git", "-C", root, "status", "--porcelain", "--", ":(literal)" + path],
                                 capture_output=True, text=True).stdout
            if out.strip():
                lines.append("held root=%s path=%s" % (root, path))
    if lines:
        print("\n".join(lines))
    sys.exit(1 if lines else 0)


def diff(args):
    if len(args) == 2 and args[0] == "--out":  # the flag snap was given the file with
        args = args[1:]
    if len(args) != 1:
        usage("diff <file>")
    doc = json.load(open(args[0], encoding="utf-8"))
    memo = load_memo(args[0])
    table = procs()
    hits = new_roots(doc, table)
    hits += shell_orphans(doc, table)
    hits += registry_orphans(doc, table, set(hits))
    # A driver's daemon is not the stage's, nor is what runs under it, whenever either was started.
    patterns = doc.get("daemons") or []
    if patterns:
        keep = daemon_pids(table, patterns, doc["session"], own_chain(table, doc["session"]))
        hits = [pid for pid in hits if pid not in keep]
    lines, quiet = [], []
    for pid in hits:
        ppid, start, _cpu, cmd = table[pid][:4]
        lines.append("process pid=%d start=%d age=%s parent=%d cmd=%s"
                     % (pid, start, age(NOW - start), ppid, cmd[:200]))
    for root, before in doc["roots"].items():
        after = dirty(root, doc["excludes"])
        for path, (xy, digest) in sorted(after.items()):
            if path in before and before[path][1] == digest:
                continue
            change = ("added" if xy in ("??", "A ") and path not in before
                      else "deleted" if digest is None else "modified")
            if checkable(quoted(path)) and env_written(root, path, doc.get("writes") or []):
                quiet.append((root, path))
                continue
            again = (change == "modified" and digest is not None
                     and (memo.get(root) or {}).get(path, {}).get("restored") == digest)
            lines.append("tree root=%s path=%s change=%s%s"
                         % (root, quoted(path), change, " again=1" if again else ""))
    # The task folder is excluded above; what it may not hold is checked here, against the files it
    # had at the snapshot, under whichever status directory it is in now.
    known = set(doc.get("task_files", []))
    for resolved in resolve_task_dirs(doc["task_dir"]) if doc.get("task_dir") else []:
        for path in task_candidates(resolved):
            if path not in known and not lawful(path):
                lines.append("tree root=%s path=%s change=added" % (resolved, quoted(path)))
    # What the environment rewrote is left as the user would leave it, so held names it at Done.
    for root, path in quiet:
        entry = memo.setdefault(root, {}).setdefault(path, {})
        entry["left"] = True
        entry.pop("restored", None)
    if quiet:
        save_memo(args[0], memo)
    print("\n".join(lines))
    sys.exit(1 if lines else 0)


def daemons(args):
    # One line per live process of a driver's server, the topmost of each: new — started at or after the
    # snapshot — and own — below the session process of the chat that both took the snapshot and asks now.
    # kill is for new and own only.
    if len(args) != 1:
        usage("daemons <snap>")
    doc = json.load(open(args[0], encoding="utf-8"))
    patterns = doc.get("daemons") or []  # a snapshot of an older version has none
    if not patterns:
        sys.exit(0)
    table = procs()
    sess = doc["session"]
    old = {int(p): s for p, s in doc["procs"].items()}
    # own: this chat's session process is the nearest one above it. Not so where another chat took the
    # snapshot (two chats that name the file alike overwrite each other's) or no chat is found above this
    # script, where the session pid is gone or was handed to another process after the snapshot, or where one
    # app-server process hosts several chats.
    asking = find_session(table)
    live = (asking == sess and sess in table and table[sess][1] <= doc["taken"]
            and "app-server" not in table[sess][3].split())
    lines = []
    for pid in daemon_tops(table, patterns, sess, own_chain(table, asking or sess)):
        ppid, start, _cpu, cmd = table[pid][:4]
        new = start >= doc["taken"] and not (pid in old and abs(old[pid] - start) <= 1)
        lines.append("daemon pid=%d start=%d new=%d own=%d cmd=%s"
                     % (pid, start, new, live and holder(table, pid)[0] == sess, cmd[:200]))
    if lines:
        print("\n".join(lines))
    sys.exit(1 if lines else 0)


def session_name(args):
    # The same name for a task in whatever status folder it sits, its own for each step of an epic and for
    # a task of the same number in another project: a digest of where the tasks root is and of the task's
    # path below it without the status folder.
    if len(args) != 1 or not os.path.isdir(args[0]):
        usage("session-name <task dir>")
    task = os.path.realpath(args[0])
    root_task = task
    while root_task.endswith(".step") and os.path.dirname(root_task) != root_task:
        root_task = os.path.dirname(root_task)
    above = os.path.dirname(root_task)
    tasks_root = os.path.dirname(above) if re.fullmatch(r"[A-Z_]+", os.path.basename(above)) else above
    below = os.path.relpath(task, root_task)
    inside = os.path.basename(root_task) + ("" if below == "." else "/" + below)
    digits = re.match(r"\d+", os.path.basename(root_task))
    code = hashlib.sha1(("%s\n%s" % (tasks_root, inside)).encode("utf-8", "surrogateescape")).hexdigest()[:6]
    print("spine-%s-%s" % (digits.group(0) if digits else "task", code))


def kill(args):
    # pid:start, so a pid the system has since handed to another process is never signalled.
    if not args:
        usage("kill <pid>:<start>…")
    table = procs()
    _, kids = descendants(table, 0)
    for arg in args:
        pid, _, start = arg.partition(":")
        if not pid.isdigit() or not start.isdigit():
            usage("kill <pid>:<start>…")
        pid = int(pid)
        if pid not in table or abs(table[pid][1] - int(start)) > 1:
            print("gone pid=%d" % pid)
            continue
        tree, stack = [], [pid]
        while stack:
            p = stack.pop()
            tree.append(p)
            stack.extend(kids.get(p, []))
        for n, sig in enumerate((signal.SIGTERM, signal.SIGKILL)):
            if n:
                time.sleep(2)
            for p in reversed(tree):
                try:
                    os.kill(p, sig)
                except OSError:
                    pass
        print("killed pid=%d" % pid)


def ts(s):
    return datetime.fromisoformat(s.replace("Z", "+00:00")).timestamp()


def pending_call(path):
    # The agent's last tool_use that no tool_result has answered yet: (tool, epoch) or None.
    pending = {}
    try:
        fh = open(path, encoding="utf-8")
    except OSError:
        return None
    for line in fh:
        try:
            row = json.loads(line)
        except ValueError:
            continue  # the last line can be half-written
        # Only a turn of the conversation is an event; other rows, such as a copy of the API
        # request, repeat calls already answered. The transcript format is not ours to rely on.
        if not isinstance(row, dict) or row.get("type") not in ("assistant", "user"):
            continue
        content = (row.get("message") or {}).get("content")
        if not isinstance(content, list) or not row.get("timestamp"):
            continue
        for item in content:
            if not isinstance(item, dict):
                continue
            if item.get("type") == "tool_use":
                pending[item.get("id")] = (item.get("name") or "", ts(row["timestamp"]))
            elif item.get("type") == "tool_result":
                pending.pop(item.get("tool_use_id"), None)
    return max(pending.values(), key=lambda v: v[1]) if pending else None


def watch(args):
    opts = {"--since": "0"}
    while args:
        flag = args.pop(0)
        if flag in ("--dir", "--stall", "--idle", "--since") and args:
            opts[flag] = args.pop(0)
        else:
            usage("watch --dir <transcript dir> --stall <s> --idle <s> [--since <epoch>]")
    if not {"--dir", "--stall", "--idle"} <= set(opts):
        usage("watch --dir <transcript dir> --stall <s> --idle <s> [--since <epoch>]")
    root, stall, idle = opts["--dir"], float(opts["--stall"]), float(opts["--idle"])
    since = float(opts["--since"])  # "wait more": silence counts from here, not from the call
    if not os.path.isdir(root):
        usage("no transcript dir %s" % root)
    # A watch outlives a session that closed mid-stage, and nobody is left to wake: it ends with it.
    # The start time tells the session from a later process given its pid.
    table = procs()
    sess = session_pid(table)
    born = table[sess][1] if sess in table else None
    while True:
        now = float(os.environ.get("STAGE_LEFTOVERS_NOW") or time.time())
        table = procs()
        if born is None or sess not in table or abs(table[sess][1] - born) > 1:
            print("session gone pid=%d" % sess)
            sys.exit(6)
        names = [n for n in os.listdir(root) if n.startswith("agent-") and n.endswith(".jsonl")]
        newest = max([os.path.getmtime(os.path.join(root, n)) for n in names] + [os.path.getmtime(root)])
        for name in sorted(names):
            call = pending_call(os.path.join(root, name))
            # Bash has its own tool timeout and long-run.sh its own --stall; only an MCP call has neither.
            if call and call[0].startswith("mcp__") and now - max(call[1], since) > stall:
                print("hung agent=%s tool=%s age=%s" % (name[6:-6], call[0], age(now - call[1])))
                below, _ = descendants(table, sess)
                mine = own_chain(table, sess)
                for pid in sorted(below - mine):
                    ppid, start, cpu, cmd = table[pid][:4]
                    if ppid != sess:
                        print("  proc pid=%d start=%d cpu=%s age=%s cmd=%s"
                              % (pid, start, cpu, age(now - start), cmd[:160]))
                sys.exit(4)
        if now - newest > idle:
            print("idle dir=%s for=%s" % (root, age(now - newest)))
            sys.exit(5)
        time.sleep(POLL)


def show_origin(args):
    # One line per pid, empty when its origin cannot be read: what diff compares, to look at by hand.
    if not args or not all(a.isdigit() for a in args):
        usage("origin <pid>…")
    print("\n".join(origin(int(a)) or "" for a in args))


SCRIPT, cmd, rest = sys.argv[1], sys.argv[2], sys.argv[3:]
{"snap": snap, "diff": diff, "foreign": foreign, "kill": kill, "watch": watch, "origin": show_origin,
 "restore": restore, "leave": leave, "held": held, "daemons": daemons, "session-name": session_name}.get(
    cmd, lambda _a: usage("unknown subcommand %s" % cmd))(rest)
PY
