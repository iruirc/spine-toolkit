"""The For Done items a re-review must carry, checked against the review that replaced them.

A re-review rewrites Review.md whole. Every item of the previous review's `## For Done` that Done has
not closed is open, and the new review carries it word for word, with the same id; an item the new
commits made moot stays, with one line `**Dropped:** <why>` under it. An item is closed when its id
opens an entry of `## Review findings closed` in a Done.md.

A finding and its id are as scripts/lib/review_findings.py reads them. A finding's block runs from
its own line to the next finding, the next heading (for a finding that is a heading, the next one
of its level or above), a rule, or the closing block - the first
run of marker lines that ends the file, such as `[REVIEWED_COMMIT]`, outside code fences - whichever comes first,
trailing blank lines left out.

An id may repeat in a previous review. Its first open item is matched by id, as above; each later item
with that id, and a first one whose id has no item in the new review, is matched by its title to an item
of the new review with an id of the same letters, so a reviewer who renumbered the repeat is still read
as carrying it, and `--restore` finds an item it renumbered. When a restore puts such an item back
under an id that is taken it gives the item a new one.

Read by scripts/fix-choice.sh carry-check.
"""

import collections
import re

from review_findings import LABEL, _HEADING, _LIST, _heading, _plain, read

Block = collections.namedtuple('Block', 'id title start end dropped last')

_DROPPED = '**Dropped:**'
_FENCE = re.compile(r'^\s*(```|~~~)')
_MARKER = re.compile(r'^\[[A-Z_]+\]')
_RULE = re.compile(r'^ {0,3}([-*_])(?:\s*\1){2,}\s*$')
_TABLE_ENTRY = re.compile(r'^\s*\|\s*(?:\*\*)?`?(%s)`?(?:\*\*)?\s*\|' % LABEL)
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
    end exclusive. A finding that is a heading runs over the headings below its own level. last is
    True when no finding follows the block: what ends it is a heading, a rule, the closing block or
    the end of the file, so prose after the last item may belong to the section rather than to it."""
    lines = text.splitlines()
    findings, _ = read(text)
    fenced = _fenced(lines)
    heads = _headings(lines)
    starts = {f.line - 1 for f in findings}
    rules = {i for i, line in enumerate(lines) if not fenced[i] and _RULE.match(line)}
    closing = _closing(lines)
    out = []
    for f in findings:
        if f.section != 'For Done' or f.id is None:
            continue
        start = f.line - 1
        own = next((lv for i, lv, _ in heads if i == start), 7)
        stops = sorted({i for i in starts if i > start}
                       | {i for i, lv, _ in heads if i > start and lv <= own}
                       | {i for i in rules if i > start} | {closing})
        end = stops[0] if stops else len(lines)
        last = end not in starts
        end = _trim(lines, start, min(end, len(lines)))
        dropped = any(_is_dropped(line) for line in lines[start + 1:end])
        out.append(Block(f.id, f.title, start, end, dropped, last))
    return out


def closed_ids(done_text):
    """The ids opening the entries of `Review findings closed` in a Done.md: a list item or a line,
    a heading, or the first cell of a table row."""
    lines = done_text.splitlines()
    heads = _headings(lines)
    ids = set()
    for k, (i, level, title) in enumerate(heads):
        if title != 'review findings closed':
            continue
        end = next((j for j, lv, _ in heads[k + 1:] if lv <= level), len(lines))
        for line in lines[i + 1:end]:
            h = _HEADING.match(line)
            hit = _heading(h.group(2)) if h else None
            m = _TABLE_ENTRY.match(line) or (None if h else _CLOSED_ENTRY.match(line))
            if hit:
                ids.add(hit[0])
            elif m:
                ids.add(m.group(1))
    return ids


def _normal(lines, b):
    kept = [line.rstrip() for line in lines[b.start:b.end] if not _is_dropped(line)]
    while kept and not kept[-1]:
        kept.pop()
    return kept


def _same(a, b, last):
    """Equal texts; for the last item of a section, also one text that is the other plus whole
    paragraphs after it, which may be the section's own prose."""
    if a == b:
        return True
    if not last:
        return False
    short, long_ = (a, b) if len(a) < len(b) else (b, a)
    return long_[:len(short)] == short and long_[len(short)] == ''


