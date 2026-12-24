#!/usr/bin/env bash
# Keeps tool output in a task folder without committing what it printed: the raw log goes to a raw/
# folder git never sees, and a scrubbed excerpt of it — the lines the caller asks for and the tail —
# is what the task commits. The redaction rules live here, in one place.
#
# Usage: scripts/evidence.sh keep <log> <evidence dir> [--name <name>] [--match <regex>]…
#          <evidence dir> lies inside a task folder (one holding Task.md). Writes <evidence dir>/raw/<name>.log,
#          a byte copy of <log>, raw/.gitignore holding `*` when it is missing, and the excerpt
#          <evidence dir>/<name>.log: the header line, the lines a --match finds (above the tail), `# tail`
#          and the last 20 lines, all after redaction. <name> defaults to <log>'s base name; a trailing .log
#          is dropped from either.
#          Prints `kept <excerpt path relative to the task folder> redacted=<n>`.
#          Project patterns: the `## Redact` block of the project config, one ``- `<regex>` `` per line.
#        scripts/evidence.sh raw <evidence dir>
#          <evidence dir> lies inside a task folder. Makes <evidence dir>/raw/ and raw/.gitignore holding `*`
#          when they are missing, and prints the absolute path of raw/: a screenshot is saved there, never
#          into a raw/ made by hand, which git sees until a .gitignore is in it.
#        scripts/evidence.sh keep-image <image> <evidence dir>
#          <image> is a .png, .jpg, .jpeg, .gif or .webp file in <evidence dir>/raw/ that was viewed and holds
#          no secret. Moves it to <evidence dir>/ and lists it in <evidence dir>/kept.txt as
#          `<sha1>  <file name>`, in place of an older line for the same name. Prints
#          `kept <image path relative to the task folder> sha1=<sha1>`.
#        scripts/evidence.sh check <task dir>
#          Walks the evidence folders of <task dir> and of its *.step/ folders at any depth — reproduce-,
#          diagnose-, research-, analyze-, plan-, review-, acceptance-, done-, phase- and validation-evidence —
#          raw/ folders skipped, and prints `evidence path=<path relative to task dir> reason=<reason>`
#          for each file that must not be committed, in path order. unmarked: a .log without the excerpt
#          header. secret: an excerpt the rules still find a value in. unlisted: an image not in its folder's
#          kept.txt. changed: an image whose sha1 is not the listed one. other: any file but kept.txt and .md.
#          The owner's Attachments/ folder, in the same places, is read for secrets only: a file whose first
#          8192 bytes hold no NUL byte is read as text, and secret is named when the rules find a value in
#          it. Any other file, an image or a binary, passes; every subfolder is walked, raw/ no exception.
#        scripts/evidence.sh changed <task dir>
#          Prints `changed path=<path relative to task dir> reason=<reason>` for each file of the last commit whose
#          content on disk differs from it and which check names, for any reason but other: git holds an older
#          version, and the new one must not be committed. The path is as git spells it. A new mode is no change.
#          Prints nothing outside git or in a repository without a commit; a task folder ignored after it was
#          committed is still read, since git follows the files it holds.
#        scripts/evidence.sh hide <task dir> [--set evidence_commit=<value>]
#          Brings the .gitignore of each evidence folder of <task dir> and of its *.step/ folders in line with
#          `[EVIDENCE_COMMIT]`, read for each task folder and each step on its own (a step without a Task.md takes
#          the value of the folder above). --set is this run's own word: it goes to resolve-settings.sh as its --set
#          for the task folder and every step, and beats what any of them says. Without it, a Task.md whose
#          [EVIDENCE_COMMIT] line gives the resolver no value (none without brackets, an indented line, an unknown
#          word) is named on stderr, and the value the resolver gave applies, the exit code unchanged. all hides
#          nothing, text the images check passes, none every file outside raw/ that check passes. A file check
#          names, one in the index, .DS_Store and any .gitignore are never written. The names go into a block
#          between `# spine evidence_commit: begin` and `# spine evidence_commit: end`, after the owner's lines,
#          which stay; without such lines the block hides the .gitignore too, and check passes that file. The block
#          is built anew on every run, and goes, with a file it leaves empty (one in the index stays, empty), when
#          there is nothing to hide. A name with a line break cannot be written: the file stays visible and stderr
#          names it. Enters no link, no repository, no step or evidence folder git ignores whole. Outside git, or
#          with the task folder itself ignored, does nothing. All is decided before the first file is written.
#          Prints `hidden files=<n>` when it hides any, nothing otherwise.
#        scripts/evidence.sh clean <task dir>
#          Deletes for good, after the task's documents are committed, the drafts git ignores in the evidence
#          folders of <task dir> and of its *.step/ folders at any depth (the list `check` walks), then the
#          folders that are left empty, the evidence folder itself with them. A draft is every file in raw/ and,
#          outside raw/, a .log that does not begin with the excerpt header and an image its folder's kept.txt
#          does not list. Every other ignored file stays, in a folder git ignores whole too: the committed
#          documents may cite it, and git holds no copy. The one exception is an ignored .gitignore: it goes last,
#          once nothing is left beside or below it. A .log or a kept.txt that cannot be read, a kept.txt that is a
#          link to nothing included, is no draft either, and stderr says so. Keeps a file git tracks, a file git
#          neither tracks nor ignores, a repository inside an evidence folder, and everything outside the evidence
#          folders: Attachments/, experiment/, _archive/. Removes a symbolic link that is a draft, never what it
#          points at, and enters none. Keeps a repository of any kind, bare ones too, a submodule's folder, a *.step/
#          folder that is a repository, that git ignores whole or whose own Task.md says `[EVIDENCE_CLEANUP] = [keep]`
#          (a keep it only inherits from its epic or the project does not count, the steps below it stay with it, and
#          a step whose settings cannot be read, or whose own [EVIDENCE_CLEANUP] line gives the resolver no value
#          ([kept], keep without brackets, an indented line), stays too, which stderr says, the exit code unchanged;
#          the folder given on the command line is the caller's decision, not asked, except that settings that cannot
#          be read at all, a missing project config included, or a line in its own Task.md the resolver took no value
#          from keep it too: nothing removed, stderr says why, exit 0), a path the index holds in another spelling of
#          case or Unicode, and a .gitignore while a file beside or below it remains. Takes no git variable from the
#          environment. Where no commit takes the folder, outside git or with the task folder itself ignored, nothing
#          is removed and stderr says which. Prints `cleaned files=<n> bytes=<n>` when it removed a file or a folder,
#          nothing otherwise.
#        scripts/evidence.sh local <task dir>
#          Names the files of <task dir> that are on this disk only, and why; writes nothing. In this order:
#          `local evidence files=<n> by=setting`, the evidence files the block of hide ignores;
#          `local evidence files=<n> by=<file>:<line>:<pattern>`, those another line ignores, one entry per
#          rule, <file> as git names it from the top of the work tree;
#          `local files=<n> by=<file>:<line>:<pattern>`, a rule that hides more than 5 entries outside the evidence
#          folders, their number in place of their paths, a folder ignored whole counted as one;
#          `local path=<path> by=<file>:<line>:<pattern>`, anything else git ignores, a folder ignored whole as one
#          `<folder>/`, the evidence in it not counted again; `local path=<path> by=uncommitted reason=<reason>`, an
#          untracked file git does not ignore (a staged one is not listed), the reason
#          as check gives it or other, each on a line of its own however many there are;
#          `local path=<path> by=changed reason=<reason>`, a file the changed subcommand prints. Paths are relative to
#          <task dir> and sorted; one with a control character or bytes that are not UTF-8 is quoted as git quotes
#          it. A repository and a link are one entry and are not entered. Left out: Run.json and .DS_Store always,
#          raw/ of an evidence folder and .gitignore where git ignores them; one git sees is `by=uncommitted` like
#          any other file. Outside git prints nothing, with the task folder itself ignored only the by=changed lines.
# Exit: 0: done; for check, nothing found. 1: check found a file. 2: usage, no task folder above
#       <evidence dir>, an image not in its raw/, no project config, a `## Redact` line that does not parse,
#       a file that cannot be read, moved, written or (for clean) removed, a folder that clean or hide cannot
#       list, a folder without Task.md given to check, hide, clean or local, settings hide cannot read, or any
#       other error.
set -uo pipefail

