"""The open items of a research-style artifact's question sections, each one whole.

Read by scripts/open-questions.sh, the open-questions gate (skills/orchestrator/SKILL.md →
Open-questions inline), and by scripts/lint-artifact-readability.sh. waits() says which answers a
plan still waits for.
"""
import re

SECTIONS = {"designer questions", "backend questions", "known unknowns", "open questions"}
HEADING = re.compile(r"^#{1,6}\s+(.*?)\s*#*\s*$")
ITEM = re.compile(r"^(\s*)(?:[-*]|\d+[.)])\s+(.*)$")
ID_FORM = r"\[?[A-Za-z]{1,3}\d+\]?"
ID = re.compile(r"^(%s)(?=[\s:.,)]|$)" % ID_FORM)
# A closed item: the mark leads, bare or in bold ("**[RESOLVED]** …", "**[RESOLVED] Q5. …**"), or
# follows a bold id ("**U3** [RESOLVED]: …") or a plain one ("Q3. [RESOLVED] …"). [ASSUMED] is the
# mark of a decision an agent took.
MARKS = "RESOLVED|DEFERRED|ASSUMED"
CLOSED = re.compile(r"^(?:\*\*)?\[({m})\]|^\*\*[^*]+\*\*\s+\[({m})\]"
                    r"|^{i}[.:,)]?\s+\[({m})\]".format(m=MARKS, i=ID_FORM))
LEADING_MARK = re.compile(r"^\[(?:%s)\]\s*" % MARKS)
MARK = re.compile(r"\s*\(recommended\)", re.I)
# The mark with its reason after a dash: "(recommended — why)". The reason stays, in brackets.
MARK_WHY = re.compile(r"\(recommended\s*[\u2014\u2013-]\s*", re.I)


def marked(line):
    return bool(MARK.search(line) or MARK_WHY.search(line))


def unmark(text):
    return MARK_WHY.sub("(", MARK.sub("", text))


def drop_reasons(text):
    """The text with every "(recommended — why)" as a bare "(recommended)"; one never closed stays."""
    at = 0
    while True:
        m = MARK_WHY.search(text, at)
        if not m:
            return text
        depth, end = 1, m.end()
        while depth and end < len(text):
            depth += {"(": 1, ")": -1}.get(text[end], 0)
            end += 1
        at = m.end()
        if not depth:
            text, at = text[:m.start()] + "(recommended)" + text[end:], m.start()


BOLD_ID = re.compile(r"^\*\*\[?[A-Za-z]{1,3}\d+\]?\.")
LOG = "open questions log"
OUTSIDE = 'an open question outside a section the gate reads — expected a heading beginning "Open Questions"'
PARAGRAPH = 'a question written as a paragraph — expected a list item "- <ID>. …"'
NESTED = "a heading inside a question section — expected its questions as list items right under that section's heading"
FENCE = re.compile(r"^\s*(```|~~~)")
# An option's marker: a capital letter, Latin or Cyrillic, with "." or ")", bare or in bold.
LETTER = re.compile(r"^(?:\*\*([A-ZА-ЯЁ])[.)]\*\*|([A-ZА-ЯЁ])[.)])\s+")
# An option wholly in bold: "**A. First**", its marker inside the bold span.
BOLD_LETTER = re.compile(r"^\*\*([A-ZА-ЯЁ])[.)]\s+(.*?)\*\*")
NUMBER = re.compile(r"^\s*(\d+)[.)]\s+")
OPTIONS_NONE = "options without (recommended)"
OPTIONS_MANY = "options with more than one (recommended)"
OPTIONS_ABSENT = "options absent"
OPTIONS_INLINE = "options in the question line"
# The words that open a proposed answer written in the question's own text instead of as an option.
PROPOSAL_WORDS = ("Предложение", "Рекомендация", "Рекомендую",
                  "Proposal", "Suggestion", "Recommendation", "Proposed")
