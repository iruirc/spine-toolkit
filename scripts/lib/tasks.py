"""The tasks of a project, read from <tasks root>/<STATUS>/<id>-<slug>/.

The tasks root comes from ## Paths in the project config: its `- Tasks:` line, else <Work>/tasks
from its `- Work:` line, else a Tasks folder the project already has, else Work/tasks.

One reader for every script that needs to know which tasks exist, what state each is in and what
it waits for: docs-route and directions both stand on it. Standard library only.

A field is a Task.md line that starts at column 0 with [NAME] = [value]; every task file ships its
optional fields commented out as documentation, and a commented line is never a value.
"""
import os
import re
import shlex
import sys
from collections.abc import Iterator
from dataclasses import dataclass, field

sys.dont_write_bytecode = True

TASK_NAME = re.compile(r'^\d{3}(-|$)')
# A slug in running text: a number and at least two words, the first starting with a letter.
# "100-track" is a phrase, not a task; "256-bit-aes" and "555-123-4567" are numbers, not tasks.
SLUG = re.compile(r'(?<![\w-])\d{3}-[a-z][a-z0-9]*(?:-[a-z0-9]+)+(?![\w-])')

ROOT_STATUSES = ('TODO', 'ACTIVE', 'DONE', 'BACKLOG', 'RESEARCH', 'CHECK', 'UNABLE_FIX')
STEP_STATUSES = ('PENDING', 'IN_PROGRESS', 'DONE', 'DEFERRED', 'BLOCKED', 'SKIPPED')
# A closed task is one that will not move again. Only DONE satisfies a dependency.
ROOT_CLOSED = ('DONE', 'UNABLE_FIX')
STEP_CLOSED = ('DONE', 'SKIPPED')


@dataclass
class Step:
    name: str
    status: 'str | None'
    depends: 'list[str]' = field(default_factory=list)
    steps: 'list[Step]' = field(default_factory=list)


@dataclass
class Task:
    slug: str
    number: str
    status: str
    path: str
    direction: 'str | None'
    depends: 'list[str]'
    opened: 'str | None'
    steps: 'list[Step]' = field(default_factory=list)


class TasksRootError(ValueError):
    """The task root cannot be used: the `- Tasks:` line of ## Paths names a folder that cannot be
    the root, or the `- Work:` line is refused (WorkRootError) or declares a link the disk does not
    hold (WorkLinkError). `str(e)` is the one-line reason, starting `## Paths: Tasks '<value>' ` or
    `## Paths: Work '<value>' `. A refused value is never replaced by the default: the project
    would write its tasks somewhere its owner did not say."""


class WorkRootError(TasksRootError):
    """The `- Work:` line of ## Paths names a folder that cannot be the work root. `str(e)` starts
    `## Paths: Work '<value>' `."""


class LinkError(ValueError):
    """A link a config declares in `## Paths` (`- Work: <path> -> <target>` or `- Link: <path> ->
    <target>`) is not what the disk holds. `kind` is 'missing-link', 'missing-target', 'not-a-link'
    or 'wrong-target'; `path` is the absolute path of the link, `target` the target as the line
    writes it. `str(e)` says what is wrong and, where a command mends it, the command, its paths
    quoted for the shell. Nothing is ever changed on disk to mend it: a folder in the link's place
    may hold what the target should."""

    def __init__(self, kind, path, target, message):
        super().__init__(message)
        self.kind, self.path, self.target = kind, path, target


class WorkLinkError(TasksRootError, LinkError):
    """The `- Work: <path> -> <target>` line declares a link, and the disk does not hold it. A
    LinkError whose `path` is also `work`; `str(e)` starts `## Paths: Work '<value>': `."""

    def __init__(self, kind, work, target, message):
        LinkError.__init__(self, kind, work, target, message)
        self.work = work