exec python3 - "$(cd -- "$(dirname -- "$0")" && pwd)/$(basename -- "$0")" "$@" <<'PY'
import hashlib, json, os, re, shutil, stat, subprocess, sys, unicodedata

SCRIPT = sys.argv[1]
HERE = os.path.dirname(SCRIPT)
ARGS = sys.argv[2:]
HEADER = "# evidence excerpt v1 — raw: raw/%s.log"
TAIL = 20
TAIL_LINE = "# tail"
MASK = "***"

# The key names a key=value, key: value or JSON pair is redacted under; the key may be part of a
# longer name (access_token, clientSecret). The name around the key is bounded, so a line of
# 100 000 word characters costs a bounded scan per position, not a quadratic one.
KEYS = r"(?:token|secret|passw(?:or)?d|api[_-]?key|auth|credential|private[_-]?key|session|cookie)"
# The line keep writes under a key's BEGIN line when the excerpt holds neither its body nor its END line:
# in an excerpt it closes the block, so the lines after it are read as the excerpt's own, not as key body.
# In a raw log it is a line like any other: a log that prints it inside a key block does not end the block.
CUT = "# private key cut: its body and END line are not in this excerpt"
BEGIN = re.compile(r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----")
END = re.compile(r"-----END [A-Z0-9 ]*PRIVATE KEY-----")
PEM_RAW = re.compile(r"(%s)(.*?)(%s|\Z)" % (BEGIN.pattern, END.pattern), re.S)
PEM_EXCERPT = re.compile(r"(%s)(.*?)(%s|(?<=\n)%s(?=\r?\n|\Z)|\Z)" % (BEGIN.pattern, END.pattern, re.escape(CUT)),
                         re.S)
# (pattern, the group that holds the value): the value alone becomes ***, the rest of the match stays.
# An Authorization header keeps its scheme word when it is a known one and loses the rest of its value up
# to the end of the line or a quote that closes a string around it; a ="…" parameter (Digest) is taken
# whole. A first word that is no known scheme may be the credential itself: everything after the colon goes.
# A key=value, key: value or key => value pair takes its key in double quotes, single quotes or none; an
# unquoted value that is a known scheme word followed by a token keeps the word and loses the token.
SCHEMES = (r"(?:Bearer|Basic|Digest|Negotiate|NTLM|Token|AWS4-HMAC-SHA256|HOBA|Mutual|SCRAM-SHA-1|"
           r"SCRAM-SHA-256|DPoP|GNAP)")
RULES = [
    (re.compile(r"(?i)\bAuthorization:[ \t]*(?:" + SCHEMES + r"[ \t]+)?((?:=\"[^\"\r\n]*\"|[^\s\"'])(?:=\"[^\"\r\n]*\"|[^\"'\r\n])*)"), 1),
    (re.compile(r"(?i)\bX-Api-Key:[ \t]*([^\s\"',]+)"), 1),
    (re.compile(r"(?i)\b(?:Set-)?Cookie:[ \t]*([^\"'\r\n]+)"), 1),
    (re.compile(r"://[^\s/:@]+:([^\s/@]+)@"), 1),
    (re.compile(r"(?i)[\"']?[\w.-]{0,64}?" + KEYS + r"[\w.-]{0,64}[\"']?[ \t]*(?:=>|[:=])[ \t]*"
                r"(?:\"((?:[^\"\\\r\n]|\\.)*)\"|'((?:[^'\\\r\n]|\\.)*)'|(?:" + SCHEMES + r"[ \t]+)?([^\s\"'&;,]+))"),
     (1, 2, 3)),
]
# Whole tokens: the match itself becomes ***.
TOKENS = [
    re.compile(r"\beyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+"),
    re.compile(r"\bAKIA[0-9A-Z]{16}\b"),
    re.compile(r"(?<![A-Za-z0-9_-])(?:ghp_|gho_|ghs_|github_pat_)[A-Za-z0-9_]+"),
    re.compile(r"(?<![A-Za-z0-9_-])sk-[A-Za-z0-9_-]{8,}"),
    re.compile(r"(?<![A-Za-z0-9_-])xox[bpas]-[A-Za-z0-9-]+"),
    re.compile(r"(?<![A-Za-z0-9_-])AIza[0-9A-Za-z_-]{8,}"),
]
# The scheme word of an Authorization header whose credential the first rule already made ***: a key=value
# read of the same header must leave it.
SCHEME = re.compile(SCHEMES, re.I)
AFTER_SCHEME = re.compile(r"[ \t]+\*\*\*")
# Every rule and token above needs one of these, lowercased, on its line: a line with none skips them all.
# A superset is fine; a cue missing here is a secret form that is never redacted.
CUES = ("token", "secret", "passw", "api", "auth", "credential", "private", "session", "cookie", "://",
        "eyj", "akia", "gh", "github_pat_", "sk-", "xox", "aiza")
IMAGES = (".png", ".jpg", ".jpeg", ".gif", ".webp")
# The evidence folders, one per stage: the same list is in stage-leftovers.sh, and a test holds them equal.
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
ATTACHMENTS = "Attachments"
NUL_PROBE = 8192
MARK = re.compile(r"# evidence excerpt v1 — raw: raw/.+\.log")
KEPT = "kept.txt"
KEPT_LINE = re.compile(r"([0-9a-f]{40})  (.+)")
# The lines around the block hide writes into an evidence folder's .gitignore.
BLOCK_BEGIN = "# spine evidence_commit: begin"
BLOCK_END = "# spine evidence_commit: end"
# local names the paths one ignore rule hides up to this many; above it, it prints their number.
NAMED = 5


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


def usage(msg, full=False):
    print("evidence: " + msg, file=sys.stderr)
    if full:
        print(usage_text(), file=sys.stderr)
    sys.exit(2)


def redact(text, extra, excerpt=False):
    """The whole text with every secret value replaced by ***, and how many values were replaced.
    A private key block keeps its BEGIN and END lines and each of its body lines becomes ***. excerpt:
    text is an excerpt keep wrote, where the CUT line closes a key block; in a raw log it does not."""
    count = 0

    def pem(m):
        nonlocal count
        # The excerpt's own `# tail` line can fall inside a block the tail cut: it is no body line.
        body = re.sub(r"[^\r\n]+", lambda l: l.group(0) if l.group(0) in (MASK, TAIL_LINE) else MASK,
                      m.group(2))
        if body != m.group(2):
            count += 1
        return m.group(1) + body + m.group(3)
    text = (PEM_EXCERPT if excerpt else PEM_RAW).sub(pem, text)

    def whole(m):
        nonlocal count
        if m.group(0) == MASK:
            return m.group(0)
        count += 1
        return MASK
    for p in extra:
        text = p.sub(whole, text)

    def value(groups):
        def sub(m):
            nonlocal count
            g = next((g for g in groups if m.group(g) is not None), None)
            v = m.group(g) if g is not None else ""
            s, e = m.start(g) - m.start(0), m.end(g) - m.start(0)
            if not v or v == MASK:
                return m.group(0)
            if (SCHEME.fullmatch(v) and AFTER_SCHEME.match(m.string, m.end())
                    and "authorization" in m.group(0)[:s].lower()):
                return m.group(0)
            count += 1
            return m.group(0)[:s] + MASK + m.group(0)[e:]
        return sub
    rules = [(p, value(g if isinstance(g, tuple) else (g,))) for p, g in RULES]
    # Every rule and token stops at the end of a line, so they run line by line, and only on a line
    # holding a cue: in a long build log most lines hold none, and the cue test is far cheaper.
    lines = text.split("\n")
    for i, line in enumerate(lines):
        low = line.lower()
        if not any(c in low for c in CUES):
            continue
        for p, sub in rules:
            line = p.sub(sub, line)
        for p in TOKENS:
            line = p.sub(whole, line)
        lines[i] = line
    return "\n".join(lines), count


def task_dir_of(path):
    """The nearest directory at or above path holding Task.md, or None."""
    d = os.path.abspath(path)
    while True:
        if os.path.isfile(os.path.join(d, "Task.md")):
            return d
        parent = os.path.dirname(d)
        if parent == d:
            return None
        d = parent


def where(task_dir, entry):
    """`<config> line <n>` for the ## Redact line holding entry, for the message that stops on it. The
    config's path is resolve-settings.sh's answer: the lookup lives there alone."""
    run = subprocess.run([os.path.join(HERE, "resolve-settings.sh"), "json", task_dir],
                         capture_output=True, text=True)
    try:
        cfg = json.loads(run.stdout)["project_config"]
        inside = False
        with open(cfg, encoding="utf-8") as fh:
            for n, line in enumerate(fh, 1):
                if line.startswith("## "):
                    inside = line.strip() == "## Redact"
                elif inside and line.strip() == entry:
                    return "%s line %d" % (cfg, n)
    except (OSError, ValueError, KeyError, TypeError):
        pass
    return "## Redact"


def project_patterns(task_dir):
    """The project's own patterns from the ## Redact block. A line that is not ``- `<regex>` ``, a regex
    that does not compile, or one that matches the empty string stops the run with its line."""
    run = subprocess.run([os.path.join(HERE, "resolve-settings.sh"), "raw", task_dir, "Redact"],
                         capture_output=True, text=True)
    sys.stderr.write(run.stderr)
    if run.returncode != 0:
        cause = ("no project config (SPINE.md) at or above it" if "no project config" in run.stderr
                 else "resolve-settings.sh raw exited %d" % run.returncode)
        usage("cannot read ## Redact for %s: %s" % (task_dir, cause))
    out = []
    for entry in run.stdout.splitlines():
        m = re.fullmatch(r"- `(.+)`", entry.strip())
        why = None if m else "not a - `<regex>` line"
        if m:
            try:
                p = re.compile(m.group(1))
                if p.fullmatch(""):
                    why = "matches the empty string"
                out.append(p)
            except re.error as e:
                why = str(e)
        if why:
            usage("%s: %s (%s)" % (where(task_dir, entry.strip()), entry.strip(), why))
    return out


def keep(args):
    pos, name, matches = [], None, []
    while args:
        a = args.pop(0)
        if a in ("--name", "--match"):
            if not args:
                usage(a + " needs a value")
            v = args.pop(0)
            if a == "--name":
                name = v
            else:
                try:
                    matches.append(re.compile(v))
                except re.error as e:
                    usage("--match %s: %s" % (v, e))
        elif a.startswith("--"):
            usage("unknown option " + a)
        else:
            pos.append(a)
    if len(pos) != 2:
        usage("keep takes <log> and <evidence dir>", full=True)
    log, evidence = pos
    if not os.path.isfile(log):
        usage("no log at " + log)
    if name is None:
        name = os.path.basename(log)
    name = name[:-4] if name.endswith(".log") else name
    if not name or name in (".", "..") or "/" in name:
        usage("not a name: " + name)
    evidence, task = evidence_dir(evidence)
    extra = project_patterns(task)

    with open(log, "rb") as fh:
        data = fh.read()
    raw = os.path.join(raw_folder(evidence), name + ".log")
    if not (os.path.exists(raw) and os.path.samefile(log, raw)):
        with open(raw, "wb") as fh:
            fh.write(data)

    text, count = redact(data.decode("utf-8", errors="surrogateescape"), extra)
    lines = [l[:-1] if l.endswith("\r") else l for l in text.split("\n")]
    if lines and lines[-1] == "":
        lines.pop()
    cut = max(len(lines) - TAIL, 0)
    matched = [i for i, l in enumerate(lines) if any(p.search(l) for p in matches)]
    if matches and not matched:
        print("evidence: no line matched --match in " + log, file=sys.stderr)
    above = []
    for i in matched:
        if i >= cut:
            continue
        above.append(lines[i])
        if BEGIN.search(lines[i]) and not END.search(lines[i]):
            # The block's END, if the log has one, decides where its body stops. When the excerpt
            # leaves the END out, the lines after BEGIN would read as body: close the block here.
            j = next((k for k in range(i + 1, len(lines)) if END.search(lines[k])), None)
            if j is not None and j < cut and j not in matched:
                above.append(CUT)
    body = [HEADER % name] + above + [TAIL_LINE] + lines[cut:]
    excerpt = os.path.join(evidence, name + ".log")
    with open(excerpt, "w", encoding="utf-8", errors="surrogateescape", newline="") as fh:
        fh.write("\n".join(body) + "\n")
    print("kept %s redacted=%d" % (os.path.relpath(excerpt, task), count))


def evidence_dir(path):
    """(absolute evidence dir, its task folder); the evidence dir lies strictly below the task folder."""
    evidence = os.path.abspath(path)
    task = task_dir_of(evidence)
    if task is None or task == evidence:
        usage("%s is not inside a task folder (no Task.md above it)" % path)
    return evidence, task


def raw_folder(evidence):
    """evidence's raw/, made with a .gitignore holding `*` when either is missing: git never sees a file
    put there. An existing .gitignore is left as it is."""
    raw_dir = os.path.join(evidence, "raw")
    os.makedirs(raw_dir, exist_ok=True)
    ignore = os.path.join(raw_dir, ".gitignore")
    if not os.path.exists(ignore):
        with open(ignore, "w", encoding="utf-8") as fh:
            fh.write("*\n")
    return raw_dir


def raw(args):
    if len(args) != 1 or args[0].startswith("--"):
        usage("raw takes <evidence dir>", full=True)
    evidence, _task = evidence_dir(args[0])
    print(raw_folder(evidence))


def sha1(path):
    h = hashlib.sha1()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def is_excerpt(first_line):
    """True when a log's first line is the header keep writes."""
    return bool(MARK.fullmatch(first_line.rstrip("\r\n")))


def is_image(name):
    return name.lower().endswith(IMAGES)


def kept_list(folder):
    """{file name: sha1} from the folder's kept.txt; a line of another shape lists nothing."""
    out = {}
    try:
        with open(os.path.join(folder, KEPT), encoding="utf-8", errors="surrogateescape") as fh:
            for line in fh:
                m = KEPT_LINE.fullmatch(line.rstrip("\r\n"))
                if m:
                    out[m.group(2)] = m.group(1)
    except FileNotFoundError:
        pass
    return out


def keep_image(args):
    if len(args) != 2 or any(a.startswith("--") for a in args):
        usage("keep-image takes <image> and <evidence dir>", full=True)
    image, evidence = args
    if not os.path.isfile(image):
        usage("no image at " + image)
    name = os.path.basename(image)
    if not is_image(name):
        usage("not an image (%s): %s" % (", ".join(IMAGES), image))
    if "\n" in name or "\r" in name:
        usage("an image name with a line break cannot be listed: %r" % name)
    evidence, task = evidence_dir(evidence)
    raw_dir = os.path.join(evidence, "raw")
    if not (os.path.isdir(raw_dir) and os.path.samefile(os.path.dirname(os.path.abspath(image)), raw_dir)):
        usage("%s is not in %s: a screenshot is saved first into the folder `evidence.sh raw <evidence dir>` prints"
              % (image, raw_dir))
    digest = sha1(image)
    dest = os.path.join(evidence, name)
    os.replace(image, dest)
    kept = os.path.join(evidence, KEPT)
    lines = []
    if os.path.exists(kept):
        with open(kept, encoding="utf-8", errors="surrogateescape") as fh:
            for line in fh:
                line = line.rstrip("\r\n")
                m = KEPT_LINE.fullmatch(line)
                if line and not (m and m.group(2) == name):
                    lines.append(line)
    lines.append("%s  %s" % (digest, name))
    with open(kept, "w", encoding="utf-8", errors="surrogateescape") as fh:
        fh.write("\n".join(lines) + "\n")
    print("kept %s sha1=%s" % (os.path.relpath(dest, task), digest))


def named_folders(folder, names):
    """The folders of folder and of its *.step/ folders, any depth, whose name is one of names."""
    for entry in sorted(os.scandir(folder), key=lambda e: e.name):
        if not entry.is_dir(follow_symlinks=False):
            continue
        if entry.name in names:
            yield entry.path
        elif entry.name.endswith(".step"):
            yield from named_folders(entry.path, names)


def evidence_roots(folder):
    """The evidence folders (CHECKED) of folder and of its *.step/ folders, any depth. Evidence folders only:
    Attachments/ is walked by attachment_roots."""
    return named_folders(folder, CHECKED)


def attachment_roots(folder):
    """The Attachments/ folders of folder and of its *.step/ folders, any depth."""
    return named_folders(folder, (ATTACHMENTS,))


def split_block(text):
    """(own_text, block_lines, first_line, last_line) of a .gitignore: the text without the block hide writes, the
    lines between the block's begin and end lines, and the 1-based numbers of those two lines, 0 and 0 without a
    block. A begin line with no end line after it is the owner's text, so that no line of theirs goes with it. Of
    several blocks none is own text, and the last one is described."""
    own, begin, block, first, last = [], None, [], 0, 0
    for n, line in enumerate(re.findall(r"[^\n]*\n|[^\n]+", text), 1):
        own.append(line)
        bare = line.rstrip("\r\n")
        if bare == BLOCK_BEGIN:
            begin = (len(own) - 1, n)
        elif bare == BLOCK_END and begin:
            at, first = begin
            last = n
            block = [l.rstrip("\r\n") for l in own[at + 1:-1]]
            del own[at:]
            begin = None
    return "".join(own), block, first, last


def ignore_text(path):
    """The text of the .gitignore at path, its bytes and line ends kept; "" when there is none."""
    try:
        with open(path, encoding="utf-8", errors="surrogateescape", newline="") as fh:
            return fh.read()
    except FileNotFoundError:
        return ""


def only_our_block(path):
    """True when the .gitignore at path, a file and no link, holds the block of hide and nothing else. False for
    one that cannot be read."""
    if os.path.islink(path) or not os.path.isfile(path):
        return False
    try:
        own, _block, first, _last = split_block(ignore_text(path))
    except OSError:
        return False
    return first > 0 and not own.strip()


def reason_of(path, extra):
    """Why the file at path must not be committed, or None."""
    name = os.path.basename(path)
    if name == ".gitignore" and only_our_block(path):
        return None
    if name in (KEPT, ".DS_Store") or name.lower().endswith(".md"):
        return None
    if is_image(name):
        listed = kept_list(os.path.dirname(path)).get(name)
        if listed is None:
            return "unlisted"
        return "changed" if sha1(path) != listed else None
    if name.endswith(".log"):
        with open(path, "rb") as fh:
            text = fh.read().decode("utf-8", errors="surrogateescape")
        if not is_excerpt(text.split("\n", 1)[0]):
            return "unmarked"
        return "secret" if redact(text, extra, excerpt=True)[1] else None
    return "other"


def attachment_reason(path, extra):
    """secret when the file at path is text and the rules find a value in it, else None. A file whose first
    NUL_PROBE bytes hold a NUL byte is binary and is not read; a text file is decoded as UTF-8 with its
    undecodable bytes kept apart, so an old encoding is no error. A path that is no regular file is skipped."""
    if not os.path.isfile(path):
        return None
    with open(path, "rb") as fh:
        head = fh.read(NUL_PROBE)
        if b"\0" in head:
            return None
        data = head + fh.read()
    return "secret" if redact(data.decode("utf-8", errors="surrogateescape"), extra)[1] else None


def check_findings(task_dir):
    """[(path relative to task_dir, reason)] for each evidence file that must not be committed, and each
    attachment that holds a secret, in path order. raw/ folders of an evidence folder are never read: git
    ignores them."""
    extra = project_patterns(task_dir)
    found = []
    for root in evidence_roots(task_dir):
        for folder, dirs, files in os.walk(root):
            dirs[:] = [d for d in dirs if d != "raw"]
            for f in files:
                path = os.path.join(folder, f)
                why = reason_of(path, extra)
                if why:
                    found.append((os.path.relpath(path, task_dir), why))
    for root in attachment_roots(task_dir):
        for folder, _dirs, files in os.walk(root):
            for f in files:
                path = os.path.join(folder, f)
                why = attachment_reason(path, extra)
                if why:
                    found.append((os.path.relpath(path, task_dir), why))
    return sorted(found)


# clean: the helpers below keep whatever they are not certain about. A file goes only when git itself says it
# is untracked and ignored, and every doubt is read as "keep": a folder git ignores, a repository of any kind
# (with a .git, or bare), a link, a path the index holds in another spelling, a submodule's folder, a
# .gitignore that still hides something, an answer git does not give, a step whose own Task.md says
# [EVIDENCE_CLEANUP] = [keep] or whose settings cannot be read. What the environment says about git
# (GIT_DIR and the like) is no part of the decision.
GIT_VARIABLES = ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_PREFIX",
                 "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_NAMESPACE",
                 "GIT_CEILING_DIRECTORIES")


