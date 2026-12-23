"""The findings of a Review.md, read by their ids.

A finding lives under a heading `Findings` or `For Done`, at any level, until the next heading of
that level or above, and opens with its id: a bold line - `**M1. Title**`, `**M1 — Title**`,
`**M1: Title**`, after an optional list marker - or a heading below it - `### M1. Title` or
`### Title (M1)`. An id has the shape of a label
of lint-artifact-readability.sh: one or two capitals or one small letter, then one or two digits.
Case is part of it, so M1 and m1 are two findings. A heading with an id may also stand at the level
of the Findings heading itself. A short bold label - `**Impact:**`, `**Regression.**`,
`**Verdict: ok**`, three words at most before its colon or period - is part of a finding, not one;
a bold line of three words at most with nothing after it (`**Minor**`) stands for a heading. The
separator after an id is a period, a colon, a dash or a middle dot.

A finding whose recommendation leaves a choice between ways carries a line `**Ways:**`, then each
way as a list item, the recommended one ending in `(recommended)`; the items may be indented under a
list-form finding, and the first line that is not one of them, a blank line included, ends them. A `**Ways:**` before any finding is not read.

A finding whose recommendation names a change that waits for a condition carries a line
`**Not now:** <what and when>`, indented under a list-form finding or not. A finding's not_now is the
text after its first such label, stripped, '' for an empty one, None without one; not_now_count
counts its labels. A `**Not now:**` before any finding is not read.

A finding whose recommendation names no change carries a line `**Leave as is:** <why>`, read as a
`**Not now:**` line is. as_is and as_is_count are its text and its count, the way not_now and
not_now_count are.

A finding's severity is the innermost group it stands in, as written, None outside one: a heading, or a
bold line standing for one, that opens with a severity word (Critical, Major, Minor and the like). A
heading of the group's level or above ends it, a deeper one does not; any heading or bold group line
ends a group a bold line opened. section stays the last heading alone.

Read by scripts/fix-choice.sh and scripts/lint-artifact-readability.sh.
"""

import collections
import re

LABEL = r'(?:[A-Z]{1,2}|[a-z])\d{1,2}'

Finding = collections.namedtuple(
    'Finding', 'id section title line ways ways_line not_now not_now_count as_is as_is_count severity')
Way = collections.namedtuple('Way', 'text recommended line')

_SEP = r'\s*(?:[.:]|—|-|\u00b7)\s+'
_LIST = re.compile(r'^(?:[-*+]|\d+[.)])\s+')
_FENCE = re.compile(r'^\s*(```|~~~)')
_HEADING = re.compile(r'^(#{1,6})\s+(.*?)\s*#*\s*$')
_BOLD_ID = re.compile(r'^\*\*(`?)(%s)\1(\*\*)?%s(.*)$' % (LABEL, _SEP))
_HEAD_LEAD = re.compile(r'^(`?)(%s)\1%s(.+)$' % (LABEL, _SEP))
_HEAD_TAIL = re.compile(r'^(.+?)\s*\((`?)(%s)\2\)$' % LABEL)
_BOLD_LABEL = re.compile(r'^\*\*[^*\n]{1,40}:\*\*')
_BOLD_SPAN = re.compile(r'^\*\*([^*\n]+)\*\*(.?)')
_WAYS = '**Ways:**'
_NOT_NOW = '**Not now:**'
_AS_IS = '**Leave as is:**'
_WAY_ITEM = re.compile(r'^[-*+]\s+(.*)$')
_RECOMMENDED = '(recommended)'
LABEL_MAX_WORDS = 3
_SEVERITY = re.compile(r'(?:critical|blocker|high|major|medium|minor|low|suggestions?|nits?)\b', re.IGNORECASE)
# A bold line that opens a group: nothing after it but a colon.
_BOLD_GROUP = re.compile(r'^\*\*([^*\n]+?)(:?)\*\*\s*(:?)\s*$')
_BOLD_LEVEL = 7      # below every heading, so any heading ends a group a bold line opened
_SECTIONS = {'findings': None, 'for done': 'For Done'}


def _plain(text):
    return text.replace('**', '').replace('`', '').strip()


def _bold(line):
    """(id, title) of a bold finding line, else None."""
    m = _BOLD_ID.match(line)
    if not m:
        return None
    rest = m.group(4)
    title = rest if m.group(3) else rest.split('**', 1)[0]
    return m.group(2), _plain(title)


def _heading(text):
    """(id, title) of a heading that is a finding, else None."""
    text = _plain(text)
    m = _HEAD_LEAD.match(text)
    if m:
        return m.group(2), m.group(3).strip()
    m = _HEAD_TAIL.match(text)
    if m:
        return m.group(3), m.group(1).strip()
    return None


def _label(body):
    """True when a bold line opens with a short label rather than a finding."""
    if _BOLD_LABEL.match(body):
        return True
    m = _BOLD_SPAN.match(body)
    if not m:
        return False
    span = m.group(1).strip()
    if body[m.end(1) + 2:].strip() == '':
        return len(span.split()) <= LABEL_MAX_WORDS
    if not (span.endswith(('.', ':')) or ':' in span or m.group(2) == ':'):
        return False
    head = span.split(':', 1)[0].rstrip('.').strip()
    return 0 < len(head.split()) <= LABEL_MAX_WORDS