def find_config(start):
    """The project config: in the nearest folder at or above `start` holding SPINE.md, else
    CLAUDE-spine-toolkit.md, that file's path; None when no folder holds either. The spelling is
    os.path.abspath's, as resolve-settings.sh spells it."""
    d = os.path.abspath(start)
    while True:
        for name in ('SPINE.md', 'CLAUDE-spine-toolkit.md'):
            path = os.path.join(d, name)
            if os.path.isfile(path):
                return path
        parent = os.path.dirname(d)
        if parent == d:
            return None
        d = parent


def paths_value(config, label):
    """The value of the first `- <label>: <value>` line under `## Paths` of the config, stripped,
    or None when there is no such line. The parenthetical guidance a template block carries, which
    may run over several lines, is not a line of the list."""
    inside = paren = False
    with open(config, encoding='utf-8') as fh:
        for line in fh:
            if line.startswith('## '):
                if inside:
                    break
                inside = line.strip() == '## Paths'
                continue
            if not inside or not line.strip():
                continue
            if paren or line.lstrip().startswith('('):
                paren = not line.rstrip().endswith(')')
                continue
            m = re.match(r'^[ \t]*-[ \t]*' + re.escape(label) + r':[ \t]*(.*?)[ \t]*$', line.rstrip('\r\n'))
            if m:
                return m.group(1)
    return None


def paths_values(config, label):
    """Every non-empty value of the `- <label>:` lines under `## Paths`, in file order. For the
    keys that may repeat, which `paths_value` would read only the first of."""
    out, inside, paren = [], False, False
    with open(config, encoding='utf-8') as fh:
        for line in fh:
            if line.startswith('## '):
                if inside:
                    break
                inside = line.strip() == '## Paths'
                continue
            if not inside or not line.strip():
                continue
            if paren or line.lstrip().startswith('('):
                paren = not line.rstrip().endswith(')')
                continue
            m = re.match(r'^[ \t]*-[ \t]*' + re.escape(label) + r':[ \t]*(.*?)[ \t]*$', line.rstrip('\r\n'))
            if m and m.group(1):
                out.append(m.group(1))
    return out


def _under(path, folder):
    return path == folder or path.startswith(folder.rstrip(os.sep) + os.sep)


def with_paths_line(text, line, key, repeat=False):
    """`text` with `line` (a `- <key>: <value>` line) at the end of its `## Paths` block, or in a
    new block at the end. A `- <key>:` line that names no folder is filled in place, not followed
    by a second. With `repeat`, for a key that may stand on several lines, the line goes right
    after the last `- <key>:` line of the block when there is one. The file's own line ending is
    kept."""
    eol = '\r\n' if '\r\n' in text else '\n'
    lines = re.split(r'\r\n|\r|\n', text)
    if lines and lines[-1] == '':
        lines.pop()
    start = next((i for i, t in enumerate(lines) if re.match(r'^## Paths\s*$', t)), None)
    if start is None:
        lines += ['', '## Paths', '', line]
    else:
        end = next((i for i in range(start + 1, len(lines)) if lines[i].startswith('## ')),
                   len(lines))
        pattern = re.compile(r'^[ \t]*-[ \t]*' + re.escape(key) + r':[ \t]*(.*?)[ \t]*$')
        empty = next((i for i in range(start + 1, end)
                      if pattern.match(lines[i]) and not pattern.match(lines[i]).group(1).strip('/ ')),
                     None)
        if empty is not None:
            lines[empty] = line
            return eol.join(lines) + eol
        if repeat:
            same = [i for i in range(start + 1, end) if pattern.match(lines[i])]
            if same:
                lines.insert(same[-1] + 1, line)
                return eol.join(lines) + eol
        last = max(i for i in range(start, end) if i == start or lines[i].strip())
        lines[last + 1:last + 1] = ([] if lines[last].startswith('- ') else ['']) + [line]
    return eol.join(lines) + eol


