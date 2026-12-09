#!/usr/bin/env bash
# Says which of Spine's permission settings a project is missing for a runtime, and writes the ones the
# user agreed to. codex-cli: rule files, the menu flag, MCP approval and writable_roots. claude-code:
# the folders Spine writes that permissions.additionalDirectories does not cover.
# How setup and the orchestrator use it: skills/setup/SKILL.md → Permissions.
#
# Usage: scripts/spine-permissions.sh check --runtime claude-code|codex-cli --project <dir> [--platform-root <dir>] [--config-home <dir>]
#        scripts/spine-permissions.sh apply --runtime claude-code|codex-cli --project <dir> [--platform-root <dir>] [--config-home <dir>] <item>…
# check prints one item per line and exits 0 when it printed none, 1 when it did. apply takes those
# lines as items and writes only them. 2: usage, either.
#   codex-cli:   rules <file> missing|outdated, menu off, mcp <server> prompts, root <path> missing|unlisted|stale
#   claude-code: root <path> missing; apply writes settings.local.json of the project; --platform-root is ignored
# --config-home defaults to ${CODEX_HOME:-~/.codex} for codex-cli, ~/.claude for claude-code.
#
# The folders Spine writes, for every runtime: the project's task root (tasks.py's tasks_root: the
# `- Tasks:` line of ## Paths, else <Work>/tasks), the whole `- Work:` folder when the line is there (it
# holds tasks/ and directions/), the `- Directions:` folder, the target of each `- Link:` line, each
# External packages root of the project config, each `places` folder of the DocsMap components — by
# realpath, those inside the project left out, a folder under another one named by the outer one only.
# A `- Link:` line that is refused, or whose link the disk does not hold, ends the run with exit 2.
#
# Each Codex item is a fact about Spine's settings, not about what Codex will do: rules missing — the file
# is not there; menu off — the flag is not set; mcp prompts — the server has no approval mode. A root is
# missing when the writable_roots Codex uses do not cover it and this process cannot write there,
# unlisted when they do not cover it but this process can: check creates and removes a dotfile in it, or
# in its nearest existing folder. That is the session's own access only when check runs in its sandbox.
# For Claude Code a root is missing when no additionalDirectories entry of the user's settings.json, the
# project's settings.json or its settings.local.json holds it or a folder above it.
set -uo pipefail

[ $# -ge 1 ] || { sed -n '7,13p' "$0" >&2; exit 2; }
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
exec python3 - "$HERE" "$@" <<'PY'
import argparse, collections, glob, json, os, re, subprocess, sys, tempfile

HERE = sys.argv[1]
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(HERE, "lib"))
from tasks import TasksRootError, find_config, paths_value, tasks_root, work_decl  # noqa: E402
from links import LinkDeclError, declared_links, link_error  # noqa: E402
CORE_RULES = os.path.join(HERE, "..", "templates", "codex-rules", "spine.rules")


def usage(msg):
    print("spine-permissions: " + msg, file=sys.stderr)
    sys.exit(2)


class Parser(argparse.ArgumentParser):
    def error(self, message):
        usage(message)


# --- a TOML subset: table headers, key = string | boolean | array of strings, comments ----------
# macOS ships python3 3.9, which has no tomllib; config.toml files Spine reads stay in this subset.

HEADER = re.compile(r'^\s*\[\[?\s*([^\[\]]+?)\s*\]\]?\s*(#.*)?$')
KEY = re.compile(r'^\s*("(?:[^"\\]|\\.)*"|\'[^\']*\'|[A-Za-z0-9_-]+)\s*=\s*(.*)$')
DOTTED = re.compile(r'^\s*((?:"[^"]*"|\'[^\']*\'|[A-Za-z0-9_-]+)(?:\s*\.\s*(?:"[^"]*"|\'[^\']*\'|[A-Za-z0-9_-]+))+)\s*=')


