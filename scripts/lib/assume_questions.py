"""Records the options an agent takes for open questions in an unattended run.

Run by scripts/open-questions.sh assume. A decided question gets the mark [ASSUMED] in every document
that holds it open, its number leaves their "**Waits for answer:**" lines that hold numbers only, and
Questions.md gets an entry (the form: skills/task-documents/SKILL.md → Questions.md). What the owner decided or put off is
never replaced.
"""
import os
import re

from open_questions import (FENCE, HEADING, ID_FORM, ITEM, LEADING_MARK, PLAN_AGAIN, PUT_OFF, WAIT, closing_mark,
                            indent, item_id, items, options as read_options, outside_code, owner_mark, record, written_id)
from question_log import GATE_ID, by_agent, log_sections, read_log, unread_ids

LEAD_ID = re.compile(r"^(%s)(?=[\s:.,)*]|$)" % ID_FORM)
# What stands between a question's number and its text: "Q1. ", "Q1: ", "Q1 — ".
AFTER_ID = re.compile(r"^(?:[\s:.,)]+|[\u2014\u2013-]\s+)")
# One id of a wait line with its markup and its note in round brackets, and what separates two of them.
WAIT_PIECE = re.compile(r"([*_`]*)(%s)([*_`]*)(?:\s*\([^()]*\))?([*_`]*)" % ID_FORM)
WAIT_SEP = re.compile(r"\s*[,;&+/]\s*|\s+")
# A line under a paragraph that does not continue it, besides a heading, a list item and a fence:
# a key of its own ("**Goal:** …"), a table row, a quote, a comment.
OWN_LINE = re.compile(r"^\s*(?:\*\*[^*]+(?:\*\*:|:\*\*)|\||>|<!--)")


class AssumeError(Exception):
    """A wrong call, a file that cannot be read or written, or a log that cannot take the entry.
    Nothing was written, unless the message names what was already saved."""


def _flat(text):
    return " ".join(text.split())


def _strip_lead(text, key):
    """The text without the id key, the marks and the separators it opens with."""
    bold = seen = False
    while True:
        mark, token = LEADING_MARK.match(text), LEAD_ID.match(text)
        if text.startswith("**"):
            bold, text = not bold, text[2:]
        elif mark:
            text = text[mark.end():]
        elif not seen and token and token.group(1).strip("[]").lower() == key:
            seen, text = True, text[token.end():]
        elif seen and AFTER_ID.match(text):
            text = AFTER_ID.sub("", text, count=1)
        else:
            return "**" + text if bold else text   # the bold opened before the id goes on after it


def _question(item, key):
    """The question on one line: the item's own text up to its first sub-item, code blocks left out."""
    kept, fence = [item["head"]], None
    for line in item["lines"][1:]:
        f = FENCE.match(line)
        if fence:
            fence = None if line.strip().startswith(fence) else fence
        elif f:
            fence = f.group(1)
        elif ITEM.match(line) or WAIT.match(line) or PLAN_AGAIN.match(line):
            break
        else:
            kept.append(line)
    return _strip_lead(_flat(" ".join(kept)), key)


def _norm(text, key):
    """A question's text as two spellings of it compare: no id, marks, markup, runs of spaces or case."""
    return _flat(re.sub(r"[*_`]", "", _strip_lead(_flat(text), key))).casefold()


def _decision(options, n):
    """The text option n is logged with. One that opens with "deferred" would read as a deferral."""
    text = options[n]["text"]
    return "option %d: %s" % (n + 1, text) if PUT_OFF.match(text) else text


class _File:
    """A text file as lines with their endings, written once through a temporary file beside it."""

    def __init__(self, path):
        self.path = path
        try:
            with open(path, encoding="utf-8", newline="") as f:
                self.raw = f.readlines()
        except FileNotFoundError:
            self.raw = []
        except (OSError, UnicodeError) as e:
            raise AssumeError("cannot read %s: %s" % (path, e))
        self.lines = [l.rstrip("\r\n") + "\n" for l in self.raw]
        self.eol = "\r\n" if self.raw and self.raw[0].endswith("\r\n") else "\n"

    def write(self, raw):
        real = os.path.realpath(self.path)
        tmp = os.path.join(os.path.dirname(real), ".%s.%d.tmp" % (os.path.basename(real), os.getpid()))
        try:
            with open(tmp, "w", encoding="utf-8", newline="") as f:
                f.write("".join(raw))
            if os.path.exists(real):
                os.chmod(tmp, os.stat(real).st_mode & 0o7777)
            os.replace(tmp, real)
        finally:
            if os.path.exists(tmp):
                os.unlink(tmp)