def git(*args, stdin=None):
    """git with its arguments and stdin (bytes), run without the variables that point it at another repository."""
    env = {k: v for k, v in os.environ.items() if k not in GIT_VARIABLES}
    return subprocess.run(["git", *args], input=stdin, capture_output=True, env=env)


def spelled(path):
    """path with Unicode composed and case folded: two spellings a disk or a config may treat as one name."""
    fold = unicodedata.normalize("NFC", path).casefold()
    return unicodedata.normalize("NFC", fold)


def is_repo(folder):
    """True when folder is a repository: it holds a .git, or it is bare (a HEAD file, objects/ and refs/)."""
    return (os.path.lexists(os.path.join(folder, ".git"))
            or (os.path.isfile(os.path.join(folder, "HEAD")) and os.path.isdir(os.path.join(folder, "objects"))
                and os.path.isdir(os.path.join(folder, "refs"))))


def ignored_whole(folder):
    """True unless git answers that folder is not ignored. Asks without the index: a tracked file inside does
    not make an ignored folder one that a commit holds."""
    return git("-C", folder, "check-ignore", "--no-index", "-q", ".").returncode != 1


def settings_of(folder, run_set=()):
    """(the resolver's answer for folder as a dict, its stderr); run_set holds the resolver's own --set
    arguments. The answer is None when the Task.md cannot be read or the resolver gives no usable answer."""
    task_md = os.path.join(folder, "Task.md")
    answer, said = None, ""
    if os.access(task_md, os.R_OK):
        run = subprocess.run([os.path.join(HERE, "resolve-settings.sh"), "json", folder, *run_set], capture_output=True)
        said = run.stderr.decode("utf-8", errors="replace")
        if run.returncode == 0:
            try:
                answer = json.loads(run.stdout)
            except ValueError:
                pass
    if not isinstance(answer, dict) or not isinstance(answer.get("sources"), dict):
        answer = None
    return answer, said


