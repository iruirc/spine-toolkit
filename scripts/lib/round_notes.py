"""The mark a review-fix round leaves under each finding it did not fix, read from Plan.md.

The section is the heading whose text is `Review fixes <n>`, at any level, until the next heading at
that level or above. Under it an item is `- [ ] <id> — <title>` or `- [ ] <id>. <title>` (the
separators of review_findings), with the id shaped as a finding's; a ticked `- [x]` item is skipped
with its lines. Under an unticked item, up to the next item line or heading, two marks are read:

- `**Left:** validation|done|owner`, the first one winning: where the finding is taken up next.
  Without it, or with a value that is none of the three, the finding is left to the owner; the
  unknown value is also a problem.
- `**Decisions:**` followed by list items, read as the `**Ways:**` of a finding are (the
  recommended one ending in `(recommended)`): the choices the owner is given. They belong to a
  finding left to the owner; under another `**Left:**` they are a problem and dropped.

Problems are (line, message), as review_findings.read returns them; a Plan.md without the section
is the problem `no section Review fixes <n>` at line 0.

Read by scripts/fix-choice.sh list --plan --round, for skills/orchestrator/SKILL.md → The fix choice.
"""

import collections
import re

from review_findings import LABEL, _HEADING, _SEP, read_choices

Note = collections.namedtuple('Note', 'left decisions line')

LEFT_VALUES = ('validation', 'done', 'owner')

_SECTION = re.compile(r'^Review fixes (\d+)$')
_ITEM = re.compile(r'^\s*[-*+]\s+\[([ xX])\]')
_OPEN_ITEM = re.compile(r'^\s*[-*+]\s+\[ \]\s+(%s)%s' % (LABEL, _SEP))
_LEFT = '**Left:**'
_DECISIONS = '**Decisions:**'


def _plain(text):
    return text.replace('**', '').replace('`', '').strip()


def _section(lines, n):
    """(first line index, end index) of the lines of section `Review fixes <n>`, else None."""
    start = level = None
    for i, line in enumerate(lines):
        h = _HEADING.match(line)
        if not h:
            continue
        if start is None:
            m = _SECTION.match(_plain(h.group(2)))
            if m and int(m.group(1)) == n:
                start, level = i + 1, len(h.group(1))
        elif len(h.group(1)) <= level:
            return start, i
    return (start, len(lines)) if start is not None else None


def read(text, n):
    """The notes of round n and the problems met on the way.

    Returns (notes, problems): notes maps the id of each unticked item of the section to a Note
    (left, decisions as Way, line of the item); problems as (line, message).
    """
    lines = text.splitlines()
    span = _section(lines, n)
    if span is None:
        return {}, [(0, 'no section Review fixes %d' % n)]
    start, end = span
    items = [i for i in range(start, end) if _ITEM.match(lines[i])]
    notes, problems = {}, []
    for k, i in enumerate(items):
        m = _OPEN_ITEM.match(lines[i])
        if not m or m.group(1) in notes:
            continue
        stop = items[k + 1] if k + 1 < len(items) else end
        stop = next((j for j in range(i + 1, stop) if _HEADING.match(lines[j])), stop)
        body = lines[:stop]
        left, left_line, decisions, decisions_line = None, 0, [], 0
        for j in range(i + 1, stop):
            stripped = body[j].strip()
            if stripped.startswith(_LEFT) and left is None:
                left, left_line = stripped[len(_LEFT):].strip(), j + 1
            elif stripped == _DECISIONS and not decisions_line:
                decisions, _ = read_choices(body, j + 1)
                decisions_line = j + 1
        if left is None:
            left = 'owner'
        elif left not in LEFT_VALUES:
            problems.append((left_line, 'unknown **Left:** value: %s' % left))
            left = 'owner'
        if decisions_line and left != 'owner':
            problems.append((decisions_line, '**Decisions:** without **Left:** owner'))
            decisions = []
        notes[m.group(1)] = Note(left, decisions, i + 1)
    return notes, problems
