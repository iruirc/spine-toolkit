"""The owner's typed reply to a fix choice, read against the ids of a review.

`read_reply` finds the mentions of finding ids in the reply: a token such as `m1`, with or without
backticks, or a range of one letter such as `m1-m3`, which names every finding between its ends. It
says which ids the reply names, which of them it leaves as they are ("leave", "skip it" and their
Russian kin), which tokens are shaped like an id of the review but name no finding in scope, and, for
each named id, the texts of the reply that are its own words, trimmed of the punctuation that joins them
to their id and of the connectors at their ends (see _trim). An id with no such text is named bare.

A mention's own text runs from its end to the next mention or to the end of the reply; the text before
the first mention belongs to every id. A list is a run of mentions with no words and none of `; . ! ?`
or a line break between neighbours ("m1, m2 and s1"); the own text of its last mention belongs to every
id of it, up to its last breaker when another list follows: what comes after that breaker is the next
list's lead, its words for the ids of that list ("skip s1; fix m1"). An id inside the words of the
mention before it, not right after a comma (alone or followed by connectors or fillers: "and", "but",
"also" and their Russian kin), with words right after it, is a reference ("m2: the same
guard as M1 in the parser"): it is named, with only the text before the first mention as its own, but
it never ends or splits the earlier text and never takes a leave; an id every mention of which is a
reference is in `refs_only`. Punctuation, backticks and the
fillers (ok, yes, both and their Russian kin) are not words. `!`, `?` and an ellipsis at the end are the
owner's; a lone final period is dropped. A lead, or the text left after a leave phrase is cut from a list's
own text, that holds only connectors and fillers has no words: "m1; but m2" names m2 bare. The rules in
full are in the header of scripts/fix-choice.sh.

Read by scripts/fix-choice.sh (parse, check-line) and scripts/run-file.sh (add-decision).
"""
import re
from dataclasses import dataclass, field

TOKEN = re.compile(r'(?<![\w`])`?([A-Za-z]{1,2})(\d{1,3})`?(?!\w)')
RANGE = re.compile(
    r'(?<![\w`])`?([A-Za-z]{1,2})(\d{1,3})`?\s*(?:-|–|…|\.\.)\s*`?([A-Za-z]{1,2})(\d{1,3})`?(?!\w)')
# What ends a list of ids: a gap between two mentions that holds one of these is not a list's inside.
BREAKER = re.compile(r'[;.!?\n]')
FILLERS = {'ok', 'okay', 'yes', 'too', 'also', 'and', 'both',
           'да', 'ок', 'ага', 'тоже', 'также', 'и', 'а', 'оба', 'обе'}
# The words that join a piece to the next or the last one ("skip m2 and fix m1"): a piece loses them at
# its ends, and "," plus them before an id still ends a way, so it is not a reference.
CONNECTORS = {'and', 'but', 'и', 'а', 'но'}
# The way out: an id whose words are only one of these phrases is left, not named.
# Compared after _phrase().
LEAVE_PHRASES = (
    'leave', 'leave as is', 'leave it', 'skip', 'leave as it is', 'leave it as it is', 'leave it as is',
    'skip it', 'leave alone', 'leave it alone', "don't touch", 'do not touch',
    'пропусти', 'пропустить', 'оставь', 'оставить',
    'оставь это', 'оставить это',
    'оставь как есть', 'оставить как есть',
    'не трогай', 'не трогать')


@dataclass
class Reply:
    named: list[str]                # every id the reply names or leaves, in order of first mention
    leaves: set[str]                # ids left (a subset of named)
    unknown: list[str]              # tokens shaped like an id of the review that name no finding here
    # per id in named: the intro and the text of each list it is in, when they have words, trimmed
    pieces: dict[str, list[str]]
    refs_only: set[str] = field(default_factory=set)    # ids in named that every mention names as a reference


def _phrase(text):
    return ' '.join(w for w in (w.casefold() for w in re.findall(r'[^\W_]+', text)) if w not in FILLERS)


def _words(text):
    return _phrase(text) != ''


