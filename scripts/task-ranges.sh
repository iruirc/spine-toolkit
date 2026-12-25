#!/usr/bin/env bash
# Where a task's repositories stood, and what changed since: conventions/task-ranges.md.
#
# Usage: scripts/task-ranges.sh record <task-dir>                                 # Base.md, once
#        scripts/task-ranges.sh tips   <task-dir> --kind reviewed|done|validated|failed  # record lines
#        scripts/task-ranges.sh ranges <task-dir> --since base|reviewed|done|validated|failed [--fallback base]  # JSON
#        scripts/task-ranges.sh since  <task-dir> --action run|continue|redo|restart|restart-full|catch-up|fix-review  # base Review reads from
#        scripts/task-ranges.sh dirty  <task-dir>                                 # uncommitted work the base did not hold
#        scripts/task-ranges.sh untouched <task-dir>                              # none, or one code line per cause
#        scripts/task-ranges.sh count  <task-dir> <repo> <sha>                    # commits after sha, or rewritten
#        scripts/task-ranges.sh unreachable <task-dir> <sha>...                   # shas not the task's
#        scripts/task-ranges.sh commits <task-dir> <a>..<b>                       # a and what follows
#        scripts/task-ranges.sh last <task-dir>                                   # newest own commit
#        scripts/task-ranges.sh names <task-dir>                                  # repositories by folder
#        scripts/task-ranges.sh owners <task-dir> <sha>...                        # which hold each sha
#        scripts/task-ranges.sh batch  <task-dir>   # stdin: ["<command>", "<arg>"...] per line; stdout: one answer line each
# Exit:  0, or 2 on a usage error, a record it cannot read, or a recorded repository gone.
#        batch: 0 once every request is answered, each answer carrying its own code; 2 with no answers on
#        an extra argument, a task-dir that is not a directory, a closed stdin, no config or a refused task root.
set -euo pipefail

[ "$#" -ge 2 ] || { echo "usage: $0 record|tips|ranges|since|dirty|untouched|count|unreachable|commits|last|names|owners|batch <task-dir> [--kind k | --since s [--fallback base] | --action a | <repo> <sha> | <sha>... | <a>..<b>]" >&2; exit 2; }
[ -d "$2" ] || { echo "not a directory: $2" >&2; exit 2; }
scripts_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# The program comes in on stdin, so batch reads its requests from the caller's stdin kept on fd 3.
if [ "$1" = batch ]; then
  ( exec 3<&0 ) 2>/dev/null || { echo "usage: $0 batch <task-dir>, one JSON array of strings per line on stdin; stdin is closed" >&2; exit 2; }
  exec 3<&0
fi

python3 - "$scripts_dir" "$@" <<'PY'
import contextlib, glob, hashlib, io, json, os, re, subprocess, sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(sys.argv[1], 'lib'))
from tasks import TasksRootError, find_config, paths_values, tasks_root

CMD, TASK_ARG, OPTS = sys.argv[2], sys.argv[3], sys.argv[4:]
TASK = os.path.realpath(TASK_ARG)
KINDS = {'base': ('BASE', 'Base.md'), 'reviewed': ('REVIEWED', 'Review.md'), 'done': ('DONE', 'Done.md'),
         'validated': ('VALIDATED', 'Validation.md'), 'failed': ('FAILED', 'Validation.md')}
RECORD = re.compile(r'^\[(BASE|REVIEWED|DONE|VALIDATED|FAILED)_COMMIT\]\s*=\s*(.*)$')


class Refusal(Exception):
    pass


def die(msg):
    # A single call prints the message and exits 2; batch answers that request with code 2.
    raise Refusal(msg)


def opt(cmd, opts, name, values):
    if len(opts) != 2 or opts[0] != name or opts[1] not in values:
        die('usage: task-ranges.sh %s <task-dir> %s %s' % (cmd, name, '|'.join(values)))
    return opts[1]


