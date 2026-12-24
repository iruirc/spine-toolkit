"""What a restart does to a task folder: archives the documents of the stages that run again, reads
the progress table of Plan.md and puts its phases back to do.

The command line is scripts/restart-task.sh. Standard library only.
"""
import argparse
import collections
import datetime
import os
import re
import shutil
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from review_findings import _HEADING  # noqa: E402
from round_notes import _SECTION, _plain  # noqa: E402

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
DELIMITER_RE = re.compile(r'^[\s|:-]+$')
# A list checkbox a status cell may open with.
BOX_RE = re.compile(r'^(?:[-*+]\s+)?\[[ xX]\]\s*')
# `Phase`, or its Russian form, before an id.
PHASE_WORD = r'(?:phase|\u0444\u0430\u0437\u0430)'
# A cell that holds a phase's title after its id: `1: Setup`, `2. Capture`, `3 - Reshape`.
TITLED_RE = re.compile(r'([A-Za-z]{0,3}\d+(?:\.\d+)*)(?:[:.)]\s+|\s+[-\u2013\u2014]\s+)\S.*')

ROUND_RE = re.compile(r'R(\d+)')
ITEM_RE = re.compile(r'^(\s*)(?:[-*+]|\d+[.)])\s+\[[ xX]\]')
TICK_RE = re.compile(r'^(\s*(?:[-*+]|\d+[.)])\s+)\[[xX]\]')
RAN_RE = re.compile(r'^\s*(?:[-*+]\s+)?`?ran:\s')
# The orchestrator's marks under a finding it has decided on: `→ R2`, `⏭️ left by owner`.
DECIDED_RE = re.compile('^\\s*(?:[-*+]\\s+)?(?:\u2192|\u23ed)')

# line: the index of the row in the lines given to progress(); cell: that of its status cell
Row = collections.namedtuple('Row', 'line id icon cell')


class Refused(Exception):
    """A plan reset cannot act on."""


def _prose(lines):
    """(index, line, code) for each line; code is true in a fenced block and on its fences."""
    fence = None
    for index, line in enumerate(lines):
        mark = FENCE_RE.match(line)
        yield index, line, bool(fence or mark)
        if mark:
            run = mark.group(1)
            if fence is None:
                fence = run
            elif run.startswith(fence) and not line.strip().lstrip(fence[0]):
                fence = None


def _tables(lines):
    """Each table outside fenced code blocks, as (index, line) pairs."""
    table = []
    for index, line, code in _prose(lines):
        if not code and line.lstrip().startswith('|'):
            table.append((index, line))
        elif table:
            yield table
            table = []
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
    cells = [re.sub('([\u2705\u26aa])\ufe0f', r'\1', c.replace('**', '').replace('`', '').strip())
             for c in CELL_SPLIT_RE.split(line.strip().strip('|'))]
    bare = [BOX_RE.sub('', c) for c in cells]
    found = [(i, icon) for i, icon in enumerate(map(_leading_icon, bare)) if icon]
    if not found:
        return None
    status, icon = next((f for f in found if bare[f[0]] == f[1]), found[0])
    name = next((c for i, c in enumerate(cells)
                 if i != status and not ICON_RE.fullmatch(bare[i]) and not BOX_RE.fullmatch(c)), '')
    name = re.sub(r'^%s\s+' % PHASE_WORD, '', name, flags=re.IGNORECASE)
    titled = TITLED_RE.fullmatch(name)
    return Row(index, titled.group(1) if titled else name, icon, status)


def progress(lines):
    """The phase rows of the progress table: the first table outside code blocks whose every body
    row has a status cell, else the first that has a row with one."""
    fallback = []
    for table in _tables(lines):
        rows = [row for row in (_row(index, line) for index, line in table) if row]
        if not rows:
            continue
        body = [(index, line) for index, line in table[1:] if not DELIMITER_RE.match(line)]
        if body and all(_row(index, line) for index, line in body):
            return rows
        fallback = fallback or rows
    return fallback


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


def _headings(lines):
    """(index, level, text) of each heading outside code blocks, without bold and code marks."""
    for index, line, code in _prose(lines):
        h = None if code else _HEADING.match(line)
        if h:
            yield index, len(h.group(1)), _plain(h.group(2))


