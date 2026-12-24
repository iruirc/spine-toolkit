#!/usr/bin/env bash
# Commit the move of a task folder, and nothing else, before its documents are committed.
# How the orchestrator uses it: skills/orchestrator/SKILL.md → The task's documents.
#
# A task folder moves between status folders with a plain mv, so the last commit still holds it at the
# old place. The old place is looked for in HEAD, never in the index and never in the memory of a run: a
# commit a hook refused changes the index, a new chat has no memory, and neither changes HEAD. It is a
# folder of the same name in another status folder, or at the task root itself, that is gone from the disk.
# The commit takes the files as HEAD holds them to the new place. After it git holds the folder where the
# disk does, so a file whose new version is left out of the next commit keeps the version git had. A
# file HEAD already holds at the new place is not overwritten: the old one only goes.
#
# Usage: scripts/task-moved.sh <task dir> -m <message>
#        <task dir> is spelled through the task root; for a step, the folder of its root task is what moved.
# Prints `moved from=<old> to=<new>` for each old place, once the commit is made, and
#        `both path=<path>` for an old place that is still on the disk: an unfinished move, left as it is.
#        <old> and <new> are relative to the repository, <path> is absolute.
# The commit is built in an index of its own, so what else is staged stays staged and out of it.
# Exit:  0 the move is committed, or there is none; 1 git made no commit, a hook refused it for one: HEAD
#        and the index are as they were, git's words on stderr; 2 usage, or git failed.
set -euo pipefail

usage() { echo "usage: $0 <task dir> -m <message>" >&2; exit 2; }
[ "$#" -eq 3 ] && [ "$2" = -m ] && [ -n "$3" ] || usage
[ -d "$1" ] || { echo "not a directory: $1" >&2; exit 2; }

exec python3 - "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/lib" "$1" "$3" <<'PY'
import os, subprocess, sys, tempfile, unicodedata

sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
from tasks import TASK_NAME, TasksRootError, find_config, tasks_root

TASK, MESSAGE = os.path.abspath(sys.argv[2]), sys.argv[3]


def fail(msg, code=2):
    print('task-moved: ' + msg, file=sys.stderr)
    sys.exit(code)


def git(folder, *args, stdin=b'', index=None):
    env = dict(os.environ, GIT_INDEX_FILE=index) if index else None
    return subprocess.run(['git', '--literal-pathspecs', '-C', folder] + list(args),
                          capture_output=True, input=stdin, env=env)


def words(run):
    return (run.stderr + run.stdout).decode('utf-8', 'replace').strip()


def must(folder, *args, **kw):
    run = git(folder, *args, **kw)
    if run.returncode != 0:
        fail('git %s failed: %s' % (args[0], words(run)))
    return os.fsdecode(run.stdout)


def nfc(name):
    return unicodedata.normalize('NFC', name)


def tree(top, prefix, *options):
    """[(mode, type, sha, path)] of HEAD below prefix, '' or a folder ending in '/'."""
    out = must(top, 'ls-tree', '-z', '--full-tree', *options, 'HEAD', *(['--', prefix] if prefix else []))
    rows = []
    for row in out.split('\0'):
        if row:
            meta, path = row.split('\t', 1)
            rows.append((*meta.split(), path))
    return rows


def root_task(root):
    """The folder of the root task TASK is or lies in, as (its parent folder, its name), or None."""
    rel = os.path.relpath(TASK, root).split(os.sep)
    if TASK_NAME.match(rel[0]):
        return root, rel[0]
    if len(rel) > 1 and not rel[0].startswith('.') and TASK_NAME.match(rel[1]):
        return os.path.join(root, rel[0]), rel[1]
    return None


def place(folder):
    """(toplevel, prefix) of a folder, or None outside git."""
    run = git(folder, 'rev-parse', '--show-toplevel', '--show-prefix')
    if run.returncode != 0:
        return None
    top, prefix = os.fsdecode(run.stdout).split('\n')[:2]
    return top, prefix


try:
    config = find_config(TASK)
    root = tasks_root(config) if config else None
except TasksRootError as e:
    fail(str(e))
if root is None:
    fail('no project config at or above %s' % TASK)
if TASK == root or not TASK.startswith(root.rstrip(os.sep) + os.sep):
    fail('%s is no folder under the task root %s' % (TASK, root))
found = root_task(root)
if found is None:
    sys.exit(0)  # a folder named by hand, with no task number: no name to look for
parent, name = found
here, base = place(parent), place(root)
if here is None or base is None or here[0] != base[0]:
    sys.exit(0)  # no git, or a status folder that is a repository of its own
top = here[0]
if git(top, 'rev-parse', '-q', '--verify', 'HEAD').returncode != 0:
    sys.exit(0)  # no commit yet

# Every folder of this name in HEAD, a status folder down or at the task root, save the one TASK is in.
# git spells a name in one Unicode form and the disk may hold another, so names compare in NFC.
places = [(root, base[1])]
for _, kind, _, path in tree(top, base[1]):
    status = path[len(base[1]):]
    if kind == 'tree' and not status.startswith(('.', '_')) and not TASK_NAME.match(status):
        places.append((os.path.join(root, status), path + '/'))
gone, spelled = [], None
for folder, prefix in places:
    if nfc(prefix) == nfc(here[1]):
        continue
    for _, kind, _, path in tree(top, prefix):
        if kind != 'tree' or nfc(path[len(prefix):]) != nfc(name):
            continue
        on_disk = os.path.join(folder, name)
        if os.path.lexists(on_disk):
            if os.path.samefile(on_disk, os.path.join(parent, name)):
                continue  # one folder, its status folder spelled in another case
            print('both path=%s' % on_disk)
        else:
            gone.append(path)
            spelled = spelled or path[len(prefix):]
if not gone:
    sys.exit(0)

# git refuses to commit a part of a merge; a commit from an index of its own would end the merge instead.
for state in ('MERGE_HEAD', 'CHERRY_PICK_HEAD', 'REVERT_HEAD'):
    if git(top, 'rev-parse', '-q', '--verify', state).returncode == 0:
        fail('%s is there: a merge, a cherry-pick or a revert is not finished in %s' % (state, top))

new = here[1] + spelled
held = {path for *_, path in tree(top, new + '/', '-r')}
lines = []
for old in gone:
    for mode, _, sha, path in tree(top, old + '/', '-r'):
        lines.append('0 %s\t%s' % ('0' * len(sha), path))
        target = new + path[len(old):]
        if target not in held:
            held.add(target)
            lines.append('%s %s\t%s' % (mode, sha, target))
with tempfile.TemporaryDirectory() as tmp:
    index = os.path.join(tmp, 'index')
    must(top, 'read-tree', 'HEAD', index=index)
    must(top, 'update-index', '-z', '--index-info', index=index,
         stdin=os.fsencode(''.join(line + '\0' for line in lines)))
    run = git(top, 'commit', '-q', '-m', MESSAGE, index=index)
    if run.returncode != 0:
        fail('git made no commit of the move: ' + words(run), 1)
# The owner's index still holds the old place, or its staged removal: both places as the new HEAD has them.
must(top, 'reset', '-q', '--', *gone, new)
for old in gone:
    print('moved from=%s to=%s' % (old, new))
PY
