#!/usr/bin/env bash
set -euo pipefail

# Checks the three anchors of every epic step's Task.md that has not started yet.
# A step's Task.md holds the what-and-why layer under ### Expected behaviour, ### Questions for
# Research and ### Acceptance, inside ## 3. [Task] (skills/task-documents/SKILL.md). Each must be
# there and carry text; where one does not apply, the text is a dash and the reason.
# Length is not measured: conventions/task-scale.md, Length is not measured.
#
# Usage: scripts/lint-step-anchors.sh <task-dir> [<task-dir> ...]
# Exit:  0 no finding, 1 a finding, 2 usage or a path that is not a directory.
#
# Every .step/ folder below each directory is checked, _archive/ excepted: it holds the copies the
# orchestrator took before overwriting an artifact. A step whose [STATUS] is set to anything but
# PENDING or TODO already ran, and its Task.md is the record of that rather than a target to fix.
# No setting changes what this script checks, so it reads no config.

USAGE="usage: $0 <task-dir> [<task-dir> ...]"
[ "$#" -ge 1 ] || { echo "$USAGE" >&2; exit 2; }
for a in "$@"; do
  case "$a" in -*) echo "$USAGE" >&2; exit 2 ;; esac
  [ -d "$a" ] || { echo "not a directory: $a" >&2; exit 2; }
done

python3 - "$@" <<'PY'
import os, re, sys

ANCHORS = ['### Expected behaviour', '### Questions for Research', '### Acceptance']
violations = []


def field(path, name):
    """A bracketed Task.md field, anchored at column 0: every task file ships the same fields
    commented out as documentation, and those are not values."""
    try:
        with open(path, encoding='utf-8') as fh:
            for line in fh:
                m = re.match(r'^\[%s\]\s*=\s*\[?([A-Za-z_]+)' % name, line)
                if m:
                    return m.group(1).strip().upper()
    except OSError:
        pass
    return None


def check_step(step_dir):
    task_md = os.path.join(step_dir, 'Task.md')
    if not os.path.isfile(task_md):
        return
    status = field(task_md, 'STATUS')
    if status and status not in ('PENDING', 'TODO'):
        return
    try:
        with open(task_md, encoding='utf-8') as fh:
            lines = [l.rstrip('\n') for l in fh]
    except OSError:
        print('%s: unreadable, skipping' % task_md, file=sys.stderr)
        return
    # Anchors count only inside ## 3. [Task]: the same heading elsewhere in the file is prose,
    # not the section the anchors belong to.
    section = []
    if '## 3. [Task]' in lines:
        start = lines.index('## 3. [Task]') + 1
        end = next((i for i in range(start, len(lines)) if lines[i].startswith('## ')), len(lines))
        section = lines[start:end]
    for anchor in ANCHORS:
        if anchor not in section:
            violations.append('%s: anchor "%s" missing' % (task_md, anchor))
            continue
        body = []
        for l in section[section.index(anchor) + 1:]:
            if l.startswith('## ') or l.startswith('### '):
                break
            if l.strip():
                body.append(l.strip())
        if not body:
            violations.append('%s: anchor "%s" has no text' % (task_md, anchor))
        elif len(body) == 1 and re.fullmatch(r'[-–—]+', body[0]):
            violations.append('%s: anchor "%s" is a bare dash, give the reason' % (task_md, anchor))


def walk(root):
    if os.path.basename(os.path.normpath(root)).endswith('.step'):
        check_step(root)
    for entry in sorted(os.listdir(root)):
        if entry == '_archive':
            continue
        sub = os.path.join(root, entry)
        if os.path.isdir(sub) and entry.endswith('.step'):
            walk(sub)


for arg in sys.argv[1:]:
    walk(arg)

for v in violations:
    print(v)

if violations:
    print()
    print('step anchors failed: %d finding(s)' % len(violations))
    sys.exit(1)

print('step anchors passed')
PY