def own_field(task_md, field):
    """True when a line of the Task.md starts, after any indentation, with [<field>] and an equals sign:
    the owner meant to set the field. Whether the resolver took a value from it is its `sources` answer; a line
    it does not read at all (indented, or a value without brackets) is a line it took no value from. A
    commented-out line starts with something else and is no field."""
    try:
        with open(task_md, encoding="utf-8", errors="replace") as fh:
            return any(re.match(r"^\s*\[%s\]\s*=" % field, line) for line in fh)
    except OSError:
        return False


def said_about(said, field, seen=None):
    """Passes on the lines of said, the resolver's stderr, that are about field; with seen, a set, only those not
    in it yet, and adds them: a step's answer repeats what its epic's and the project's files were told."""
    for line in said.splitlines():
        if field in line and (seen is None or line not in seen):
            print(line, file=sys.stderr)
            if seen is not None:
                seen.add(line)


def untaken_field(folder, answer, said, field, then):
    """True, with the reason and then, what follows from it, on stderr, when the Task.md of folder holds a [<field>]
    line that the resolver took no value from: its answer for the field then comes from the epic, the project or the
    default, which the owner did not mean."""
    task_md = os.path.join(folder, "Task.md")
    if answer["sources"].get(field.lower()) == "task" or not own_field(task_md, field):
        return False
    said_about(said, field)
    print("evidence: %s: [%s] in %s is no value the resolver takes, so %s" % (cmd, field, task_md, then),
          file=sys.stderr)
    return True


