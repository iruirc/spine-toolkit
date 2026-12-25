"""The entries of a task's decision log, Questions.md, by question id.

The form of an entry: skills/task-documents/SKILL.md → Questions.md. Read by
scripts/open-questions.sh --log, assumed and assume.
"""
import re

from open_questions import FENCE, HEADING, ID_FORM, LOG, indent, item_id, outside_code, written_id

# "- [<stage>] <id> — <first field>"
ENTRY = re.compile(r"^-\s+\[([^\]]*)\]\s+(.+?)\s+—\s+(.*)$")
FIELD = re.compile(r"^\*\*(Question|Decision|Rejected|Decided by):\*\*(.*)$")
KEYS = {"Question": "question", "Decision": "decision", "Decided by": "decided_by"}
# An entry written before the template, "<id> — RESOLVED: <decision>" or "<id> — DEFERRED …".
OLD_FORM = re.compile(r"^(?:(DEFERRED)\b|RESOLVED\b\s*[:\u2014\u2013-]?)\s*(.*)$")
# A line that opens with a question's id, its markup dropped, whatever stands before the id: a bullet,
# a heading, a table's edge, a stage or a mark in brackets. Neither a list item nor a
# heading, it needs a separator after the id and no indent, or it is prose.
OPENER = re.compile(r"^\s*(?:(?P<item>(?:[-+]|\d+[.)])\s+|#{1,6}\s+)|[|>]\s*)?(?:\[[^\]]*\][\s:.\u2014\u2013-]*)*?(?P<id>%s)(?![^\W_])"
                    r"(?P<sep>\s*[:.)|\u2014\u2013-])?" % ID_FORM)
BULLET = re.compile(r"^\s*(?:[-*+]|\d+[.)])\s")
# The estimation gate numbers its own questions C<number> and logs them under Plan.
GATE_ID = re.compile(r"^c\d+$")
# "Decided by" of a decision an agent took: its first word.
AGENT = re.compile(r"agent(?![\w-])", re.I)


def by_agent(entry):
    """True when the entry's "Decided by" begins with the word agent."""
    return bool(AGENT.match(entry["decided_by"]))


def _entries(lines):
    """(line index, stage, id token, lines) of every entry under an "Open Questions Log" heading, code left out."""
    level, cur, fence = None, None, None
    for n, line in enumerate(lines):
        line = line.rstrip("\r\n").expandtabs(4)
        if fence:
            if line.strip().startswith(fence):
                fence = None
            continue
        f = FENCE.match(line)
        if f:
            fence = f.group(1)
            continue
        h = HEADING.match(line)
        e = ENTRY.match(line)
        text = line.strip()
        # Anything at the margin but a field label ends the entry.
        if cur and (h or (text and line[0] != " " and not FIELD.match(text))):
            yield cur
            cur = None
        if h:
            depth = len(line) - len(line.lstrip("#"))
            if h.group(1).lower().startswith(LOG):
                level = depth
            elif level is not None and depth <= level:
                level = None
        elif level is not None and e:
            cur = (n, e.group(1), e.group(2), [e.group(3)])
        elif cur and text:
            cur[3].append(text)
    if cur:
        yield cur


def _question_entries(lines):
    """(line index, id token, {question, decision, decided_by}) of every entry of a question."""
    for n, stage, token, body in _entries(lines):
        key = item_id(token)
        if key is None or (stage.strip().lower() == "plan" and GATE_ID.match(key)):
            continue
        fields, label = {}, None
        old = OLD_FORM.match(body[0])
        if old:
            label = "Decision"
            fields[label] = ["deferred" if old.group(1) else old.group(2)]
            # What follows DEFERRED says why or until when: no part of the decision.
            if old.group(1):
                label = None
            body = body[1:]
        for line in body:
            m = FIELD.match(line)
            if m:
                label, line = m.group(1), m.group(2)
                fields[label] = []
            if label:
                fields[label].append(line.strip())
        yield n, token, {name: " ".join(filter(None, fields.get(label, []))) for label, name in KEYS.items()}


def log_sections(lines):
    """(start, end) line indexes of every "Open Questions Log" section, its heading left out."""
    start = level = None
    for n, line in outside_code(lines):
        h = HEADING.match(line)
        if not h:
            continue
        depth = len(line) - len(line.lstrip("#"))
        log = h.group(1).lower().startswith(LOG)
        if level is not None and (log or depth <= level):
            yield start, n
            level = None
        if log:
            start, level = n + 1, depth
    if level is not None:
        yield start, len(lines)


def unread_ids(lines):
    """The normalized ids whose last entry, by the line that opens it, read_log cannot read: another
    form of the line, or an entry that names neither a question nor a decision. A list item deeper
    than the first level of its section belongs to the item above it and opens nothing."""
    out = set()
    entries = {n: (item_id(token), entry) for n, token, entry in _question_entries(lines)}
    for start, end in log_sections(lines):
        section = [(n, line.rstrip("\r\n").expandtabs(4)) for n, line in outside_code(lines) if start <= n < end]
        margin = min((indent(line) for _, line in section if BULLET.match(line)), default=0)
        for n, line in section:
            if n in entries:
                key, entry = entries[n]
                (out.discard if entry["question"] or entry["decision"] else out.add)(key)
                continue
            e = ENTRY.match(line)
            if e and item_id(e.group(2)):
                continue   # the estimation gate's
            o = OPENER.match(re.sub(r"[*_`]", "", re.sub(r"^(\s*)\*(?=\s)", r"\1-", line)))
            if o and indent(line) <= (margin if BULLET.match(line) else 0) and (o.group("item") or o.group("sep")):
                out.add(o.group("id").strip("[]").lower())
    return out


def read_log(lines):
    """Normalized id → {question, decision, decided_by} of the last entry with that id, in the order
    of those last entries."""
    return {key: entry for key, (_, entry) in last_entries(lines).items()}


def last_entries(lines):
    """read_log, each entry in a pair with its id as the log writes it, brackets off.

    An entry of the old form gives "deferred", or the text after RESOLVED, as its decision.
    The estimation gate's entries and those whose id is not a question's are left out.
    """
    out = {}
    for _, token, entry in _question_entries(lines):
        out.pop(item_id(token), None)
        out[item_id(token)] = (written_id(token), entry)
    return out
