#!/usr/bin/env bash
set -euo pipefail

# Routes a change set to the documentation components a project declares.
# The vocabulary and the doctrine: conventions/docs-components.md.
# Why a script and not a sentence in a brief: matching a diff against a dozen glob patterns by
# eye is how a router names the wrong document with full confidence.
#
# Usage:
#   scripts/docs-route.sh state    <project-root> [--task-dir <dir>]
#   scripts/docs-route.sh registry <project-root> [--paths]
#   scripts/docs-route.sh route    <project-root> --task-dir <dir> --phase <id>   < change set
#   scripts/docs-route.sh check    <project-root> --task-dir <dir> [--phase <id>] < change set
#   scripts/docs-route.sh audit    <project-root>                                 < change set
#   scripts/docs-route.sh reorigin <prefix>                                        < change set
#
# The change set is `git diff --name-status` on stdin. A line with no tab is read as a modified
# path, so a plan can pipe the paths it intends to touch before any of them exists. Every command
# that takes one reads stdin unconditionally: feed it `</dev/null` when there is nothing to say.
#
# Paths in a change set are relative to the project root, and the registry is written the same
# way. A diff taken inside a checkout is not: git prints paths relative to that checkout. Pipe it
# through `reorigin <path-of-the-checkout>` first — that is what lets one phase touch code in one
# repository and its documentation in another, which is the case this mechanism exists for.
#
# `audit` also prints `<doc>:<line>: broken-path: <path>` for a backticked path in a places document
# that exists in no checkout (conventions/docs-components.md, "Paths in a document").
#
# Exit: 0 clean, 1 something the caller must act on, 2 usage or a malformed registry.
#
# The source goes into a variable and reaches python as -c rather than on stdin the way the other
# scripts here do it: a heredoc fed to `python3 -` IS stdin, and this script reads the change set
# from there. lint-step-anchors.sh never reads stdin, which is why the shape looks safe.

[ "$#" -ge 2 ] || { echo "usage: $0 <command> <project-root> [options]" >&2; exit 2; }

SRC=$(cat <<'PY'
import glob as globlib
import json
import os
import re
import subprocess
import sys

RESOLVE = sys.argv[1]
# The task model is shared with the other scripts. No bytecode: a python without a cache prefix
# would otherwise leave scripts/lib/__pycache__ in the plugin.
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(os.path.dirname(RESOLVE), 'lib'))
from tasks import TasksRootError, find_config, task_field
from doc_paths import PathChecker
from links import LinkDeclError, LinkError, check_under_links, declared_links, to_link_form
ARGV = sys.argv[2:]
CMD = ARGV[0]
ROOT = os.path.abspath(ARGV[1])

LEVELS = ('blocking', 'advisory', 'off')
LIST_KEYS = ('places', 'covers')
# Keys an older registry carried. Each is refused by name rather than ignored: a component that
# still says it feeds task progress would otherwise read as if it did.
RETIRED = ('genre', 'fed_by')


def opt(name, default=None):
    if name in ARGV:
        i = ARGV.index(name)
        if i + 1 < len(ARGV):
            return ARGV[i + 1]
    return default


_SETTINGS_CACHE = {}
_WARNED = set()
# The resolver reports every field it could not use; this script asked about the documentation
# ones, and forwarding the rest makes a [MODELS] typo arrive as a documentation problem.
_MINE = ('[DOCS]', '[DOCS_STRICTNESS]', '[DOCS_FRESHNESS]')


def _emit_stderr(text, everything=False):
    """Print each resolver stderr line at most once per run: `route` reads the same project's
    config through several directories (a task, then ROOT twice over), which would otherwise
    repeat the same warning once per call."""
    for line in text.splitlines():
        if not line or line in _WARNED:
            continue
        if not everything and not line.split(": '", 1)[0].endswith(_MINE):
            continue
        _WARNED.add(line)
        print(line, file=sys.stderr)