def read_choices(lines, start, stops=()):
    """The list items from lines[start] on, as Way, and the index where they stop.

    Each item is `- text`, the recommended one ending in `(recommended)`, which is stripped from its
    text; a Way's line is the 1-based number of its line. The first line that is not a plain item, a
    blank line or a bold item included, ends them, and so does an item whose text starts with one of
    `stops`. Returns (ways, index of that line or len(lines)).
    """
    ways = []
    i = start
    while i < len(lines):
        item = _WAY_ITEM.match(lines[i].strip())
        if not item or item.group(1).startswith(('**',) + tuple(stops)):
            break
        text = item.group(1).strip()
        rec = text.endswith(_RECOMMENDED)
        if rec:
            text = text[:-len(_RECOMMENDED)].rstrip()
        ways.append(Way(text, rec, i + 1))
        i += 1
    return ways, i


def read(text):
    """The findings of a Review.md and the problems met on the way.

    Returns (findings, problems): findings in file order, a repeat of an id included, each a finding
    of its own with its own ways, not_now and as_is, its line also a `duplicate id <id>` problem; a bold
    finding without an id among them with id None; problems as (line, message) with message
    `finding without an id` or `duplicate id <id>`. A finding's ways are a tuple of Way, empty
    without a `**Ways:**` line, and ways_line is that line's number, 0 without one; not_now,
    not_now_count, as_is and as_is_count as the module says.
    """
    findings, problems, seen = [], [], set()
    area = section = None
    depth = 0
    fence = None
    cur = None      # index of the finding the lines below belong to
    ways = {}       # finding index -> (line of **Ways:**, [Way])
    not_now = {}    # finding index -> [text of each **Not now:**]
    as_is = {}      # finding index -> [text of each **Leave as is:**]
    skip = 0        # lines up to this number were read as the items of a **Ways:** label

    groups = []     # (level, text) of the severity groups open here, the innermost last

    def severity():
        return groups[-1][1] if groups else None

    def group(level, text):
        while groups and groups[-1][0] >= level:
            groups.pop()
        if _SEVERITY.match(text):
            groups.append((level, text))

    def add(fid, title, n):
        nonlocal cur
        if fid in seen:
            problems.append((n, 'duplicate id %s' % fid))
        seen.add(fid)
        findings.append(Finding(fid, section, title, n, (), 0, None, 0, None, 0, severity()))
        cur = len(findings) - 1

    lines = text.splitlines()
    for n, line in enumerate(lines, 1):
        if n <= skip:
            continue
        f = _FENCE.match(line)
        if fence:
            if f and f.group(1) == fence:
                fence = None
            continue
        if f:
            fence = f.group(1)
            continue
        h = _HEADING.match(line)
        if h:
            cur = None
            level, title = len(h.group(1)), h.group(2)
            key = _plain(title).lower()
            if key in _SECTIONS:
                area, depth = key, level
                section = _SECTIONS[key] or 'Findings'
                groups.clear()
                continue
            if area is not None and level <= depth:
                hit = _heading(title) if level == depth else None
                if hit:
                    add(hit[0], hit[1], n)
                    continue
                area = section = None
            if area is None:
                continue
            hit = _heading(title)
            if hit:
                add(hit[0], hit[1], n)
            elif area == 'findings':
                section = _plain(title)
                group(level, section)
            continue
        if area is None:
            continue
        stripped = line.strip()
        if _LIST.sub('', stripped, count=1) == _WAYS and cur is not None:
            items, skip = read_choices(lines, n)
            ways[cur] = (n, items)
            continue
        unlisted = _LIST.sub('', stripped, count=1)
        if unlisted.startswith(_NOT_NOW) and cur is not None:
            not_now.setdefault(cur, []).append(unlisted[len(_NOT_NOW):].strip())
            continue
        if unlisted.startswith(_AS_IS) and cur is not None:
            as_is.setdefault(cur, []).append(unlisted[len(_AS_IS):].strip())
            continue
        if line[:1].isspace():
            continue
        body = _LIST.sub('', line, count=1)
        if not body.startswith('**'):
            continue
        hit = _bold(body)
        if hit:
            add(hit[0], hit[1], n)
        elif _BOLD_GROUP.match(body) and _label(body):
            m = _BOLD_GROUP.match(body)
            if _SEVERITY.match(m.group(1)) or not (m.group(2) or m.group(3)):
                group(_BOLD_LEVEL, _plain(m.group(1)))
        elif not _label(body):
            problems.append((n, 'finding without an id'))
            span = _BOLD_SPAN.match(body)
            findings.append(Finding(None, section, _plain(span.group(1) if span else body), n, (), 0, None, 0,
                                    None, 0, severity()))
            cur = len(findings) - 1
    for i, (n, items) in ways.items():
        findings[i] = findings[i]._replace(ways=tuple(items), ways_line=n)
    for i, texts in not_now.items():
        findings[i] = findings[i]._replace(not_now=texts[0], not_now_count=len(texts))
    for i, texts in as_is.items():
        findings[i] = findings[i]._replace(as_is=texts[0], as_is_count=len(texts))
    return findings, problems