def work_decl(config):
    """The `- Work:` line of ## Paths as (Work, target): Work absolute and normpath'd, the target
    as written after `->`, or None with no arrow. None when there is no line or it is empty.
    `<path>` is written from the project folder, as `/Work`; WorkRootError for one that starts
    with ~, is the project folder itself, or leaves it. The target is what `ln -s` takes: relative
    to the folder the link sits in, or absolute, anywhere."""
    value = paths_value(config, 'Work')
    if not value:
        return None

    def refuse(why):
        raise WorkRootError("## Paths: Work '%s' %s" % (value, why))

    path, arrow, target = value.partition('->')
    path, target = path.strip(), target.strip()
    if arrow and not target:
        refuse('has an arrow and no target; write it as /Work -> <target>, or drop the arrow')
    if path.startswith('~'):
        refuse('starts with ~; write it from the project folder, as /Work')
    home = os.path.dirname(os.path.abspath(config))
    work = os.path.normpath(os.path.join(home, path.lstrip('/')))
    if work == home:
        refuse('is the project folder itself')
    if not _under(work, home):
        refuse('is outside the project folder')
    return work, (target if arrow else None)


def link_target_path(work, target):
    """The absolute path a link at `work` to `target` reaches, as the kernel reads it: an absolute
    target as is, a relative one from the physical folder that holds the link (os.path.realpath of
    its folder), since a `..` read from a logical path that crosses a link lands elsewhere."""
    if os.path.isabs(target):
        return os.path.normpath(target)
    return os.path.normpath(os.path.join(os.path.realpath(os.path.dirname(work)), target))


def link_problem(path, target, what):
    """What is wrong with the link at `path` declared to reach `target`, as (kind, why), or None
    when it reaches it. `what` names the target in `why`: 'the task repository' for Work, 'the
    target' for a Link. The target is read as link_target_path reads it, the two are compared by
    realpath, and the commands in `why` quote their paths for the shell.

    The checks run in this order, the first that holds wins: anything but a link at `path` (a
    folder, a file) is 'not-a-link', so what it holds is never advised away; then a declared target
    that does not exist is 'missing-target', whether `path` is absent or a link to anywhere, since a
    link made before the target is there would dangle; then no link at `path` is 'missing-link';
    then a link that reaches another place is 'wrong-target'."""
    target_abs = link_target_path(path, target)
    q_path, q_target = shlex.quote(path), shlex.quote(target)
    if os.path.lexists(path) and not os.path.islink(path):
        noun = 'folder' if os.path.isdir(path) else 'file'
        return 'not-a-link', ('%s is a %s, not the declared link to %s; move what it holds into %s, remove '
                              'the %s, then: ln -s %s %s' % (path, noun, target, what, noun, q_target, q_path))
    if not os.path.exists(target_abs):
        return 'missing-target', '%s %s (%s) does not exist' % (what, target, target_abs)
    if not os.path.lexists(path):
        return 'missing-link', 'there is no link %s; create it: ln -s %s %s' % (path, q_target, q_path)
    if os.path.realpath(path) == os.path.realpath(target_abs):
        return None
    return 'wrong-target', ('%s links to %s, not %s; replace it: rm %s && ln -s %s %s'
                            % (path, os.readlink(path), target, q_path, q_target, q_path))


def _work_link_error(config):
    """The WorkLinkError the declared Work link earns on disk, or None: no line, no arrow, or a
    link that reaches its target. The cases and their order are link_problem's."""
    decl = work_decl(config)
    if not decl or decl[1] is None:
        return None
    work, target = decl
    problem = link_problem(work, target, 'the task repository')
    if problem is None:
        return None
    kind, why = problem
    return WorkLinkError(kind, work, target, "## Paths: Work '%s': %s" % (paths_value(config, 'Work'), why))


def work_link_state(config):
    """'none' with no `- Work:` line or one with no arrow; else 'ok' or the kind of the
    WorkLinkError the declared link earns. A refused line raises WorkRootError."""
    decl = work_decl(config)
    if not decl or decl[1] is None:
        return 'none'
    err = _work_link_error(config)
    return err.kind if err else 'ok'