def split_key(text):
    # A dotted key, each part bare or quoted: mcp_servers."XcodeBuildMCP".tools
    parts, i = [], 0
    while i < len(text):
        c = text[i]
        if c in " \t.":
            i += 1
        elif c == '"':
            j = i + 1
            while j < len(text) and text[j] != '"':
                j += 2 if text[j] == "\\" else 1
            parts.append(text[i + 1:j].encode().decode("unicode_escape"))
            i = j + 1
        elif c == "'":
            j = text.index("'", i + 1)
            parts.append(text[i + 1:j])
            i = j + 1
        else:
            j = i
            while j < len(text) and text[j] not in " \t.":
                j += 1
            parts.append(text[i:j])
            i = j
    return tuple(parts)


def scan(text):
    # Yields (kind, piece) over a value: str for a string, "[" "]" "," for structure, word for the rest.
    i = 0
    while i < len(text):
        c = text[i]
        if c in " \t\r\n":
            i += 1
        elif c == "#":
            while i < len(text) and text[i] != "\n":
                i += 1
        elif c == '"':
            j, out = i + 1, []
            while j < len(text) and text[j] != '"':
                if text[j] == "\\" and j + 1 < len(text):
                    out.append({"n": "\n", "t": "\t", '"': '"', "\\": "\\"}.get(text[j + 1], text[j + 1]))
                    j += 2
                else:
                    out.append(text[j])
                    j += 1
            yield "str", "".join(out)
            i = j + 1
        elif c == "'":
            j = text.find("'", i + 1)
            j = len(text) if j < 0 else j
            yield "str", text[i + 1:j]
            i = j + 1
        elif c in "[],{}":
            yield c, c
            i += 1
        else:
            j = i
            while j < len(text) and text[j] not in " \t\r\n,]}#":
                j += 1
            yield "word", text[i:j]
            i = j


def value(text):
    toks = list(scan(text))
    if not toks:
        return None
    if toks[0][0] == "str":
        return toks[0][1]
    if toks[0][0] == "word":
        return {"true": True, "false": False}.get(toks[0][1], toks[0][1])
    if toks[0][0] == "[":
        return [t[1] for t in toks if t[0] == "str"]
    return None


def depth(line):
    # Bracket balance of one line outside strings and comments.
    d = 0
    for kind, _ in scan(line):
        d += {"[": 1, "]": -1}.get(kind, 0)
    return d


class Toml:
    """A config.toml as lines, with each table's span and each key's span."""

    def __init__(self, path):
        self.path = path
        # newline="" keeps CRLF visible, so save writes the file back with the user's line endings.
        text = open(path, encoding="utf-8", newline="").read() if os.path.isfile(path) else ""
        self.nl = "\r\n" if "\r\n" in text else "\n"
        self.last_nl = text.endswith("\n") or not text
        self.lines = text.splitlines()
        self.parse()

    def parse(self):
        self.tables = {(): [0, len(self.lines), {}]}  # path -> [header line or 0, end, {key: (start, end)}]
        self.dotted = set()  # the full path of every table a dotted key defines, `a.b.c = 1` → (a, b)
        cur, i = (), 0
        while i < len(self.lines):
            line = self.lines[i]
            h = HEADER.match(line)
            if h and not KEY.match(line):
                self.tables[cur][1] = i
                cur = split_key(h.group(1))
                self.tables.setdefault(cur, [i, len(self.lines), {}])
                i += 1
                continue
            d = DOTTED.match(line)
            if d:
                parts = cur + split_key(d.group(1))
                for n in range(len(cur) + 1, len(parts)):
                    self.dotted.add(parts[:n])
            k = KEY.match(line)
            if k:
                start, d = i, depth(k.group(2))
                while d > 0 and i + 1 < len(self.lines):
                    i += 1
                    d += depth(self.lines[i])
                self.tables[cur][2][split_key(k.group(1))[0]] = (start, i)
            i += 1
        self.tables[cur][1] = len(self.lines)

    def get(self, table, key):
        t = self.tables.get(table)
        if not t or key not in t[2]:
            return None
        s, e = t[2][key]
        return value(KEY.match(self.lines[s]).group(2) + "\n" + "\n".join(self.lines[s + 1:e + 1]))

    def has(self, table, key):
        t = self.tables.get(table)
        return bool(t) and key in t[2]

    def set_lines(self, table, key, lines):
        # Replace key's lines, or add them after the table's last key; a new table goes at the end.
        t = self.tables.get(table)
        if t and key in t[2]:
            s, e = t[2][key]
            self.lines[s:e + 1] = lines
        elif t:
            last = max([e for _, e in t[2].values()] + [t[0]])
            self.lines[last + 1:last + 1] = lines
        else:
            while self.lines and not self.lines[-1].strip():
                self.lines.pop()
            if self.lines:
                self.lines.append("")
            self.lines += ["[" + ".".join(table) + "]"] + lines
        self.parse()

    def insert_after_header(self, table, line):
        self.lines.insert(self.tables[table][0] + 1, line)
        self.parse()

    def save(self):
        os.makedirs(os.path.dirname(self.path) or ".", exist_ok=True)
        with open(self.path, "w", encoding="utf-8", newline="") as f:
            f.write(self.nl.join(self.lines) + (self.nl if self.lines and self.last_nl else ""))