def _sections(lines, rows):
    """The candidate detail sections of the rows, after the progress table, as (row, start, end,
    tier), and the Review fixes sections no R<n> row stands for, in the same shape.

    A heading names a phase by `Phase <id>` (tier 1), by `<id>` (tier 2) or by another word and
    the id (tier 3); a row's candidates are those of its best tier, less the ones inside a tier 1
    or 2 section of another phase while one outside remains. A round's section is its
    `Review fixes <n>` heading, tier 1."""
    headings = list(_headings(lines))
    # The empty string after the last newline belongs to no section.
    last = len(lines) - 1 if lines[-1] == '' else len(lines)
    spans = [(start, next((i for i, depth, _ in headings[k + 1:] if depth <= level), last), text)
             for k, (start, level, text) in enumerate(headings) if start > rows[-1].line]
    reviews = {}
    for start, end, text in spans:
        found = _SECTION.search(text)
        if found:
            reviews.setdefault(int(found.group(1)), []).append((start, end))

    candidates = {}
    for row in rows:
        number = ROUND_RE.fullmatch(row.id)
        if number:
            candidates[row] = [(start, end, 1) for start, end
                               in reviews.get(int(number.group(1)), [])[:1]]
            continue
        tail = re.escape(row.id) + r'(?!\w|\.\d)'
        forms = [re.compile(r'(?i:%s)\s+%s' % (PHASE_WORD, tail)), re.compile(tail),
                 re.compile(r'[^\W\d_]+\s+' + tail)]
        named = []
        for start, end, text in spans if row.id else []:
            tier = next((n for n, form in enumerate(forms, 1) if form.match(text)), None)
            if tier:
                named.append((start, end, tier))
        best = min((tier for _, _, tier in named), default=0)
        candidates[row] = [c for c in named if c[2] == best]

    strong = [(row.id, start, end) for row, found in candidates.items()
              for start, end, tier in found if tier < 3]
    sections = []
    for row, found in candidates.items():
        outside = [c for c in found
                   if not any(other != row.id and start < c[0] < end for other, start, end in strong)]
        sections += [(row,) + c for c in outside or found]

    claimed = {start for _, start, _, _ in sections}
    numbers = {int(m.group(1)) for m in (ROUND_RE.fullmatch(row.id) for row in rows) if m}
    orphans = [(Row(None, 'R%d' % n, '', None), start, end, 1)
               for n, found in reviews.items() if n not in numbers
               for start, end in found if start not in claimed]
    return sections, orphans


def _owners(sections, claimers):
    """Line index to the row whose section it is in. An inner section takes its lines over from
    the one around it when its heading is of the same tier or a stronger one - a weaker one is a
    step of that phase - and a row in `claimers` takes its own whatever is around."""
    owner, tiers = {}, {}
    for row, start, end, tier in sorted(sections, key=lambda s: (s[1], s[0] in claimers)):
        for i in range(start, end):
            if row in claimers or i not in owner or tier <= tiers[i]:
                owner[i], tiers[i] = row, tier
    return owner


def _decided(lines, start, end):
    """The lines, among lines[start:end], of the items that carry a decision mark, their nested
    items included. A mark belongs to the nearest item above it that it is indented under, else
    to the nearest item above."""
    items, stops, kept = [], [], set()
    for i, line, code in _prose(lines):
        if not start <= i < end or code:
            continue
        item = ITEM_RE.match(line)
        if _HEADING.match(line):
            stops.append(i)
            items = []
        elif item:
            items.append((i, len(item.group(1))))
        elif items and DECIDED_RE.match(line):
            depth = len(line) - len(line.lstrip())
            above = items[::-1]
            first, level = next((x for x in above if x[1] < depth),
                                next((x for x in above if x[1] <= depth), items[-1]))
            stop = next((j for j in range(first + 1, end)
                         if _HEADING.match(lines[j])
                         or (ITEM_RE.match(lines[j]) and len(ITEM_RE.match(lines[j]).group(1)) <= level)),
                        end)
            kept.update(range(first, stop))
    return kept


def _to_do(line, row):
    """The table line of `row` with its whole status cell replaced by the waiting icon."""
    cells = CELL_SPLIT_RE.split(line)
    bare = line.strip()
    i = row.cell + len(bare) - len(bare.lstrip('|'))
    cell = cells[i]
    head = cell[:len(cell) - len(cell.lstrip())]
    box = BOX_RE.match(cell.replace('**', '').replace('`', '').strip())
    mark = re.sub(r'\[.\]\s*$', '[ ] ', box.group(0)) if box else ''
    cells[i] = head + mark + '\u26aa' + cell[len(cell.rstrip()):]
    return '|'.join(cells)


def _replace(path, text):
    path = os.path.realpath(path)
    handle, temporary = tempfile.mkstemp(dir=os.path.dirname(path), suffix='.tmp')
    try:
        with open(handle, 'w', encoding='utf-8', errors='surrogateescape', newline='') as fh:
            fh.write(text)
        shutil.copymode(path, temporary)
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.remove(temporary)