def git(repo, *args):
    r = subprocess.run(['git', '-C', repo] + list(args), capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else None


def inside(path, folder):
    return path == folder or path.startswith(folder + os.sep)


def setup_refused(msg):
    print(msg, file=sys.stderr)
    sys.exit(2)


if CMD == 'batch' and OPTS:
    setup_refused('usage: task-ranges.sh batch <task-dir>, one JSON array of strings per line on stdin')
# The config and the task root come from the resolver's library (lib/tasks.py), found from the task
# folder as given: a task reached through a linked Tasks folder finds its project through that path only.
CONFIG = find_config(TASK_ARG)
if not CONFIG:
    setup_refused('no project config (SPINE.md) at or above %s' % TASK)
try:
    TASKS = os.path.realpath(tasks_root(CONFIG))
except TasksRootError as e:
    setup_refused(str(e))
HOME = os.path.realpath(os.path.dirname(CONFIG))
# TASK is the physical path, so the root of the config found above is spelled physically too. A task
# folder outside that root is its own tasks folder.
if not inside(TASK, TASKS):
    TASKS = TASK


def repositories():
    found = [HOME]
    for key, patterns in (('External packages', paths_values(CONFIG, 'External packages')),
                          ('Roots', paths_values(CONFIG, 'Roots'))):
        for pat in patterns:
            rel = pat.lstrip('/') if key == 'External packages' else os.path.expanduser(pat)
            found += [p for p in sorted(glob.glob(os.path.join(HOME, rel))) if os.path.isdir(p)]
    out = {}
    for p in found:
        top = git(p, 'rev-parse', '--show-toplevel')
        # A root that holds checkouts rather than being one.
        tops = [top] if top else [os.path.dirname(g) for g in sorted(glob.glob(os.path.join(p, '*', '.git')))]
        for t in tops:
            t = os.path.realpath(t)
            if not inside(t, TASKS):
                out.setdefault(os.path.relpath(t, HOME), t)
    return out


REPOS = repositories()


def heads(kind):
    return ['[%s_COMMIT] = %s: %s' % (kind, rel, git(top, 'rev-parse', 'HEAD'))
            for rel, top in sorted(REPOS.items()) if git(top, 'rev-parse', '-q', '--verify', 'HEAD')]


def fingerprint(top):
    # One sha over the path and content of every uncommitted path outside the tasks folder: None when
    # the checkout is clean, False when git cannot tell. What is staged and what is not reads the same.
    tasks = os.path.relpath(TASKS, top)
    spec = ['--', '.', ':(exclude)' + tasks] if not tasks.startswith('..') else []
    r = subprocess.run(['git', '-C', top, 'status', '--porcelain', '-z', '--untracked-files=all', '--no-renames']
                       + spec, capture_output=True)
    if r.returncode != 0:
        return False
    paths = sorted({e[3:] for e in r.stdout.split(b'\0') if len(e) > 3})
    if not paths:
        return None
    h = hashlib.sha1()
    for p in paths:
        full = os.path.join(top.encode(), p)
        if os.path.islink(full):
            digest = b'link:' + os.readlink(full)
        elif os.path.isdir(full):
            digest = b'dir'  # a nested checkout: its own state is its own repository's
        elif os.path.isfile(full):
            with open(full, 'rb') as fh:
                digest = hashlib.sha1(fh.read()).hexdigest().encode()
        else:
            digest = b'-'
        h.update(p + b'\0' + digest + b'\0')
    return h.hexdigest()


def base_dirty():
    path, out = os.path.join(TASK, 'Base.md'), {}
    if os.path.isfile(path):
        with open(path, encoding='utf-8') as fh:
            for line in fh:
                m = re.fullmatch(r'\[BASE_DIRTY\]\s*=\s*(.+?):\s+([0-9a-f]{40})', line.strip())
                if m:
                    out.setdefault(m.group(1), m.group(2))
    return out


def recorded(kind, name):
    path, out = os.path.join(TASK, name), {}
    if not os.path.isfile(path):
        return out
    with open(path, encoding='utf-8') as fh:
        for line in fh:
            m = RECORD.match(line.strip())
            if not m or m.group(1) != kind:
                continue
            v = re.fullmatch(r'(?:(.+?):\s+)?([0-9a-f]{7,40})', m.group(2).strip())
            if not v:
                die('%s: cannot read "%s"' % (path, line.strip()))
            # A line written before repositories were named is the project's; the first line wins.
            out.setdefault(v.group(1) or '.', v.group(2))
    return out


def fallback_base(top):
    # The nearest merge-base over the local and the remote main branch: either may run ahead of
    # the other with commits that are not the task's. None when HEAD sits on one of them.
    head, best = git(top, 'rev-parse', 'HEAD'), None
    for ref in (git(top, 'symbolic-ref', '-q', '--short', 'refs/remotes/origin/HEAD'), 'main', 'master'):
        sha = ref and git(top, 'rev-parse', '-q', '--verify', ref + '^{commit}') and git(top, 'merge-base', 'HEAD', ref)
        if sha == head:
            return None
        if sha and (best is None or count(top, sha) < count(top, best)):
            best = sha
    return best


def count(top, sha):
    rel = os.path.relpath(TASKS, top)
    spec = ['--', '.', ':(exclude)' + rel] if not rel.startswith('..') else []
    return int(git(top, 'rev-list', '--count', sha + '..HEAD', *spec))


def elsewhere(top, sha):
    # A commit touching only another task's folder: the tasks folder is shared by every task.
    paths = [os.path.join(top, f) for f in (git(top, 'diff-tree', '--no-commit-id', '--name-only', '-r', '--root', sha) or '').splitlines()]
    return bool(paths) and all(inside(p, TASKS) and not inside(p, TASK) for p in paths)


_own = None


def with_own():
    # The tasks repository is never a range to review, but its phase-closing commits are the task's.
    # It holds the root or lies inside it (a root that is a folder of a task repository), and is
    # not a code repository already listed: a Tasks folder inside the project's own repository
    # does not make that one a second.
    # Once per call: no request of a batch changes it.
    global _own
    if _own is None:
        own, _own = git(TASK, 'rev-parse', '--show-toplevel'), dict(REPOS)
        own = own and os.path.realpath(own)
        if own and (inside(own, TASKS) or inside(TASKS, own)) and own not in REPOS.values():
            _own[None] = own
    return _own


_base = None


def ours(rel, top, sha):
    # A base the history no longer holds bounds nothing: reachable from HEAD is all that is left.
    global _base
    if _base is None:
        _base = recorded('BASE', 'Base.md')
    full, base = git(top, 'rev-parse', '-q', '--verify', sha + '^{commit}'), _base.get(rel)
    if not full:
        return False
    if git(top, 'merge-base', '--is-ancestor', full, 'HEAD') is None:
        # A checkout switched to another branch, here or by another session, still holds it.
        return bool(git(top, 'for-each-ref', '--contains', full, 'refs/heads'))
    bounded = base and git(top, 'merge-base', '--is-ancestor', base, 'HEAD') is not None
    return not bounded or git(top, 'merge-base', '--is-ancestor', full, base) is None


_names = None


def names():
    # The name a commit reference in Walkthrough.md carries: the checkout's folder, or its path from
    # the project root where two checkouts of the task share a folder name. The tasks repository last.
    global _names
    if _names is None:
        found = sorted(with_own().items(), key=lambda kv: (kv[0] is None, kv[0] or ''))
        rels = {key: os.path.relpath(top, HOME) for key, top in found}
        base = {key: os.path.basename(top) for key, top in found}
        _names = {key: (rels[key] if list(base.values()).count(base[key]) > 1 else base[key], rels[key])
                  for key, _ in found}
    return _names


def measure(since):
    kind, name = KINDS[since]
    rec = recorded(kind, name)
    gone = sorted(set(rec) - set(REPOS))
    if gone:
        die('%s names %s, which is not a repository of this task on disk' % (name, ', '.join(gone)))
    out = {}
    for rel, top in sorted(REPOS.items()):
        sha = rec.get(rel)
        if not sha and since == 'base':
            sha = fallback_base(top)
        if not sha:
            out[rel] = {'range': None, 'commits': None, 'state': 'unknown'}
        elif git(top, 'merge-base', '--is-ancestor', sha, 'HEAD') is None:
            out[rel] = {'range': None, 'commits': None, 'state': 'rewritten'}
        else:
            out[rel] = {'range': sha + '..HEAD', 'commits': count(top, sha), 'state': 'ok'}
    return out


def dirty_repos():
    recorded_dirty, out = base_dirty(), []
    for rel, top in sorted(REPOS.items()):
        fp = fingerprint(top)
        # A status git cannot answer is not a clean one: the lint that reads this must not pass it.
        if fp is False:
            die('git status failed in %s' % rel)
        if fp and fp != recorded_dirty.get(rel):
            out.append(rel)
    return out


def run(cmd, opts):
    global _base
    if cmd == 'record':
        if opts:
            die('usage: task-ranges.sh record <task-dir>')
        base = os.path.join(TASK, 'Base.md')
        if not os.path.exists(base):
            # What was uncommitted before the task, an environment switch the project never commits, is
            # not the task's work: dirty leaves it out while it stays as it was. A status git cannot
            # answer gets no line, so dirty counts that repository's every change, and stops on it.
            dirty = ['[BASE_DIRTY] = %s: %s' % (rel, fp) for rel, fp in
                     ((rel, fingerprint(top)) for rel, top in sorted(REPOS.items())) if fp]
            with open(base, 'w', encoding='utf-8') as fh:
                fh.write('# Base\n\n' + '\n'.join(heads('BASE') + dirty) + '\n')
            # A later request of the same batch reads the base just written.
            _base = None
    elif cmd == 'tips':
        kind = opt(cmd, opts, '--kind', ['reviewed', 'done', 'validated', 'failed'])
        lines = heads(KINDS[kind][0])
        if kind == 'done':
            # Where Done left the fix rounds: a later catch-up counts its own from here.
            plan = os.path.join(TASK, 'Plan.md')
            text = open(plan, encoding='utf-8').read() if os.path.isfile(plan) else ''
            # A round is a progress row, a status in it, whose id is R<n>; the title is the fallback for a Plan.md that predates the id.
            # The statuses are the ones of conventions/status-icons.md, by its reader regex.
            rounds = re.findall(r'^\|\s*R(\d+)\s*\|.*(?:⚪|🔵|✅|⏸️?|⛔|⏭️?)', text, re.M) + re.findall(r'Review fixes (\d+)', text)
            lines.append('[REVIEW_FIXES] = %d' % max([int(n) for n in rounds] or [0]))
        print('\n'.join(lines))
    elif cmd == 'ranges':
        SINCES = ['base', 'reviewed', 'done', 'validated', 'failed']
        fallback = opts[2:] == ['--fallback', 'base']
        if not (len(opts) in (2, 4) and opts[0] == '--since' and opts[1] in SINCES and (len(opts) == 2 or fallback)) \
                or (fallback and opts[1] not in ('reviewed', 'done')):
            die('usage: task-ranges.sh ranges <task-dir> --since %s [--fallback base, with reviewed|done]' % '|'.join(SINCES))
        since = opts[1]

        repos = measure(since)
        # Per repository: a record the previous review or Done cannot give is measured from the base;
        # the others keep theirs (conventions/task-ranges.md -> Ranges).
        lost = [rel for rel, r in repos.items() if r['state'] != 'ok'] if fallback else []
        if lost:
            base = measure('base')
            for rel in lost:
                repos[rel] = dict(base[rel], since='base', fallback=repos[rel]['state'])
        print(json.dumps({'since': since, 'repos': repos}, sort_keys=True))
    elif cmd == 'since':
        ACTIONS = ['run', 'continue', 'redo', 'restart', 'restart-full', 'catch-up', 'fix-review']
        action = opt(cmd, opts, '--action', ACTIONS)
        # The base Review reads from, by the rules of conventions/task-ranges.md -> Ranges.
        if action == 'catch-up':
            print('done')
        elif action == 'fix-review':
            print('reviewed')
        elif action in ('restart', 'restart-full') or not os.path.isfile(os.path.join(TASK, 'Review.md')):
            print('base')
        else:
            print('reviewed')
    elif cmd == 'dirty':
        if opts:
            die('usage: task-ranges.sh dirty <task-dir>')
        for rel in dirty_repos():
            print(rel)
    elif cmd == 'untouched':
        if opts:
            die('usage: task-ranges.sh untouched <task-dir>')
        # Whether anything outside the task root changed since Validation and Review: one line per cause,
        # by repository, or none. A record that is missing or rewritten is code, never a clean pass.
        found = {rel: [] for rel in REPOS}
        for since in ('validated', 'reviewed'):
            for rel, r in measure(since).items():
                if r['state'] != 'ok':
                    found[rel].append('%s since %s' % (r['state'], since))
                elif r['commits'] > 0:
                    found[rel].append('%d commits since %s' % (r['commits'], since))
        for rel in dirty_repos():
            found[rel].append('uncommitted')
        lines = ['code %s: %s' % (rel, cause) for rel, causes in sorted(found.items()) for cause in causes]
        print('\n'.join(lines) or 'none')
    elif cmd == 'count':
        if len(opts) != 2:
            die('usage: task-ranges.sh count <task-dir> <repo> <sha>')
        name, sha = opts
        if name not in REPOS:
            die('%s is not a repository of this task' % name)
        top = REPOS[name]
        full = git(top, 'rev-parse', '-q', '--verify', sha + '^{commit}')
        if full and git(top, 'merge-base', '--is-ancestor', full, 'HEAD') is not None:
            print(count(top, full))
        else:
            print('rewritten')
    elif cmd == 'last':
        if opts:
            die('usage: task-ranges.sh last <task-dir>')
        rec = recorded('BASE', 'Base.md')
        for rel, top in sorted(REPOS.items()):
            sha = rec.get(rel) or fallback_base(top)
            if not sha or git(top, 'merge-base', '--is-ancestor', sha, 'HEAD') is None:
                print('%s unknown' % rel)
                continue
            tasks = os.path.relpath(TASKS, top)
            spec = ['--', '.', ':(exclude)' + tasks] if not tasks.startswith('..') else []
            last = git(top, 'rev-list', '-1', '--first-parent', sha + '..HEAD', *spec)
            if last:
                print('%s %s' % (rel, last))
    elif cmd == 'unreachable':
        if not opts:
            die('usage: task-ranges.sh unreachable <task-dir> <sha>...')
        checked = with_own()
        for sha in opts:
            if not any(ours(rel, top, sha) for rel, top in checked.items()):
                print(sha)
    elif cmd == 'names':
        if opts:
            die('usage: task-ranges.sh names <task-dir>')
        for name, rel in names().values():
            print('%s %s' % (name, rel))
    elif cmd == 'owners':
        if not opts:
            die('usage: task-ranges.sh owners <task-dir> <sha>...')
        checked, named = with_own(), names()
        for sha in opts:
            print(' '.join([sha] + [named[rel][0] for rel, top in checked.items() if ours(rel, top, sha)]))
    elif cmd == 'commits':
        m = re.fullmatch(r'([0-9a-f]{7,40})\.\.([0-9a-f]{7,40})', opts[0]) if len(opts) == 1 else None
        if not m:
            die('usage: task-ranges.sh commits <task-dir> <a>..<b>')
        for top in with_own().values():
            a, b = (git(top, 'rev-parse', '-q', '--verify', s + '^{commit}') for s in m.groups())
            if a and b and git(top, 'merge-base', '--is-ancestor', a, b) is not None:
                # First parent only: a merge brings upstream commits into a..b that are not the task's.
                listed = [a] + git(top, 'rev-list', '--first-parent', '--reverse', a + '..' + b).split()
                print('\n'.join(c for c in listed if not elsewhere(top, c)))
                return
        die('no repository of the task holds %s' % opts[0])
    else:
        die('unknown command "%s"' % cmd)


def answer(cmd, opts):
    # One request: (exit code, stdout, stderr), the text a single call prints.
    out, err = io.StringIO(), io.StringIO()
    code = 0
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        try:
            run(cmd, opts)
        except Refusal as e:
            print(e, file=sys.stderr)
            code = 2
    return code, out.getvalue(), err.getvalue()


def request(line):
    # One stdin line of batch: [<command>, <arg>...], every item a string, never batch itself.
    usage = 'usage: a batch request is a JSON array of strings, ["<command>", "<arg>"...]: %s' % line
    try:
        req = json.loads(line)
    except ValueError:
        die(usage)
    if not (isinstance(req, list) and req and all(isinstance(x, str) for x in req)):
        die(usage)
    if req[0] == 'batch':
        die('usage: batch inside batch: %s' % line)
    return req


if CMD == 'batch':
    # One setup for every request: the config, the repositories and their names are read once.
    with open(3, encoding='utf-8', closefd=False) as stdin:
        for line in stdin:
            line = line.strip()
            if not line:
                continue
            try:
                req = request(line)
            except Refusal as e:
                code, out, err = 2, '', '%s\n' % e
            else:
                code, out, err = answer(req[0], req[1:])
            print(json.dumps({'code': code, 'out': out, 'err': err}, sort_keys=True), flush=True)
else:
    code, out, err = answer(CMD, OPTS)
    sys.stdout.write(out)
    sys.stderr.write(err)
    sys.exit(code)
PY