# --- the items -------------------------------------------------------------------------------------

def rule_sources(platform_root):
    # project file name -> template path; the core's first, then each of the platform's.
    out = [("spine.rules", CORE_RULES)]
    if platform_root:
        for p in sorted(glob.glob(os.path.join(platform_root, "runtimes", "codex-cli", "rules", "*.rules"))):
            out.append(("spine-" + os.path.basename(p), p))
    return out


def read(path):
    try:
        return open(path, "rb").read()
    except OSError:
        return None


def platform_servers(platform_root):
    # The commands of the MCP servers the platform's stages call, from runtimes/codex-cli/mcp.json.
    path = os.path.join(platform_root or "", "runtimes", "codex-cli", "mcp.json")
    if not platform_root or not os.path.isfile(path):
        return []
    try:
        return [str(n) for n in json.load(open(path, encoding="utf-8"))["servers"]]
    except (ValueError, KeyError, TypeError, OSError):
        usage("cannot read " + path)


def package_name(arg):
    # npx's package argument without its version: xcodebuildmcp@1.2.3 → xcodebuildmcp, @s/p@1 → @s/p.
    scope, rest = ("@", arg[1:]) if arg.startswith("@") else ("", arg)
    return scope + rest.split("@")[0]


def external_roots(project):
    # Each `- External packages: <glob>` line of the project config, cut before its first glob part.
    for name in ("SPINE.md", "CLAUDE-spine-toolkit.md"):
        path = os.path.join(project, name)
        if os.path.isfile(path):
            break
    else:
        return []
    out = []
    for line in open(path, encoding="utf-8"):
        m = re.match(r"^- External packages:\s*(.+?)\s*$", line)
        if not m:
            continue
        parts = []
        for part in m.group(1).lstrip("/").split("/"):
            if re.search(r"[*?\[]", part):
                break
            parts.append(part)
        root = os.path.normpath(os.path.join(project, *parts))
        if root not in out:
            out.append(root)
    return out


def real(path):
    # realpath of the nearest existing ancestor joined with the rest, so a folder not made yet under a
    # linked parent is named the way the sandbox will see it once it is.
    path = os.path.abspath(path)
    rest = []
    while not os.path.lexists(path):
        parent = os.path.dirname(path)
        if parent == path:
            break
        rest.insert(0, os.path.basename(path))
        path = parent
    return os.path.join(os.path.realpath(path), *rest)


def places(project):
    # The `places` paths of the DocsMap components, from docs-route.sh.
    # A registry docs-route.sh rejects is its own problem: no places, one line on stderr.
    r = subprocess.run([os.path.join(HERE, "docs-route.sh"), "registry", project, "--paths"],
                       stdin=subprocess.DEVNULL, capture_output=True, text=True)
    if r.returncode == 2:
        print("spine-permissions: DocsMap skipped: " + (r.stderr.strip().splitlines() or ["unreadable"])[0],
              file=sys.stderr)
        return []
    out = []
    for line in r.stdout.splitlines():
        parts = line.split("\t")
        if len(parts) < 3 or parts[1] != "places":
            continue
        # A glob is cut at its first glob part and what is left is already a folder; a plain path that
        # is a file stands for its folder, a glob for the folder before it.
        kept, cut = [], False
        for part in parts[2].lstrip("/").split("/"):
            if re.search(r"[*?\[]", part):
                cut = True
                break
            kept.append(part)
        path = os.path.normpath(os.path.join(project, *kept))
        base = os.path.basename(path)
        if not cut and (os.path.isfile(path)
                        or (not os.path.exists(path) and "." in base and not parts[2].endswith("/"))):
            path = os.path.dirname(path)
        out.append(path)
    return out


