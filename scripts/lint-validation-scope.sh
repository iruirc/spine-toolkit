#!/usr/bin/env bash
set -euo pipefail

# Checks the ## Regression set table a validator writes into a task's Validation.md against the
# task's history: a repository the task changed that the table leaves out, a ran row without a test
# count or a log, a ran row that a later code commit made stale, a carried row whose sha is not in
# the history, and a PASSED or PASSED_WITH_FLAKES status without the records the next Validation
# narrows from. Its classes: section, missing, count, log, stale, carried, record. A repository
# carried whole from earlier runs although it changed since gets a line of a further class, reach,
# which is not a finding (below).
#
# It works on repositories, never on modules: which module of a repository should have run is the
# module graph, and the reviewer checks that. A repository counts as changed when
# task-ranges.sh ranges --since base holds a commit of it (or cannot tell, state not ok) or
# task-ranges.sh dirty names it — uncommitted state Base.md recorded and nothing changed since is not
# the task's (conventions/task-ranges.md, Ranges). Every question about git goes through
# task-ranges.sh, all of them in one "task-ranges.sh batch" run; a commit that touches only the tasks
# folder is not one (the Validation.md commit itself must not age its own row).
#
# A carried row is judged per repository, never per row: a repository whose modules were carried from
# different Validations (one module re-run after a commit, the other carried from before it) is
# current. A carried sha that is not in the history is a finding of its own, per row. A Run is
# "carried <sha>", optionally followed by its source, "(phase <id>)" or "(validation)".
#
# A carried row is a reach line, not a finding, when its sha has later commits and either it comes
# from a phase, "(phase <id>)", whatever ran rows its repository has, or its repository has no ran
# row and every carried row of it is behind — the rule for "(validation)" and bare rows. Whether
# those commits touch a module the carried run covers is the module graph, which this lint does not
# see, and Review confirms it from the diff. The line is
# informational, "Validation.md: reach: <n> commits after <sha> in <repo>, confirm the diff does not
# reach <module> (<where>)", and it does not change the exit code.
#
# A repository the task changed where the change reaches no module has one row with Run "none":
# Module and Log "—", Why "no module reached", Tests 0, HEAD the sha the validator decided on. It
# covers its repository for missing and record, it is the only row of its repository, its HEAD ages
# as a ran row's does, and it prints a reach line, "reach: <n> commits in <repo> since base, confirm
# the diff reaches no module (row <repo>)", for Review to confirm from the diff; where the base cannot
# be measured, "base <state> in <repo>" stands for the count.
#
# The table format is in skills/task-documents/SKILL.md, in its Validation.md section.
#
# Usage: scripts/lint-validation-scope.sh <task-dir>
# Exit:  0 nothing found, or nothing to measure (no Validation.md); reach lines alone are still 0;
#        1 one line per finding, "Validation.md: <class>: <what> (<where>)", then the reach lines;
#        2 usage, or task-ranges.sh could not answer.

HERE="$(dirname -- "${BASH_SOURCE[0]}")"
usage() {
  echo "usage: $0 <task-dir>" >&2
  exit 2
}
[ "$#" -eq 1 ] || usage
[ -d "$1" ] || { echo "not a directory: $1" >&2; exit 2; }

python3 - "$HERE/task-ranges.sh" "$1" <<'PY'
import json, os, re, subprocess, sys

# task-ranges.sh gets the folder as given: it finds the project config along that path, and a task
# behind a linked task root has none above its physical one. The physical path is for this script's own
# comparisons only.
RANGES, GIVEN, TASK = sys.argv[1], sys.argv[2], os.path.realpath(sys.argv[2])
HEADER = ['Repository', 'Module', 'Why', 'Run', 'Tests', 'HEAD', 'Log']
SHA = re.compile(r'[0-9a-f]{7,40}')
CARRIED = re.compile(r'carried\s+`?([^\s`]+)`?(?:\s+\((phase\s+\S+|validation)\))?')
RECORD = re.compile(r'^\[VALIDATED_COMMIT\]\s*=\s*(.*)$')