def settings(start):
    """Every setting of this dir, from the one reader (scripts/resolve-settings.sh). Memoized per
    directory. A resolver failure is an error, not a default — it stops the run with exit 2, the
    usage/malformed code this script already uses for input it cannot read."""
    if start in _SETTINGS_CACHE:
        return _SETTINGS_CACHE[start]
    out = subprocess.run([RESOLVE, 'json', start], capture_output=True, text=True)
    _emit_stderr(out.stderr, everything=out.returncode != 0)
    if out.returncode != 0:
        print('docs-route.sh: resolve-settings.sh failed for %s' % start, file=sys.stderr)
        sys.exit(2)
    _SETTINGS_CACHE[start] = json.loads(out.stdout)
    return _SETTINGS_CACHE[start]


def under(prefix, path):
    p = path.strip().lstrip('/')
    return '%s/%s' % (prefix.rstrip('/'), p) if prefix else p


def parse_map(path, prefix, errors):
    """One DocsMap.md, in declaration order. A package map is written relative to the package
    root and prefixed here, because everything downstream matches project-relative paths."""
    comps, cur, key = [], None, None
    for lineno, raw in enumerate(open(path, encoding='utf-8'), 1):
        line = raw.rstrip('\n')
        head = re.match(r'^## (.+?)\s*$', line)
        if head:
            cur = {'name': head.group(1).strip(), 'source': os.path.relpath(path, ROOT),
                   'strictness': None, 'places': [], 'covers': [], 'declared': set()}
            comps.append(cur)
            key = None
            continue
        if cur is None:
            continue
        item = re.match(r'^(\s*)-\s+(.+?)\s*$', line)
        if item and key in RETIRED:
            continue
        if item and key in LIST_KEYS:
            if not item.group(1):
                # A value that lost its indentation reads as prose and would leave the component
                # quietly short of what it declares, which is the divergence this whole mechanism
                # exists to catch.
                errors.append('%s:%d: "- %s" is not indented — a value under "%s:" takes two '
                              'spaces, and a dash at column zero is prose'
                              % (os.path.relpath(path, ROOT), lineno, item.group(2), key))
                continue
            cur[key].append(under(prefix, item.group(2)))
            continue
        field = re.match(r'^([a-z_]+):\s*(.*?)\s*$', line)
        if field:
            key, val = field.group(1), field.group(2)
            if key in RETIRED:
                cur['declared'].add(key)
            elif key == 'strictness' and val:
                cur[key] = val
            elif key in LIST_KEYS and val:
                cur[key].append(under(prefix, val))
        elif line.strip():
            key = None
    return comps


def package_roots():
    roots = []
    out = subprocess.run([RESOLVE, 'raw', ROOT, 'Paths'], capture_output=True, text=True)
    _emit_stderr(out.stderr, everything=out.returncode != 0)
    if out.returncode != 0:
        print('docs-route.sh: resolve-settings.sh raw failed for %s ## Paths' % ROOT, file=sys.stderr)
        sys.exit(2)
    for pat in re.findall(r'^\s*-\s*External packages:\s*(.+?)\s*$', out.stdout, flags=re.M):
        for p in sorted(globlib.glob(os.path.join(ROOT, pat.strip().lstrip('/')))):
            if os.path.isdir(p):
                roots.append(os.path.relpath(p, ROOT))
    return roots


LINK_ERRORS = (LinkError, LinkDeclError, TasksRootError)


def link_form(rel):
    """`rel` in the form through a declared link, so a path written by its real place and one
    written through the link are one place. A trailing slash survives. With no config, or a
    declaration the registry load has already refused, `rel` as it came."""
    config = find_config(ROOT)
    if config is None:
        return rel
    try:
        out = to_link_form(config, rel)
    except LINK_ERRORS:
        return rel
    if rel.endswith('/') and not out.endswith('/'):
        out += '/'
    return out


def declared_link_paths():
    """The absolute paths of the declared links; [] with no config or a declaration that is
    refused, which load_registry reports."""
    config = find_config(ROOT)
    if config is None:
        return []
    try:
        return [path for path, _target, _label in declared_links(config)]
    except LINK_ERRORS:
        return []