def task_root(project):
    # The task root as tasks.py resolves it from ## Paths (the `- Tasks:` line, else <Work>/tasks, else a
    # Tasks folder already there, else <project>/Work/tasks); <project>/Tasks with no config. A line
    # Spine refuses ends the run with its reason.
    config = find_config(project)
    try:
        return tasks_root(config) if config else os.path.join(project, "Tasks")
    except TasksRootError as e:
        usage(str(e))


def work_and_directions(project):
    # The `- Work:` folder, link or not, since it holds directions/ beside tasks/, the folder of the
    # `- Directions:` line, which may sit behind a link of its own, and the path of each `- Link:` line,
    # whose target is where its documents are written. Any may lie outside the project once links are
    # followed; real() and write_roots() decide. A refused `Link:` line, or a declared link the disk does
    # not hold, ends the run with its message, and here, before places() reads the DocsMap through it.
    config = find_config(project)
    if not config:
        return []
    home = os.path.dirname(os.path.abspath(config))
    out = []
    try:
        decl = work_decl(config)
    except TasksRootError as e:
        usage(str(e))
    if decl:
        out.append(decl[0])
    try:
        for path, target, label in declared_links(config):
            if label != "Link":
                continue
            err = link_error(config, path, target)
            if err:
                usage(str(err))
            out.append(path)
    except LinkDeclError as e:
        usage(str(e))
    directions = paths_value(config, "Directions")
    if directions and directions.strip("/ "):
        out.append(os.path.normpath(os.path.join(home, directions.lstrip("/"))))
    return out


def write_roots(project):
    # Where Spine writes, as realpaths: the tasks folder, the Work folder and the directions, the
    # external packages, the documentation places.
    inside = real(project)
    out = []
    for r in map(real, [task_root(project)] + work_and_directions(project) + external_roots(project)
                 + places(project)):
        if r == inside or r.startswith(inside.rstrip(os.sep) + os.sep) or r in out:
            continue
        out.append(r)
    return [r for r in out if not any(o != r and r.startswith(o.rstrip(os.sep) + os.sep) for o in out)]


ROOTS = ("sandbox_workspace_write",)


def covers(roots, path):
    # A listed root covers itself and every folder under it; a relative entry covers nothing.
    path = os.path.realpath(path)
    for r in roots:
        r = os.path.expanduser(r)
        if not os.path.isabs(r):
            continue
        r = os.path.realpath(r)
        if path == r or path.startswith(r.rstrip(os.sep) + os.sep):
            return True
    return False


def writable(path):
    # Whether this process may create a file there, or in the nearest folder that exists when it does
    # not: inside the sandbox, the session's own access. A path that is a file is not writable.
    while not os.path.exists(path):
        parent = os.path.dirname(path)
        if parent == path:
            return False
        path = parent
    if not os.path.isdir(path):
        return False
    try:
        fd, probe = tempfile.mkstemp(prefix=".spine-write-probe-", dir=path)
    except OSError:
        return False
    os.close(fd)
    try:
        os.unlink(probe)
    except OSError:
        pass
    return True


def listed_roots(conf):
    # writable_roots as (the user's, Spine's): an element on a line ending in `# spine` is Spine's.
    t = conf.tables.get(ROOTS)
    if not t or "writable_roots" not in t[2]:
        return [], []
    s, e = t[2]["writable_roots"]
    user, own = [], []
    for i in range(s, e + 1):
        line = conf.lines[i]
        found = [p for k, p in scan(KEY.match(line).group(2) if i == s else line) if k == "str"]
        (own if re.search(r"#\s*spine\s*$", line) else user).extend(found)
    return user, own