def step_keeps(step):
    """True when the step's own Task.md says [EVIDENCE_CLEANUP] = [keep] (the resolver's source for the field is
    `task`: a keep the step inherits from its epic or the project is not its own), and also when its settings
    cannot be read, or its own field is there but the resolver took no value from it ([kept], keep without
    brackets, an indented line), which stderr then says with the resolver's own line. A step with no Task.md
    has no field of its own."""
    if not os.path.isfile(os.path.join(step, "Task.md")):
        return False
    answer, said = settings_of(step)
    if answer is None:
        print("evidence: clean: the settings of %s cannot be read, so it is kept" % step, file=sys.stderr)
        return True
    if untaken_field(step, answer, said, "EVIDENCE_CLEANUP", "%s is kept" % step):
        return True
    return answer.get("evidence_cleanup") == "keep" and answer["sources"].get("evidence_cleanup") == "task"


def clean_roots(folder):
    """The evidence folders (CHECKED) of folder and of its *.step/ folders, any depth, as evidence_roots has
    them, but a step folder that is ignored whole, is a repository or keeps its drafts (step_keeps), the
    steps below it included, is left out, and so is an evidence folder that is a repository."""
    for entry in sorted(os.scandir(folder), key=lambda e: e.name):
        if not entry.is_dir(follow_symlinks=False):
            continue
        if entry.name in CHECKED:
            if not is_repo(entry.path):
                yield entry.path
        elif (entry.name.endswith(".step") and not is_repo(entry.path) and not ignored_whole(entry.path)
              and not step_keeps(entry.path)):
            yield from clean_roots(entry.path)


def tracked_in(top):
    """(every path the index holds, the paths of its gitlinks), both spelled, from the top of the work tree."""
    run = git("-C", top, "ls-files", "-s", "-z")
    if run.returncode != 0:
        usage("%s: git ls-files failed in %s: %s" % (cmd, top, run.stderr.decode("utf-8", "replace").strip()))
    tracked, links = set(), set()
    for entry in run.stdout.split(b"\0"):
        head, _tab, path = os.fsdecode(entry).partition("\t")
        if not path:
            continue
        tracked.add(spelled(path))
        if head.startswith("160000 "):
            links.add(spelled(path))
    return tracked, links


def same_file(task, parts, root):
    """True when the path git named (parts, from the task folder) is no path on the disk, or is the very file the
    path through root, the spelling the disk holds, names. The entries themselves are compared: a link, dangling
    or not, is itself and not what it points at."""
    named, rewritten = (os.path.join(task, *parts), os.path.join(task, *(root + parts[len(root):])))
    if not os.path.lexists(named):
        return True
    try:
        return os.path.samestat(os.lstat(named), os.lstat(rewritten))
    except OSError:
        return False


def clean_files(task, top, prefix, tracked, roots):
    """The ignored, untracked files below roots, as paths relative to task. Git lists them from the top of the
    work tree and the index's own list is checked against them, so a tracked file the disk spells differently
    is not taken for an untracked one. Not returned: a repository's entry, a file under a repository or a
    link, a file outside roots."""
    spec = [prefix] if prefix else []
    run = git("--literal-pathspecs", "-C", top, "ls-files", "--others", "--ignored", "--exclude-standard", "-z", "--", *spec)
    if run.returncode != 0:
        usage("clean: git ls-files failed in %s: %s" % (task, run.stderr.decode("utf-8", "replace").strip()))
    lead = [c for c in prefix.split("/") if c]
    # Git prints a path precomposed, a disk may hold it decomposed: a root is matched in the spelling git uses,
    # and the path goes on in the spelling of the disk, which is the one the files are opened by.
    rel_roots = [os.path.relpath(r, task).split(os.sep) for r in roots]
    composed = lambda comps: [unicodedata.normalize("NFC", c) for c in comps]
    key_roots = [composed(r) for r in rel_roots]
    out = []
    for raw_entry in run.stdout.split(b"\0"):
        if not raw_entry:
            continue
        entry = os.fsdecode(raw_entry)
        parts = entry.split("/")
        if entry.endswith("/") or spelled(entry) in tracked:
            continue
        if [spelled(c) for c in parts[:len(lead)]] != [spelled(c) for c in lead]:
            continue
        parts = parts[len(lead):]
        # A root whose name is spelled exactly as git printed it wins. Only when none is, a root that composes
        # to the same name is taken, and then only where the rewritten path is the file git named, or git's
        # spelling is no path on the disk: two siblings that differ in composition alone (a disk that tells
        # them apart) are two folders, and the one that is no root is not cleaned through the other.
        at = next((i for i, r in enumerate(rel_roots) if parts[:len(r)] == r and len(parts) > len(r)), None)
        if at is None:
            for i, r in enumerate(key_roots):
                if composed(parts[:len(r)]) == r and len(parts) > len(r) and same_file(task, parts, rel_roots[i]):
                    at = i
                    break
        if at is None:
            continue
        root = rel_roots[at]
        parts = root + parts[len(root):]
        # Every folder above the file is a real folder, and from the evidence folder down none is a repository.
        folder = task
        for i, comp in enumerate(parts[:-1]):
            folder = os.path.join(folder, comp)
            if os.path.islink(folder) or (i >= len(root) - 1 and is_repo(folder)):
                break
        else:
            out.append("/".join(parts))
    return out


