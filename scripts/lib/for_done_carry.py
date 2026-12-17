"""The For Done items a re-review must carry, checked against the review that replaced them.

A re-review rewrites Review.md whole. Every item of the previous review's `## For Done` that Done has
not closed is open, and the new review carries it word for word, with the same id; an item the new
commits made moot stays, with one line `**Dropped:** <why>` under it. An item is closed when its id
opens an entry of `## Review findings closed` in a Done.md.

A finding and its id are as scripts/lib/review_findings.py reads them. A finding's block runs from
its own line to the next finding, the next heading of any level, or the closing block - the first
run of marker lines that ends the file, such as `[REVIEWED_COMMIT]`, outside code fences - whichever comes first,
trailing blank lines left out.

Read by scripts/fix-choice.sh carry-check.
"""

import collections
import re

from review_findings import LABEL, _HEADING, _LIST, _plain, read

Block = collections.namedtuple('Block', 'id title start end dropped')

_DROPPED = '**Dropped:**'
_FENCE = re.compile(r'^\s*(```|~~~)')
_MARKER = re.compile(r'^\[[A-Z_]+\]')
_CLOSED_ENTRY = re.compile(r'^\s*(?:(?:[-*+]|\d+[.)])\s+)?(?:\*\*)?`?(%s)`?' % LABEL)


def _is_dropped(line):
    return _LIST.sub('', line.strip(), count=1).startswith(_DROPPED)


def _headings(lines):
    """[(index, level, plain lower title)] of the headings outside code fences."""
    out, fence = [], None
    for i, line in enumerate(lines):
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
            out.append((i, len(h.group(1)), _plain(h.group(2)).lower()))
    return out


def _fenced(lines):
    """[bool] per line: True inside a code fence, its fence lines included."""
    out, fence = [], None
    for line in lines:
        f = _FENCE.match(line)
        if fence:
            out.append(True)
            if f and f.group(1) == fence:
                fence = None
            continue
        if f:
            fence = f.group(1)
            out.append(True)
            continue
        out.append(False)
    return out


def _closing(lines):
    """Index of the first line of the closing block - the trailing run of marker lines, blank lines
    between them, outside code fences and after line 1 - or len(lines) without one."""
    fenced = _fenced(lines)
    start = len(lines)
    i = len(lines) - 1
    while i >= 1:
        if not lines[i].strip():
            i -= 1
            continue
        if fenced[i] or not _MARKER.match(lines[i]):
            break
        start = i
        i -= 1
    return start


def _trim(lines, start, end):
    while end > start and not lines[end - 1].strip():
        end -= 1
    return end


def blocks(text):
    """The For Done findings of a Review.md as Block, in file order; start and end are 0-based,
    end exclusive."""
    lines = text.splitlines()
    findings, _ = read(text)
    bounds = sorted({f.line - 1 for f in findings} | {i for i, _, _ in _headings(lines)} | {_closing(lines)})
    out = []
    for f in findings:
        if f.section != 'For Done' or f.id is None:
            continue
        start = f.line - 1
        end = next((b for b in bounds if b > start), len(lines))
        end = _trim(lines, start, end)
        dropped = any(_is_dropped(line) for line in lines[start + 1:end])
        out.append(Block(f.id, f.title, start, end, dropped))
    return out


def closed_ids(done_text):
    """The ids opening the entries of `Review findings closed` in a Done.md."""
    lines = done_text.splitlines()
    heads = _headings(lines)
    ids = set()
    for k, (i, level, title) in enumerate(heads):
        if title != 'review findings closed':
            continue
        end = next((j for j, lv, _ in heads[k + 1:] if lv <= level), len(lines))
        for line in lines[i + 1:end]:
            m = _CLOSED_ENTRY.match(line)
            if m:
                ids.add(m.group(1))
    return ids


def _normal(lines, b):
    kept = [line.rstrip() for line in lines[b.start:b.end] if not _is_dropped(line)]
    while kept and not kept[-1]:
        kept.pop()
    return kept


def compare(old, new, closed):
    """[('lost' | 'changed', Block of old)] for the open items of old, in its order."""
    old_lines, new_lines = old.splitlines(), new.splitlines()
    now = {b.id: b for b in blocks(new)}
    out = []
    for b in blocks(old):
        if b.id in closed:
            continue
        n = now.get(b.id)
        if n is None:
            out.append(('lost', b))
        elif _normal(old_lines, b) != _normal(new_lines, n):
            out.append(('changed', b))
    return out


def restore(new, old, lost):
    """new with the lines of each lost block of old appended to its For Done section; without the
    section, a `## For Done` with them goes before the closing block, or at the end."""
    if not lost:
        return new
    old_lines, lines = old.splitlines(), new.splitlines()
    chunk = []
    for b in lost:
        chunk += [''] + old_lines[b.start:b.end]
    heads = _headings(lines)
    closing = _closing(lines)
    section = next(((k, i, lv) for k, (i, lv, t) in enumerate(heads) if t == 'for done' and i < closing), None)
    if section:
        k, i, level = section
        end = next((j for j, lv, _ in heads[k + 1:] if lv <= level), len(lines))
        at = _trim(lines, i + 1, min(end, closing))
        tail = lines[at:]
        if tail and tail[0].strip():
            chunk.append('')
    else:
        at = _trim(lines, 0, closing)
        chunk = ['', '## For Done'] + chunk
        tail = lines[at:]
        if tail:
            chunk.append('')
            while tail and not tail[0].strip():
                tail = tail[1:]
    out = lines[:at] + chunk + tail
    return '\n'.join(out) + '\n'