def link_errors(paths):
    """What each project-relative path in `paths` earns by lying under a declared link the disk
    does not hold, as messages, once each. A refused declaration is one message and ends the
    check: every later one would repeat it."""
    config = find_config(ROOT)
    out = []
    if config is None:
        return out
    for rel in paths:
        try:
            check_under_links(config, os.path.join(ROOT, rel))
        except LINK_ERRORS as err:
            if str(err) not in out:
                out.append(str(err))
            if not isinstance(err, LinkError):
                break
    return out


def load_registry():
    """Every declared component, project map first, packages after in path order."""
    comps, errors = [], []
    s = settings(ROOT)
    docs_map = s.get('docs_map', 'DocsMap.md')
    errors += link_errors([docs_map])
    top = os.path.join(ROOT, docs_map)
    if os.path.isfile(top):
        comps += parse_map(top, '', errors)
    for pkg in package_roots():
        pm = os.path.join(ROOT, pkg, 'DocsMap.md')
        if os.path.isfile(pm):
            comps += parse_map(pm, pkg, errors)

    default_level = s.get('docs_strictness', 'advisory')
    seen = {}
    for c in comps:
        c['places'] = list(dict.fromkeys(link_form(pl) for pl in c['places']))
        c['covers'] = list(dict.fromkeys(link_form(cv) for cv in c['covers']))
        heads = [h for h in (literal_prefix(pl) for pl in c['places']) if h is not None]
        for message in link_errors(heads):
            if message not in errors:
                errors.append(message)
        where = '%s: component "%s"' % (c['source'], c['name'])
        if 'genre' in c['declared']:
            errors.append('%s declares genre — delete the line; a component describes current state, '
                          'and task progress lives in directions (conventions/directions.md)' % where)
        if 'fed_by' in c['declared']:
            errors.append('%s declares fed_by — delete it; task progress lives in directions '
                          '(conventions/directions.md)' % where)
        if c['strictness'] is None:
            c['strictness'] = default_level
        elif c['strictness'] not in LEVELS:
            errors.append('%s declares strictness "%s" — one of %s' % (where, c['strictness'], '/'.join(LEVELS)))
        if not c['places']:
            errors.append('%s declares no places' % where)
        if not c['covers']:
            errors.append('%s declares no covers' % where)
        if c['name'] in seen:
            errors.append('name "%s" is declared twice: %s and %s — a registry that merges them '
                          'silently produces the divergence this mechanism exists to catch'
                          % (c['name'], seen[c['name']], c['source']))
        else:
            seen[c['name']] = c['source']
    return comps, errors


def matcher(pattern):
    """A pattern with no glob character matches the path itself and everything under it, so a
    bare directory does not have to remember its trailing slash. `**` crosses separators, `*`
    does not."""
    p = pattern.strip().lstrip('/').rstrip('/')
    if '*' not in p and '?' not in p:
        return lambda path: path == p or path.startswith(p + '/')
    out, i = [], 0
    while i < len(p):
        if p.startswith('**', i):
            out.append('.*')
            i += 2
        elif p[i] == '*':
            out.append('[^/]*')
            i += 1
        elif p[i] == '?':
            out.append('[^/]')
            i += 1
        else:
            out.append(re.escape(p[i]))
            i += 1
    rx = re.compile('^%s$' % ''.join(out))
    return lambda path: bool(rx.match(path))


def die(errors):
    for e in errors:
        print(e, file=sys.stderr)
    sys.exit(2)


HEADER = ('# Docs\n\n'
          '> Routed by spine-toolkit:docs-route. One row per phase and component. Fill Verdict\n'
          '> with Applicable, N/A or Pending; N/A requires a reason in Note.\n\n'
          '| Phase | Component | Strictness | Verdict | Note |\n'
          '|---|---|---|---|---|\n')


def read_change_set():
    changed, created = [], []
    for line in sys.stdin:
        parts = line.rstrip('\n').split('\t')
        if not parts or not parts[-1].strip():
            continue
        path = link_form(parts[-1].strip().lstrip('/'))
        status = parts[0].strip() if len(parts) > 1 else 'M'
        changed.append(path)
        if status.startswith('A'):
            created.append(path)
    return changed, created