def folder_ignored(folder):
    """True when git answers that folder itself is ignored. Asked by its name from the folder above: asked from
    inside, git also says yes to a line that names only what the folder holds (`<folder>/*`)."""
    return git("-C", os.path.dirname(folder), "check-ignore", "--no-index", "-q", "--",
               os.path.basename(folder)).returncode == 0


def draft(task, entry, unread):
    """True when entry, a path from task outside raw/, is a draft no document may cite: a .log without the excerpt
    header, a link to nothing or to a folder included, or an image its folder's kept.txt does not list. A .log or
    a kept.txt that cannot be read, a link to nothing included, is a doubt, read as keep: its path goes to unread."""
    path = os.path.join(task, entry)
    folder, name = os.path.split(path)
    if name.lower().endswith(".log"):
        asked = entry
    elif is_image(name):
        asked = os.path.join(os.path.dirname(entry), KEPT)
    else:
        return False
    try:
        if is_image(name):
            listed = kept_list(folder)
            kept = os.path.join(folder, KEPT)
            if not listed and os.path.lexists(kept) and not os.path.exists(kept):
                unread.add(asked)
                return False
            return spelled(name) not in {spelled(n) for n in listed}
        if not stat.S_ISREG(os.stat(path).st_mode):
            return True
        with open(path, "rb") as fh:
            return not is_excerpt(fh.readline(4096).decode("utf-8", errors="surrogateescape"))
    except FileNotFoundError:
        return True
    except OSError:
        unread.add(asked)
        return False


def only_folders_remain(folder):
    """True when nothing but folders, and the folder's own .gitignore, is left in folder and below it. A folder
    that cannot be listed may hold a file: the answer is then False."""
    unreadable = []
    for here, dirs, files in os.walk(folder, onerror=unreadable.append):
        if unreadable:
            return False
        if is_repo(here) or any(os.path.islink(os.path.join(here, d)) for d in dirs):
            return False
        if any(f != ".gitignore" or here != folder for f in files):
            return False
    return not unreadable


def prune_empty(folder, at, links, failed, task):
    """Removes folder and every folder below it that holds nothing, bottom-up; at is its path from the top of
    the work tree. Enters no link, no repository, and no gitlink's folder, which is empty until the submodule
    is initialised. A folder that cannot be listed stays, and failed says so."""
    if os.path.islink(folder) or not os.path.isdir(folder) or is_repo(folder) or spelled(at) in links:
        return 0
    removed = 0
    try:
        entries = sorted(os.scandir(folder), key=lambda e: e.name)
    except OSError as e:
        failed.append("%s: %s" % (os.path.relpath(folder, task), e.strerror or e))
        return 0
    for entry in entries:
        if entry.is_dir(follow_symlinks=False):
            removed += prune_empty(entry.path, at + "/" + entry.name, links, failed, task)
    try:
        os.rmdir(folder)
        removed += 1
    except OSError:
        pass
    return removed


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


def hide_roots(folder, run_set, above=None, seen=None):
    """(evidence folder, its [EVIDENCE_COMMIT] value) for folder and its *.step/ folders, any depth; run_set is the
    --set of this run, for every one of them, above the value a folder without a Task.md takes. Not entered: a
    link, a repository, a folder that is ignored itself.
    A folder of which git ignores only what it holds (`<folder>/*`) is entered: a later line may take some of it
    back. Settings that cannot be read stop the run. seen holds the resolver's lines passed on so far."""
    value, seen = above, set() if seen is None else seen
    if above is None or os.path.lexists(os.path.join(folder, "Task.md")):
        answer, said = settings_of(folder, run_set)
        value = (answer or {}).get("evidence_commit")
        if value not in ("all", "text", "none"):
            sys.stderr.write(said)
            usage("hide: the settings of %s cannot be read, nothing hidden" % folder)
        # What a file says about the field decides nothing when the run gave the value.
        if not run_set:
            said_about(said, "EVIDENCE_COMMIT", seen)
            # A badly formed line the resolver named with its path; an unknown word it puts in some `Task.md`.
            if not any(l.startswith(os.path.abspath(os.path.join(folder, "Task.md")) + ":") and "[EVIDENCE_COMMIT]: '" in l
                       for l in said.splitlines()):
                untaken_field(folder, answer, "", "EVIDENCE_COMMIT", "%s applies" % value)
    for entry in sorted(os.scandir(folder), key=lambda e: e.name):
        step = entry.name.endswith(".step")
        if (not (step or entry.name in CHECKED) or not entry.is_dir(follow_symlinks=False) or is_repo(entry.path)
                or folder_ignored(entry.path)):
            continue
        if step:
            yield from hide_roots(entry.path, run_set, value, seen)
        else:
            yield entry.path, value


def evidence_files(root):
    """The files of an evidence folder as paths from it: raw/ folders, repositories and linked folders are not
    entered, .DS_Store and .gitignore are left out. A folder that cannot be listed stops the run."""
    def stop(e):
        raise e
    for folder, dirs, files in os.walk(root, onerror=stop):
        dirs[:] = [d for d in dirs if d != "raw" and not is_repo(os.path.join(folder, d))]
        for f in files:
            if f not in (".DS_Store", ".gitignore"):
                yield os.path.relpath(os.path.join(folder, f), root)


def ignore_lines(root, rel):
    """The .gitignore lines that hide the file rel of root and no other. Git may compose a name the disk holds
    decomposed, so such a name gets a line in each spelling, unless the composed one is another file."""
    names = [rel]
    composed = unicodedata.normalize("NFC", rel)
    if composed != rel:
        there = os.path.join(root, composed)
        if not os.path.lexists(there) or os.path.samestat(os.lstat(there), os.lstat(os.path.join(root, rel))):
            names.append(composed)
    out = []
    for name in names:
        bare = name.rstrip(" ")
        out.append("/" + re.sub(r"([\\*?\[])", r"\\\1", bare) + "\\ " * (len(name) - len(bare)))
    return out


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