# A marker standing as a word of its own, then ":" — "Proposal:", "**Proposal:**", "Proposal**:";
# after a letter, a digit or a hyphen it is part of a longer word ("Counterproposal:", "Not-Proposal:").
PROPOSAL = re.compile(r"(?<![\w-])(?:%s)\*{0,2}\s*:" % "|".join(PROPOSAL_WORDS), re.I)
# A code span: its "?" and its words are code, not the question's.
CODE_SPAN = re.compile(r"`[^`\n]*`")
# The lines of a plan that waits() reads, each at the line's start or right after a bullet, with or
# without a checkbox; the key's colon stands inside the bold or right after it.
KEY_LINE = r"^\s*(?:(?:[-*]|\d+[.)])\s+(?:\[[ xX]\]\s+)?)?\*\*%s(?::\*\*|\*\*:)(.*)$"
WAIT = re.compile(KEY_LINE % "Waits for answer")
PLAN_AGAIN = re.compile(KEY_LINE % "Plan again")
# What stands between the words of a wait line: any punctuation and markup but a hyphen, which may
# be part of a word, and the brackets of an id.
WORD_BREAK = re.compile(r"(?:[^\w\[\]-]|_)+")
# Two ids joined as a range: both are read, and what lies between them is not.
RANGE = re.compile(r"(?<![^\W_])%s\s*(?:-|\u2013|\u2014|\.{2,}|\u2026)\s*%s(?![^\W_])" % (ID_FORM, ID_FORM))
HOLDS_ID = re.compile(r"[A-Za-z]{1,3}\d+")
# A decision of the log that puts the question off: its first word.
PUT_OFF = re.compile(r"\W*deferred(?![\w-])", re.I)
# The sections whose questions the owner answers by picking one of the options.
DECIDES = {"open questions", "known unknowns"}


def indent(line):
    return len(line) - len(line.lstrip(" "))


def _token(head):
    """The item's id as written, its brackets kept, bold and a leading closing mark left out."""
    token = ID.match(LEADING_MARK.sub("", head.replace("**", "").strip()))
    return token.group(1) if token else None


def written_id(head):
    """The item's id as written, without brackets, bold or closing mark; None when it has none."""
    token = _token(head)
    return token.strip("[]") if token else None


def item_id(head):
    """written_id, lowercased."""
    written = written_id(head)
    return written and written.lower()


def closing_mark(head):
    """The closing mark of an item: RESOLVED, DEFERRED, ASSUMED, or None when it is open."""
    closed = CLOSED.match(head)
    return next(filter(None, closed.groups())) if closed else None


def owner_mark(marks):
    """What the closing marks of one question's items say of the owner: "owner" when one is RESOLVED,
    else "deferred" when one is DEFERRED, else None."""
    marks = set(marks)
    return "owner" if "RESOLVED" in marks else "deferred" if "DEFERRED" in marks else None


def done(cur):
    while not cur["lines"][-1].strip():
        cur["lines"].pop()
    return cur


def read_section(title):
    """The heading's title when the gate reads that section, else None."""
    t = title.lower()
    if t.startswith(LOG):
        return None
    for s in SECTIONS:
        if t == s or (t.startswith(s) and not t[len(s)].isalpha()):
            return title
    return None


def _decides(section):
    """True when the section is Open Questions or Known unknowns, by read_section's prefix rule."""
    t = section.lower()
    return any(t == s or (t.startswith(s) and not t[len(s)].isalpha()) for s in DECIDES)


def items(path, lines, warns):
    section, base, cur, fence = None, None, None, None
    # Where the section outside the gate starts, whether it was reported, and whether it is the log.
    head_at, warned, log = None, False, False
    # The level of the read section a deeper heading sits in: such a heading is reported as nested.
    read_level, nested = None, False
    for n, line in enumerate(lines, 1):
        line = line.rstrip("\n").expandtabs(4)
        if fence:
            if cur:
                cur["lines"].append(line)
            if line.strip().startswith(fence):
                fence = None
            continue
        f = FENCE.match(line)
        h = None if f else HEADING.match(line)
        m = None if f else ITEM.match(line)
        if cur and (h or (line.strip() and indent(line) <= base)):
            yield done(cur)
            cur = None
        if h:
            section = read_section(h.group(1))
            base, head_at, warned = None, n, False
            level = len(line) - len(line.lstrip("#"))
            nested = section is None and read_level is not None and level > read_level
            if section is not None:
                read_level = level
            elif not nested:
                read_level = None
            log = h.group(1).lower().startswith(LOG)
            continue
        if f:
            fence = f.group(1)
        else:
            bold = BOLD_ID.match(line.strip())
            if section is None and not log and not warned and (bold or marked(line)):
                warns.append((head_at or n, NESTED if nested else OUTSIDE))
                warned = True
            elif section is not None and bold and not m:
                warns.append((n, PARAGRAPH))
        if section is None:
            continue
        if m and (base is None or len(m.group(1)) <= base):
            base = len(m.group(1))
            cur = {"artifact": path, "section": section, "head": m.group(2), "lines": [line], "line": n}
        elif cur:
            cur["lines"].append(line)
    if cur:
        yield done(cur)


