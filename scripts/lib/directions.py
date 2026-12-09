"""Directions: a direction of work is a file <Directions>/<name>.md; its `## Tasks` block between
the markers is generated here from the tasks themselves, never written by hand.

The command line is scripts/directions.sh. Standard library only.
"""
import datetime
import os
import re
import subprocess
import sys
from dataclasses import dataclass, field

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from tasks import (ROOT_CLOSED, ROOT_STATUSES, SLUG, STEP_CLOSED, STEP_STATUSES,  # noqa: E402
                   TasksRootError, WorkLinkError, check_under_work, dependency, find_config,
                   find_step, load_tasks, tasks_root, walk_steps, with_paths_line)
from doc_paths import PathChecker  # noqa: E402
from core_compat import stale_core  # noqa: E402

BEGIN = '<!-- spine:direction:begin -->'
END = '<!-- spine:direction:end -->'
DASH = '—'
MET, UNMET, ARROW = '✓', '✗', '↳'
UNSTAGED = 1 << 30
BLOCKED_ICON = '⛔'
# Status -> icon, in the order the legend and a counter row list them.
ICONS = {'DONE': '✅', 'SKIPPED': '⏭️', 'UNABLE_FIX': '❌', 'ACTIVE': '🔵', 'IN_PROGRESS': '🔵',
         'TODO': '⚪', 'PENDING': '⚪', 'DEFERRED': '⏸️', 'BACKLOG': '💤', 'RESEARCH': '🔍',
         'CHECK': '🧪', 'BLOCKED': BLOCKED_ICON}
LEGEND = [('✅', 'DONE'), ('⏭️', 'SKIPPED'), ('❌', 'UNABLE_FIX'), ('🔵', 'ACTIVE/IN_PROGRESS'),
          ('⚪', 'TODO/PENDING'), ('⏸️', 'DEFERRED'), ('💤', 'BACKLOG'), ('🔍', 'RESEARCH'),
          ('🧪', 'CHECK'), (BLOCKED_ICON, 'waits for an unmet dependency')]
INDENT = '\u2003\u2003'  # two em spaces per level of depth beyond the first


@dataclass
class Stage:
    number: str
    title: str
    tasks: 'list[str]'
    line: int
    at: 'list[int]' = field(default_factory=list)  # the line of each entry of `tasks`


@dataclass
class Direction:
    name: str
    path: str
    lines: 'list[str]'
    sections: 'dict[str, tuple[int, int]]' = field(default_factory=dict)
    stages: 'list[Stage]' = field(default_factory=list)
    block: 'tuple[int, int] | None' = None
    markers_ok: bool = False


def _resolve_raw(root, resolve):
    out = subprocess.run([resolve, 'raw', root, 'Paths'], capture_output=True, text=True)
    if out.returncode != 0:
        sys.stderr.write(out.stderr)
        print('directions.sh: resolve-settings.sh raw failed for %s ## Paths' % root, file=sys.stderr)
        sys.exit(2)
    return out.stdout


# Blanks and tabs only: `\s` would cross the newline and take the next line for an empty value.
DIRECTIONS_LINE = r'^[ \t]*-[ \t]*Directions:[ \t]*(.*?)[ \t]*$'


def configured_dir(root, resolve):
    """The `- Directions:` path as written, joined to the project root, links not followed; None
    when the line is absent. A leading `/` is the project root, not the filesystem's. A path under
    a Work declared as a link that is not in place raises WorkLinkError: directions are not off
    then, the owner's link is missing."""
    m = re.search(DIRECTIONS_LINE, _resolve_raw(root, resolve), flags=re.M)
    if not m or not m.group(1).strip('/ '):
        return None
    path = os.path.join(root, m.group(1).lstrip('/'))
    config = find_config(root)
    if config:
        check_under_work(config, path)
    return path


def directions_dir(root, resolve):
    """The directions folder with links followed (it may live in another repository), or None when
    directions are off: no line, or a folder that is not there."""
    path = configured_dir(root, resolve)
    real = os.path.realpath(path) if path else None
    # A folder that is not there is the same as no line (generate and check do the same).
    return real if real and os.path.isdir(real) else None


def _split_lines(text):
    lines = re.split(r'\r\n|\r|\n', text)
    if lines and lines[-1] == '':
        lines.pop()
    return lines


def _walk(lines):
    """(line number, text) of every line outside a fenced code block, fences themselves skipped."""
    fence = None
    for n, text in enumerate(lines, 1):
        m = re.match(r'^\s*(`{3,}|~{3,})', text)
        if m:
            if fence is None:
                fence = m.group(1)[0]
            elif m.group(1)[0] == fence:
                fence = None
            continue
        if fence is None:
            yield n, text


def _read(path):
    with open(path, encoding='utf-8', newline='') as fh:
        return fh.read()


