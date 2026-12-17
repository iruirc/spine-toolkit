#!/usr/bin/env bash
# Undo a fix round's code in every repository of a task, all or nothing, and find the last green
# Validation: conventions/task-ranges.md.
#
# Usage: scripts/round-revert.sh check <task-dir>                 # per repository with commits: "<repo> <sha>..HEAD"
#        scripts/round-revert.sh apply <task-dir> -m <message>    # the check, then one revert commit per repository
#        scripts/round-revert.sh green <task-dir>                 # newest passing _archive/Validation-*.md that
#                                                                 # checked the reviewed code in every repository
# The round is what `task-ranges.sh ranges <task-dir> --since reviewed` reports. The tasks folder is
# left as it is: a commit of the round that holds task documents keeps them. green takes a copy only
# when, in every repository of the round's ranges, its [VALIDATED_COMMIT] sha has the tree of the
# [REVIEWED_COMMIT] sha outside the tasks folder: the code a revert puts back is the code it checked.
# Exit:  0; 1 when the revert is refused (stdout `dirty <repo>`, `rewritten <repo>`, `unknown <repo>`,
#        `apply-failed <repo>`; nothing changed in any repository, or `rollback-failed <repo>` lines after
#        `apply-failed` for a repository the rollback could not put back, left reverted) or when green finds no copy
#        that checked the reviewed code; 2 on a usage error.
set -euo pipefail

usage() { echo "usage: $0 check|green <task-dir> | apply <task-dir> -m <message>" >&2; exit 2; }
[ "$#" -ge 2 ] || usage
case "$1" in
  check|green) [ "$#" -eq 2 ] || usage ;;
  apply) [ "$#" -eq 4 ] && [ "$3" = -m ] && [ -n "$4" ] || usage ;;
  *) usage ;;
esac
[ -d "$2" ] || { echo "not a directory: $2" >&2; exit 2; }
scripts_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

exec python3 - "$scripts_dir" "$@" <<'PY'
import glob, json, os, re, subprocess, sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(sys.argv[1], 'lib'))
from tasks import TasksRootError, find_config, tasks_root

SCRIPTS = sys.argv[1]
CMD, TASK_ARG = sys.argv[2], sys.argv[3]
MESSAGE = sys.argv[5] if CMD == 'apply' else None
TASK = os.path.realpath(TASK_ARG)


def fail(msg, code=2):
    print(msg, file=sys.stderr)
    sys.exit(code)


def git(top, *args, stdin=None):
    return subprocess.run(['git', '-C', top] + list(args), capture_output=True, input=stdin)


def validated(path):
    # The [VALIDATED_COMMIT] lines of a copy, the first per repository; a line with no repository is
    # the project's (conventions/task-ranges.md).
    out = {}
    with open(path, encoding='utf-8') as fh:
        for line in fh:
            m = re.fullmatch(r'\[VALIDATED_COMMIT\]\s*=\s*(?:(.+?):\s+)?([0-9a-f]{7,40})', line.strip())
            if m:
                out.setdefault(m.group(1) or '.', m.group(2))
    return out


def green():
    tasks, home, repos = reviewed_ranges()
    if any(info['state'] != 'ok' for info in repos.values()):
        return 1  # no reviewed sha to compare a copy with
    for path in sorted(glob.glob(os.path.join(TASK, '_archive', 'Validation-*.md')), reverse=True):
        with open(path, encoding='utf-8') as fh:
            first = fh.readline().strip()
        if not re.fullmatch(r'\[VALIDATION_STATUS\]\s*=\s*(PASSED|PASSED_WITH_FLAKES)', first):
            continue
        shas = validated(path)
        same = True
        for rel, info in repos.items():
            top = os.path.realpath(os.path.join(home, rel))
            reviewed = info['range'].split('..')[0]
            if rel not in shas or git(top, 'diff', '--quiet', shas[rel], reviewed, '--', '.',
                                      *exclusion(top, tasks)).returncode != 0:
                same = False
                break
        if same:
            print(path)
            return 0
    return 1


