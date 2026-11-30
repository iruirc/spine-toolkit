"""The findings of a Review.md, read by their ids.

A finding lives under a heading `Findings` or `For Done`, at any level, until the next heading of
that level or above, and opens with its id: a bold line - `**M1. Title**`, `**M1 — Title**`,
`**M1: Title**`, after an optional list marker - or a heading below it - `### M1. Title` or
`### Title (M1)`. An id has the shape of a label
of lint-artifact-readability.sh: one or two capitals or one small letter, then one or two digits.
Case is part of it, so M1 and m1 are two findings.

Read by scripts/fix-choice.sh and scripts/lint-artifact-readability.sh.
"""

import collections
import re

LABEL = r'(?:[A-Z]{1,2}|[a-z])\d{1,2}'

Finding = collections.namedtuple('Finding', 'id section title line')

_SEP = r'\s*(?:[.:]|—|-)\s+'
_LIST = re.compile(r'^(?:[-*+]|\d+[.)])\s+')
_FENCE = re.compile(r'^\s*(```|~~~)')
_HEADING = re.compile(r'^(#{1,6})\s+(.*?)\s*#*\s*$')
_BOLD_ID = re.compile(r'^\*\*(`?)(%s)\1(\*\*)?%s(.*)$' % (LABEL, _SEP))
_HEAD_LEAD = re.compile(r'^(`?)(%s)\1%s(.+)$' % (LABEL, _SEP))
_HEAD_TAIL = re.compile(r'^(.+?)\s*\((`?)(%s)\2\)$' % LABEL)
_BOLD_LABEL = re.compile(r'^\*\*[^*\n]{1,40}:\*\*')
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


def read(text):
    """The findings of a Review.md and the problems met on the way.

    Returns (findings, problems): findings in file order, the first of each id only; problems as
    (line, message) with message `finding without an id` or `duplicate id <id>`.
    """
    findings, problems, seen = [], [], set()
    area = section = None
    depth = 0
    fence = None

    def add(fid, title, n):
        if fid in seen:
            problems.append((n, 'duplicate id %s' % fid))
            return
        seen.add(fid)
        findings.append(Finding(fid, section, title, n))

    for n, line in enumerate(text.splitlines(), 1):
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
            level, title = len(h.group(1)), h.group(2)
            key = _plain(title).lower()
            if key in _SECTIONS:
                area, depth = key, level
                section = _SECTIONS[key] or 'Findings'
                continue
            if area is not None and level <= depth:
                area = section = None
            if area is None:
                continue
            hit = _heading(title)
            if hit:
                add(hit[0], hit[1], n)
            elif area == 'findings':
                section = _plain(title)
            continue
        if area is None or line[:1].isspace():
            continue
        body = _LIST.sub('', line, count=1)
        if not body.startswith('**'):
            continue
        hit = _bold(body)
        if hit:
            add(hit[0], hit[1], n)
        elif not _BOLD_LABEL.match(body):
            problems.append((n, 'finding without an id'))
    return findings, problems