def options(lines, base, reasons=True):
    """The direct sub-items of a question, each with its deeper and continuation lines. The reason
    of a "(recommended — why)" stays in the text, or with reasons=False goes with the mark."""
    matches, fence = [], None
    for line in lines:   # a list line inside a code block is no option
        f = FENCE.match(line)
        if fence:
            fence = None if line.strip().startswith(fence) else fence
            matches.append(None)
        else:
            fence = f.group(1) if f else None
            matches.append(None if f else ITEM.match(line))
    subs = [(n, m) for n, m in enumerate(matches) if m and len(m.group(1)) > base]
    if not subs:
        return []
    level = min(len(m.group(1)) for _, m in subs)
    starts = [n for n, m in subs if len(m.group(1)) == level]
    out = []
    for k, start in enumerate(starts):
        chunk = lines[start:starts[k + 1] if k + 1 < len(starts) else len(lines)]
        head = ITEM.match(chunk[0]).group(2)
        marker, bold = LETTER.match(head), BOLD_LETTER.match(head)
        number = NUMBER.match(chunk[0])
        if bold and not marker:
            label, first = bold.group(1), bold.group(2) + head[bold.end():]
        else:
            label = (marker.group(1) or marker.group(2)) if marker else number.group(1) if number else None
            first = head[marker.end():] if marker else head
        parts = [first]
        own = [head]   # the option's own lines, its nested sub-items left out: where its mark counts
        nested = False
        for line in chunk[1:]:
            m = ITEM.match(line)
            if not m and line.strip() and indent(line) <= level:
                break   # back at the options' column: the question's own text, not this option's
            nested = nested or bool(m)
            parts.append(m.group(2) if m else line.strip())
            if not nested:
                own.append(line)
        text = " ".join(parts)
        out.append({
            "label": label,
            "text": " ".join(unmark(text if reasons else drop_reasons(text)).split()),
            "recommended": any(marked(l) for l in own),
        })
    return out


def prose(text):
    """The question's text without its fenced blocks and code spans."""
    kept, fence = [], None
    for line in text.split("\n"):
        f = FENCE.match(line)
        if fence:
            fence = None if line.strip().startswith(fence) else fence
        elif f:
            fence = f.group(1)
        else:
            kept.append(CODE_SPAN.sub(" ", line))
    return "\n".join(kept)


def inline_proposal(text):
    """True when a proposal marker stands after the first "?" of the question's text, code left out."""
    text = prose(text)
    q = text.find("?")
    return q >= 0 and bool(PROPOSAL.search(text, q + 1))


def option_problem(opts, section, text):
    """OPTIONS_INLINE when a question with no options carries a proposal after its "?",
    OPTIONS_ABSENT when a question of Open Questions or Known unknowns has no options, OPTIONS_NONE
    or OPTIONS_MANY when two or more options lack exactly one mark, else None.

    section is the record's section, the heading title as written; text is the record's text, the
    question whole: with no options it has no sub-items, so all of it is the question's own line.
    """
    if not opts and inline_proposal(text):
        return OPTIONS_INLINE
    if not opts and _decides(section):
        return OPTIONS_ABSENT
    marked = sum(o["recommended"] for o in opts)
    if len(opts) >= 2 and marked == 0:
        return OPTIONS_NONE
    if marked > 1:
        return OPTIONS_MANY
    return None