def _letters(an_id):
    """The letters of an id, case kept: `F` of `F12`."""
    return re.match(r'[A-Za-z]+', an_id).group(0)


def _number(an_id):
    return int(an_id[len(_letters(an_id)):])


def _relabel(line, old_id, new_id):
    """line with the first old_id that no letter or digit comes before and no digit follows replaced
    by new_id."""
    return re.sub(r'(?<![A-Za-z0-9])%s(?!\d)' % re.escape(old_id), lambda _: new_id, line, count=1)


def compare(old, new, closed):
    """[('lost' | 'changed', Block of old)] for the open items of old, in its order.

    The first open item of old with an id is matched to the For Done item of new with that id. Each
    later item with the same id, and a first one new has no item of its id for, is matched to an item
    of new whose id has the same letters (case aside), with the same title, that nothing matched
    before; its first line is read under that item's id. Without one the item is lost."""
    old_lines, new_lines = old.splitlines(), new.splitlines()
    by_id = {}
    for b in blocks(new):
        by_id.setdefault(b.id, b)
    pool = blocks(new)
    open_ = [b for b in blocks(old) if b.id not in closed]
    pair, taken, seen = {}, set(), set()
    for b in open_:
        if b.id not in seen and b.id in by_id:
            pair[b] = by_id[b.id]
            taken.add(by_id[b.id])
        seen.add(b.id)
    for b in open_:
        if b in pair:
            continue
        key = _letters(b.id).casefold()
        pair[b] = next((n for n in pool if n not in taken and n.title == b.title
                        and _letters(n.id).casefold() == key), None)
        if pair[b]:
            taken.add(pair[b])
    out = []
    for b in open_:
        n = pair[b]
        if n is None:
            out.append(('lost', b))
            continue
        mine = _normal(old_lines, b)
        if mine:
            mine[0] = _relabel(mine[0], b.id, n.id)
        if not _same(mine, _normal(new_lines, n), b.last or n.last):
            out.append(('changed', b))
    return out


def _next_id(an_id, ids):
    """The id of an_id's letters with the highest number of those letters (case aside) among ids, plus 1."""
    key = _letters(an_id).casefold()
    top = max([_number(i) for i in ids if _letters(i).casefold() == key] + [0])
    return '%s%d' % (_letters(an_id), top + 1)


def restore(new, old, lost):
    """(text, ids): new with the lines of each lost block of old put after the last item of its For Done
    section, or right under its heading when it has none, so a subheading of the section stays below;
    without the section, a `## For Done` with them goes before the closing block, or at the end.
    ids has one entry per lost block: None when it went in with its own id, else its new id. A block is
    renumbered when its id is the id of a finding of new or one this call already used; the new id has
    the old id's letters and the number after the highest of those letters among the findings of new
    and of old and the ids this call gave. Only the id on its first line changes."""
    if not lost:
        return new, []
    old_lines, lines = old.splitlines(), new.splitlines()
    held = {f.id for f in read(new)[0] if f.id}
    known = held | {f.id for f in read(old)[0] if f.id}
    used, given, chunk = set(), [], []
    for b in lost:
        body = old_lines[b.start:b.end]
        if b.id in held or b.id in used:
            fresh = _next_id(b.id, known | used)
            body = [_relabel(body[0], b.id, fresh)] + body[1:]
            used.add(fresh)
            given.append(fresh)
        else:
            used.add(b.id)
            given.append(None)
        chunk += [''] + body
    heads = _headings(lines)
    closing = _closing(lines)
    section = next(((k, i, lv) for k, (i, lv, t) in enumerate(heads) if t == 'for done' and i < closing), None)
    if section:
        k, i, level = section
        end = min(next((j for j, lv, _ in heads[k + 1:] if lv <= level), len(lines)), closing)
        mine = [b for b in blocks(new) if i < b.start < end]
        at = mine[-1].end if mine else i + 1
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
    return '\n'.join(out) + '\n', given