def exclusion(top, tasks):
    rel = os.path.relpath(tasks, top)
    return [] if rel == '..' or rel.startswith('..' + os.sep) else [':(exclude)' + rel]


def dirty(top, tasks):
    r = git(top, 'status', '--porcelain', '--untracked-files=all', '--', '.', *exclusion(top, tasks))
    if r.returncode != 0:
        fail('git status failed in %s' % top)
    return bool(r.stdout.strip())


def reviewed_ranges():
    config = find_config(TASK_ARG)
    if not config:
        fail('no project config (SPINE.md) at or above %s' % TASK)
    try:
        tasks = os.path.realpath(tasks_root(config))
    except TasksRootError as e:
        fail(str(e))
    home = os.path.realpath(os.path.dirname(config))
    r = subprocess.run([os.path.join(SCRIPTS, 'task-ranges.sh'), 'ranges', TASK_ARG, '--since', 'reviewed'],
                       capture_output=True, text=True)
    if r.returncode != 0:
        fail(r.stderr.strip() or 'task-ranges.sh ranges failed')
    return tasks, home, json.loads(r.stdout)['repos']


def round_repos():
    tasks, home, repos = reviewed_ranges()
    refused, found = [], []
    for rel, info in sorted(repos.items()):
        top = os.path.realpath(os.path.join(home, rel))
        if info['state'] != 'ok':
            refused.append('%s %s' % (info['state'], rel))
        elif info['commits']:
            if dirty(top, tasks):
                refused.append('dirty ' + rel)
            found.append((rel, top, info['range']))
    return tasks, found, refused


def undo_diff(top, tasks, rng):
    sha = rng.split('..')[0]
    r = git(top, 'diff', '--binary', sha, 'HEAD', '--', '.', *exclusion(top, tasks))
    if r.returncode != 0:
        return None
    return r.stdout


if CMD == 'green':
    sys.exit(green())

tasks, found, refused = round_repos()
if refused:
    print('\n'.join(refused))
    sys.exit(1)
if CMD == 'check':
    for rel, top, rng in found:
        print('%s %s' % (rel, rng))
    sys.exit(0)

# apply: every reverse patch must fit before any repository changes.
patches = []
for rel, top, rng in found:
    diff = undo_diff(top, tasks, rng)
    if diff is None or (diff and git(top, 'apply', '-R', '--check', stdin=diff).returncode != 0):
        refused.append('apply-failed ' + rel)
    elif diff:
        patches.append((rel, top, diff))
if refused:
    print('\n'.join(refused))
    sys.exit(1)

done, left = [], []
for rel, top, diff in patches:
    before = git(top, 'rev-parse', 'HEAD').stdout.decode().strip()
    if git(top, 'apply', '-R', '--index', stdin=diff).returncode != 0:
        committed = False  # git apply is atomic: nothing of this repository changed
    else:
        # Only the paths of the revert: task documents someone staged stay staged and uncommitted.
        committed = git(top, 'commit', '-q', '-m', MESSAGE, '--', '.', *exclusion(top, tasks)).returncode == 0
        if not committed and git(top, 'apply', '--index', stdin=diff).returncode != 0:
            left.append(rel)  # the round's own diff did not put the tree back
    if not committed:
        # Take back each revert already committed. --keep leaves what the tasks folder holds uncommitted.
        for r, t, b in done:
            if git(t, 'reset', '-q', '--keep', b).returncode != 0:
                left.append(r)
        print('apply-failed ' + rel)
        for r in left:
            print('rollback-failed ' + r)
        sys.exit(1)
    done.append((rel, top, before))
for rel, top, _ in done:
    print('%s: %s' % (rel, git(top, 'rev-parse', 'HEAD').stdout.decode().strip()))
PY
