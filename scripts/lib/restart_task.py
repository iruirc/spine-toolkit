"""What a restart does to a task folder: archives the documents of the stages that run again, reads
the progress table of Plan.md and puts its phases back to waiting.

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
from round_notes import _plain  # noqa: E402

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

# The word a header calls its rows by, when they are phases.
HEADED_RE = re.compile(r'\b(?:%s|step)\b' % PHASE_WORD, re.IGNORECASE)

ROUND_RE = re.compile(r'R(\d+)')
# The opening of an ordinary phase's id cell: `2`, `2.3`, `2a`, `A1`, `2 Screen`. A longer prefix
# numbers criteria and risks: `AC1`.
PHASE_ID_RE = re.compile(r'(?!R\d)[A-Z]?\d+(?:\.\d+)*[a-z]?(?!\w)')
# The headings of a round's own section. Strict: `Review fixes <n>`, at most after a label naming
# the same round and before the closing forms of round_notes._SECTION. With the round's row in the
# table also titled, a colon or a dash and any text after that, and else the label alone, with the
# phase word: a bare `R1` may as well number a risk.
_ROUND_LABEL = r'(?:(?i:%s)\s+)?R(\d+)' % PHASE_WORD
_ROUND_SEP = r'\s*[.:)\u00b7\u2013\u2014-]'
_ROUND_HEAD = r'(?:%s%s\s*)?Review fixes (\d+)' % (_ROUND_LABEL, _ROUND_SEP)
_PARENTHETICAL = r'(?:\s*\([^()]*\))?'
OWN_ROUND_RE = re.compile(_ROUND_HEAD + r':?' + _PARENTHETICAL + r':?')
TITLED_ROUND_RE = re.compile(_ROUND_HEAD + _PARENTHETICAL + r'\s*[:\u2013\u2014-](?!\d).*')
LABEL_ROUND_RE = re.compile(r'(?i:%s)\s+R(\d+)(?:%s(?!\d).*)?' % (PHASE_WORD, _ROUND_SEP))
ITEM_RE = re.compile(r'^(\s*)(?:[-*+]|\d+[.)])\s+\[[ xX]\]')
TICK_RE = re.compile(r'^(\s*(?:[-*+]|\d+[.)])\s+)\[[xX]\]')
RAN_RE = re.compile(r'^\s*(?:[-*+]\s+)?`?ran:\s')
# The orchestrator's marks under a finding it has decided on: `→ R2`, `⏭️ left by owner`.
DECIDED_RE = re.compile('^\\s*(?:[-*+]\\s+)?(?:\u2192|\u23ed)')

# The mark of a task that has been through Done and is back in work.
REOPENED_RE = re.compile(r'^\[REOPENED\] = .*(?:\r?\n|\Z)', re.MULTILINE)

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
    name = titled.group(1) if titled else name
    # A round's row may give its title where its id stands.
    return Row(index, re.sub(r'^Review fixes (\d+)$', r'R\1', name), icon, status)


def _headed(table, status):
    """Whether the header of a table names its rows phases: one of its first two cells, that of
    the status not counted, has the word. Further right it says which phase a criterion is for."""
    if len(table) < 2 or not DELIMITER_RE.match(table[1][1]):
        return False
    cells = CELL_SPLIT_RE.split(table[0][1].strip().strip('|'))
    return any(HEADED_RE.search(c) for c in [c for i, c in enumerate(cells) if i != status][:2])


def _candidates(lines):
    """(rank, rows, line) of each table outside code blocks that has a row with a status cell,
    `line` being the index of its header."""
    for table in _tables(lines):
        rows = [row for row in (_row(index, line) for index, line in table) if row]
        if not rows:
            continue
        body = [(index, line) for index, line in table[1:] if not DELIMITER_RE.match(line)]
        ids = [row.id for row in rows]
        kind = (2 if any(map(PHASE_ID_RE.match, ids))
                else 0 if all(map(ROUND_RE.fullmatch, ids)) else 1)
        yield ((kind > 0 and _headed(table, rows[0].cell), kind,
                bool(body) and all(_row(index, line) for index, line in body)), rows, table[0][0])


def _choose(lines):
    """The rows of the progress table, the index of its header, and those of the other tables that
    have the id of an ordinary phase. A table whose header names its rows phases goes first, unless
    it holds nothing but R<n> rows. Then one with the id of an ordinary phase, then one with any
    id that is not a round's: a plan's risks are numbered R1 too, and may be marked `✅ covered`,
    but a table of nothing but R<n> rows is taken only when there is no other. Among equals it is
    the first whose every body row has a status cell, else the first."""
    found = list(_candidates(lines))
    if not found:
        return [], None, []
    best = max(found, key=lambda c: c[0])
    return best[1], best[2], [c[2] for c in found if c is not best and c[0][1] == 2]


def progress(lines):
    """The phase rows of the progress table."""
    return _choose(lines)[0]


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


def _done(task_dir):
    """(path of Done.md, its text), the text None when there is no such file."""
    path = os.path.join(task_dir, 'Done.md')
    if not os.path.isfile(path):
        return path, None
    with open(path, encoding='utf-8', errors='surrogateescape', newline='') as fh:
        return path, fh.read()


def reopened(task_dir):
    text = _done(task_dir)[1]
    return text is not None and bool(REOPENED_RE.search(text))


def mark_reopened(task_dir, on):
    """Puts the mark on, or takes it off; the ids of the phases that keep it on."""
    path, text = _done(task_dir)
    if text is None or bool(REOPENED_RE.search(text)) == on:
        return []
    if on:
        gap = '' if text.endswith('\n') or not text else '\n'
        text += '%s[REOPENED] = %s\n' % (gap, datetime.date.today().isoformat())
    else:
        plan, left = os.path.join(task_dir, 'Plan.md'), []
        if os.path.isfile(plan):
            with open(plan, encoding='utf-8', errors='surrogateescape') as fh:
                rows = progress(fh.read().split('\n'))
            left = [row.id for row in rows if row.icon[0] not in '✅⏭' and not ROUND_RE.fullmatch(row.id)]
        if left:
            return left
        text = REOPENED_RE.sub('', text)
    _replace(path, text)
    return []


def _headings(lines):
    """(index, level, text) of each heading outside code blocks, without bold and code marks."""
    for index, line, code in _prose(lines):
        h = None if code else _HEADING.match(line)
        if h:
            yield index, len(h.group(1)), _plain(h.group(2))


def _sections(lines, rows):
    """The detail sections after the progress table as (row, start, end, tier): first those of the
    phases, then those of the review-fix rounds, a section of a round with no R<n> row under a row
    of its own without a line.

    A heading names a phase by `Phase <id>` (tier 1), by `<id>` (tier 2) or by another word and
    the id (tier 3); a row's candidates are those of its best tier, less the ones inside a tier 1
    or 2 section of another phase while one outside remains. A round's sections are its own
    headings, tier 1: those with `Review fixes <n>`, else, for a round with a row, those with its
    label alone. A candidate inside another one of the same row is ignored."""
    headings = list(_headings(lines))
    # The empty string after the last newline belongs to no section.
    last = len(lines) - 1 if lines[-1] == '' else len(lines)
    spans = [(start, next((i for i, depth, _ in headings[k + 1:] if depth <= level), last), text)
             for k, (start, level, text) in enumerate(headings) if start > rows[-1].line]
    own, titled, labelled = {}, {}, {}
    for start, end, text in spans:
        for form, found_by in ((OWN_ROUND_RE, own), (TITLED_ROUND_RE, titled)):
            found = form.fullmatch(text)
            if found and found.group(1) in (None, found.group(2)):
                found_by.setdefault(int(found.group(2)), []).append((start, end, 1))
                break
        else:
            found = LABEL_ROUND_RE.fullmatch(text)
            if found and 'Review fixes' not in text:
                labelled.setdefault(int(found.group(1)), []).append((start, end, 1))

    def outermost(found):
        return [c for c in found if not any(o[0] < c[0] < o[1] for o in found)]

    candidates, rounds = {}, []
    for row in rows:
        number = ROUND_RE.fullmatch(row.id)
        if number:
            n = int(number.group(1))
            headed = sorted(own.get(n, []) + titled.get(n, [])) or labelled.get(n, [])
            rounds += [(row,) + c for c in outermost(headed)]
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
        candidates[row] = outermost([c for c in named if c[2] == best])

    claimed = {start for found in candidates.values() for start, _, _ in found}
    numbers = {int(m.group(1)) for m in (ROUND_RE.fullmatch(row.id) for row in rows) if m}
    rounds += [(Row(None, 'R%d' % n, '', None),) + c
               for n, found in own.items() if n not in numbers
               for c in outermost(found) if c[0] not in claimed]

    strong = [(row.id, start, end) for row, found in candidates.items()
              for start, end, tier in found if tier < 3]
    strong += [(row.id, start, end) for row, start, end, _ in rounds]
    phases = []
    for row, found in candidates.items():
        outside = [c for c in found
                   if not any(other != row.id and start < c[0] < end for other, start, end in strong)]
        phases += [(row,) + c for c in outside or found]
    return phases, rounds


def _owners(sections, claimers, skipped=frozenset()):
    """Line index to the row whose section it is in. An inner section takes its lines over from
    the one around it when its id extends that one's (`2.3` in `2`), or its heading is of the same
    tier or a stronger one - a weaker one is a step of that phase. In the section of a `skipped`
    row only a `Phase <id>` heading is strong enough. A row in `claimers` takes its own lines
    whatever is around."""
    owner, tiers = {}, {}
    for row, start, end, tier in sorted(sections, key=lambda s: (s[1], s[0] in claimers)):
        for i in range(start, end):
            around = owner.get(i)
            if (around is None or row in claimers or row.id.startswith(around.id + '.')
                    or tier <= (1 if around in skipped else tiers[i])):
                owner[i], tiers[i] = row, tier
    return owner


def _lines_of(sections):
    return {i for _, start, end, _ in sections for i in range(start, end)}


def _decided(lines, start, end):
    """The lines, among lines[start:end], of the items that carry a decision mark, their nested
    items included. A mark belongs to the nearest item above it that it is indented under, else
    to the nearest item above."""
    items, kept = [], set()
    fenced = {i for i, _, code in _prose(lines) if code}
    for i, line, code in _prose(lines):
        if not start <= i < end or code:
            continue
        item = ITEM_RE.match(line)
        if _HEADING.match(line):
            items = []
        elif item:
            items.append((i, len(item.group(1))))
        elif items and DECIDED_RE.match(line):
            depth = len(line) - len(line.lstrip())
            above = items[::-1]
            first, level = next((x for x in above if x[1] < depth),
                                next((x for x in above if x[1] <= depth), items[-1]))
            stop = end
            for j in range(first + 1, end):
                after = ITEM_RE.match(lines[j])
                if j not in fenced and (_HEADING.match(lines[j])
                                        or (after and len(after.group(1)) <= level)):
                    stop = j
                    break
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
    """Puts the phases of a plan, or the one named `phase`, back to waiting: the row goes to
    the waiting icon, the items of its section are unticked and their `ran:` lines dropped. Without
    `phase` a skipped phase stays, and the review-fix rounds leave the plan unless `keep_rounds`.
    Returns the numbers of rows reset, rounds removed and skipped rows left, and the notes on
    sections and rows a full reset could not pair."""
    with open(plan, encoding='utf-8', errors='surrogateescape', newline='') as fh:
        lines = fh.read().split('\n')
    rows, header, others = _choose(lines)
    if not rows:
        raise Refused('no progress table')
    phases, reviews = _sections(lines, rows)

    skipped, removed, gone, kept, notes = [], [], set(), set(), []
    if phase is None:
        rounds = [row for row in rows if ROUND_RE.fullmatch(row.id)]
        skipped = [row for row in rows if row not in rounds and row.icon.startswith('\u23ed')]
        targets = [row for row in rows if row not in rounds and row not in skipped]
        removed = [] if keep_rounds else rounds
        paired = {row for row, _, _, _ in phases + reviews}
        notes = ['phase %s is skipped and has no section' % row.id
                 for row in skipped if row not in paired]
        notes += ['round %s leaves the plan, no section Review fixes %s found' % (row.id, row.id[1:])
                  for row in removed if row not in paired]
        notes += ['the table at line %d has phase numbers and icons too, not reset: the phases are '
                  'those of the table at line %d' % (other + 1, header + 1) for other in others]
        owner = _owners(phases, set(skipped), set(skipped))
        in_skipped = _lines_of(s for s in phases if s[0] in skipped)
        # The lines of the rounds' sections, and among them those that are a phase's and stay.
        in_rounds, stay = set(), set()
        for row, start, end, _ in reviews:
            span = set(range(start, end))
            held = span & (in_skipped | _lines_of(s for s in phases if start <= s[1] < end))
            in_rounds |= span
            stay |= held
            where = 'section Review fixes %s at line %d' % (row.id[1:], start + 1)
            if row.line is None:
                notes.append('%s has no row in the table, %s'
                             % (where, 'kept' if keep_rounds else 'removed'))
            if held and not keep_rounds:
                names = sorted({owner[i].id for i in held if i in owner})
                notes.append('%s keeps the lines of phase %s' % (where, ', '.join(names)))
        in_rounds -= stay
        untouched = _lines_of(reviews) if keep_rounds else in_rounds
        editable = [i for i in range(len(lines))
                    if i not in untouched and owner.get(i) not in skipped]
        if not keep_rounds:
            gone = in_rounds
    else:
        found = [row for row in rows if row.id == phase]
        if not found:
            raise Refused('no phase %s in the progress table at line %d' % (phase, header + 1))
        if len(found) > 1:
            raise Refused('phase %s has rows at lines %s'
                          % (phase, ', '.join(str(row.line + 1) for row in found)))
        target = found[0]
        spans = [(start, end) for row, start, end, _ in phases + reviews if row == target]
        if not spans:
            raise Refused('no section for phase %s' % phase)
        if len(spans) > 1:
            raise Refused('phase %s has sections at lines %s'
                          % (phase, ', '.join(str(start + 1) for start, _ in spans)))
        targets = [target]
        start, end = spans[0]
        owner = _owners(phases + reviews, {target})
        editable = [i for i in range(start, end) if owner[i] == target]
        if ROUND_RE.fullmatch(target.id):
            phase_lines = _lines_of(s for s in phases if start <= s[1] < end)
            editable = [i for i in editable if i not in phase_lines]
            names = sorted({s[0].id for s in phases if start <= s[1] < end})
            if names:
                notes.append('section Review fixes %s at line %d keeps the lines of phase %s'
                             % (target.id[1:], start + 1, ', '.join(names)))
            kept = _decided(lines, start, end)

    dropped = {row.line for row in removed} | gone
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
    return len(targets), len(removed), len(skipped), notes


def main(argv):
    parser = argparse.ArgumentParser(prog='restart-task.sh', allow_abbrev=False)
    commands = parser.add_subparsers(dest='command', required=True)
    move = commands.add_parser('archive', allow_abbrev=False)
    move.add_argument('task_dir')
    move.add_argument('--profile', required=True, choices=sorted(STAGES))
    move.add_argument('--from', dest='start', required=True)
    for name in ('landed', 'reopen', 'close', 'reopened'):
        commands.add_parser(name, allow_abbrev=False).add_argument('task_dir')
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
        elif args.command == 'reopened':
            print('true' if reopened(task_dir) else 'false')
        elif args.command in ('reopen', 'close'):
            for phase in mark_reopened(task_dir, args.command == 'reopen'):
                print(phase)
        else:
            for path in archive(task_dir, args.profile, args.start):
                print(path)
    except (OSError, Refused) as err:
        print('%s: %s' % (parser.prog, err), file=sys.stderr)
        return 2
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