def parse_direction(path):
    lines = _split_lines(_read(path))
    d = Direction(name=os.path.splitext(os.path.basename(path))[0], path=path, lines=lines)

    heads = [(n, m.group(1).strip()) for n, t in _walk(lines)
             for m in [re.match(r'^## (.+?)\s*$', t)] if m]
    for i, (n, name) in enumerate(heads):
        d.sections[name] = (n, heads[i + 1][0] - 1 if i + 1 < len(heads) else len(lines))

    if 'Stages' in d.sections:
        lo, hi = d.sections['Stages']
        cur = None
        for n, t in _walk(lines):
            if not lo < n <= hi:
                continue
            m = re.match(r'^### (\S+?)\.\s+(.*?)\s*$', t)
            if m:
                cur = Stage(number=m.group(1), title=m.group(2), tasks=[], line=n)
                d.stages.append(cur)
                continue
            m = re.match(r'^Tasks:\s*(.*?)\s*$', t)
            if m and cur is not None:
                items = [s.strip() for s in m.group(1).split(',') if s.strip()]
                cur.tasks += items
                cur.at += [n] * len(items)

    # A marker shown inside a fenced code block is documentation, not part of the pair.
    begins = [n for n, t in _walk(lines) if BEGIN in t]
    ends = [n for n, t in _walk(lines) if END in t]
    if (len(begins) == 1 and len(ends) == 1 and begins[0] < ends[0]
            and lines[begins[0] - 1].strip() == BEGIN and lines[ends[0] - 1].strip() == END):
        d.block = (begins[0], ends[0])
        d.markers_ok = True
    return d


def short_ref(dep):
    slug, _, step = dep.partition('/')
    ref = slug[:3] if re.match(r'^\d{3}-', slug) else slug
    return '%s/%s' % (ref, step) if step else ref


def _stage_of(direction):
    where = {}
    for st in direction.stages:
        for slug in st.tasks:
            where.setdefault(slug, st)
    return where


def render_block(direction, tasks):
    """The text between the markers, without the marker lines or a final newline."""
    where = _stage_of(direction)
    mine = [t for t in tasks.values() if t.direction == direction.name]

    def order(t):
        st = where.get(t.slug)
        n = UNSTAGED
        if st is not None:
            n = int(st.number) if st.number.isdigit() else UNSTAGED - 1
        return n, t.number, t.slug

    mine.sort(key=order)
    rows = ['| Stage | Task | Status | Waits for | Opened |', '|---|---|---|---|---|']
    ready, blocked = [], []
    shown = set()  # the icons that stand in the block, for the legend

    def row(*cells):
        return '|' + '|'.join(' %s ' % c if c else ' ' for c in cells) + '|'

    def waits(deps):
        return ', '.join('%s %s' % (short_ref(d), MET if dependency(d, tasks)[0] else UNMET)
                         for d in deps) or DASH

    def status_cell(status, is_blocked):
        icon = BLOCKED_ICON if is_blocked else ICONS.get(status, '')
        if icon:
            shown.add(icon)
        return '%s %s' % (icon, status or DASH) if icon else (status or DASH)

    def sort_out(label, deps, ready_ok, closed):
        """Files an item under Ready or Blocked; True when it lands in Blocked."""
        unmet = [d for d in deps if not dependency(d, tasks)[0]]
        if closed:
            return False
        if unmet:
            names = ', '.join(short_ref(d) + (' unable to fix' if dependency(d, tasks)[1] else '')
                              for d in unmet)
            blocked.append('%s (%s)' % (label, names))
            return True
        if ready_ok:
            ready.append(label)
        return False

    def counter(steps, depth):
        counts = {}
        for s in steps:
            counts[s.status] = counts.get(s.status, 0) + 1
        keys = [k for k in ICONS if k in counts]  # DONE and SKIPPED lead ICONS
        keys += sorted(k for k in counts if k is not None and k not in ICONS)
        keys += [None] * (None in counts)
        parts = []
        for k in keys:
            icon = ICONS.get(k, '')
            if icon:
                shown.add(icon)
            parts.append('%d %s' % (counts[k], icon or k or DASH))
        text = '%s %d %s: %s' % (ARROW, len(steps), 'step' if len(steps) == 1 else 'steps',
                                 ' · '.join(parts))
        return row('', INDENT * (depth - 1) + text, '', '', '')

    def render_steps(t, steps, prefix, depth):
        for s in steps:
            path = prefix + s.name
            ref = '%s/%s' % (t.number, path)
            closed = s.status in STEP_CLOSED
            is_blocked = sort_out(ref, s.depends, s.status == 'PENDING', closed)
            rows.append(row('', '%s%s %s' % (INDENT * (depth - 1), ARROW, ref),
                            status_cell(s.status, is_blocked),
                            waits(s.depends), DASH))
            if not s.steps:
                continue
            # A closed node closes everything under it: nothing there is runnable or blocked.
            if closed:
                rows.append(counter(s.steps, depth + 1))
            else:
                render_steps(t, s.steps, path + '/', depth + 1)

    for t in mine:
        st = where.get(t.slug)
        cell = st.number if st else DASH
        closed = t.status in ROOT_CLOSED
        is_blocked = sort_out(t.slug, t.depends, t.status == 'TODO', closed)
        rows.append(row(cell, t.slug, status_cell(t.status, is_blocked), waits(t.depends),
                        t.opened or DASH))
        if t.steps and closed:
            rows.append(counter(t.steps, 1))
        elif t.steps:
            render_steps(t, t.steps, '', 1)

    stages = []
    for st in direction.stages:
        listed = [tasks[s] for s in st.tasks if s in tasks and tasks[s].direction == direction.name]
        done = sum(1 for t in listed if t.status in ROOT_CLOSED)
        stages.append('%s %s' % (st.number, 'done' if listed and done == len(listed)
                                 else '%d/%d' % (done, len(listed))))
    legend = ' · '.join('%s %s' % (icon, label) for icon, label in LEGEND if icon in shown)
    return '\n'.join(rows + ['',
                             'Ready: ' + (', '.join(ready) or DASH),
                             'Blocked: ' + (', '.join(blocked) or DASH),
                             'Stages: ' + (' · '.join(stages) or DASH),
                             'Legend: ' + (legend or DASH)])


