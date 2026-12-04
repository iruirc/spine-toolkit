"""The tasks of a project, read from <tasks root>/<STATUS>/<id>-<slug>/.

The tasks root is Tasks unless the `- Tasks:` line of ## Paths in the project config says otherwise.

One reader for every script that needs to know which tasks exist, what state each is in and what
it waits for: docs-route and directions both stand on it. Standard library only.

A field is a Task.md line that starts at column 0 with [NAME] = [value]; every task file ships its
optional fields commented out as documentation, and a commented line is never a value.
"""
import os
import re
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
    """The `- Tasks:` line of ## Paths names a folder that cannot be the task root. `str(e)` is
    the one-line reason, starting `## Paths: Tasks '<value>' `. A refused value is never replaced
    by the default: the project would write its tasks somewhere its owner did not say."""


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


def tasks_root(config):
    """The task root, absolute, as the config's `- Tasks:` line spells it: `/Work/tasks` is the
    config's folder plus Work/tasks, and a missing or empty line is <config folder>/Tasks. Links
    are kept (normpath, never realpath): Tasks is often a link to another repository, and every
    path derived from the root must read the same through it. Refuses what would put the tasks
    outside the project, on the project itself, or among the directions."""
    home = os.path.dirname(os.path.abspath(config))
    value = paths_value(config, 'Tasks')
    if not value:
        return os.path.join(home, 'Tasks')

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
    return root


def task_folders(root):
    """Every task folder, as <tasks root>/<status>/<id>-<slug> relative to `root`, in sorted
    order; the tasks root is Tasks unless the project config's ## Paths says otherwise, and a
    refused value raises TasksRootError. The tasks folder can be its own repository, so a hidden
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