def hide(args):
    pos, run_set = [], []
    while args:
        a = args.pop(0)
        if a == "--set":
            pair = args.pop(0) if args else ""
            if not re.fullmatch(r"evidence_commit=\S(.*\S)?", pair):
                usage("--set %s: hide takes evidence_commit=<value>" % pair)
            run_set += ["--set", pair]
        elif a.startswith("--"):
            usage("unknown option " + a)
        else:
            pos.append(a)
    if len(pos) != 1:
        usage("hide takes <task dir>", full=True)
    task = os.path.abspath(pos[0])
    if not os.path.isfile(os.path.join(task, "Task.md")):
        usage("%s is not a task folder (no Task.md in it)" % pos[0])
    if run_set:
        answer, _said = settings_of(task, run_set)
        # A value the resolver does not take leaves the field to the files; unreadable settings stop hide_roots.
        if answer is not None and answer["sources"].get("evidence_commit") != "run":
            usage("--set %s: not a value the resolver takes" % run_set[-1])
    repo = task_repo(task)
    if repo is None:
        return
    top, prefix = repo
    # The files are listed before check reads them: one that appears in between is not taken for a checked one.
    wanted = [(root, [f for f in evidence_files(root) if value == "none" or (value == "text" and is_image(f))])
              for root, value in hide_roots(task, run_set)]
    if not wanted:
        return
    named = set()
    if any(files for _root, files in wanted):
        named = {path for path, _why in check_findings(task)}
    tracked, _links = tracked_in(top)
    count, writes = 0, []
    for root, files in wanted:
        lines, at = set(), os.path.relpath(root, task)
        for rel in files:
            path = os.path.join(at, rel)
            if path in named or spelled(os.path.join(prefix, path)) in tracked:
                continue
            if "\n" in rel or "\r" in rel:
                print("evidence: hide: a name with a line break cannot be hidden, git still sees %r" % path,
                      file=sys.stderr)
                continue
            lines.update(ignore_lines(root, rel))
            count += 1
        ignore = os.path.join(root, ".gitignore")
        if os.path.islink(ignore) or (os.path.lexists(ignore) and not os.path.isfile(ignore)):
            if lines:
                usage("hide: %s is not a regular file, nothing hidden" % ignore)
            continue
        old = ignore_text(ignore)
        own, _block, first, _last = split_block(old)
        if not lines and not first:
            continue
        new = own if own.strip() else ""
        if lines:
            if new and not new.endswith("\n"):
                new += "\n"
            new += "\n".join([BLOCK_BEGIN] + ([] if new else ["/.gitignore"]) + sorted(lines) + [BLOCK_END]) + "\n"
        if new != old:
            # A .gitignore in the index is emptied, never deleted: the owner committed it.
            writes.append((ignore, new, spelled(os.path.join(prefix, at, ".gitignore")) in tracked))
    for ignore, text, stays in writes:
        if text or stays:
            write_ignore(ignore, text)
        else:
            os.unlink(ignore)
    if count:
        print("hidden files=%d" % count)


def clean(args):
    if len(args) != 1 or args[0].startswith("--"):
        usage("clean takes <task dir>", full=True)
    task = os.path.abspath(args[0])
    if not os.path.isfile(os.path.join(task, "Task.md")):
        usage("%s is not a task folder (no Task.md in it)" % args[0])
    repo = work_tree(task)
    if repo is None:
        print("evidence: %s is not in a git repository: no commit holds its documents, nothing removed" % task,
              file=sys.stderr)
        return
    top, prefix = repo
    if ignored_whole(task):
        print("evidence: git ignores the task folder %s: no commit holds its documents, nothing removed" % task,
              file=sys.stderr)
        return
    # The folder given on the command line is the caller's decision, a recognized keep included; but settings
    # nobody can read, or a line the resolver took no value from, are a doubt, and a doubt is read as keep.
    answer, said = settings_of(task)
    if answer is None:
        sys.stderr.write(said)
        print("evidence: clean: the settings of %s cannot be read, nothing removed" % task, file=sys.stderr)
        return
    if untaken_field(task, answer, said, "EVIDENCE_CLEANUP", "%s is kept" % task):
        return
    roots = list(clean_roots(task))
    tracked, links = tracked_in(top)
    found = clean_files(task, top, prefix, tracked, roots)
    # In raw/ everything goes, outside it only drafts. A .gitignore outside raw/ is left to the last loop below.
    # Decided for every file before any of them is removed.
    unread = set()
    found = [e for e in found if "raw" in e.split("/")[:-1] or os.path.basename(e) == ".gitignore"
             or draft(task, e, unread)]
    for entry in sorted(unread):
        print("evidence: clean: %s cannot be read, so it is kept" % entry, file=sys.stderr)
    files, size, failed = 0, 0, []

    def remove(entry):
        nonlocal files, size
        path = os.path.join(task, entry)
        try:
            n = os.lstat(path).st_size
            os.unlink(path)
        except FileNotFoundError:
            return
        except OSError as e:
            failed.append("%s: %s" % (entry, e.strerror or e))
            return
        files += 1
        size += n
    for entry in found:
        if os.path.basename(entry) != ".gitignore":
            remove(entry)
    # A .gitignore goes last, deepest first, and only where nothing it hides is left: while it stays, git does
    # not see the files it hides.
    for entry in sorted((e for e in found if os.path.basename(e) == ".gitignore"), key=lambda e: -e.count("/")):
        if only_folders_remain(os.path.dirname(os.path.join(task, entry))):
            remove(entry)
    folders = sum(prune_empty(r, "/".join([c for c in prefix.split("/") if c] + os.path.relpath(r, task).split(os.sep)),
                              links, failed, task) for r in roots)
    if files or folders:
        print("cleaned files=%d bytes=%d" % (files, size))
    if failed:
        usage("clean: cannot remove " + "; ".join(failed))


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


def nfc(path):
    """path as git lists it: composed, where a disk may hold it decomposed."""
    return unicodedata.normalize("NFC", path)


def step_parts(rel):
    """The components of rel, a path from the task folder, with its *.step/ prefixes dropped."""
    parts = rel.split("/")
    while len(parts) > 1 and parts[0].endswith(".step"):
        parts = parts[1:]
    return parts


def in_evidence(rel):
    """True when rel lies in an evidence folder, or is one that git lists as an entry of its own."""
    parts = step_parts(rel)
    return len(parts) > 1 and parts[0] in CHECKED


def passed_over(rel, ignored):
    """True for what local does not name: Run.json and .DS_Store, and where git ignores them raw/ of an evidence
    folder and .gitignore. One git sees is named: the commit left it out because stage-leftovers.sh foreign named it."""
    parts = step_parts(rel)
    return (parts[-1] == ".DS_Store" or parts == ["Run.json"]
            or (ignored and (parts[-1] == ".gitignore" or (in_evidence(rel) and "raw" in parts[1:-1]))))


def untracked(top, prefix, tracked, warned, options, specs):
    """The untracked entries git lists under specs, as paths from the task folder; a repository, and with
    --directory a folder, ends in a slash. A file the index holds in another spelling is in git and left out.
    What git says it could not read goes to stderr, once: warned holds what was said."""
    run = git("--literal-pathspecs", "-C", top, "ls-files", "--others", "--exclude-standard", "-z", *options, "--", *specs)
    said = run.stderr.decode("utf-8", "replace").strip()
    if run.returncode != 0:
        usage("local: git ls-files failed in %s: %s" % (top, said))
    for line in said.splitlines():
        if line not in warned:
            print("evidence: local: " + line, file=sys.stderr)
        warned.add(line)
    depth = len([c for c in prefix.split("/") if c])
    entries = [e for e in os.fsdecode(run.stdout).split("\0") if e and spelled(e) not in tracked]
    return [rel for rel in ("/".join(e.split("/")[depth:]) for e in entries) if rel]


def holds_file(folder):
    """True when folder holds, at any depth, something but folders, .DS_Store and .gitignore, or cannot be listed."""
    unreadable = []
    for here, dirs, files in os.walk(folder, onerror=unreadable.append):
        if (unreadable or any(f not in (".DS_Store", ".gitignore") for f in files)
                or any(os.path.islink(os.path.join(here, d)) for d in dirs)):
            return True
    return bool(unreadable)


def ignore_rules(top, prefix, entries):
    """{entry: (file, line, pattern)} for the entries, paths from the task folder, that a line of git's ignore files
    hides. A folder that is not ignored itself, only what it holds, has none."""
    if not entries:
        return {}
    asked = "".join(os.path.join(prefix, e) + "\0" for e in entries)
    run = git("-C", top, "check-ignore", "--no-index", "-v", "-n", "-z", "--stdin", stdin=os.fsencode(asked))
    fields = os.fsdecode(run.stdout).split("\0")
    if run.returncode not in (0, 1) or len(fields) != 4 * len(entries) + 1:
        usage("local: git check-ignore failed in %s: %s" % (top, run.stderr.decode("utf-8", "replace").strip()))
    rules = {}
    for i, entry in enumerate(entries):
        source, line, pattern = fields[4 * i:4 * i + 3]
        if source and not pattern.startswith("!"):
            rules[entry] = (source, int(line), pattern)
    return rules