def record(it):
    head = it["head"]
    token = ID.match(head[2:] if head.startswith("**") else head)
    base = indent(it["lines"][0])
    opts = options(it["lines"][1:], base)
    marked = [o["text"] for o in opts if o["recommended"]]
    return {
        "artifact": it["artifact"],
        "line": it["line"],
        "section": it["section"],
        "id": token.group(1) if token else head[:80],
        "text": "\n".join(l[base:] for l in it["lines"]),
        "recommended": marked[0] if len(marked) == 1 else None,
        "options": opts,
    }


def collect(path, lines):
    """The open records of one artifact in source order, and its warnings as (line, message).

    A record is {artifact, section, id, text, recommended, options, line}; line is the question's own bullet.
    """
    warns = []
    records = [record(it) for it in items(path, lines, warns) if not CLOSED.match(it["head"])]
    for r in records:
        problem = option_problem(r["options"], r["section"], r["text"])
        if problem:
            warns.append((r["line"], problem))
    return records, sorted(warns)


def outside_code(lines):
    """(index, line) of every line that is neither inside a code block nor its fence."""
    fence = None
    for n, line in enumerate(lines):
        if fence:
            if line.strip().startswith(fence):
                fence = None
            continue
        f = FENCE.match(line)
        if f:
            fence = f.group(1)
        else:
            yield n, line


def _wait_words(rest):
    """(ids, what cannot be read) of a wait line's text after its key, each word as written."""
    ids, unread = [], [m.group(0) for m in RANGE.finditer(rest)]
    words = WORD_BREAK.split(RANGE.sub(lambda m: " ".join(re.findall(ID_FORM, m.group(0))), rest))
    for word in filter(None, (w.strip("-") for w in words)):
        if re.fullmatch(ID_FORM, word):
            ids.append(word.strip("[]"))
        elif HOLDS_ID.search(word):
            unread.append(word)
    tail = rest.rstrip(" *_`")
    if tail.endswith(","):   # the list goes on where it is not read: on the next line
        unread.append(tail.split()[-1])
    return ids, unread


def waits(path, lines, log):
    """What a plan still waits an answer for, as {id, line, phase, state, item} in line order.

    state is open, deferred or unknown for each id of a wait line that has no answer, item being
    the question's record for the first two when the plan holds it. What a wait line holds and
    cannot be read (a range, a word with an id in it, a closing comma) is unknown too, its id the
    text as written. Every "Plan again" line gives replan, under the id of the item above it in its
    section, whatever waits for it. log is what question_log.read_log returns; a plan's own item
    goes before it. id and phase are None when the line has none.
    """
    lines = [l.rstrip("\r\n").expandtabs(4) for l in lines]
    out, questions, starts = [], {}, {}
    for it in items(path, lines, []):
        if PLAN_AGAIN.match(it["lines"][0]):
            continue   # the mark written as a bullet of its own is no question
        starts[it["line"]] = it
        token = _token(it["head"])
        if not token:
            continue
        mark = closing_mark(it["head"])
        state = {None: "open", "DEFERRED": "deferred", "RESOLVED": None, "ASSUMED": None}[mark]
        questions.setdefault(item_id(token), []).append((state, token, it))
    phase, above = None, None
    for n, line in outside_code(lines):
        heading, wait = HEADING.match(line), WAIT.match(line)
        if heading:
            phase, above = heading.group(1), None
        above = starts.get(n + 1, above)
        if PLAN_AGAIN.match(line):
            token = above and _token(above["head"])
            out.append({"id": token and token.strip("[]"), "line": n + 1, "phase": phase,
                        "state": "replan", "item": None})
        if not wait:
            continue
        ids, unread = _wait_words(wait.group(1))
        out += [{"id": word, "line": n + 1, "phase": phase, "state": "unknown", "item": None} for word in unread]
        for written in ids or ([] if unread else [None]):
            key, item = written and written.lower(), None
            if key in questions:
                # Two items under one id: an open one goes before a deferred, and that before a resolved.
                state, token, it = min(questions[key], key=lambda q: ("open", "deferred", None).index(q[0]))
                if state:
                    item = record(it)
                    del item["line"]
                    item.update(id=token, logged=log.get(key))
            else:
                decision = log.get(key, {}).get("decision")
                state = "unknown" if not decision else "deferred" if PUT_OFF.match(decision) else None
            if state:
                out.append({"id": written, "line": n + 1, "phase": phase, "state": state, "item": item})
    return sorted(out, key=lambda e: e["line"])