def docs_enabled(task_dir):
    """A task's own value first, the project's lever second: [DOCS] is already the first link of
    the resolver's own chain, so an explicit override still wins in both directions. task_dir=None
    reads the project's own lever."""
    return settings(task_dir or ROOT).get('docs_lever', 'on') != 'off'


def declared_new(task_dir):
    """[DOCS_NEW] = [Name, Other] — the one thing routing cannot derive, since a subsystem being
    born has no covers to match against yet. Returns the names and the items refused: a suffix is
    the genre an older toolkit asked for, and a name read with it attached is a component nobody
    will ever declare."""
    raw = task_field(task_dir, 'DOCS_NEW') or ''
    names, errors = [], []
    for item in raw.split(','):
        item = item.strip()
        if not item:
            continue
        if ':' in item:
            errors.append('[DOCS_NEW] item "%s" carries a genre — name the component alone' % item)
            continue
        names.append(item)
    return names, errors


def affected(comps, changed):
    """Every component whose covers matched a changed path."""
    hits = []
    for c in comps:
        ms = [matcher(pat) for pat in c['covers']]
        if any(m(p) for p in changed for m in ms):
            hits.append(c)
    return hits


def append_rows(task_dir, phase, rows):
    path = os.path.join(task_dir, 'Docs.md')
    text = open(path, encoding='utf-8').read() if os.path.isfile(path) else HEADER
    for name, level in rows:
        row = '| %s | %s | %s |  |  |\n' % (phase, name, level)
        if re.search(r'^\| %s \| %s \|' % (re.escape(phase), re.escape(name)), text, flags=re.M):
            continue
        text += row
    with open(path, 'w', encoding='utf-8') as fh:
        fh.write(text)


def read_rows(task_dir):
    """Returns the parsed rows, the lines that would not parse, and whether the table carries the
    Genre column of an older toolkit. The Note is free text and the last column, so the split stops
    there and lets it hold pipes of its own; a row that still does not yield five cells is refused
    rather than dropped, because a silently discarded row is a question nobody is ever asked again.
    An old six-column row would split into five cells with its genre read as the strictness, so
    that table is refused whole, by its header."""
    path = os.path.join(task_dir, 'Docs.md')
    if not os.path.isfile(path):
        return [], [], False
    rows, bad, legacy = [], [], False
    for line in open(path, encoding='utf-8'):
        if not line.startswith('|') or line.startswith('|---'):
            continue
        if [c.strip() for c in line.strip().strip('|').split('|')][:1] == ['Phase']:
            legacy = legacy or 'Genre' in [c.strip() for c in line.split('|')]
            continue
        cells = [c.strip() for c in line.strip().strip('|').split('|', 4)]
        if len(cells) != 5:
            bad.append(line.strip())
            continue
        rows.append(dict(zip(('phase', 'name', 'strictness', 'verdict', 'note'), cells)))
    return rows, bad, legacy


def legacy_table(task_dir):
    return ('%s: written with a Genre column by an older toolkit — delete that column from the '
            'header, the separator and every row' % os.path.join(task_dir, 'Docs.md'))


def writable(places):
    """A place the run cannot write to — another repository, a checkout that is not here — is a
    requirement that cannot be met where the work is happening. Stopping on one is a trap, not
    discipline: the strictness degrades and says so. A place resolving outside the project root
    is not reachable from this run by definition, which is what the multirepo case looks like.
    A place at or under a declared link is the exception: it is judged where the link leads."""
    links = declared_link_paths()
    for place in places:
        p = os.path.normpath(os.path.join(ROOT, place))
        if any(p == lp or p.startswith(lp + os.sep) for lp in links):
            p = os.path.realpath(p)
        elif not (p == ROOT or p.startswith(ROOT + os.sep)):
            continue
        while True:
            if os.path.isdir(p):
                if os.access(p, os.W_OK):
                    return True
                break
            parent = os.path.dirname(p)
            if parent == p:
                break
            p = parent
    return False