def reset(plan, phase=None, keep_rounds=False, dry_run=False):
    """Puts the phases of a plan, or the one named `phase`, back to do: the row goes to the waiting
    icon, the items of its section are unticked and their `ran:` lines dropped. Without `phase` a
    skipped phase stays, and the review-fix rounds leave the plan unless `keep_rounds`.
    Returns the numbers of rows reset, rounds removed and skipped rows left, and the notes on
    sections and rows a full reset could not pair."""
    with open(plan, encoding='utf-8', errors='surrogateescape', newline='') as fh:
        lines = fh.read().split('\n')
    rows = progress(lines)
    if not rows:
        raise Refused('no progress table')
    sections, orphans = _sections(lines, rows)

    rounds, skipped, removed, kept, notes = [], [], [], set(), []
    if phase is None:
        rounds = [row for row in rows if ROUND_RE.fullmatch(row.id)]
        skipped = [row for row in rows if row not in rounds and row.icon.startswith('\u23ed')]
        targets = [row for row in rows if row not in rounds and row not in skipped]
        strays = [row for row, _, _, _ in orphans]
        removed = [] if keep_rounds else rounds
        paired = {row for row, _, _, _ in sections}
        notes = ['phase %s is skipped and has no section' % row.id
                 for row in skipped if row not in paired]
        notes += ['round %s leaves the plan, no section Review fixes %s found' % (row.id, row.id[1:])
                  for row in removed if row not in paired]
        notes += ['section Review fixes %s at line %d has no row in the table, %s'
                  % (row.id[1:], start + 1, 'kept' if keep_rounds else 'removed')
                  for row, start, _, _ in orphans]
        owner = _owners(sections + orphans, set(skipped + rounds + strays))
        left_alone = set(skipped + rounds + strays)
        editable = [i for i in range(len(lines)) if owner.get(i) not in left_alone]
        if not keep_rounds:
            removed = removed + strays
    else:
        found = [row for row in rows if row.id == phase]
        if not found:
            raise Refused('no phase %s in the progress table' % phase)
        if len(found) > 1:
            raise Refused('phase %s has rows at lines %s'
                          % (phase, ', '.join(str(row.line + 1) for row in found)))
        target = found[0]
        spans = [(start, end) for row, start, end, _ in sections if row == target]
        if not spans:
            raise Refused('no section for phase %s' % phase)
        if len(spans) > 1:
            raise Refused('phase %s has sections at lines %s'
                          % (phase, ', '.join(str(start + 1) for start, _ in spans)))
        targets = [target]
        owner = _owners(sections, {target})
        editable = [i for i in range(*spans[0]) if owner[i] == target]
        if ROUND_RE.fullmatch(target.id):
            kept = _decided(lines, *spans[0])

    dropped = {row.line for row in removed if row.line is not None}
    dropped.update(i for i, row in owner.items() if row in removed)
    code = {i for i, _, fenced in _prose(lines) if fenced}
    result = list(lines)
    for i in editable:
        if i in code or i in kept:
            continue
        if RAN_RE.match(lines[i]):
            dropped.add(i)
        else:
            result[i] = TICK_RE.sub(r'\1[ ]', lines[i])
    for row in targets:
        result[row.line] = _to_do(lines[row.line], row)
    if not dry_run:
        _replace(plan, '\n'.join(line for i, line in enumerate(result) if i not in dropped))
    return len(targets), sum(row.line is not None for row in removed), len(skipped), notes


def main(argv):
    parser = argparse.ArgumentParser(prog='restart-task.sh', allow_abbrev=False)
    commands = parser.add_subparsers(dest='command', required=True)
    move = commands.add_parser('archive', allow_abbrev=False)
    move.add_argument('task_dir')
    move.add_argument('--profile', required=True, choices=sorted(STAGES))
    move.add_argument('--from', dest='start', required=True)
    commands.add_parser('landed', allow_abbrev=False).add_argument('task_dir')
    again = commands.add_parser('reset', allow_abbrev=False)
    again.add_argument('plan')
    which = again.add_mutually_exclusive_group()
    which.add_argument('--phase')
    which.add_argument('--keep-rounds', action='store_true')
    again.add_argument('--dry-run', action='store_true')
    args = parser.parse_args(argv[1:])
    if args.command != 'reset':
        task_dir = os.path.abspath(args.task_dir)
        if not os.path.isdir(task_dir):
            parser.error('no such task folder: %s' % args.task_dir)
        if args.command == 'archive' and args.start not in STAGES[args.profile]:
            parser.error('%s has no stage %s' % (args.profile, args.start))
    try:
        if args.command == 'reset':
            phases, rounds, skipped, notes = reset(args.plan, args.phase, args.keep_rounds,
                                                   args.dry_run)
            for note in notes:
                print('%s: %s' % (parser.prog, note), file=sys.stderr)
            print('phases=%d rounds=%d skipped=%d' % (phases, rounds, skipped))
        elif args.command == 'landed':
            print('true' if landed(task_dir) else 'false')
        else:
            for path in archive(task_dir, args.profile, args.start):
                print(path)
    except (OSError, Refused) as err:
        print('%s: %s' % (parser.prog, err), file=sys.stderr)
        return 2
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
