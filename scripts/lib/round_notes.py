"""The mark a review-fix round leaves under each finding it did not fix, read from Plan.md.

The section is the first heading whose text ENDS with `Review fixes <n>`: after the number only
closing `**` or backticks, then optionally a `:` or a parenthetical, then the end of the heading -
`Review fixes 1`, `Phase R1 — Review fixes 1`, `R1. Review fixes 1 (P0)`, `R1 — **Review fixes 1**`,
`Phase R1 - Review fixes 1:`, but not `Review fixes 10` or `Review fixes 1.2` for round 1, nor a
prose heading such as `Notes: we deferred Review fixes 1 work` -, at any level, until the next
heading at that level or above. Under it an item is `- [ ] <id> — <title>` or `- [ ] <id>. <title>` (the separators of
review_findings), with the id shaped as a finding's, plain, in backticks or bold as a bold finding
line of review_findings is (`- [ ] **m1. Title**`, `- [ ] **m1** — Title`), after an optional
second list marker (`- [ ] - **m1 — Title**`) and optional heading marks, which a round agent
copies with the finding's heading from Review.md (`- [ ] #### m1. Title`); a ticked `- [x]` item is
skipped with its lines. Under an unticked item, up to the next item line or heading, two marks are
read, each on a line of its own, bare or as a list item (`- **Left:** done`):

- `**Left:** validation|done|owner`, the first one winning: where the finding is taken up next.
  Without it, or with a value that is none of the three, the finding is left to the owner; the
  unknown value is also a problem.
- `**Decisions:**` followed by list items, read as the `**Ways:**` of a finding are (the
  recommended one ending in `(recommended)`): the choices the owner is given. A list item that
  starts with `→` or `⏭️` - the orchestrator's `→ R2`, `→ Validation`, `⏭️ left by owner` - ends
  them. They belong to a
  finding left to the owner; under another `**Left:**` they are a problem and dropped.

Problems are (line, message), as review_findings.read returns them; a Plan.md without the section
is the problem `no section Review fixes <n>` at line 0. Given the ids of Review.md, an unticked item
whose first word, past any marks, is one of them but whose shape is none of the above is the problem
`finding item <id> not read: write it as "- [ ] <id>. <title>"`: without it the finding would read
as one the round did not leave. A check of **Verification:** that names a finding later in its text
is no problem.

An id may repeat among the items, as it may in Review.md: each item is its own note, in item order,
and its title is the text after the id and its separator. scripts/fix-choice.sh pairs the notes of an
id with the findings that share it.

Read by scripts/fix-choice.sh list --plan --round, for skills/orchestrator/SKILL.md → The fix choice.

validation_pending reads every `Review fixes <n>` section at once: whether any of them holds an
unticked item with a line `→ Validation` under it, bare or as a list item - a check the next
Validation owes, which no round without code may skip. Read by scripts/fix-choice.sh pending, for
the contract's `validation_pending`.
"""

import collections
import re

from review_findings import LABEL, _HEADING, _SEP, _bold, read_choices

Note = collections.namedtuple('Note', 'left decisions line title')

LEFT_VALUES = ('validation', 'done', 'owner')

_SECTION = re.compile(r'(?<!\w)Review fixes (\d+)(?:\*\*|`)*:?(?:\s*\([^()]*\))?:?\s*$')
_ITEM = re.compile(r'^\s*[-*+]\s+\[([ xX])\]')
_OPEN_ITEM = re.compile(r'^\s*[-*+]\s+\[ \]\s+(?:[-*+]\s+)?(?:#{1,6}\s+)?(.*)$')
_LEADING_ID = re.compile(r'^\W*(%s)(?!\w)' % LABEL)
_MARK_ITEM = re.compile(r'^[-*+]\s+(?=\*\*)')
_PLAIN_ID = re.compile(r'^(`?)(%s)\1%s' % (LABEL, _SEP))
_STOPS = ('\u2192', '\u23ed')
_TO_VALIDATION = re.compile(r'^\s*(?:[-*+]\s+)?\u2192\s*Validation\s*$')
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
            m = _SECTION.search(_plain(h.group(2)))
            if m and int(m.group(1)) == n:
                start, level = i + 1, len(h.group(1))
        elif len(h.group(1)) <= level:
            return start, i
    return (start, len(lines)) if start is not None else None


def _item(line):
    """(id, title) of an unticked item line, else None. The title is the text after the id and its
    separator, with bold and code marks removed."""
    m = _OPEN_ITEM.match(line)
    if not m:
        return None
    rest = m.group(1)
    if rest.startswith('**'):
        return _bold(rest)
    m = _PLAIN_ID.match(rest)
    return (m.group(2), _plain(rest[m.end():])) if m else None


def _unread_id(line, ids):
    """The finding id an unticked item opens with when its shape is not read, else None."""
    m = _OPEN_ITEM.match(line)
    hit = _LEADING_ID.match(m.group(1)) if m else None
    return hit.group(1) if hit and hit.group(1) in ids else None


def read(text, n, ids=()):
    """The notes of round n and the problems met on the way.

    Returns (notes, problems): notes maps each id to the list of Notes of its unticked items of the
    section, in item order, an id the items repeat having one Note per item (left, decisions as Way,
    line of the item, title); problems as (line, message), one per item. ids are the finding ids of
    Review.md, for the item that opens with one in a shape not read.
    """
    lines = text.splitlines()
    span = _section(lines, n)
    if span is None:
        return {}, [(0, 'no section Review fixes %d' % n)]
    start, end = span
    items = [i for i in range(start, end) if _ITEM.match(lines[i])]
    notes, problems = {}, []
    for k, i in enumerate(items):
        hit = _item(lines[i])
        if hit is None:
            unread = _unread_id(lines[i], ids)
            if unread:
                problems.append((i + 1, 'finding item %s not read: write it as "- [ ] %s. <title>"'
                                 % (unread, unread)))
            continue
        fid, title = hit
        stop = items[k + 1] if k + 1 < len(items) else end
        stop = next((j for j in range(i + 1, stop) if _HEADING.match(lines[j])), stop)
        body = lines[:stop]
        left, left_line, decisions, decisions_line = None, 0, [], 0
        for j in range(i + 1, stop):
            stripped = _MARK_ITEM.sub('', body[j].strip())
            if stripped.startswith(_LEFT) and left is None:
                left, left_line = stripped[len(_LEFT):].strip(), j + 1
            elif stripped == _DECISIONS and not decisions_line:
                decisions, _ = read_choices(body, j + 1, _STOPS)
                decisions_line = j + 1
        if left is None:
            left = 'owner'
        elif left not in LEFT_VALUES:
            problems.append((left_line, 'unknown **Left:** value: %s' % left))
            left = 'owner'
        if decisions_line and left != 'owner':
            problems.append((decisions_line, '**Decisions:** without **Left:** owner'))
            decisions = []
        notes.setdefault(fid, []).append(Note(left, decisions, i + 1, title))
    return notes, problems


def validation_pending(text):
    """True when an unticked item of any `Review fixes <n>` section carries a line `→ Validation`."""
    level, open_item = None, False
    for line in text.splitlines():
        h = _HEADING.match(line)
        if h:
            depth = len(h.group(1))
            if level is not None and depth <= level:
                level = None
            if level is None and _SECTION.search(_plain(h.group(2))):
                level = depth
            open_item = False
            continue
        if level is None:
            continue
        item = _ITEM.match(line)
        if item:
            open_item = item.group(1) == ' '
        elif open_item and _TO_VALIDATION.match(line):
            return True
    return False
