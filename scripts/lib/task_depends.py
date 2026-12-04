"""The unmet [DEPENDS] of one task folder, for scripts/task-depends.sh.

One line per dependency that is not DONE, in the order of the field:
<item as written> TAB <status> TAB <argument of the command that runs it>. The status is the root
task's folder, the step's [STATUS] (`unset` when it has none) or `missing`. The argument is the
folder name of an open root task, the absolute path of an open step's folder — task-dir.sh reads an
argument with a `/` as a path, and a bare step name is ambiguous — and empty for a dependency no run
closes: UNABLE_FIX, a SKIPPED step, one that does not exist.
"""
import os
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from tasks import (TasksRootError, dependency, find_config, list_field,  # noqa: E402
                   load_tasks, resolve_dependency, task_field)

USAGE = 'usage: task-depends.sh <task dir>'
CLOSED = ('UNABLE_FIX', 'SKIPPED')


def line(dep, tasks, project):
    found = resolve_dependency(dep, tasks)
    if found is None:
        return '%s\tmissing\t' % dep
    t, s = found
    if s is None:
        status, arg = t.status, t.slug
    else:
        status = s.status or 'unset'
        names = [name + '.step' for name in dep.partition('/')[2].split('/')]
        arg = os.path.join(project, t.path, *names)
    return '%s\t%s\t%s' % (dep, status, '' if status in CLOSED else arg)


def main(argv):
    if len(argv) != 2:
        print(USAGE, file=sys.stderr)
        return 2
    task_dir = os.path.abspath(argv[1])
    if not os.path.isfile(os.path.join(task_dir, 'Task.md')):
        print('not a task folder (no Task.md): %s' % argv[1], file=sys.stderr)
        return 2
    config = find_config(task_dir)
    if config is None:
        print('no project config (SPINE.md) at or above %s' % task_dir, file=sys.stderr)
        return 2
    project = os.path.dirname(config)
    try:
        tasks = load_tasks(project)
    except TasksRootError as err:
        print(err, file=sys.stderr)
        return 2
    unmet = [d for d in list_field(task_field(task_dir, 'DEPENDS')) if not dependency(d, tasks)[0]]
    for dep in unmet:
        print(line(dep, tasks, project))
    return 1 if unmet else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