ANSWERS = {}


def ask_all(requests):
    # One batch run answers every question the lint will ask: the requests go in as JSON lines, the
    # answers come back in order, keyed here by the request. A duplicate is asked once.
    unique = list(dict.fromkeys(tuple(r) for r in requests))
    r = subprocess.run([RANGES, 'batch', GIVEN], input=''.join(json.dumps(list(q)) + '\n' for q in unique),
                       capture_output=True, text=True)
    if r.returncode != 0:
        sys.stderr.write(r.stderr)
        sys.exit(2)
    answers = [json.loads(l) for l in r.stdout.split('\n') if l.strip()]
    if len(answers) != len(unique):
        sys.stderr.write('task-ranges.sh batch answered %d of %d requests\n' % (len(answers), len(unique)))
        sys.exit(2)
    return dict(zip(unique, answers))


def ask(*request):
    a = ANSWERS[tuple(request)]
    if a['code'] != 0:
        sys.stderr.write(a['err'])
        sys.exit(2)
    return a['out'].strip()


def cells(line):
    # a cell code-formatted in single backticks reads as its plain value
    return [re.sub(r'^`([^`]*)`$', r'\1', c.strip()).strip() for c in line.strip().strip('|').split('|')]


path = os.path.join(TASK, 'Validation.md')
if not os.path.isfile(path):
    sys.exit(0)
with open(path, encoding='utf-8') as fh:
    lines = fh.read().split('\n')

found = []

# The section runs from its heading to the next ## heading; the table is its first run of | lines.
start = next((i for i, l in enumerate(lines) if re.fullmatch(r'##\s+Regression set\s*', l.strip())), None)
table = []
if start is None:
    found.append('section: no ## Regression set (Validation.md)')
else:
    end = next((i for i in range(start + 1, len(lines)) if re.match(r'##\s', lines[i])), len(lines))
    body = [l.strip() for l in lines[start + 1:end]]
    first = next((i for i, l in enumerate(body) if l.startswith('|')), None)
    if first is not None:
        while first < len(body) and body[first].startswith('|'):
            table.append(body[first])
            first += 1
    if not table or cells(table[0]) != HEADER:
        found.append('section: no table with the header %s (## Regression set)' % ' | '.join(HEADER))
        table = []
    elif len(table) < 2 or not all(re.fullmatch(r':?-+:?', c) for c in cells(table[1])):
        found.append('section: the header is not followed by a separator line (## Regression set)')
        table = []

# Everything the rest asks of task-ranges.sh goes in one batch: the base ranges, the dirty list and one
# count per row HEAD or carried sha. A count for a row the checks below reject is never read.
requests = [['ranges', '--since', 'base'], ['dirty']]
for line in table[2:]:
    c = cells(line)
    if len(c) != len(HEADER):
        continue
    if SHA.fullmatch(c[5]):
        requests.append(['count', c[0], c[5]])
    m = CARRIED.fullmatch(c[3])
    if m and SHA.fullmatch(m.group(1)):
        requests.append(['count', c[0], m.group(1)])
ANSWERS = ask_all(requests)

known = json.loads(ask('ranges', '--since', 'base'))['repos']
rows = []  # (repo, module, run, tests, head, log, where)
for line in table[2:]:
    c = cells(line)
    where = 'row ' + (c[0] if c else '?')
    if len(c) != len(HEADER):
        found.append('section: a row with %d cells, not %d (%s)' % (len(c), len(HEADER), where))
        continue
    if c[1] not in ('', '—', '-'):
        where += ', ' + c[1]
    if c[0] not in known:
        found.append('section: %s is not a repository of the task (%s)' % (c[0], where))
        continue
    rows.append(tuple(c) + (where,))

listed = {r[0] for r in rows}
changed = {rel for rel, v in known.items() if v['state'] != 'ok' or v['commits'] > 0}
changed |= set(ask('dirty').split())
if table:
    found += ['missing: %s has changes and no row (## Regression set)' % rel for rel in sorted(changed - listed)]