class _Doc(_File):
    def __init__(self, path):
        super().__init__(path)
        self.items = [i for i in items(path, self.lines, [])
                      if not (WAIT.match(i["lines"][0]) or PLAN_AGAIN.match(i["lines"][0]))]
        for i in self.items:
            i["doc"], i["key"], i["mark"] = self, item_id(i["head"]), closing_mark(i["head"])

    def edited(self, marked, decided):
        """The raw lines with these lines' items marked and the decided ids out of the wait lines."""
        out = list(self.raw)
        for n in marked:
            at = ITEM.match(self.lines[n - 1]).start(2)
            out[n - 1] = out[n - 1][:at] + "[ASSUMED] " + out[n - 1][at:]
        for n, line in outside_code(self.lines):
            body = line.rstrip("\n")
            wait = WAIT.match(body)
            if wait and _stands_alone(self.lines, n):
                rest = _wait_without(wait.group(1), decided)
                out[n] = "" if rest is None else body[:wait.start(1)] + rest + self.raw[n][len(body):]
        return out


def _wait_without(rest, decided):
    """A wait line's text without the decided ids, each going with its note; None when no id is left.
    A text that holds anything but ids, their notes, separators and markup is returned as it is."""
    body = rest.strip()
    pieces, at = [], 0
    while True:
        m = WAIT_PIECE.match(body, at)
        if not m or m.group(1) != (m.group(3) + m.group(4))[::-1]:
            return rest
        sep = WAIT_SEP.match(body, m.end())
        pieces.append((m.group(2).strip("[]").lower() in decided, m.group(0), sep.group(0) if sep else ""))
        if m.end() == len(body):
            break
        if not sep:
            return rest
        at = sep.end()
    kept = [(text, sep) for gone, text, sep in pieces if not gone]
    if not kept:
        return None
    if len(kept) == len(pieces):
        return rest
    start = len(rest) - len(rest.lstrip())
    return rest[:start] + "".join(t + s for t, s in kept[:-1]) + kept[-1][0] + rest[start + len(body):]


def _stands_alone(lines, n):
    """True when the wait line n is whole on its line: the next line does not continue it, and no
    deeper line stands under it when it is a list item."""
    after = lines[n + 1] if n + 1 < len(lines) else ""
    if after.strip() and not any(form.match(after) for form in (HEADING, ITEM, FENCE, OWN_LINE)):
        return False
    if ITEM.match(lines[n]):
        under = next((l for l in lines[n + 1:] if l.strip()), "")
        return not under or indent(under.expandtabs(4)) <= indent(lines[n].expandtabs(4))
    return True


def _with_entries(log, entries):
    """The log file's lines with the entries at the end of its last log section."""
    raw, eol = list(log.raw), log.eol
    if not any(l.strip() for l in raw):
        raw = ["# Questions" + eol]
    end = None
    for _, end in log_sections(log.lines):
        pass
    if end in (None, len(raw)) and not raw[-1].endswith(("\n", "\r")):
        raw[-1] += eol
    if end is None:
        raw += [eol] * bool(raw[-1].strip()) + ["## Open Questions Log" + eol]
        end = len(raw)
    at = end
    while not raw[at - 1].strip():
        at -= 1
    # Entries stand line under line; after a heading or a paragraph comes a blank line.
    before = [] if re.match(r"- |\s", raw[at - 1]) else [eol]
    after = [eol] if at == end and end < len(raw) else []
    return raw[:at] + before + [l + eol for e in entries for l in e] + after + raw[at:]


