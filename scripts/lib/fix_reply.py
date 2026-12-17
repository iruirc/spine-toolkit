"""The owner's typed reply to a fix choice, read against the ids of a review.

`read_reply` finds the mentions of finding ids in the reply: a token such as `m1`, with or without
backticks, or a range of one letter such as `m1-m3`, which names every finding between its ends. It
says which ids the reply names, which of them it leaves as they are ("leave", "skip it" and their
Russian kin), which tokens are shaped like an id of the review but name no finding in scope, and, for
each named id, the texts of the reply that are its own words, trimmed of the punctuation that joins them
to their id (see _trim). An id with no such text is named bare.

A mention's own text runs from its end to the next mention or to the end of the reply; the text before
the first mention belongs to every id. A list is a run of mentions with no words and none of `; . ! ?`
or a line break between neighbours ("m1, m2 and s1"); the own text of its last mention belongs to every
id of it. Punctuation, backticks and the fillers (ok, yes, both and their Russian kin) are not words.
The rules in full are in the header of scripts/fix-choice.sh.

Read by scripts/fix-choice.sh (parse, check-line).
"""
import re
from dataclasses import dataclass

TOKEN = re.compile(r'(?<![\w`])`?([A-Za-z]{1,2})(\d{1,3})`?(?!\w)')
RANGE = re.compile(r'(?<![\w`])`?([A-Za-z]{1,2})(\d{1,3})`?\s*(?:-|–|…|\.\.)\s*`?([A-Za-z]{1,2})(\d{1,3})`?(?!\w)')
# What ends a list of ids: a gap between two mentions that holds one of these is not a list's inside.
BREAKER = re.compile(r'[;.!?\n]')
FILLERS = {'ok', 'okay', 'yes', 'too', 'also', 'and', 'both',
           'да', 'ок', 'ага', 'тоже', 'также', 'и', 'а', 'оба', 'обе'}
# The way out: an id whose words are only one of these phrases is left, not named. Compared after _phrase().
LEAVE_PHRASES = ('leave', 'leave as is', 'leave it', 'skip', 'leave as it is', 'leave it as it is', 'leave it as is',
                 'skip it', 'leave alone', 'leave it alone', "don't touch", 'do not touch',
                 'пропусти', 'оставь это',
                 'оставить это',
                 'оставить', 'оставь',
                 'оставить как есть',
                 'оставь как есть',
                 'не трогать', 'не трогай',
                 'пропустить')


@dataclass
class Reply:
    named: list[str]                # every id the reply names or leaves, in order of first mention
    leaves: set[str]                # ids left (a subset of named)
    unknown: list[str]              # tokens shaped like an id of the review that name no finding here
    pieces: dict[str, list[str]]    # per id in named: the intro and the text of each list it is in, when they have words, trimmed


def _phrase(text):
    return ' '.join(w for w in (w.casefold() for w in re.findall(r'[^\W_]+', text)) if w not in FILLERS)


def _words(text):
    return _phrase(text) != ''


_LEAVE = {_phrase(p) for p in LEAVE_PHRASES}
_LONGEST = max(len(p.split()) for p in _LEAVE)


def _head(text):
    """The words of text before the leave phrase it ends with, or None when it ends with none."""
    ws = _phrase(text).split()
    for k in range(min(len(ws), _LONGEST), 0, -1):
        if ' '.join(ws[-k:]) in _LEAVE:
            return ws[:-k]
    return None


def _cut_leave(text):
    """text without the leave phrase it ends with, cut at the first character of the phrase's first
    word and found by the same word comparison as _head(); text itself when it ends with none."""
    words = [(m.group().casefold(), m.start()) for m in re.finditer(r'[^\W_]+', text)]
    words = [(w, at) for w, at in words if w not in FILLERS]
    for k in range(min(len(words), _LONGEST), 0, -1):
        if ' '.join(w for w, _ in words[-k:]) in _LEAVE:
            return text[:words[-k][1]]
    return text


def _trim(text):
    """A piece without the punctuation that joins it to its id: leading whitespace and : — – - , on its
    first line, and trailing whitespace and ;. A separator after a line break is the owner's own (a list
    bullet), and a - or – right before a digit is a sign ("-5 pt"): both stay."""
    i, first_line = 0, True
    while i < len(text):
        c = text[i]
        if c.isspace():
            first_line = first_line and c != '\n'
        elif not (first_line and c in ':—–,-') or (c in '-–' and text[i + 1:i + 2].isdigit()):
            break
        i += 1
    return re.sub(r'[\s;]+$', '', text[i:])