def places_files(comps):
    """Every Markdown file under the places of the components, project-relative, sorted. A place
    that does not exist contributes nothing."""
    found = set()
    for c in comps:
        for place in c['places']:
            head = literal_prefix(place)
            if head is None:
                continue
            full = os.path.join(ROOT, head)
            if os.path.isfile(full):
                if head.endswith('.md'):
                    found.add(head)
                continue
            match = matcher(place)
            for d, dirs, files in os.walk(full):
                dirs[:] = [x for x in dirs if not x.startswith('.')]
                for name in files:
                    rel = os.path.relpath(os.path.join(d, name), ROOT)
                    if name.endswith('.md') and match(rel):
                        found.add(rel)
    return sorted(found)


def literal_prefix(pattern):
    """The part of a pattern that is a real path — everything before the first glob character.
    A glob cannot be stat'ed, and its fixed head is what says which checkout it points into.
    None when there is no fixed head at all: a pattern opening with a wildcard says nothing about
    where it lives, and answering "the project root" would be a guess wearing a fact's clothes."""
    p = pattern.strip().lstrip('/')
    cut = min([i for i in (p.find('*'), p.find('?')) if i >= 0] or [len(p)])
    return p[:cut].rstrip('/') or None


def repo_of(rel):
    """The nearest ancestor holding a .git, as a project-relative path; '' is the project's own
    repository. `.git` is a directory in a plain clone and a file in a submodule or a worktree
    checkout, and this mechanism exists for trees that hold several checkouts at once."""
    p = os.path.normpath(os.path.join(ROOT, rel))
    if not (p == ROOT or p.startswith(ROOT + os.sep)):
        return ''
    while True:
        if os.path.exists(os.path.join(p, '.git')):
            r = os.path.relpath(p, ROOT)
            return '' if r == '.' else r
        if p == ROOT:
            return ''
        p = os.path.dirname(p)


if CMD == 'audit':
    if not docs_enabled(None):
        sys.exit(0)
    comps, errors = load_registry()
    if errors:
        die(errors)
    for c in comps:
        homes = {repo_of(h) for h in (literal_prefix(pl) for pl in c['places']) if h is not None}
        covered = {repo_of(h) for h in (literal_prefix(cv) for cv in c['covers']) if h is not None}
        if homes and covered and not (homes & covered):
            print('%s is declared in %s and all of its coverage is in %s'
                  % (c['name'], ' and '.join(sorted(h or '<project>' for h in homes)),
                     ' and '.join(sorted(v or '<project>' for v in covered))))
    _changed, created = read_change_set()
    # A path under any component's places is where documentation lives, not a subsystem being
    # born.
    pats = [matcher(pat) for c in comps for pat in c['covers'] + c['places']]
    loose = [p for p in created if not any(m(p) for m in pats)]
    if loose:
        print('files created outside every covers — candidate for a new component: %s'
              % ', '.join(loose))
    # A document describes current state, so a path it names that is gone is drift; the rules are
    # conventions/docs-components.md, "Paths in a document".
    checker = PathChecker(ROOT)
    pkgs = package_roots()
    for rel in places_files(comps):
        home = next((p for p in pkgs if rel.startswith(p.rstrip('/') + '/')), None)
        for n, kind, path in checker.check(os.path.join(ROOT, rel),
                                           os.path.join(ROOT, home) if home else None):
            print('%s:%d: %s: %s' % (rel, n, kind, path))
    sys.exit(0)

if CMD == 'reorigin':
    # A change set speaks the language of the checkout it was taken in; the registry speaks the
    # language of the project root, which in a multi-repository project is a container and not a
    # repository at all. Without this the two never meet.
    prefix = ARGV[1].strip().strip('/')
    for line in sys.stdin:
        parts = line.rstrip('\n').split('\t')
        if len(parts) < 2:
            if parts and parts[0].strip():
                print('%s/%s' % (prefix, parts[0].strip().lstrip('/')))
            continue
        print('\t'.join([parts[0]] + ['%s/%s' % (prefix, c.strip().lstrip('/')) for c in parts[1:]]))
    sys.exit(0)

