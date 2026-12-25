"""The entries of a task's decision log, Questions.md, by question id.

The form of an entry: skills/task-documents/SKILL.md → Questions.md. Read by
scripts/open-questions.sh --log, assumed and assume.
"""
import re

from open_questions import FENCE, HEADING, LOG, item_id, written_id

# "- [<stage>] <id> — <first field>"
ENTRY = re.compile(r"^-\s+\[([^\]]*)\]\s+(.+?)\s+—\s+(.*)$")
FIELD = re.compile(r"^\*\*(Question|Decision|Rejected|Decided by):\*\*(.*)$")
KEYS = {"Question": "question", "Decision": "decision", "Decided by": "decided_by"}
# An entry written before the template, "<id> — RESOLVED: <decision>" or "<id> — DEFERRED …".
OLD_FORM = re.compile(r"^(?:(DEFERRED)\b|RESOLVED\b\s*[:\u2014\u2013-]?)\s*(.*)$")
# The estimation gate numbers its own questions C<number> and logs them under Plan.
GATE_ID = re.compile(r"^c\d+$")
# "Decided by" of a decision an agent took: its first word.
AGENT = re.compile(r"agent(?![\w-])", re.I)


def by_agent(entry):
    """True when the entry's "Decided by" begins with the word agent."""
    return bool(AGENT.match(entry["decided_by"]))


def _entries(lines):
    """(stage, id token, lines) of every entry under an "Open Questions Log" heading, code left out."""
    level, cur, fence = None, None, None
    for line in lines:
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
            cur = (e.group(1), e.group(2), [e.group(3)])
        elif cur and text:
            cur[2].append(text)
    if cur:
        yield cur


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
    for stage, token, body in _entries(lines):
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
        out.pop(key, None)
        out[key] = (written_id(token),
                    {name: " ".join(filter(None, fields.get(label, []))) for label, name in KEYS.items()})
    return out