def regenerate(direction, tasks):
    """Rewrite the block in place. Returns True when the file changed. Everything outside the
    marker lines stays byte for byte, line endings included."""
    text = _read(direction.path)
    raw = re.findall(r'[^\r\n]*(?:\r\n|\r|\n)|[^\r\n]+', text)
    first, last = direction.block
    nl = '\r\n' if raw[first - 1].endswith('\r\n') else '\n'
    block = render_block(direction, tasks).replace('\n', nl)
    new = ''.join(raw[:first]) + block + nl + ''.join(raw[last - 1:])
    if new == text:
        return False
    with open(direction.path, 'w', encoding='utf-8', newline='') as fh:
        fh.write(new)
    return True


def direction_files(real):
    """The names of the direction files in a folder. README.md is the folder's index."""
    return [name for name in sorted(os.listdir(real) if os.path.isdir(real) else [])
            if name.endswith('.md') and not name.startswith('.') and name != 'README.md'
            and os.path.isfile(os.path.join(real, name))]


def marker_problem(path):
    """Why the file has no valid marker pair, or None."""
    if parse_direction(path).markers_ok:
        return None
    text = _read(path)
    if BEGIN in text or END in text:
        return ('malformed marker pair: one %s above one %s, each on its own line, is what the '
                'format allows' % (BEGIN, END))
    return 'no marker pair: add %s and %s under ## Tasks' % (BEGIN, END)


def _empty_guard(real, tasks, root):
    """No task found while a table lists tasks: the task root is missing or unread, not empty.
    Prints the refusal and returns 2 so that nothing is rewritten or judged; None otherwise."""
    if tasks:
        return None
    filled = 0
    for name in direction_files(real):
        d = parse_direction(os.path.join(real, name))
        if not d.markers_ok:
            continue
        first, last = d.block
        if any(t.lstrip().startswith('|') and SLUG.search(t) for t in d.lines[first:last - 1]):
            filled += 1
    if not filled:
        return None
    print('refused: no task found under %s; %d direction tables list tasks'
          % (_shown(_task_root(root), root), filled))
    return 2


def cmd_generate(root, resolve):
    configured = configured_dir(root, resolve)
    if configured is None:
        return 0
    real = os.path.realpath(configured)
    if not os.path.isdir(real):
        return 0
    shown = os.path.relpath(configured, root)
    tasks = load_tasks(root)
    rc = _empty_guard(real, tasks, root)
    if rc:
        return rc
    refused = False
    for name in direction_files(real):
        path = os.path.join(real, name)
        d = parse_direction(path)
        label = os.path.join(shown, name)
        if not d.markers_ok:
            print('refused %s: %s' % (label, marker_problem(path)))
            refused = True
        elif regenerate(d, tasks):
            print('regenerated %s' % label)
    return 1 if refused else 0


# ---- check ----

REQUIRED = ('Goal', 'Stages', 'Tasks', 'Journal')
# A task reference in running text: a slug, optionally followed by /<step>, or /<step>/<step> for a
# step of a step. `Task.md` after a slug is a path, not a step.
_NAME = r'[a-z0-9]+(?:-[a-z0-9]+)*'
REF = re.compile(SLUG.pattern + r'(?:/(' + _NAME + r'(?:/' + _NAME + r')*)(?![\w/-]|\.\w))?')
# A task written by its number alone on a stage's Tasks: line: `503`, `503/2`.
BARE = re.compile(r'\d+(?:/[\w.-]+)?')
MARK = re.compile(r'\[[xX ]\]\s*(?:`?' + SLUG.pattern + r'|`\d{3}`)')
STATUS_WORDS = set(ROOT_STATUSES) | set(STEP_STATUSES)