if CMD == 'state':
    # Answers the one question a Method A run cannot answer for itself, since a workflow script
    # has no filesystem access: is there anything here to route against at all?
    task_dir = opt('--task-dir')
    on = docs_enabled(task_dir)
    if on:
        comps, errors = load_registry()
        # A malformed registry answers `on`, so the run meets the error by name instead of
        # silently skipping a registry someone meant to be read.
        on = bool(comps or errors)
    print('on' if on else 'off')
    sys.exit(0)

if CMD == 'registry':
    comps, errors = load_registry()
    if errors:
        die(errors)
    paths = '--paths' in ARGV
    for c in comps:
        print('\t'.join([c['name'], c['strictness'], c['source']]))
        if paths:
            for kind in LIST_KEYS:
                for p in c[kind]:
                    print('\t'.join(['', kind, p]))
    sys.exit(0)

if CMD == 'route':
    task_dir = opt('--task-dir')
    phase = opt('--phase', '1')
    if not task_dir:
        print('route needs --task-dir')
        sys.exit(2)
    if not docs_enabled(task_dir):
        sys.exit(0)
    comps, errors = load_registry()
    if errors:
        die(errors)
    changed, _created = read_change_set()
    default_level = settings(ROOT).get('docs_strictness', 'advisory')
    names, refused = declared_new(task_dir)
    if refused:
        die(refused)
    if read_rows(task_dir)[2]:
        die([legacy_table(task_dir)])
    rows = [(c['name'], c['strictness']) for c in affected(comps, changed)]
    known = {c['name'] for c in comps}
    rows += [(n, default_level) for n in names if n not in known]
    if rows:
        append_rows(task_dir, phase, rows)
        for name, level in rows:
            if level == 'off':
                # Routed and recorded, per the strictness that says so — but not asked.
                print('%s (off): routed and recorded, not asked.' % name)
            else:
                print('%s (%s): does this change alter what the component asserts?' % (name, level))
    sys.exit(0)

if CMD == 'check':
    task_dir = opt('--task-dir')
    phase = opt('--phase')
    if not task_dir:
        print('check needs --task-dir')
        sys.exit(2)
    if not docs_enabled(task_dir):
        sys.exit(0)
    comps, errors = load_registry()
    if errors:
        die(errors)
    by_name = {c['name']: c for c in comps}
    changed, _created = read_change_set()
    rows, bad, legacy = read_rows(task_dir)
    if legacy:
        die([legacy_table(task_dir)])
    if bad:
        die(['%s: malformed row, expected five columns: %s' % (os.path.join(task_dir, 'Docs.md'), b) for b in bad])
    blocked = False
    for row in rows:
        if phase and row['phase'] != phase:
            continue
        comp = by_name.get(row['name'])
        # The registry is the authority on strictness. The row's copy is only the fallback for a
        # component named in [DOCS_NEW] and not yet declared, since reading the row would let a
        # value written at routing time survive a change to the lever.
        level = comp['strictness'] if comp else row['strictness']
        if level == 'off':
            continue
        places = comp['places'] if comp else []
        if level == 'blocking' and places and not writable(places):
            print('%s: places are not writable from here — strictness degraded to advisory' % row['name'])
            level = 'advisory'
        gap = None
        verdict = row['verdict']
        if verdict == 'N/A':
            if not row['note']:
                gap = 'N/A needs a reason'
        elif verdict == 'Applicable':
            ms = [matcher(pl) for pl in places]
            if not any(m(p) for p in changed for m in ms):
                gap = 'Applicable, but no file under %s changed in this range' % (', '.join(places) or 'its places')
        elif not verdict:
            gap = 'the question is unanswered'
        elif verdict == 'Pending':
            gap = 'Pending is an open question, not an answer'
        else:
            gap = 'verdict "%s" is not one of Applicable, N/A, Pending' % verdict
        if gap:
            print('%s (%s): %s' % (row['name'], level, gap))
            if level == 'blocking':
                blocked = True
    sys.exit(1 if blocked else 0)

print('unknown command "%s"' % CMD)
sys.exit(2)
PY
)
RESOLVE="$(dirname -- "${BASH_SOURCE[0]}")/resolve-settings.sh"
python3 -c "$SRC" "$RESOLVE" "$@"