class State:
    """What check reports and apply writes, read once from the files."""

    def __init__(self, a):
        self.a = a
        self.rules = rule_sources(a.platform_root)
        self.user = Toml(os.path.join(a.config_home, "config.toml"))
        self.conf = Toml(os.path.join(a.project, ".codex", "config.toml"))
        names = platform_servers(a.platform_root)
        self.servers = {}  # server key → its table path, for every server the platform lists
        for path in self.user.tables:
            if len(path) != 2 or path[0] != "mcp_servers":
                continue
            cmd, args = self.user.get(path, "command"), self.user.get(path, "args")
            if not isinstance(cmd, str):
                continue
            base = os.path.basename(cmd)
            if base in names or (base == "npx" and any(
                    isinstance(x, str) and not x.startswith("-") and package_name(x) in names
                    for x in (args if isinstance(args, list) else []))):
                self.servers[path[1]] = path
        self.wanted = write_roots(a.project)
        self.listed, self.own = listed_roots(self.conf)
        # Codex lays the project's config over the user's, and an array replaces the one below it.
        layer = self.conf if self.conf.has(ROOTS, "writable_roots") else self.user
        # A root Spine wrote by a path that is no longer one of the wanted ones covers nothing: it is stale.
        user, own = listed_roots(layer)
        self.covering = user + [r for r in own if r in self.wanted]
        self.uncovered = [r for r in self.wanted if not covers(self.covering, r)]
        self.can_write = {r: writable(r) for r in self.uncovered}

    def items(self):
        out = []
        for name, src in self.rules:
            want, have = read(src), read(os.path.join(self.a.project, ".codex", "rules", name))
            if want is None:
                usage("cannot read " + src)
            if have is None:
                out.append("rules %s missing" % name)
            elif have != want:
                out.append("rules %s outdated" % name)
        if self.user.get(("features",), "default_mode_request_user_input") is not True:
            out.append("menu off")
        out += ["mcp %s prompts" % k for k, path in self.servers.items()
                if not self.user.has(path, "default_tools_approval_mode")]
        out += ["root %s %s" % (r, "unlisted" if self.can_write[r] else "missing") for r in self.uncovered]
        out += ["root %s stale" % r for r in self.own if r not in self.wanted]
        return out

    def known(self, item):
        m = re.match(r"^rules (\S+) (missing|outdated)$", item)
        if m:
            return m.group(1) in dict(self.rules)
        m = re.match(r"^mcp (.+) prompts$", item)
        if m:
            return m.group(1) in self.servers
        m = re.match(r"^root (.+) (missing|unlisted|stale)$", item)
        if m:
            return m.group(1) in (self.own if m.group(2) == "stale" else self.wanted)
        return item == "menu off"


class ClaudeState:
    """What check reports and apply writes for Claude Code, read once from the three settings files."""

    def __init__(self, a):
        self.a = a
        self.local = os.path.join(a.project, ".claude", "settings.local.json")
        self.wanted = write_roots(a.project)
        self.listed = []
        for path in (os.path.join(a.config_home, "settings.json"),
                     os.path.join(a.project, ".claude", "settings.json"), self.local):
            self.listed += directories(load_settings(path))
        self.uncovered = [r for r in self.wanted if not covers(self.listed, r)]

    def items(self):
        return ["root %s missing" % r for r in self.uncovered]

    def known(self, item):
        m = re.match(r"^root (.+) missing$", item)
        # A root already covered is no longer printed; apply takes it again and adds nothing.
        return bool(m) and m.group(1) in self.wanted


def load_settings(path):
    # A settings file as ordered JSON; absent is {}; one that is not an object is as unreadable as bad JSON.
    if not os.path.isfile(path):
        return collections.OrderedDict()
    with open(path, encoding="utf-8") as f:
        data = json.load(f, object_pairs_hook=collections.OrderedDict)
    if not isinstance(data, dict):
        raise ValueError("%s is not a JSON object" % path)
    return data


def directories(data):
    perms = data.get("permissions")
    dirs = perms.get("additionalDirectories") if isinstance(perms, dict) else None
    return [d for d in dirs if isinstance(d, str)] if isinstance(dirs, list) else []