@dataclass
class Finding:
    where: str
    kind: str
    message: str
    task: 'str | None' = None       # the slug a task finding is about
    direction: 'str | None' = None  # the direction a file finding is about

    def line(self):
        return '%s: %s: %s' % (self.where, self.kind, self.message)


def _has_status_header(lines):
    i = 0
    while i < len(lines) and not lines[i].strip():
        i += 1
    while i < len(lines) and lines[i].lstrip().startswith('>'):
        if re.match(r'^\s*>\s*Status:', lines[i]):
            return True
        i += 1
    return False


def _status_mark(text):
    m = MARK.search(text)
    if m:
        return m.group(0)
    if text.lstrip().startswith('|') and SLUG.search(text):
        for cell in text.strip().strip('|').split('|'):
            if cell.strip() in STATUS_WORDS:
                return cell.strip()
    return None


def check_direction(d, label, tasks):
    out = []

    def add(line, kind, message):
        out.append(Finding('%s:%d' % (label, line), kind, message, direction=d.name))

    for name in REQUIRED:
        if name not in d.sections:
            add(1, 'section', 'missing section ## %s' % name)
    if not _has_status_header(d.lines):
        add(1, 'section', 'missing status header: a "> Status: ..." line in the leading > block')
    if not d.markers_ok:
        add(d.sections['Tasks'][0] if 'Tasks' in d.sections else 1, 'markers', marker_problem(d.path))

    listed = {}
    for st in d.stages:
        for slug, line in zip(st.tasks, st.at):
            t = tasks.get(slug)
            if t is None:
                continue
            if slug in listed and listed[slug] is not st:
                add(line, 'stage-twice', '%s is already listed in stage %s' % (slug, listed[slug].number))
            listed.setdefault(slug, st)
            if t.direction != d.name:
                add(line, 'stage-foreign', '%s belongs to %s, not to %s' % (
                    slug, 'direction ' + t.direction if t.direction else 'no direction', d.name))

    stage_lines = {}
    for st in d.stages:
        for slug, line in zip(st.tasks, st.at):
            stage_lines.setdefault(line, []).append(slug)
    for n, text in _walk(d.lines):
        if d.block and d.block[0] <= n <= d.block[1]:
            continue
        # Without a valid pair the old table is not the generated block: it would flood the file.
        mark = _status_mark(text) if d.markers_ok else None
        if mark:
            add(n, 'status-mark', 'status written in the file (%s): the status of a task is in its '
                'folder, the table shows it' % mark)
        if n in stage_lines:
            # A placeholder on a Tasks: line (—, TBD) is not a reference; a bare number is one
            # that is written short.
            refs = [(s.partition('/')[0], s.partition('/')[2]) for s in stage_lines[n]
                    if REF.fullmatch(s)]
            for s in stage_lines[n]:
                if BARE.fullmatch(s) and (s, '') not in refs:
                    refs.append((s, ''))
        else:
            refs = [(m.group(0).partition('/')[0], m.group(1) or '') for m in REF.finditer(text)]
        seen = set()
        for slug, step in refs:
            if (slug, step) in seen:
                continue
            seen.add((slug, step))
            t = tasks.get(slug)
            if t is None:
                hint = ': write the full slug' if BARE.fullmatch(slug) else ''
                add(n, 'unknown-task', 'no task %s%s' % (slug, hint))
            elif step and find_step(t, step) is None:
                add(n, 'unknown-task', 'no step %s/%s' % (slug, step))
    return out


def _node_where(tasks, node):
    slug, _, step = node.partition('/')
    return tasks[slug].path + ''.join('/%s.step' % name for name in step.split('/') if name)


def find_cycles(tasks):
    """One chain per cycle, from the smallest member: [(node, [node, ..., node])]."""
    graph = {}
    for t in tasks.values():
        graph[t.slug] = t.depends
        for path, _, s in walk_steps(t.steps):
            graph['%s/%s' % (t.slug, path)] = s.depends
    graph = {n: sorted({d for d in deps if d in graph}) for n, deps in graph.items()}

    def reach(start):
        seen, stack = set(), list(graph[start])
        while stack:
            n = stack.pop()
            if n not in seen:
                seen.add(n)
                stack += graph[n]
        return seen

    reached = {n: reach(n) for n in graph}
    done, out = set(), []
    for n in sorted(graph):
        if n in done or n not in reached[n]:
            continue
        members = {m for m in reached[n] if n in reached[m]}
        done |= members
        paths, queue = {n: [n]}, [n]
        while queue:
            cur = queue.pop(0)
            for nxt in graph[cur]:
                if nxt == n:
                    out.append((n, paths[cur] + [n]))
                    queue = []
                    break
                if nxt in members and nxt not in paths:
                    paths[nxt] = paths[cur] + [nxt]
                    queue.append(nxt)
    return out


