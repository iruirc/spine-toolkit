#!/usr/bin/env bash
# Resolution step 1 of the orchestrator: find a task folder and spell it through the session's task root.
#
# A task repository reached through a link at the task root has no project config above its physical
# path, and resolve-settings.sh walks the path as given: handed the physical path, it finds nothing
# and stops. This script turns every way of naming a task — its id, a path through the link, the
# physical path — into the one spelling through the task root, so the contract and every stage carry
# that. It reads no settings of the project config: only where the task root is, the `- Tasks:` and
# `- Work:` lines of ## Paths (and the `- Directions:` line the root must stay clear of), through
# scripts/lib/tasks.py.
#
# The task root is the one the nearest project config at or above --from (the current directory by
# default) names, in tasks_root's order: the `- Tasks:` line, else <Work>/tasks from the `- Work:` line,
# else a Tasks folder or link in the config's folder (the old layout), else Work/tasks there; a folder
# or a link to one, spelled with the link kept. A Work declared as a link that is not in place is a
# stop. An argument with a "/" is a path, relative to the current directory; any other is a task id,
# matched as <id>-* at the top of the root and in a status folder, and as <id>.step or <id>-*.step at
# any depth below. A folder whose whole name is the id — a root task by its full name, an epic's
# 2.step — wins over the folders it only begins. A path names a
# task only where it holds a Task.md, and a status folder that cannot be read is passed over. A root
# that is not a folder, a dangling link included, is a stop: no other folder stands in for it.
#
# Usage: scripts/task-dir.sh <task_id | path> [--from <dir>]
# Exit:  0 the task folder on stdout, absolute, through the task root;
#        2 usage, no project config at or above --from, a refused `- Tasks:` or `- Work:` line, a
#          declared Work link that is not in place, a task root that is not a folder, or a path that
#          is not one or holds no Task.md;
#        3 no folder for the id;
#        4 more than one folder for the id — every one on stdout, a line each;
#        5 a path under neither the task root nor the folder it links to.
set -euo pipefail

usage() { echo "usage: $0 <task_id | path> [--from <dir>]" >&2; exit 2; }

arg="" from="$PWD"
while [ "$#" -gt 0 ]; do
  case "$1" in
    --from) [ "$#" -ge 2 ] || usage; from="$2"; shift 2 ;;
    -*) usage ;;
    *) [ -z "$arg" ] || usage; arg="$1"; shift ;;
  esac
done
[ -n "$arg" ] || usage

exec python3 - "$arg" "$from" "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/lib" <<'PY'
import os, sys

ARG, FROM = sys.argv[1], sys.argv[2]
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[3])
from tasks import TasksRootError, find_config, tasks_root


def fail(code, msg):
    print(msg, file=sys.stderr)
    sys.exit(code)


def under(path, folder):
    return path == folder or path.startswith(folder.rstrip(os.sep) + os.sep)


def task_root(start):
    """The root the nearest project config names, written lexically: the link is kept, not followed."""
    config = find_config(start)
    if config is None:
        fail(2, 'no project config (SPINE.md) at or above %s' % os.path.abspath(start))
    try:
        root = tasks_root(config)
    except TasksRootError as e:
        fail(2, str(e))
    if not os.path.isdir(root):
        fail(2, '%s is not a folder' % root)
    return root


TASKS = task_root(FROM)

if '/' in ARG:
    if not os.path.isdir(ARG):
        fail(2, 'not a directory: %s' % ARG)
    lexical = os.path.normpath(os.path.abspath(ARG))
    # A `..` after a link names the folder the filesystem reaches, not the one normpath leaves: the
    # lexical spelling stands only where it names the same folder.
    if under(lexical, TASKS) and os.path.isdir(lexical) and os.path.samefile(lexical, ARG):
        found = lexical
    else:
        real, real_tasks = os.path.realpath(ARG), os.path.realpath(TASKS)
        if not under(real, real_tasks):
            fail(5, '%s is not under %s' % (ARG, TASKS))
        rest = os.path.relpath(real, real_tasks)
        found = TASKS if rest == '.' else os.path.join(TASKS, rest)
    # The root itself, a status folder, an _archive: under the root, but nothing a run can be given.
    if not os.path.isfile(os.path.join(found, 'Task.md')):
        fail(2, 'not a task folder, no Task.md: %s' % ARG)
    print(found)
    sys.exit(0)

exact, begun = {}, {}


def keep(path, name):
    (exact if name == ARG else begun).setdefault(os.path.realpath(path), path)


def listing(folder):
    """A folder's names, or none where it cannot be read: os.walk below passes such a folder over too."""
    try:
        return sorted(os.listdir(folder))
    except OSError:
        return []


# A child of the root with a Task.md is a root task, not a status folder: its subfolders are not tasks by id.
for depth in (TASKS, *(os.path.join(TASKS, s) for s in listing(TASKS))):
    if not os.path.isdir(depth) or (depth != TASKS and os.path.isfile(os.path.join(depth, 'Task.md'))):
        continue
    for name in listing(depth):
        if not name.endswith('.step') and (name == ARG or name.startswith(ARG + '-')) \
                and os.path.isdir(os.path.join(depth, name)):
            keep(os.path.join(depth, name), name)
# Links below the root are followed — a status folder may be one — and each folder is entered once, so a
# loop cannot hang the search.
seen = set()
for top, dirs, _ in os.walk(TASKS, followlinks=True):
    real = os.path.realpath(top)
    if real in seen:
        dirs[:] = []
        continue
    seen.add(real)
    dirs.sort()
    for name in dirs:
        if name.endswith('.step') and (name in (ARG, ARG + '.step') or name.startswith(ARG + '-')):
            keep(os.path.join(top, name), name if name == ARG else name[:-len('.step')])

matches = sorted((exact or begun).values())
if not matches:
    fail(3, 'not found: %s under %s' % (ARG, TASKS))
if len(matches) > 1:
    print('\n'.join(matches))
    fail(4, 'ambiguous: %s' % ARG)
print(matches[0])
PY