def assume(paths, log_path, stage, only, pick, reason, today):
    """Decide the open questions of paths by their recommended option, or one of them by pick.
    A question that has not exactly one is left, with pick too.

    only is a list of ids or None; pick is (id, option number from 1) or None, reason its why.
    Returns the lines to print, one per question in source order. Raises AssumeError, with nothing
    written, on a wrong id, option number or reason, on a file that cannot be read and on a log that
    cannot take the entry; and on a file that cannot be written, naming those already saved.
    """
    docs = {}
    for path in paths:
        docs.setdefault(os.path.realpath(path), path)
    if os.path.realpath(log_path) in docs:
        raise AssumeError("the log is not an artifact: " + log_path)
    if not os.path.isdir(os.path.dirname(os.path.realpath(log_path))):
        raise AssumeError("no folder for the log: " + log_path)
    reason = _flat(reason)
    if pick and not reason:
        raise AssumeError("--pick needs the reason on stdin")
    docs = [_Doc(path) for path in docs.values()]
    log = _File(log_path)
    logged, unread = read_log(log.lines), unread_ids(log.lines)

    by_key = {}
    for i in (i for d in docs for i in d.items):
        by_key.setdefault(i["key"], []).append(i)
    wanted = [pick[0].strip("[]").lower()] if pick else only and [k.strip("[]").lower() for k in only]
    for key in wanted or []:
        if key not in by_key:
            raise AssumeError("no such question: " + key)

    out, entries, marked, decided, expected = [], [], [], set(), {}
    seen = set()
    for i in (i for d in docs for i in d.items):
        key = i["key"]
        if wanted and key not in wanted or key in seen:
            continue
        if key is None:
            if not i["mark"]:
                out.append("left %s:%d" % (i["artifact"], i["line"]))
            continue
        # The copies the call is about: the open ones, and with pick those an agent decided too.
        copies = [c for c in by_key[key] if not c["mark"] or (pick and c["mark"] == "ASSUMED")]
        held = owner_mark(c["mark"] for c in by_key[key])
        if not copies and not (pick and held):
            continue
        seen.add(key)
        name = written_id((copies or [i])[0]["head"])
        if not copies:
            out.append("%s %s" % (held, name))
            continue
        # A copy without options, carried over from another document, leaves them to the others.
        choices = list(filter(None, (record(c)["options"] for c in copies)))
        options = choices[-1] if choices else []
        # The reason of a recommendation is no part of the option: copies may word it differently.
        bare = [read_options(c["lines"][1:], indent(c["lines"][0]), reasons=False) for c in copies]
        differ = len({tuple((o["text"], o["recommended"]) for o in b) for b in bare if b}) > 1

        entry = logged.get(key)
        question = _question(copies[0], key)
        asked = {_norm(_question(c, key), key) for c in copies}
        if entry and entry["question"]:
            asked.add(_norm(entry["question"], key))
        last = entry["decision"] if entry else ""
        if key in unread:   # it may be the owner's answer
            out.append("conflict " + name)
            continue
        if PUT_OFF.match(last):
            out.append("deferred " + name)
            continue
        # The log reader takes C<number> under Plan for the estimation gate's, never for a question.
        if len(asked) > 1 or (stage.lower() == "plan" and GATE_ID.match(key)):
            out.append("conflict " + name)
            continue
        if held or (last and not by_agent(entry)):
            out.append("%s %s" % (held or "owner", name))
            continue
        if differ:
            out.append("conflict " + name)
            continue

        advised = [n for n, o in enumerate(options) if o["recommended"]]
        sound = len(advised) == 1 and options[advised[0]]["text"]
        if pick and not sound:   # with no recommendation the question is the owner's
            out.append("left " + name)
            continue
        if pick:
            if not (1 <= pick[1] <= len(options) and options[pick[1] - 1]["text"]):
                raise AssumeError("no option %d in %s" % (pick[1], name))
            taken = pick[1] - 1
        elif last:
            taken = None   # the agent's earlier decision stands
        elif sound:
            taken = advised[0]
        else:
            out.append("left " + name)
            continue
        if taken is not None and _flat(last) not in [_decision(c, taken) for c in choices]:
            others = [n for n in range(len(options)) if n != taken]
            rejected = [options[n]["text"] for n in others] or ["none offered"]
            if pick:
                why = next((k for k, n in enumerate(others) if n in advised), -1)
                rejected[why] += " \u2014 " + reason
            expected[key] = _decision(options, taken)
            entries.append([
                ("- [%s] %s \u2014 **Question:** %s" % (stage, name, question)).rstrip(),
                "  **Decision:** " + expected[key],
                "  **Rejected:** " + "; ".join(rejected),
                "  **Decided by:** agent (%s, auto), %s" % (stage, today),
            ])
        out.append("assumed " + name)
        marked += [c for c in copies if not c["mark"]]
        decided.add(key)

    writes = [(d, d.edited([c["line"] for c in marked if c["doc"] is d], decided)) for d in docs]
    if entries:
        new = _with_entries(log, entries)
        read = read_log(new)
        if any(read.get(k, {}).get("decision") != d or not by_agent(read[k]) for k, d in expected.items()):
            raise AssumeError("the log cannot take an entry, look for an unclosed code block: " + log_path)
        # The log first: a call cut short after it leaves items that the next call only marks.
        writes.insert(0, (log, new))
    saved = []
    for f, raw in writes:
        if raw == f.raw:
            continue
        try:
            f.write(raw)
        except (OSError, UnicodeError) as e:
            raise AssumeError("cannot write %s: %s%s" % (f.path, e, "; already saved: " + ", ".join(saved) if saved else ""))
        saved.append(f.path)
    return out