def check_tasks(tasks, direction_names, shown):
    out = []
    for t in tasks.values():
        def add(where, kind, message):
            out.append(Finding(where, kind, message, task=t.slug))

        if not t.direction and t.status not in ROOT_CLOSED:
            add(t.path, 'no-direction', 'open task without a [DIRECTION] line')
        elif t.direction and t.direction != 'none' and t.direction not in direction_names:
            add(t.path, 'missing-direction', '[DIRECTION] names %s, and %s is not there' % (
                t.direction, os.path.join(shown or '', t.direction + '.md')))
        for where, deps in [(t.path, t.depends)] + [
                (_node_where(tasks, '%s/%s' % (t.slug, path)), s.depends)
                for path, _, s in walk_steps(t.steps)]:
            for dep in deps:
                slug, _, step = dep.partition('/')
                if slug not in tasks:
                    hint = ': write the full slug' if re.fullmatch(r'\d{3}', dep) else ''
                    add(where, 'unknown-dependency', '[DEPENDS] names %s, which is no task%s' % (dep, hint))
                elif step and find_step(tasks[slug], step) is None:
                    add(where, 'unknown-dependency',
                        '[DEPENDS] names %s, which is no step of %s' % (dep, slug))
    for start, chain in find_cycles(tasks):
        out.append(Finding(_node_where(tasks, start), 'cycle',
                           'cycle: ' + ' → '.join(short_ref(n) for n in chain),
                           task=start.partition('/')[0]))
    return out


def task_folder(path):
    """A task folder given as a path; a step folder, however deep, stands for its epic."""
    path = path.rstrip('/')
    while path.endswith('.step'):
        path = os.path.dirname(path)
    return path


def task_slug(path):
    return os.path.basename(task_folder(path))


def cmd_check(root, resolve, task_arg=None):
    configured = configured_dir(root, resolve)
    real = os.path.realpath(configured) if configured else None
    # Off: no `Directions:` line, or a folder that is not there (generate does the same).
    if real is None or not os.path.isdir(real):
        return 0
    shown = os.path.relpath(configured, root)
    tasks = load_tasks(root)
    rc = _empty_guard(real, tasks, root)
    if rc:
        return rc
    only = None
    if task_arg is not None:
        only = task_slug(task_arg)
        status = os.path.basename(os.path.dirname(task_folder(task_arg)))
        # Not a task under Tasks/<STATUS>/ (one at the Tasks/ root, say): nothing to report.
        if only in tasks and status != tasks[only].status:
            return 0
        if only not in tasks and status not in ROOT_STATUSES:
            return 0
        if only not in tasks:
            print('directions.sh: no task %s in %s' % (only, root), file=sys.stderr)
            return 2
    names = direction_files(real)
    findings = []
    paths = PathChecker(root)
    for name in names:
        d = parse_direction(os.path.join(real, name))
        label = os.path.join(shown, name)
        findings += check_direction(d, label, tasks)
        findings += [Finding('%s:%d' % (label, n), kind, path, direction=d.name)
                     for n, kind, path in paths.check(os.path.join(real, name))]
    findings += check_tasks(tasks, {n[:-3] for n in names}, shown)
    base = _task_root(root)
    if _under(real, os.path.realpath(base)):
        findings.append(Finding(shown, 'directions-location', 'Directions lies inside the task root %s'
                                % os.path.relpath(base, root)))
    dropped = 0
    if only is not None:
        mine = tasks[only].direction
        kept = [f for f in findings if f.task == only or (mine and f.direction == mine)]
        dropped, findings = len(findings) - len(kept), kept
    for f in findings:
        print(f.line())
    if dropped:
        print('%d more findings elsewhere — run directions.sh check' % dropped)
    return 1 if findings or dropped else 0


# ---- enable ----

DEFAULT_DIR = '/Directions'


def config_file(root):
    """The project config of `root` with links followed: SPINE.md, else the legacy
    CLAUDE-spine-toolkit.md; None when neither is there."""
    for name in ('SPINE.md', 'CLAUDE-spine-toolkit.md'):
        path = os.path.join(root, name)
        if os.path.isfile(path):
            return os.path.realpath(path)
    return None


def _task_root(root):
    """The task root of the project as the config spells it, links kept; <root>/Tasks without a
    config. A refused `- Tasks:` line raises TasksRootError."""
    config = find_config(root)
    return tasks_root(config) if config else os.path.join(root, 'Tasks')


