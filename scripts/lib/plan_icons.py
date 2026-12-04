"""Plan icons: converts the status icons of Plan.md files to the set of conventions/status-icons.md.

The command line is scripts/plan-icons.sh. Standard library only.
"""
import os
import re
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from tasks import TasksRootError, task_folders  # noqa: E402

USAGE = 'usage: plan-icons.sh migrate <project-root> [--dry-run]'
TABLE_ICONS = {'⬜': '⚪', '\U0001f504': '\U0001f535', '\U0001f6ab': '⛔',
               '⊘': '⏭️'}
TABLE_RE = re.compile('[%s]|⏸(?!️)' % ''.join(TABLE_ICONS))


def _table_icon(m):
    return TABLE_ICONS.get(m.group(0), '⏸️')


def migrate_line(line):
    """The new line and the number of icons replaced in it."""
    if line.startswith('|'):
        return TABLE_RE.subn(_table_icon, line)
    if 'left by owner' in line:
        return line.replace('⊘', '⏭️'), line.count('⊘')
    return line, 0


def migrate_text(text):
    """The new text and the (old line, new line) pairs that changed. Line endings are kept."""
    out, changed = [], []
    for line in text.splitlines(keepends=True):
        new, n = migrate_line(line)
        out.append(new)
        if n:
            changed.append((line.rstrip('\r\n'), new.rstrip('\r\n')))
    return ''.join(out), changed


def plan_files(root):
    """Absolute paths: per task folder its Plan.md, then every *.step/Plan.md below it at any depth,
    sorted; nothing under a folder named _archive."""
    root = os.path.abspath(root)
    out = []
    for rel in task_folders(root):
        task = os.path.join(root, rel)
        found = []
        for here, dirs, files in os.walk(task):
            dirs[:] = [d for d in dirs if d != '_archive']
            if here != task and not here.endswith('.step'):
                continue
            if 'Plan.md' in files:
                found.append(os.path.join(here, 'Plan.md'))
        top = os.path.join(task, 'Plan.md')
        out.extend(([top] if top in found else []) + sorted(p for p in found if p != top))
    return out


def main(argv):
    args = argv[1:]
    dry = '--dry-run' in args
    rest = [a for a in args if a != '--dry-run']
    if len(rest) != 2 or rest[0] != 'migrate':
        print(USAGE, file=sys.stderr)
        return 1
    root = os.path.abspath(rest[1])
    try:
        files = plan_files(root)
    except TasksRootError as e:
        print(str(e), file=sys.stderr)
        return 1
    any_change = False
    for path in files:
        with open(path, encoding='utf-8', newline='') as fh:
            text = fh.read()
        new, changed = migrate_text(text)
        if not changed:
            continue
        any_change = True
        # the count of icons replaced, not of lines
        marks = sum(migrate_line(old)[1] for old, _ in changed)
        rel = os.path.relpath(path, root)
        if dry:
            print('would migrate %s: %d marks' % (rel, marks))
            for old, nw in changed:
                print('- ' + old)
                print('+ ' + nw)
        else:
            with open(path, 'w', encoding='utf-8', newline='') as fh:
                fh.write(new)
            print('migrated %s: %d marks' % (rel, marks))
    if not any_change:
        print('nothing to migrate')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