def check_under_work(config, path):
    """Raises WorkLinkError when `path` lies under a Work the config declares as a link and the
    link is not what it declares. A path outside Work, or a Work with no arrow, is never checked."""
    decl = work_decl(config)
    if not decl or decl[1] is None:
        return
    if _under(os.path.normpath(os.path.abspath(path)), decl[0]):
        err = _work_link_error(config)
        if err:
            raise err


def _tasks_root_and_layout(config):
    """(root, layout) by the order tasks_root documents, refusals raised, the Work link unchecked."""
    home = os.path.dirname(os.path.abspath(config))
    value = paths_value(config, 'Tasks')
    if not value:
        decl = work_decl(config)
        if decl:
            return os.path.join(decl[0], 'tasks'), 'work'
        if os.path.lexists(os.path.join(home, 'Tasks')):
            return os.path.join(home, 'Tasks'), 'legacy'
        return os.path.join(home, 'Work', 'tasks'), 'default'

    def refuse(why):
        raise TasksRootError("## Paths: Tasks '%s' %s" % (value, why))

    if value.startswith('~'):
        refuse('starts with ~; write it from the project folder, as /Tasks')
    root = os.path.normpath(os.path.join(home, value.lstrip('/')))
    if root == home:
        refuse('is the project folder itself')
    if not _under(root, home):
        refuse('is outside the project folder')
    directions = paths_value(config, 'Directions')
    if directions and directions.strip('/ '):
        folder = os.path.normpath(os.path.join(home, directions.lstrip('/')))
        if _under(root, folder):
            refuse('is the Directions folder or inside it')
    return root, 'tasks-line'


def tasks_layout(config):
    """Which step of the tasks_root order chose the root: 'tasks-line', 'work', 'legacy' (a Tasks
    folder or link in the project folder, and neither a Tasks nor a Work line) or 'default'. Only a
    report: the resolver says nothing of a legacy layout, the caller decides whether to. Refusals
    raise as in tasks_root; the Work link is not checked."""
    return _tasks_root_and_layout(config)[1]


def tasks_root(config):
    """The task root, absolute, from ## Paths of the config, in this order: the `- Tasks:` line
    (`/Work/tasks` is the config's folder plus Work/tasks); else <Work>/tasks from the `- Work:`
    line; else <config folder>/Tasks where that exists, a folder or a link, and neither line is
    there (the legacy layout); else <config folder>/Work/tasks. An empty line is no line. Links
    are kept (normpath, never realpath): the root is often reached through a link to another
    repository, and every path derived from it must read the same through it. Refuses what would
    put the tasks outside the project, on the project itself, or among the directions, and a Work
    line work_decl refuses. Where the root lies under a Work declared as a link, the link is
    checked first: WorkLinkError when the disk does not hold what the line declares."""
    root = _tasks_root_and_layout(config)[0]
    check_under_work(config, root)
    return root


def task_folders(root):
    """Every task folder, as <tasks root>/<status>/<id>-<slug> relative to `root`, in sorted
    order; the tasks root is tasks_root's, or Tasks where there is no project config. A refused
    line or a declared Work link the disk does not hold raises TasksRootError (WorkLinkError
    included) rather than reading as no tasks; a root that does not exist, with no link declared
    over it, is an empty list. The tasks folder can be its own repository, so a hidden
    or underscored folder (.git, _calibration) is never a status, and a task is only a folder
    named the way task-new numbers one — a glob of Tasks/*/* matches the rest just as readily."""
    root = os.path.abspath(root)
    config = find_config(root)
    base = tasks_root(config) if config else os.path.join(root, 'Tasks')
    rel = os.path.relpath(base, root)
    out = []
    for status in sorted(os.listdir(base)) if os.path.isdir(base) else []:
        d = os.path.join(base, status)
        if status.startswith(('.', '_')) or not os.path.isdir(d):
            continue
        for name in sorted(os.listdir(d)):
            if TASK_NAME.match(name) and os.path.isdir(os.path.join(d, name)):
                out.append('%s/%s/%s' % (rel, status, name))
    return out