def repo_of(path):
    """The toplevel of the git repository holding the nearest existing folder of `path`, or
    'none'."""
    folder = os.path.realpath(path)
    while not os.path.isdir(folder) and os.path.dirname(folder) != folder:
        folder = os.path.dirname(folder)
    out = subprocess.run(['git', '-C', folder, 'rev-parse', '--show-toplevel'],
                         capture_output=True, text=True)
    top = out.stdout.strip()
    return os.path.realpath(top) if out.returncode == 0 and top else 'none'


def _shown(path, root):
    """`path` relative to the project root where it lies under it, else absolute, links followed."""
    real, base = os.path.realpath(path), os.path.realpath(root)
    return os.path.relpath(real, base) if _under(real, base) else real


def _is_repo_root(folder):
    """True when `folder` (real) is the toplevel of a git repository."""
    out = subprocess.run(['git', '-C', folder, 'rev-parse', '--show-toplevel'],
                         capture_output=True, text=True)
    return out.returncode == 0 and os.path.realpath(out.stdout.strip()) == folder


def _under(path, folder):
    """True when `path` is `folder` or lies below it (both real)."""
    return os.path.commonpath([path, folder]) == folder


def _path_problem(path):
    """Why `path` cannot be the directions folder, or None. It is written into `## Paths`: rooted
    at the project, never `/` alone, never leaving the project, one line."""
    if not path.startswith('/'):
        return 'the path %r does not start with /' % path
    if not path.strip('/'):
        return 'the path %r names the project root' % path
    if '..' in path.split('/'):
        return 'the path %r has a .. component' % path
    if re.search(r'[\x00-\x1f\x7f]', path) or path != path.strip():
        return 'the path %r has a control character or edge spaces' % path
    return None


def cmd_enable(root, resolve, path=None):
    """Turn directions on: the folder, its link beside a symlinked Tasks, the `## Paths` line.
    Nothing is changed unless every check passes first; a folder under a declared Work link that
    is not in place is refused, and the link is the owner's to make."""
    try:
        return _enable(root, resolve, path)
    except WorkLinkError as err:
        print('refused: %s' % err)
        return 1


def _enable(root, resolve, path):
    # The default applies only when no path was given: an explicit /Directions is kept as written.
    given = path is not None
    path = path if given else DEFAULT_DIR
    problem = _path_problem(path)
    if problem:
        print('refused: %s' % problem)
        return 1
    config = config_file(root)
    if config is None:
        print('refused: no SPINE.md or CLAUDE-spine-toolkit.md in %s' % root)
        return 1
    # The task root is where the old layout keeps it, <root>/Tasks, whatever line named it: the
    # directions then default to <root>/Directions (beside a linked Tasks, linked from the project).
    # Any other root, <Work>/tasks included, takes its directions beside it.
    tasks = _task_root(root)
    legacy = os.path.normpath(tasks) == os.path.normpath(os.path.join(root, 'Tasks'))
    configured = configured_dir(root, resolve)
    if configured is not None:
        real = os.path.realpath(configured)
        if os.path.isdir(real):
            print(real)
            return 0
        path = '/' + os.path.relpath(configured, root)
        if _path_problem(path):
            print('refused: the configured Directions path %r cannot be used' % path)
            return 1
    if not legacy and configured is None and not given:
        # Any other root: the directions go beside it, in the folder that holds it
        # (<Work>/directions by default).
        path = '/' + os.path.relpath(os.path.join(os.path.dirname(tasks), 'directions'), root)
    here = os.path.join(root, path.lstrip('/'))
    check_under_work(find_config(root), here)
    link = None
    if (legacy and os.path.islink(tasks) and path == DEFAULT_DIR
            and not _is_repo_root(os.path.realpath(tasks))):
        # Tasks lives in another folder; the directions go beside it and the project links them.
        link = here
        # A link or folder already at <root>/Directions is the folder, whatever it is.
        real = (os.path.realpath(link) if os.path.lexists(link)
                else os.path.join(os.path.dirname(os.path.realpath(tasks)), 'directions'))
    else:
        real = os.path.realpath(here)
    tasks_real = os.path.realpath(tasks)
    if _under(real, tasks_real):
        print('refused: %s lies inside the task root (%s), whose folders are task statuses'
              % (_shown(real, root), os.path.relpath(tasks, root)))
        return 1
    # The nearest part of the path that exists must be a folder: a file there is in the way,
    # either as the folder itself or as a parent of it.
    nearest = real
    while not os.path.lexists(nearest) and os.path.dirname(nearest) != nearest:
        nearest = os.path.dirname(nearest)
    if not os.path.isdir(nearest):
        print('refused: %s is a file, not a folder' % _shown(nearest, root))
        return 1

    try:
        if not os.path.isdir(real):
            os.makedirs(real)
            print('created %s (repository %s)' % (_shown(real, root), repo_of(real)))
        if link is not None and not os.path.lexists(link):
            target = os.path.relpath(real, os.path.realpath(root))
            os.symlink(target, link)
            print('linked %s -> %s (repository %s)' % (os.path.relpath(link, root), target,
                                                       repo_of(real)))
        if configured is None:
            text = with_paths_line(_read(config), '- Directions: %s' % path, 'Directions')
            with open(config, 'w', encoding='utf-8', newline='') as fh:
                fh.write(text)
            print('wrote - Directions: %s to %s' % (path, _shown(config, root)))
    except OSError as err:
        print('refused: %s' % err)
        return 1
    return 0


