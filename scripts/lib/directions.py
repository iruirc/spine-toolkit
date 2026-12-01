"""Directions: a direction of work is a file <Directions>/<name>.md; its `## Tasks` block between
the markers is generated here from the tasks themselves, never written by hand.

The command line is scripts/directions.sh. Standard library only.
"""
import os
import re
import subprocess
import sys
from dataclasses import dataclass, field

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from tasks import ROOT_CLOSED, STEP_CLOSED, load_tasks  # noqa: E402

BEGIN = '<!-- spine:direction:begin -->'
END = '<!-- spine:direction:end -->'
DASH = '—'
MET, UNMET, ARROW = '✓', '✗', '↳'
UNSTAGED = 1 << 30


@dataclass
class Stage:
    number: str
    title: str
    tasks: 'list[str]'
    line: int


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


def configured_dir(root, resolve):
    """The `- Directions:` path as written, joined to the project root, links not followed; None
    when the line is absent. A leading `/` is the project root, not the filesystem's."""
    m = re.search(r'^\s*-\s*Directions:\s*(.*?)\s*$', _resolve_raw(root, resolve), flags=re.M)
    if not m or not m.group(1).strip('/ '):
        return None
    return os.path.join(root, m.group(1).lstrip('/'))


def directions_dir(root, resolve):
    """The directions folder with links followed (it may live in another repository), or None."""
    path = configured_dir(root, resolve)
    return os.path.realpath(path) if path else None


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
                cur.tasks += [s.strip() for s in m.group(1).split(',') if s.strip()]

    # A marker shown inside a fenced code block is documentation, not part of the pair.
    begins = [n for n, t in _walk(lines) if BEGIN in t]
    ends = [n for n, t in _walk(lines) if END in t]
    if (len(begins) == 1 and len(ends) == 1 and begins[0] < ends[0]
            and lines[begins[0] - 1].strip() == BEGIN and lines[ends[0] - 1].strip() == END):
        d.block = (begins[0], ends[0])
        d.markers_ok = True
    return d


def dependency(dep, tasks):
    """(met, unable_to_fix) for a [DEPENDS] item: `<slug>` or `<slug>/<step>`. Only DONE meets it.
    An item that names nothing is unmet; `check` reports it."""
    slug, _, step = dep.partition('/')
    t = tasks.get(slug)
    if t is None:
        return False, False
    if not step:
        return t.status == 'DONE', t.status == 'UNABLE_FIX'
    for s in t.steps:
        if s.name == step:
            return s.status == 'DONE', False
    return False, False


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

    def waits(deps):
        return ', '.join('%s %s' % (short_ref(d), MET if dependency(d, tasks)[0] else UNMET)
                         for d in deps) or DASH

    def sort_out(label, ref, deps, ready_ok, closed):
        unmet = [d for d in deps if not dependency(d, tasks)[0]]
        if closed:
            return
        if unmet:
            names = ', '.join(short_ref(d) + (' unable to fix' if dependency(d, tasks)[1] else '')
                              for d in unmet)
            blocked.append('%s (%s)' % (label, names))
        elif ready_ok:
            ready.append(label)

    for t in mine:
        st = where.get(t.slug)
        cell = st.number if st else DASH
        rows.append('| %s | %s | %s | %s | %s |' % (cell, t.slug, t.status, waits(t.depends),
                                                    t.opened or DASH))
        sort_out(t.slug, t.number, t.depends, t.status == 'TODO', t.status in ROOT_CLOSED)
        for s in t.steps:
            ref = '%s/%s' % (t.number, s.name)
            rows.append('| %s | %s %s | %s | %s | %s |' % (cell, ARROW, ref, s.status or DASH,
                                                          waits(s.depends), DASH))
            # A closed epic closes its steps: nothing in it is runnable, so nothing is blocked.
            sort_out(ref, ref, s.depends,
                     s.status == 'PENDING' and t.status not in ROOT_CLOSED,
                     s.status in STEP_CLOSED or t.status in ROOT_CLOSED)

    stages = []
    for st in direction.stages:
        listed = [tasks[s] for s in st.tasks if s in tasks and tasks[s].direction == direction.name]
        done = sum(1 for t in listed if t.status in ROOT_CLOSED)
        stages.append('%s %s' % (st.number, 'done' if listed and done == len(listed)
                                 else '%d/%d' % (done, len(listed))))
    return '\n'.join(rows + ['',
                             'Ready: ' + (', '.join(ready) or DASH),
                             'Blocked: ' + (', '.join(blocked) or DASH),
                             'Stages: ' + (' · '.join(stages) or DASH)])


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


def cmd_generate(root, resolve):
    configured = configured_dir(root, resolve)
    if configured is None:
        return 0
    real = os.path.realpath(configured)
    if not os.path.isdir(real):
        return 0
    shown = os.path.relpath(configured, root)
    tasks = load_tasks(root)
    refused = False
    for name in sorted(os.listdir(real)):
        path = os.path.join(real, name)
        # README.md is the folder's index, not a direction.
        if (not name.endswith('.md') or name.startswith('.') or name == 'README.md'
                or not os.path.isfile(path)):
            continue
        d = parse_direction(path)
        label = os.path.join(shown, name)
        if not d.markers_ok:
            text = _read(path)
            reason = ('malformed marker pair: one %s above one %s, each on its own line, is what '
                      'the format allows' % (BEGIN, END)) if BEGIN in text or END in text \
                else 'no marker pair: add %s and %s under ## Tasks' % (BEGIN, END)
            print('refused %s: %s' % (label, reason))
            refused = True
        elif regenerate(d, tasks):
            print('regenerated %s' % label)
    return 1 if refused else 0


def main(argv):
    if len(argv) < 4 or argv[2] not in ('dir', 'generate') or not os.path.isdir(argv[3]):
        print('usage: directions.sh dir|generate <project-root>', file=sys.stderr)
        return 2
    resolve, cmd, root = argv[1], argv[2], os.path.abspath(argv[3])
    if cmd == 'dir':
        path = directions_dir(root, resolve)
        if path:
            print(path)
        return 0
    return cmd_generate(root, resolve)


if __name__ == '__main__':
    sys.exit(main(sys.argv))