def by_setting(top, prefix, rule):
    """True when rule is a line of the block hide wrote into an evidence folder's .gitignore."""
    source, line, _pattern = rule
    lead = prefix + "/" if prefix else ""
    if not source.startswith(lead):
        return False
    parts = step_parts(source[len(lead):])
    if len(parts) != 2 or parts[0] not in CHECKED or parts[1] != ".gitignore":
        return False
    _own, _block, first, last = split_block(ignore_text(os.path.join(top, source)))
    return first < line < last


def tracked_changes(task):
    """[(path, reason)] for each file of the last commit whose content on disk differs from it and which check names,
    in path order. other is no reason here: the kind of a file was settled when it was committed. The path is as git
    spells it, which a disk that ignores case may spell in another way, and only that spelling leaves the file out
    of a commit."""
    if git("-C", task, "rev-parse", "-q", "--verify", "HEAD").returncode != 0:
        return []  # no commit yet
    # diff-index, not diff: the diff settings of the owner's git config are not for this.
    run = git("-C", task, "diff-index", "--name-only", "--no-renames", "--relative", "--diff-filter=MT", "-z", "HEAD", "--", ".")
    if run.returncode != 0:
        usage("%s: git diff-index failed in %s: %s" % (cmd, task, run.stderr.decode("utf-8", "replace").strip()))
    changed = [p for p in os.fsdecode(run.stdout).split("\0") if p]
    folders = {spelled(name) for name in (*CHECKED, ATTACHMENTS)}
    changed = [p for p in changed if len(step_parts(p)) > 1 and spelled(step_parts(p)[0]) in folders]
    if not changed:
        return []
    named = {}
    for path, why in check_findings(task):
        named.setdefault(spelled(path), []).append((path, why))
    found = []
    for rel in sorted(changed):
        here = os.lstat(os.path.join(task, rel))
        for path, why in named.get(spelled(rel), []):
            if why != "other" and os.path.samestat(here, os.lstat(os.path.join(task, path))) and not same_content(task, rel):
                found.append((rel, why))
                break
    return found


def same_content(task, rel):
    """True when the commit of rel would hold what the last one holds: a new mode or a new date is no new content."""
    if os.path.islink(os.path.join(task, rel)):
        return False
    old = git("-C", task, "rev-parse", "-q", "--verify", "HEAD:./" + rel)
    new = git("-C", task, "hash-object", "--", rel)
    return old.returncode == 0 and new.returncode == 0 and old.stdout == new.stdout


def show_changed(args):
    if len(args) != 1 or args[0].startswith("--"):
        usage("changed takes <task dir>", full=True)
    task = os.path.abspath(args[0])
    if not os.path.isdir(task):
        usage("%s is not a folder" % args[0])
    # Not task_repo: git follows the files it holds when a later .gitignore line names their folder.
    if work_tree(task) is not None:
        for path, why in tracked_changes(task):
            print("changed path=%s reason=%s" % (path, why))


def local_changed(task):
    for path, why in tracked_changes(task):
        print("local path=%s by=changed reason=%s" % (quoted(path), why))


def local_files(args):
    if len(args) != 1 or args[0].startswith("--"):
        usage("local takes <task dir>", full=True)
    task = os.path.abspath(args[0])
    if not os.path.isfile(os.path.join(task, "Task.md")):
        usage("%s is not a task folder (no Task.md in it)" % args[0])
    repo = task_repo(task)
    if repo is None:
        if work_tree(task) is not None:
            local_changed(task)
        return
    top, prefix = repo
    tracked, _links = tracked_in(top)
    whole, ignored, warned = [prefix or "."], ["--ignored"], set()
    visible = [e for e in untracked(top, prefix, tracked, warned, [], whole) if not passed_over(e, False)]
    # With --directory git also lists a folder that is not ignored itself when all it holds is: it has no rule and
    # goes, its files are listed beside it.
    outside = [e for e in untracked(top, prefix, tracked, warned, ignored + ["--directory"], whole)
               if not in_evidence(e) and not passed_over(e, True)
               and (not e.endswith("/") or holds_file(os.path.join(task, e)))]
    rules = ignore_rules(top, prefix, outside)
    # A step folder that is one entry already, ignored whole or a repository, takes the evidence in it with it.
    closed = tuple(nfc(e) for e in [*rules, *visible] if e.endswith("/"))
    roots = [r for r in (os.path.relpath(r, task) for r in evidence_roots(task)) if not nfc(r).startswith(closed)]
    evidence = []
    if roots:
        evidence = [e for e in untracked(top, prefix, tracked, warned, ignored,
                                          [os.path.join(prefix, r) for r in roots]) if not passed_over(e, True)]
    setting, counts = 0, {}
    for rule in ignore_rules(top, prefix, evidence).values():
        if by_setting(top, prefix, rule):
            setting += 1
        else:
            counts[rule] = counts.get(rule, 0) + 1
    reasons = {}
    if any(in_evidence(e) or step_parts(e)[0] == ATTACHMENTS for e in visible):
        reasons = {nfc(path): why for path, why in check_findings(task)}
    if setting:
        print("local evidence files=%d by=setting" % setting)
    for rule in sorted(counts):
        print("local evidence files=%d by=%s" % (counts[rule], quoted("%s:%d:%s" % rule)))
    hidden = {}
    for rule in rules.values():
        hidden[rule] = hidden.get(rule, 0) + 1
    for rule in sorted(hidden):
        if hidden[rule] > NAMED:
            print("local files=%d by=%s" % (hidden[rule], quoted("%s:%d:%s" % rule)))
    for entry in sorted(e for e in rules if hidden[rules[e]] <= NAMED):
        print("local path=%s by=%s" % (quoted(entry), quoted("%s:%d:%s" % rules[entry])))
    for entry in sorted(visible):
        print("local path=%s by=uncommitted reason=%s" % (quoted(entry), reasons.get(nfc(entry), "other")))
    local_changed(task)


def check(args):
    if len(args) != 1 or args[0].startswith("--"):
        usage("check takes <task dir>", full=True)
    task = os.path.abspath(args[0])
    if not os.path.isfile(os.path.join(task, "Task.md")):
        usage("%s is not a task folder (no Task.md in it)" % args[0])
    found = check_findings(task)
    for path, why in found:
        print("evidence path=%s reason=%s" % (path, why))
    sys.exit(1 if found else 0)


if not ARGS:
    usage("a subcommand is needed", full=True)
cmd = ARGS.pop(0)
COMMANDS = {"keep": keep, "raw": raw, "keep-image": keep_image, "check": check, "changed": show_changed, "hide": hide, "clean": clean,
            "local": local_files}
if cmd not in COMMANDS:
    usage("unknown subcommand " + cmd, full=True)
try:
    COMMANDS[cmd](ARGS)
except OSError as e:
    # A file that cannot be read or moved is no finding: exit 1 belongs to check's findings.
    usage("%s: %s" % (cmd, e))
except Exception as e:
    # Nor is an error nobody expected: Python's own exit 1 would read as a finding.
    usage("%s: unexpected %s: %s" % (cmd, type(e).__name__, e))
PY