JOINERS = FILLERS | CONNECTORS
_LEAVE = {_phrase(p) for p in LEAVE_PHRASES}
_LONGEST = max(len(p.split()) for p in _LEAVE)


def _only_joiners(text):
    """Whether text holds no word but connectors and fillers: nothing the owner said of an id."""
    return all(w.casefold() in JOINERS for w in re.findall(r'[^\W_]+', text))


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
    first line, then the connectors that open it, with the spaces and commas after each, while words
    remain after them ("and fix" is "fix", a lone "but" stays; a filler such as "too" or "both" at the
    start is the owner's words and stays); and trailing whitespace , and ;. A separator after a line
    break is the owner's own (a list bullet), and a - or – right before a digit is a sign ("-5 pt"):
    both stay. At the end it loses the fillers and connectors that only join
    it to the next id, with the , before them ("rename, and"), and a list marker - * or • standing alone
    after whitespace, the bullet of the next line's id. Before those it loses one final period that does
    not follow another, so "rename." is "rename" and "rename, and." is "rename"; an ellipsis, "!" and "?"
    are the owner's and stay, and a period after one of them goes ("rename?." is "rename?")."""
    i, first_line = 0, True
    while i < len(text):
        c = text[i]
        if c.isspace():
            first_line = first_line and c != '\n'
        elif not (first_line and c in ':—–,-') or (c in '-–' and text[i + 1:i + 2].isdigit()):
            break
        i += 1
    text = text[i:]
    while True:
        lead = re.match(r'[^\W_]+', text)
        rest = re.sub(r'^[\s,]+', '', text[lead.end():]) if lead else ''
        if lead and lead.group().casefold() in CONNECTORS and _words(rest):
            text = rest
        else:
            break
    text = re.sub(r'[\s;,]+$', '', text)
    if re.search(r'(?<!\.)\.$', text) and _words(text[:-1]):
        text = re.sub(r'[\s;,]+$', '', text[:-1])
    while True:
        word = re.search(r'(?<![^\W_])[^\W_]+$', text)
        if word and word.group().casefold() in JOINERS and _words(text[:word.start()]):
            text = re.sub(r'[\s;,]+$', '', text[:word.start()])
        elif re.search(r'\s[-*•]$', text):
            text = re.sub(r'[\s;,]+$', '', text[:-1])
        else:
            break
    return text


def _after_comma(before):
    """Whether before ends with a comma followed only by whitespace and connectors or fillers."""
    words = r'|'.join(re.escape(w) for w in sorted(JOINERS, key=len, reverse=True))
    return re.search(r',(?:\s*(?:%s)(?![^\W_]))*\s*$' % words, before, re.IGNORECASE) is not None


def _reference(before, after):
    """Whether a mention that is not the first stands inside the text of the mention before it
    ("m2: apply the guard M1 has"): words stand before it with no breaker since that mention's text
    began, and no leave phrase ends them, and it is followed directly by a word, not by : — – -, a
    breaker, another mention or the end. Fillers are not words on either side. A mention right after a
    comma, alone or followed only by connectors and fillers, is never a reference: "m1: rename, m2 fix
    the test" and "m1: rename, and m2 fix the test" name m2."""
    if BREAKER.search(before) or not _words(before) or _head(before) is not None \
            or _after_comma(before):
        return False
    for m in re.finditer(r'[^\W_]+|\s|.', after):
        g = m.group()
        if g == '\n':
            return False
        if g.isspace() or g.casefold() in FILLERS:
            continue
        return bool(re.fullmatch(r'[^\W_]+', g))
    return False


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
    found = _mentions(reply, ids, letters)
    # A reference - an id inside the words of the mention before it - ends no text and takes no leave;
    # it is named below with the intro as its only words, and a token of it naming no finding is unknown.
    mentions, refs = [], []
    for n, m in enumerate(found):
        after = reply[m[1]:found[n + 1][0] if n + 1 < len(found) else len(reply)]
        if mentions and _reference(reply[mentions[-1][1]:m[0]], after):
            refs.append(m)
        else:
            mentions.append(m)
    intro = reply[:mentions[0][0]] if mentions else ''
    owns = [reply[end:mentions[n + 1][0] if n + 1 < len(mentions) else len(reply)]
            for n, (start, end, hits, bad) in enumerate(mentions)]
    # A list is a run of mentions with no words and no breaker between neighbours; it shares the own
    # text of its last mention, so it shares what that text says: leave or a way.
    lists = []
    for n in range(len(mentions)):
        if n > 0 and not _words(owns[n - 1]) and not BREAKER.search(owns[n - 1]):
            lists[-1].append(n)
        else:
            lists.append([n])
    # The text after a list up to the next list is split in two: up to its last breaker it is the
    # list's own text; after it, the next list's lead, which opens that list's clause as the intro
    # opens the first one's. taken[k]: a leave phrase in front of list k is its own - one that ends
    # its lead or the intro, or one that ends a text with no breaker when that text has words before
    # the phrase or the reply has words before its first id ("fix m1, leave s1", "m1: rename. Leave
    # s1"); otherwise it is the earlier list's own ("m1: leave s1" leaves m1). A list such a phrase
    # took that is followed by another list with no breaker between gives all its text to that list's
    # lead ("leave s1, fix m1"). A phrase a list took is cut from the text it ended.
    taken = [_head(intro) is not None] if mentions else []
    own, lead = [], ['']
    for k, members in enumerate(lists):
        gap = owns[members[-1]]
        if k + 1 == len(lists):
            own.append(gap)
            break
        breakers = list(BREAKER.finditer(gap))
        if breakers:
            mine, ahead = gap[:breakers[-1].end()], gap[breakers[-1].end():]
            took = _head(ahead) is not None
        elif taken[k]:
            mine, ahead = '', gap
            took = _head(ahead) is not None
        else:
            mine, ahead = gap, ''
            h = _head(gap)
            took = h is not None and (bool(h) or _words(intro))
            mine = _cut_leave(mine) if took else mine
            mine = '' if took and _only_joiners(mine) else mine
        own.append(mine)
        ahead = _cut_leave(ahead) if took and ahead else ahead
        # A lead of only connectors ("m1; but m2") is no words of the next list.
        lead.append('' if _only_joiners(ahead) else ahead)
        taken.append(took)
    # The intro goes to every id, less a leave phrase the first mention took:
    # "leave m1; m2" gives m2 no words.
    given_intro = _cut_leave(intro) if mentions and taken[0] else intro
    named, unknown, texts = [], [], {}
    left, spoken_way = set(), set()
    for k, members in enumerate(lists):
        # marked: the list says leave - its own words are a leave phrase, or it has none and a leave
        # phrase stands before it. way: its own words say anything else. Both go to every mention of it.
        said = _phrase(own[k])
        marked = said in _LEAVE or (not said and taken[k])
        way = bool(said) and said not in _LEAVE
        parts = [_trim(t) for t in (lead[k], own[k]) if _words(t)]
        given = set()
        for n in members:
            for hit in mentions[n][2]:
                if hit not in named:
                    named.append(hit)
                    texts[hit] = [_trim(given_intro)] if _words(given_intro) else []
                if hit not in given:
                    texts[hit].extend(parts)
                given.add(hit)
                if marked:
                    left.add(hit)
                if way:
                    spoken_way.add(hit)
    for m in refs:
        for hit in m[2]:
            if hit not in texts:
                texts[hit] = [_trim(given_intro)] if _words(given_intro) else []
    # Named in the order of first mention, references included.
    named = list(dict.fromkeys(hit for m in found for hit in m[2]))
    for m in found:
        for token in m[3]:
            if token not in unknown:
                unknown.append(token)
    # An id is left when a list it is in says leave and none gives it a way; else named as before.
    leaves = {i for i in named if i in left and i not in spoken_way}
    refs_only = {hit for m in refs for hit in m[2]} - {hit for m in mentions for hit in m[2]}
    return Reply(named, leaves, unknown, texts, refs_only)
