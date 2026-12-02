"""The tasks of a project, read from Tasks/<STATUS>/<id>-<slug>/.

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


def task_folders(root):
    """Every task folder, as Tasks/<status>/<id>-<slug>, in sorted order. Tasks/ can be its own
    repository, so a hidden or underscored folder (.git, _calibration) is never a status, and a
    task is only a folder named the way task-new numbers one — a glob of Tasks/*/* matches the
    rest just as readily."""
    base = os.path.join(root, 'Tasks')
    out = []
    for status in sorted(os.listdir(base)) if os.path.isdir(base) else []:
        d = os.path.join(base, status)
        if status.startswith(('.', '_')) or not os.path.isdir(d):
            continue
        for name in sorted(os.listdir(d)):
            if TASK_NAME.match(name) and os.path.isdir(os.path.join(d, name)):
                out.append('Tasks/%s/%s' % (status, name))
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


def load_tasks(root):
    """Every task of the project, keyed by slug (the folder name)."""
    tasks = {}
    for rel in task_folders(root):
        _tasks, status, slug = rel.split('/')
        d = os.path.join(root, rel)
        tasks[slug] = Task(slug=slug, number=slug[:3], status=status, path=rel,
                           direction=task_field(d, 'DIRECTION'),
                           depends=list_field(task_field(d, 'DEPENDS')),
                           opened=task_date(d), steps=_read_steps(d))
    return tasks
