"""What a restart does to a task folder: archives the documents of the stages that run again, and
reads the progress table of Plan.md.

The command line is scripts/restart-task.sh. Standard library only.
"""
import argparse
import collections
import datetime
import os
import re
import shutil
import sys

_TAIL = ('Validation', 'Review', 'Done')
# Each list is ORDER of workflows/profile-<p>.js.
STAGES = {
    'FEATURE': ('Research', 'Plan', 'Execute') + _TAIL,
    'BUG': ('Reproduce', 'Diagnose', 'Plan', 'Fix') + _TAIL,
    'REFACTOR': ('Analyze', 'Plan', 'Refactor') + _TAIL,
    'TEST': ('Analyze', 'Plan', 'Write') + _TAIL,
    'EPIC': ('Research', 'Plan', 'Execute', 'Acceptance', 'Done'),
    'QUICK': ('Edit',) + _TAIL,
    'REVIEW': ('Review',),
    'RESEARCH': ('Research', 'Review', 'Done'),
}
DOCUMENTS = {
    'Reproduce': 'Reproduce', 'Diagnose': 'Research', 'Research': 'Research', 'Analyze': 'Research',
    'Plan': 'Plan', 'Edit': 'Plan', 'Validation': 'Validation', 'Acceptance': 'Validation',
    'Review': 'Review', 'Done': 'Done',
}
# Stages that work through the phases of Plan.md and leave no document of their own.
CODE_STAGES = ('Execute', 'Fix', 'Refactor', 'Write')

ICON_RE = re.compile('(?:⚪|\U0001f535|✅|⏸️?|⛔|⏭️?)')
FENCE_RE = re.compile(r'^\s*(`{3,}|~{3,})')
CELL_SPLIT_RE = re.compile(r'(?<!\\)\|')

# line: the index of the row in the lines given to progress()
Row = collections.namedtuple('Row', 'line id icon')


def _tables(lines):
    """Each table outside fenced code blocks, as (index, line) pairs."""
    table, fence = [], None
    for index, line in enumerate(lines):
        mark = FENCE_RE.match(line)
        if fence is None and not mark and line.lstrip().startswith('|'):
            table.append((index, line))
            continue
        if table:
            yield table
            table = []
        if mark:
            run = mark.group(1)
            if fence is None:
                fence = run
            elif run.startswith(fence) and not line.strip().lstrip(fence[0]):
                fence = None
    if table:
        yield table


def _leading_icon(cell):
    """The phase icon a cell starts with, alone or followed by whitespace; None otherwise."""
    m = ICON_RE.match(cell)
    if m and (m.end() == len(cell) or cell[m.end()].isspace()):
        return m.group(0)
    return None


def _row(index, line):
    """The Row of a table line, or None when no cell of it gives a status. The status cell is a
    cell that is a phase icon alone, else the first that starts with one and goes on with words."""
    cells = [c.replace('**', '').replace('`', '').strip()
             for c in CELL_SPLIT_RE.split(line.strip().strip('|'))]
    found = [(i, icon) for i, icon in enumerate(map(_leading_icon, cells)) if icon]
    if not found:
        return None
    status, icon = next((f for f in found if cells[f[0]] == f[1]), found[0])
    name = next((c for i, c in enumerate(cells) if i != status and not ICON_RE.fullmatch(c)), '')
    return Row(index, re.sub(r'^Phase\s+', '', name), icon)


def progress(lines):
    """The phase rows of the first table outside code blocks that has a row with a status cell."""
    for table in _tables(lines):
        rows = [row for row in (_row(index, line) for index, line in table) if row]
        if rows:
            return rows
    return []


def _free_path(folder, name, stamp):
    path, n = os.path.join(folder, '%s-%s.md' % (name, stamp)), 1
    while os.path.lexists(path):
        n += 1
        path = os.path.join(folder, '%s-%s-%d.md' % (name, stamp, n))
    return path


def archive(task_dir, profile, start):
    """Archives the documents of the stages from `start` on; yields each new path once its file
    is there, so that an error midway leaves the caller the list of what did move."""
    stages = STAGES[profile][STAGES[profile].index(start):]
    names = []
    for stage in reversed(stages):
        name = DOCUMENTS.get(stage)
        if name and name not in names:
            names.append(name)
    # From a code stage the plan stays in place: the phases are read from it.
    copied = 'Plan' if start in CODE_STAGES else None
    if copied:
        names.append(copied)
    folder = os.path.join(task_dir, '_archive')
    stamp = datetime.datetime.now().strftime('%Y-%m-%dT%H%M%S')
    moves = [(name, os.path.join(task_dir, name + '.md'), _free_path(folder, name, stamp))
             for name in names if os.path.isfile(os.path.join(task_dir, name + '.md'))]
    if moves:
        os.makedirs(folder, exist_ok=True)
    for name, source, target in moves:
        if name == copied:
            shutil.copyfile(source, target)
        else:
            os.rename(source, target)
        yield target


def landed(task_dir):
    """Whether Plan.md or an archived plan has a done phase."""
    plans = [os.path.join(task_dir, 'Plan.md')]
    folder = os.path.join(task_dir, '_archive')
    if os.path.isdir(folder):
        plans += [os.path.join(folder, f) for f in os.listdir(folder)
                  if f.startswith('Plan-') and f.endswith('.md')]
    for path in plans:
        if os.path.isfile(path):
            with open(path, encoding='utf-8', errors='replace') as fh:
                if any(row.icon == '✅' for row in progress(fh.read().split('\n'))):
                    return True
    return False


def main(argv):
    parser = argparse.ArgumentParser(prog='restart-task.sh', allow_abbrev=False)
    commands = parser.add_subparsers(dest='command', required=True)
    move = commands.add_parser('archive', allow_abbrev=False)
    move.add_argument('task_dir')
    move.add_argument('--profile', required=True, choices=sorted(STAGES))
    move.add_argument('--from', dest='start', required=True)
    commands.add_parser('landed', allow_abbrev=False).add_argument('task_dir')
    args = parser.parse_args(argv[1:])
    task_dir = os.path.abspath(args.task_dir)
    if not os.path.isdir(task_dir):
        parser.error('no such task folder: %s' % args.task_dir)
    if args.command == 'archive' and args.start not in STAGES[args.profile]:
        parser.error('%s has no stage %s' % (args.profile, args.start))
    try:
        if args.command == 'landed':
            print('true' if landed(task_dir) else 'false')
        else:
            for path in archive(task_dir, args.profile, args.start):
                print(path)
    except OSError as err:
        print('%s: %s' % (parser.prog, err), file=sys.stderr)
        return 2
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