def task_field(task_dir, name):
    """A bracketed Task.md field, anchored at column 0. Every task file ships the optional
    fields commented out as documentation, and reading one of those as a value would switch
    the mechanism off for every task in every project."""
    if not task_dir:
        return None
    try:
        fh = open(os.path.join(task_dir, 'Task.md'), encoding='utf-8')
    except OSError:
        return None
    with fh:
        for line in fh:
            m = re.match(r'^\[%s\]\s*=\s*\[(.*?)\]' % re.escape(name), line)
            if m:
                return m.group(1).strip()
    return None


def task_date(task_dir):
    """The value of the **Date:** line of Task.md, or None."""
    try:
        fh = open(os.path.join(task_dir, 'Task.md'), encoding='utf-8')
    except OSError:
        return None
    with fh:
        for line in fh:
            m = re.match(r'^\*\*Date:\*\*\s*(\S+)', line)
            if m:
                return m.group(1)
    return None


def list_field(value):
    """A comma-separated field value as a list: items stripped, empty ones dropped."""
    return [item.strip() for item in (value or '').split(',') if item.strip()]


def _step_order(name):
    # Numeric steps first, by value; named ones after, alphabetically.
    return (0, int(name), '') if name.isdigit() else (1, 0, name)


def _read_steps(task_dir):
    names = []
    for entry in os.listdir(task_dir):
        if entry.endswith('.step') and os.path.isdir(os.path.join(task_dir, entry)):
            names.append(entry[:-len('.step')])
    steps = []
    for name in sorted(names, key=_step_order):
        d = os.path.join(task_dir, name + '.step')
        steps.append(Step(name=name, status=task_field(d, 'STATUS'),
                          depends=list_field(task_field(d, 'DEPENDS')),
                          steps=_read_steps(d)))
    return steps


def walk_steps(steps, prefix='', depth=1) -> 'Iterator[tuple[str, int, Step]]':
    """Every step of the tree, parents before their children, as (path, depth, step). The path
    joins the names from the top with '/': '3d', then '3d/01'."""
    for step in steps:
        path = prefix + step.name
        yield path, depth, step
        yield from walk_steps(step.steps, path + '/', depth + 1)


def find_step(task, path):
    """The step at a '/'-joined path of names from the task's top level, or None."""
    steps = task.steps
    found = None
    for name in path.split('/'):
        found = next((s for s in steps if s.name == name), None)
        if found is None:
            return None
        steps = found.steps
    return found


def resolve_dependency(dep, tasks):
    """What a [DEPENDS] item names: (task, None) for `<slug>`, (task, step) for `<slug>/<step path>`,
    the path being the names of a step and its parents joined with `/`; None when the slug or the
    step does not exist."""
    slug, _, path = dep.partition('/')
    t = tasks.get(slug)
    if t is None:
        return None
    if not path:
        return t, None
    s = find_step(t, path)
    return (t, s) if s is not None else None


def dependency(dep, tasks):
    """(met, unable_to_fix) for a [DEPENDS] item. Only DONE meets it, a step that has steps
    included. An item that names nothing is unmet; `directions.sh check` reports it."""
    found = resolve_dependency(dep, tasks)
    if found is None:
        return False, False
    t, s = found
    if s is None:
        return t.status == 'DONE', t.status == 'UNABLE_FIX'
    return s.status == 'DONE', False


def load_tasks(root):
    """Every task of the project, keyed by slug (the folder name)."""
    tasks = {}
    for rel in task_folders(root):
        status, slug = rel.split('/')[-2:]
        d = os.path.join(root, rel)
        tasks[slug] = Task(slug=slug, number=slug[:3], status=status, path=rel,
                           direction=task_field(d, 'DIRECTION'),
                           depends=list_field(task_field(d, 'DEPENDS')),
                           opened=task_date(d), steps=_read_steps(d))
    return tasks