def check_head(repo, head, where):
    # a ran or none row was measured on HEAD: a later code commit makes it stale
    if not SHA.fullmatch(head):
        found.append('stale: HEAD "%s" is not a sha (%s)' % (head, where))
        return
    n = ask('count', repo, head)
    if n == 'rewritten':
        found.append('stale: HEAD %s is not in the history of %s (%s)' % (head, repo, where))
    elif n != '0':
        found.append('stale: %s commits after %s (%s)' % (n, head, where))


DASH = ('—', '-')
NONE_CELLS = (('Module', 1, DASH, '—'), ('Why', 2, ('no module reached',), 'no module reached'),
              ('Tests', 4, ('0',), '0'), ('Log', 6, DASH, '—'))
ran = {r[0] for r in rows if r[3] == 'ran'}
nones = {}  # repository -> [where] of its none rows
carried = {}  # repository -> [(commits after the sha, sha, module, where, from a phase)], rewritten shas left out
for repo, module, why, run, tests, head, log, where in rows:
    if run == 'ran':
        if not re.fullmatch(r'\d+', tests):
            found.append('count: Tests is "%s", not a number (%s)' % (tests, where))
        target = os.path.realpath(os.path.join(TASK, log))
        if os.path.isabs(log) or not target.startswith(TASK + os.sep) or not os.path.isfile(target):
            found.append('log: "%s" is not a file of the task folder (%s)' % (log, where))
        check_head(repo, head, where)
        continue
    if run == 'none':
        row = (repo, module, why, run, tests, head, log)
        found += ['section: a none row has %s "%s", not %s (%s)' % (name, row[i], expected, where)
                  for name, i, allowed, expected in NONE_CELLS if row[i] not in allowed]
        check_head(repo, head, where)
        nones.setdefault(repo, []).append(where)
        continue
    m = CARRIED.fullmatch(run)
    if not m or not SHA.fullmatch(m.group(1)):
        found.append('section: Run is "%s", not ran, none or carried <sha> [(phase <id>) | (validation)] (%s)' % (run, where))
        continue
    n = ask('count', repo, m.group(1))
    if n == 'rewritten':
        found.append('carried: %s is not in the history of %s (%s)' % (m.group(1), repo, where))
    else:
        carried.setdefault(repo, []).append((n, m.group(1), module if module not in ('', '—', '-') else repo, where, bool(m.group(2) and m.group(2).startswith('phase'))))

others = {r[0] for r in rows if r[3] != 'none'}
found += ['section: none is the only row of its repository (%s)' % wheres[0]
          for repo, wheres in nones.items() if len(wheres) > 1 or repo in others]

reach = [('reach: %s commits in %s since base' % (known[repo]['commits'], repo) if known[repo]['state'] == 'ok'
          else 'reach: base %s in %s' % (known[repo]['state'], repo)) + ', confirm the diff reaches no module (row %s)' % repo
         for repo in nones]
for repo, held in carried.items():
    whole = repo not in ran and all(n != '0' for n, _, _, _, _ in held)
    reach += ['reach: %s commits after %s in %s, confirm the diff does not reach %s (%s)' % (n, sha, repo, module, where)
              for n, sha, module, where, phase in held if n != '0' and (phase or whole)]

# A PASSED or PASSED_WITH_FLAKES Validation leaves the records the next one narrows from, one per repository it covered.
if lines and re.match(r'\[VALIDATION_STATUS\]\s*=\s*PASSED(?:_WITH_FLAKES)?\b', lines[0].strip()):
    recorded = set()
    for line in lines:
        m = RECORD.match(line.strip())
        v = m and re.fullmatch(r'(?:(.+?):\s+)?([0-9a-f]{7,40})', m.group(1).strip())
        if v:
            recorded.add(v.group(1) or '.')
    found += ['record: no [VALIDATED_COMMIT] line for %s (closing block)' % repo for repo in sorted(listed - recorded)]

if found or reach:
    print('\n'.join('Validation.md: ' + f for f in found + reach))
sys.exit(1 if found else 0)
PY