def _mentions(reply, ids, letters):
    """The mentions: a token that names a finding or is reported unknown, or a range of one letter,
    which also holds the tokens at its ends. Each is (start, end, the ids it names, the tokens it
    reports), in the order they come; the ids of a range in order, its inside right after its first end."""
    def resolve(token):
        return token if token in ids else next((i for i in ids if i.casefold() == token.casefold()), None)

    def reported(token):
        return re.match(r'[A-Za-z]+', token).group().casefold() in letters

    found = []
    for m in RANGE.finditer(reply):
        if m.group(1) != m.group(3):
            continue
        first, last = m.group(1) + m.group(2), m.group(3) + m.group(4)
        tokens = [first] + [m.group(1) + str(k) for k in range(int(m.group(2)) + 1, int(m.group(4)))] + [last]
        ends = {first, last}
        hits = [h for h in map(resolve, tokens) if h]
        bad = [t for t in tokens if t in ends and not resolve(t) and reported(t)]
        if hits or bad:
            found.append((m.start(), m.end(), hits, bad))
    for m in TOKEN.finditer(reply):
        if any(s <= m.start() < e for s, e, _, _ in found):
            continue
        token = m.group(1) + m.group(2)
        hit = resolve(token)
        if hit or reported(token):
            found.append((m.start(), m.end(), [hit] if hit else [], [] if hit else [token]))
    found.sort()
    return found


def read_reply(reply, ids, letters):
    """Read `reply` against `ids`, the findings in scope; `letters` are the casefolded letter parts
    of every id of the review, so a token of such letters that names no finding here is unknown."""
    mentions = _mentions(reply, ids, letters)
    intro = reply[:mentions[0][0]] if mentions else ''
    owns = [reply[end:mentions[n + 1][0] if n + 1 < len(mentions) else len(reply)]
            for n, (start, end, hits, bad) in enumerate(mentions)]
    # A leave phrase ending the text before a mention is that mention's when the text has words before
    # the phrase, or the reply has words before its first id: "fix m1, leave s1", "m1: rename. Leave s1".
    # Otherwise it is the earlier id's own: "m1: leave s1" leaves m1. The intro's is the first mention's.
    prefix = []
    for n in range(len(mentions)):
        h = _head(intro if n == 0 else owns[n - 1])
        prefix.append(h is not None and (n == 0 or bool(h) or _words(intro)))
    # A mention's own words for leave: its own text, less a leave phrase the next mention took.
    own_words = [_head(owns[n]) if n + 1 < len(mentions) and prefix[n + 1] else _phrase(owns[n]).split()
                 for n in range(len(mentions))]
    # A list is a run of mentions with no words and no breaker between neighbours; it shares the own
    # text of its last mention, so it shares what that text says: leave or a way.
    lists = []
    for n in range(len(mentions)):
        if n > 0 and not _words(owns[n - 1]) and not BREAKER.search(owns[n - 1]):
            lists[-1].append(n)
        else:
            lists.append([n])
    # marked: the list says leave - its words are a leave phrase, or it has no words and a leave phrase
    # stands before it. way: it says anything else. Both go to every mention of the list.
    marked, way, text = {}, {}, {}
    for members in lists:
        said = ' '.join(own_words[members[-1]])
        for n in members:
            marked[n] = said in _LEAVE or (not said and prefix[members[0]])
            way[n] = bool(said) and said not in _LEAVE
            text[n] = owns[members[-1]]
            # A leave phrase the next mention took off the end of the list's text is not the list's.
            if members[-1] + 1 < len(mentions) and prefix[members[-1] + 1]:
                text[n] = _cut_leave(text[n])
    # The intro goes to every id, less a leave phrase the first mention took: "leave m1; m2" gives m2 no words.
    given_intro = _cut_leave(intro) if mentions and prefix[0] else intro
    named, unknown, texts = [], [], {}
    left, spoken_way = set(), set()
    for members in lists:
        given = set()
        for n in members:
            for hit in mentions[n][2]:
                if hit not in named:
                    named.append(hit)
                    texts[hit] = [_trim(given_intro)] if _words(given_intro) else []
                if hit not in given and _words(text[n]):
                    texts[hit].append(_trim(text[n]))
                given.add(hit)
                if marked[n]:
                    left.add(hit)
                if way[n]:
                    spoken_way.add(hit)
            for token in mentions[n][3]:
                if token not in unknown:
                    unknown.append(token)
    # An id is left when a list it is in says leave and none gives it a way; else named as before.
    leaves = {i for i in named if i in left and i not in spoken_way}
    return Reply(named, leaves, unknown, texts)