def apply_claude(a, wanted):
    # Every item is checked before the write; the file is read as is and written back with the roots added.
    st = ClaudeState(a)
    for item in wanted:
        if not st.known(item):
            usage("unknown item: " + item)
    data = load_settings(st.local)
    perms = data.setdefault("permissions", collections.OrderedDict())
    if not isinstance(perms, dict):
        usage("%s: permissions is not an object" % st.local)
    dirs = perms.setdefault("additionalDirectories", [])
    if not isinstance(dirs, list):
        usage("%s: permissions.additionalDirectories is not a list" % st.local)
    for item in wanted:
        root = item[len("root "):-len(" missing")]
        if root not in dirs and not covers(st.listed, root):
            dirs.append(root)
    if subprocess.run(["git", "-C", a.project, "check-ignore", "-q", ".claude/settings.local.json"],
                      stdin=subprocess.DEVNULL, capture_output=True).returncode == 1:
        print("spine-permissions: %s is not ignored by git; it holds paths of this machine" % st.local,
              file=sys.stderr)
    os.makedirs(os.path.dirname(st.local), exist_ok=True)
    with open(st.local, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")


def check(a):
    return (ClaudeState(a) if a.runtime == "claude-code" else State(a)).items()


def apply(a, wanted):
    # Every item is checked before the first write; an item already in place is written again as is.
    st = State(a)
    for item in wanted:
        if not st.known(item):
            usage("unknown item: " + item)
    # A table a dotted key already defines cannot get a header of its own: TOML rejects the file.
    for item in wanted:
        conf, table = ((st.user, ("features",)) if item == "menu off" else
                       (st.conf, ROOTS) if item.startswith("root ") else (None, None))
        if conf is not None and table in conf.dotted:
            usage("%s defines [%s] with a dotted key; set it there by hand" % (conf.path, ".".join(table)))
    # Every template is read before the first write: a rules file is never opened for one it cannot fill.
    templates = {}
    for item in wanted:
        if item.startswith("rules "):
            name = item.split()[1]
            templates[name] = read(dict(st.rules)[name])
            if templates[name] is None:
                usage("cannot read " + dict(st.rules)[name])
    own, roots_changed = list(st.own), False
    for item in wanted:
        kind, rest = item.split(" ", 1)
        if kind == "rules":
            name = rest.split()[0]
            dest = os.path.join(a.project, ".codex", "rules", name)
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            with open(dest, "wb") as f:
                f.write(templates[name])
        elif kind == "menu":
            if st.user.get(("features",), "default_mode_request_user_input") is not True:
                st.user.set_lines(("features",), "default_mode_request_user_input",
                                  ["default_mode_request_user_input = true"])
                st.user.save()
        elif kind == "mcp":
            path = st.servers[rest[:-len(" prompts")]]
            if not st.user.has(path, "default_tools_approval_mode"):
                st.user.insert_after_header(path, 'default_tools_approval_mode = "approve"')
                st.user.save()
        else:
            root, what = rest.rsplit(" ", 1)
            if what in ("missing", "unlisted") and root not in own + st.listed:
                own.append(root)
            elif what == "stale" and root in own:
                own.remove(root)
            roots_changed = True
    if roots_changed:
        q = lambda r: json.dumps(r, ensure_ascii=False)
        body = ["  %s," % q(r) for r in st.listed] + ["  %s, # spine" % q(r) for r in own]
        st.conf.set_lines(ROOTS, "writable_roots",
                          ["writable_roots = ["] + body + ["]"] if body else ["writable_roots = []"])
        st.conf.save()


def main():
    p = Parser(prog="spine-permissions.sh")
    p.add_argument("command", choices=["check", "apply"])
    p.add_argument("--runtime", required=True, choices=["codex-cli", "claude-code"])
    p.add_argument("--project", required=True)
    p.add_argument("--platform-root")
    p.add_argument("--config-home")
    p.add_argument("items", nargs="*")
    a = p.parse_intermixed_args(sys.argv[2:])
    a.project = os.path.abspath(os.path.expanduser(a.project))
    if a.config_home is None:
        a.config_home = ("~/.claude" if a.runtime == "claude-code"
                         else os.environ.get("CODEX_HOME") or "~/.codex")
    a.config_home = os.path.expanduser(a.config_home)
    if a.command == "check":
        if a.items:
            usage("check takes no items")
        items = check(a)
        for i in items:
            print(i)
        sys.exit(1 if items else 0)
    if not a.items:
        usage("apply needs at least one item")
    (apply_claude if a.runtime == "claude-code" else apply)(a, a.items)


try:
    main()
except (OSError, UnicodeDecodeError, ValueError) as e:
    usage(str(e))
PY