NAME = re.compile(r'[a-z0-9][a-z0-9-]*')
RESERVED = ('readme', 'none')  # readme is the folder's index; none is the `[DIRECTION]` opt-out
TEMPLATE = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))),
                        'templates', 'directions', 'direction.md')


def cmd_new(root, resolve, name):
    """Create <Directions>/<name>.md from the template, then fill its task table."""
    real = directions_dir(root, resolve)
    if real is None:
        print('refused: directions are off in %s; run directions.sh enable first (the '
              '/direction-new command does)' % root)
        return 1
    if not NAME.fullmatch(name) or name in RESERVED:
        print('refused: %r is not a direction name: lowercase letters, digits and hyphens, '
              'starting with a letter or digit, and not readme or none' % name)
        return 1
    path = os.path.join(real, name + '.md')
    if os.path.lexists(path):
        print('refused: %s already exists' % _shown(path, root))
        return 1
    # The table generate fills next would refuse after the file is written; refuse first.
    rc = _empty_guard(real, load_tasks(root), root)
    if rc:
        return rc
    try:
        text = _read(TEMPLATE)
    except OSError as err:
        print('refused: %s' % err)
        return 1
    text = (text.replace('{{DATE}}', datetime.date.today().isoformat())
            .replace('{{DIRECTION_NAME}}', name))
    try:
        with open(path, 'x', encoding='utf-8', newline='') as fh:
            fh.write(text)
    except OSError as err:
        print('refused: %s' % err)
        return 1
    print('created %s (repository %s)' % (_shown(path, root), repo_of(real)))
    return cmd_generate(root, resolve)


# ---- tasks and assign ----

def cmd_tasks(root, resolve):
    """`<slug>\t<STATUS>\t<direction|—>` per open root task, by number. Nothing when directions are off."""
    if directions_dir(root, resolve) is None:
        return 0
    for t in sorted(load_tasks(root).values(), key=lambda t: t.slug):
        if t.status not in ROOT_CLOSED:
            print('%s\t%s\t%s' % (t.slug, t.status, t.direction or DASH))
    return 0


FIELD_LINE = re.compile(r'^\[[A-Z_]+\]\s*=\s*\[')


def write_direction_field(task_md, value):
    """Set `[DIRECTION] = [value]` in the Task.md at `task_md`. A column-0 line is replaced (what
    follows its closing bracket stays); else the line goes after `[NEED_REVIEW]`, else after the
    last column-0 `[FIELD] = [` line, else after the `# ` title. A commented line is never touched."""
    text = _read(task_md)
    lines = text.splitlines(keepends=True)
    field_line = '[DIRECTION] = [%s]' % value
    at = next((i for i, ln in enumerate(lines) if re.match(r'^\[DIRECTION\]\s*=\s*\[', ln)), None)
    if at is not None:
        lines[at] = re.sub(r'^(\[DIRECTION\]\s*=\s*\[).*?\]', lambda m: m.group(1) + value + ']',
                           lines[at], count=1)
    else:
        after = next((i for i, ln in enumerate(lines) if re.match(r'^\[NEED_REVIEW\]\s*=\s*\[', ln)), None)
        extra = []
        if after is None:
            after = max((i for i, ln in enumerate(lines) if FIELD_LINE.match(ln)), default=None)
        if after is None:
            after = next((i for i, ln in enumerate(lines) if re.match(r'^# (?!\[)', ln)), None)
            if after is not None and after + 1 < len(lines) and not lines[after + 1].strip():
                extra = ['']
        if after is None:
            after, extra = -1, []
        eol = next((ln[len(ln.rstrip('\r\n')):] for ln in lines[max(after, 0):] if ln.endswith('\n')), '\n')
        if after >= 0 and not lines[after].endswith('\n'):
            lines[after] += eol  # the file had no final newline: the new line takes that place
            new = [e + eol for e in extra] + [field_line]
        else:
            new = [e + eol for e in extra] + [field_line + eol]
        lines[after + 1:after + 1] = new
    out = ''.join(lines)
    if out != text:
        with open(task_md, 'w', encoding='utf-8', newline='') as fh:
            fh.write(out)


def cmd_assign(root, resolve, name, slugs):
    """Set `[DIRECTION]` of open root tasks, then regenerate and report the stage entries that no
    longer fit. Everything is checked before anything is written."""
    real = directions_dir(root, resolve)
    if real is None:
        print('refused: directions are off in %s; run directions.sh enable first' % root)
        return 1
    names = [n[:-3] for n in direction_files(real)]
    tasks = load_tasks(root)
    slugs = list(dict.fromkeys(slugs))
    problems = []
    if name != 'none' and name not in names:
        problems.append('no direction %s in %s (directions.sh new creates it; none opts a task out)'
                        % (name, _shown(real, root)))
    for slug in slugs:
        t = tasks.get(slug)
        if t is None:
            problems.append('no task %s: a slug of a root task, not a step' % slug)
        elif t.status in ROOT_CLOSED:
            problems.append('%s is %s: only open tasks are assigned' % (slug, t.status))
        elif not os.access(os.path.join(root, t.path, 'Task.md'), os.R_OK | os.W_OK):
            problems.append('%s has no writable Task.md' % slug)
    if problems:
        print('refused: %s' % '; '.join(problems))
        return 1
    for slug in slugs:
        old = tasks[slug].direction or DASH
        try:
            write_direction_field(os.path.join(root, tasks[slug].path, 'Task.md'), name)
        except OSError as err:
            print('refused: %s' % err)
            return 1
        print('assigned %s: %s → %s' % (slug, old, name))
    code = cmd_generate(root, resolve)
    tasks = load_tasks(root)
    shown = os.path.relpath(configured_dir(root, resolve), root)
    for fname in direction_files(real):
        label = os.path.join(shown, fname)
        for f in check_direction(parse_direction(os.path.join(real, fname)), label, tasks):
            if f.kind == 'stage-foreign' and f.message.split(' ', 1)[0] in slugs:
                print(f.line())
    return code


USAGE = ('usage: directions.sh dir|generate|check|enable|new|tasks|assign <project-root> '
         '[--task <task-dir>] [<path>] [<name>] [<name|none> <slug>...]')


WRITES = ('generate', 'enable', 'new', 'assign')


def _core_guard(cmd, root):
    """In Claude Code, a core older than the installed spine-toolkit refuses every command that
    writes (exit 2) and warns on stderr for the rest: an agent that took a stale version from the
    plugin cache would otherwise rewrite the tables with rules the project has outgrown."""
    if os.environ.get('CLAUDECODE') != '1':
        return None
    config_dir = os.environ.get('CLAUDE_CONFIG_DIR') or os.path.expanduser('~/.claude')
    registry = (os.environ.get('SPINE_PLUGIN_REGISTRY')
                or os.path.join(config_dir, 'plugins', 'installed_plugins.json'))
    core = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    stale = stale_core(core, root, registry)
    if stale is None:
        return None
    own, installed, path = stale
    line = 'this core is %s, the installed one is %s (%s); run %s' % (
        own, installed, path, os.path.join(path, 'scripts', 'directions.sh'))
    if cmd in WRITES:
        print('refused: %s' % line)
        return 2
    print('warning: %s' % line, file=sys.stderr)
    return None


def main(argv):
    cmd, rest = (argv[2], argv[4:]) if len(argv) >= 4 else (None, [])
    # Arity of each subcommand's arguments after <project-root>.
    fits = {'dir': not rest, 'generate': not rest,
            'check': not rest or (len(rest) == 2 and rest[0] == '--task'),
            'enable': len(rest) <= 1, 'new': len(rest) == 1,
            'tasks': not rest, 'assign': len(rest) >= 2}
    if not fits.get(cmd) or not os.path.isdir(argv[3]):
        print(USAGE, file=sys.stderr)
        return 2
    resolve, root = argv[1], os.path.abspath(argv[3])
    rc = _core_guard(cmd, root)
    if rc:
        return rc
    # Every command that reads the tasks stands on load_tasks; a refused `- Tasks:` line is the
    # owner's to fix, so it ends the run with its reason and no traceback.
    try:
        return _run(cmd, rest, root, resolve)
    except TasksRootError as err:
        print(err, file=sys.stderr)
        return 2


def _run(cmd, rest, root, resolve):
    if cmd == 'dir':
        path = directions_dir(root, resolve)
        if path:
            print(path)
        return 0
    if cmd == 'check':
        return cmd_check(root, resolve, rest[1] if rest else None)
    if cmd == 'enable':
        return cmd_enable(root, resolve, rest[0] if rest else None)
    if cmd == 'new':
        return cmd_new(root, resolve, rest[0])
    if cmd == 'tasks':
        return cmd_tasks(root, resolve)
    if cmd == 'assign':
        return cmd_assign(root, resolve, rest[0], rest[1:])
    return cmd_generate(root, resolve)


if __name__ == '__main__':
    sys.exit(main(sys.argv))
