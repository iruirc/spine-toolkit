#!/usr/bin/env bash
# Reads the findings of a Review.md by their ids, and the owner's typed reply against them.
# How the orchestrator uses it: skills/orchestrator/SKILL.md → The fix choice.
# What a finding and its id look like: scripts/lib/review_findings.py.
#
# Usage: scripts/fix-choice.sh list <Review.md> [--only <id>…] [--plan <Plan.md> --round <n>]
#          One line per finding, "finding id=<id> section=<section> ways=<N> deferred=<0|1> title=<title>";
#          deferred=1 when it carries **Not now:**, and then the next line is "not_now text=<text>",
#          the text after the label; then one line per way its **Ways:** label lists,
#          "way id=<id> recommended=<0|1> text=<text>" (ways=0 and no way line without the label); a bold finding
#          without an id is printed with id=?, so "all" can still take it; --only keeps the findings
#          it names.
#          --plan and --round come together: the mark round <n> left in Plan.md under the section
#          "Review fixes <n>" (scripts/lib/round_notes.py). The finding line then carries
#          "left=<left>" before deferred: validation, done or owner as the round marked it, "-"
#          for a finding the round did not leave, and after its way lines one line per decision
#          the round offers the owner, "decision id=<id> recommended=<0|1> text=<text>". Without
#          --plan the output has no left field and no decision line.
#          Exit 0; 1 no finding; 2 a finding without an id or a duplicate id, or a problem with
#          the marks of the round (each on stderr as "fix-choice: <line>: <message>", the findings
#          still printed), usage, a missing file.
#        scripts/fix-choice.sh parse <Review.md> [--only <id>…] [--prompt <file>]   (the reply on stdin)
#          The flags come in any order. --prompt names the file of the prompt the owner answered:
#          a reply line that says what a prompt line of two words or more says, or that is one of
#          two or more consecutive lines the prompt says together, as a wrapped line's halves are
#          (scripts/lib/prompt_echo.py: emphasis and code marks, markers, quotes and spacing
#          aside; a list marker needs whitespace after it, so "1.5 cm" and "-5" keep theirs; a line
#          that is only a review id, with or without a colon, is never a candidate, not even as
#          half of a wrap), is echo when it names a finding of the review or sits next to another such line,
#          so a line the owner typed alone to name a way copied from the prompt is the owner's. Echo
#          is printed first as "dropped text=<line>", and the ids are read from the lines left. Only
#          echo left names nothing, so exit 1.
#          "named id=<id> bare=<0|1>" for each finding the reply names as a word of its own, once, in
#          the order of its first mention: an exact id first, else the one id equal to it but for case.
#          A mention's own text runs from its end to the next mention (named or unknown, a range
#          being one) or to the end of the reply; the text before the first mention belongs to every
#          id. bare=1 when neither holds a word for any mention of the id: punctuation, backticks and
#          the fillers (ok, okay, yes, too, also, and, both and their Russian kin) are not words, a verb
#          like "fix" is.
#          "unknown token=<t>" for a word shaped like an id whose letters some id of the file has,
#          but which names no finding here (m7 beside m1…m3; one outside --only). Words of other
#          letters (R2, phase 2) are not ids and are not reported. A range of one letter - m1-m3,
#          m1–m3, m1…m3, m1..m3 - names every finding between its ends as well.
#          "leave id=<id>" in place of its named line for an id the reply leaves as it is, so no round
#          takes it: once punctuation, case and the fillers are set aside, a mention of it says one
#          phrase of LEAVE_PHRASES ("leave", "leave as is", "skip it", "don't touch" and their Russian
#          kin) and no mention gives it other words. A mention says the phrase when its own text is the
#          phrase ("s1: leave"), or it has no words of its own and the phrase ends the text before it -
#          the intro ("leave s1 s2"), or an earlier id's text that has words before the phrase, or any
#          text when the reply has words before its first id ("m1: rename. Leave s1", "fix m1, leave
#          s1"); such a phrase is then not the earlier id's. "s1: leave, but rename the test" is a way.
#          Exit 0 a finding named or left and nothing unknown; 1 nothing named or left; 3 something unknown;
#          2 usage, a missing file, a --prompt with no value or a file that cannot be read. The
#          problems of the file go to stderr as for list.
#        scripts/fix-choice.sh check-line <Review.md> [--only <id>…]   (the offered line on stdin)
#          Checks the line the orchestrator offers before it prints it. Reads it as parse does, without
#          --prompt, and prints "deferred id=<id> text=<not now>" for each finding with **Not now:**
#          the line names - bare or with a way - in the order of its first mention, then parse's
#          "unknown token=<t>" lines. A finding the line leaves, or does not name, is fine.
#          Exit 0 nothing deferred named and nothing unknown, an empty line included; 4 a deferred
#          finding named, whatever else; 3 something unknown; 2 usage, a missing file.
#        scripts/fix-choice.sh pending <Plan.md>
#          "true" when an unticked item of any "Review fixes <n>" section carries a line
#          "→ Validation" (scripts/lib/round_notes.py), else "false"; a missing Plan.md is "false".
#          The orchestrator sends it as the contract's validation_pending. Exit 0; 2 usage.
#        scripts/fix-choice.sh carry-check <old Review.md> <new Review.md> [--done <Done.md>] [--restore]
#          The For Done items of the previous review a re-review must carry (scripts/lib/for_done_carry.py):
#          an item is open unless its id opens an entry of "Review findings closed" in the Done.md --done
#          names. One line per open item, in the order of the old file: "lost id=<id> title=<title>" when
#          the new file has no item with its id, "changed id=<id> title=<title>" when its text differs, a
#          "**Dropped:**" line and trailing spaces aside; an item carried with a "**Dropped:**" line is
#          fine. --restore appends each lost item word for word to the new file's For Done section, or
#          writes the section before the closing block, and prints "restored id=<id> title=<title>" in
#          place of its lost line. Exit 0 nothing lost or changed (after --restore, nothing changed);
#          5 a lost or changed line, or a restore that would not take (the file is left as it was);
#          2 usage, a file that cannot be read, a problem of the new file (on stderr as for list). A
#          problem of the old file is only a warning on stderr: the archive is not the reviewer's to fix.
set -uo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# The program is python's stdin, so the reply goes in on fd 3.
exec 3<&0
exec python3 - "$HERE/lib" "$@" <<'PY'
import os, sys
sys.path.insert(0, sys.argv[1])
import re
from prompt_echo import strip_echo
from review_findings import read
from round_notes import read as read_round, validation_pending
import for_done_carry

USAGE = ('usage: fix-choice.sh list <Review.md> [--only <id>...] [--plan <Plan.md> --round <n>]'
         ' | parse <Review.md> [--only <id>...] [--prompt <file>]'
         ' | check-line <Review.md> [--only <id>...] | pending <Plan.md>'
         ' | carry-check <old Review.md> <new Review.md> [--done <Done.md>] [--restore]')


def usage():
    print(USAGE, file=sys.stderr)
    sys.exit(2)


args = sys.argv[2:]
if args[:1] == ['pending']:
    if len(args) != 2:
        usage()
    try:
        with open(args[1], encoding='utf-8', errors='replace') as fh:
            plan_text = fh.read()
    except FileNotFoundError:
        plan_text = ''
    except OSError:
        print('fix-choice: cannot read the plan: %s' % args[1], file=sys.stderr)
        usage()
    print('true' if validation_pending(plan_text) else 'false')
    sys.exit(0)
if args[:1] == ['carry-check']:
    files, done_path, do_restore = [], None, False
    rest = args[1:]
    i = 0
    while i < len(rest):
        if rest[i] == '--restore':
            do_restore = True
        elif rest[i] == '--done':
            if i + 1 >= len(rest):
                usage()
            done_path = rest[i + 1]
            i += 1
        elif rest[i].startswith('--'):
            usage()
        else:
            files.append(rest[i])
        i += 1
    if len(files) != 2:
        usage()

    def slurp(p):
        try:
            with open(p, encoding='utf-8', errors='replace') as fh:
                return fh.read()
        except OSError:
            print('fix-choice: cannot read %s' % p, file=sys.stderr)
            sys.exit(2)

    old_text, new_text = slurp(files[0]), slurp(files[1])
    for n, msg in read(old_text)[1]:
        print('fix-choice: warning: %s:%d: %s' % (files[0], n, msg), file=sys.stderr)
    bad = False
    for n, msg in read(new_text)[1]:
        print('fix-choice: %s:%d: %s' % (files[1], n, msg), file=sys.stderr)
        bad = True
    if bad:
        sys.exit(2)
    closed = for_done_carry.closed_ids(slurp(done_path)) if done_path else set()
    found = for_done_carry.compare(old_text, new_text, closed)
    lost = [b for kind, b in found if kind == 'lost']
    if do_restore and lost:
        result = for_done_carry.restore(new_text, old_text, lost)
        still = {b.id for kind, b in for_done_carry.compare(old_text, result, closed) if kind == 'lost'}
        if still:
            print('fix-choice: the restore did not take, the file is left as it was', file=sys.stderr)
            do_restore = False
        else:
            target = files[1]
            tmp = os.path.join(os.path.dirname(os.path.abspath(target)), '.%s.carry' % os.path.basename(target))
            with open(tmp, 'w', encoding='utf-8') as fh:
                fh.write(result)
            os.replace(tmp, target)
    left = False
    for kind, b in found:
        if kind == 'lost' and do_restore:
            kind = 'restored'
        else:
            left = True
        print('%s id=%s title=%s' % (kind, b.id, b.title))
    sys.exit(5 if left else 0)
if len(args) < 2 or args[0] not in ('list', 'parse', 'check-line'):
    usage()
cmd, path, rest = args[0], args[1], args[2:]
only = None
prompt_file = None
plan_file = None
round_n = None
i = 0
while i < len(rest):
    flag = rest[i]
    i += 1
    if flag == '--only':
        only = []
        while i < len(rest) and not rest[i].startswith('--'):
            only.append(rest[i])
            i += 1
        if not only:
            usage()
    elif flag == '--prompt' and cmd == 'parse':
        if i >= len(rest):
            usage()
        prompt_file = rest[i]
        i += 1
    elif flag in ('--plan', '--round') and cmd == 'list':
        if i >= len(rest):
            usage()
        if flag == '--plan':
            plan_file = rest[i]
        else:
            if not rest[i].isascii() or not rest[i].isdigit() or int(rest[i]) < 1:
                usage()
            round_n = int(rest[i])
        i += 1
    else:
        usage()
if (plan_file is None) != (round_n is None):
    usage()
plan = None
if plan_file is not None:
    try:
        with open(plan_file, encoding='utf-8', errors='replace') as fh:
            plan = fh.read()
    except OSError:
        print('fix-choice: cannot read the plan: %s' % plan_file, file=sys.stderr)
        usage()
prompt = None
if prompt_file is not None:
    try:
        with open(prompt_file, encoding='utf-8', errors='replace') as fh:
            prompt = fh.read()
    except OSError:
        print('fix-choice: cannot read the prompt: %s' % prompt_file, file=sys.stderr)
        usage()
if not os.path.isfile(path):
    print('fix-choice: no such file: %s' % path, file=sys.stderr)
    sys.exit(2)

with open(path, encoding='utf-8', errors='replace') as fh:
    findings, problems = read(fh.read())
for n, message in problems:
    print('fix-choice: %d: %s' % (n, message), file=sys.stderr)
letters = {re.sub(r'\d', '', f.id).casefold() for f in findings if f.id}
review_ids = [f.id for f in findings if f.id]
if only is not None:
    findings = [f for f in findings if f.id in only]

if cmd == 'list':
    notes = {}
    if plan is not None:
        notes, round_problems = read_round(plan, round_n)
        for n, message in round_problems:
            print('fix-choice: %d: %s' % (n, message), file=sys.stderr)
        problems = problems + round_problems
    for f in findings:
        fid = f.id or '?'
        note = notes.get(f.id) if f.id else None
        left = '' if plan is None else ' left=%s' % (note.left if note else '-')
        print('finding id=%s section=%s ways=%d%s deferred=%d title=%s'
              % (fid, f.section, len(f.ways), left, int(f.not_now is not None), f.title))
        if f.not_now is not None:
            print('not_now text=%s' % f.not_now)
        for w in f.ways:
            print('way id=%s recommended=%d text=%s' % (fid, int(w.recommended), w.text))
        for d in (note.decisions if note else ()):
            print('decision id=%s recommended=%d text=%s' % (fid, int(d.recommended), d.text))
    sys.exit(2 if problems else 0 if findings else 1)

TOKEN = re.compile(r'(?<![\w`])`?([A-Za-z]{1,2})(\d{1,3})`?(?!\w)')
RANGE = re.compile(r'(?<![\w`])`?([A-Za-z]{1,2})(\d{1,3})`?\s*(?:-|\u2013|\u2026|\.\.)\s*`?([A-Za-z]{1,2})(\d{1,3})`?(?!\w)')
ids = [f.id for f in findings if f.id]
FILLERS = {'ok', 'okay', 'yes', 'too', 'also', 'and', 'both',
           '\u0434\u0430', '\u043e\u043a', '\u0430\u0433\u0430', '\u0442\u043e\u0436\u0435', '\u0442\u0430\u043a\u0436\u0435', '\u0438', '\u0430', '\u043e\u0431\u0430', '\u043e\u0431\u0435'}
# The way out: an id whose words are only one of these phrases is left, not named. Compared after phrase().
LEAVE_PHRASES = ('leave', 'leave as is', 'leave it', 'skip', 'leave as it is', 'leave it as it is', 'leave it as is',
                 'skip it', 'leave alone', 'leave it alone', "don't touch", 'do not touch',
                 '\u043f\u0440\u043e\u043f\u0443\u0441\u0442\u0438', '\u043e\u0441\u0442\u0430\u0432\u044c \u044d\u0442\u043e',
                 '\u043e\u0441\u0442\u0430\u0432\u0438\u0442\u044c \u044d\u0442\u043e',
                 '\u043e\u0441\u0442\u0430\u0432\u0438\u0442\u044c', '\u043e\u0441\u0442\u0430\u0432\u044c',
                 '\u043e\u0441\u0442\u0430\u0432\u0438\u0442\u044c \u043a\u0430\u043a \u0435\u0441\u0442\u044c',
                 '\u043e\u0441\u0442\u0430\u0432\u044c \u043a\u0430\u043a \u0435\u0441\u0442\u044c',
                 '\u043d\u0435 \u0442\u0440\u043e\u0433\u0430\u0442\u044c', '\u043d\u0435 \u0442\u0440\u043e\u0433\u0430\u0439',
                 '\u043f\u0440\u043e\u043f\u0443\u0441\u0442\u0438\u0442\u044c')
named, unknown = [], []
with open(3, encoding='utf-8', errors='replace', closefd=False) as fh:
    reply = fh.read()
if prompt is not None:
    reply, dropped = strip_echo(reply, prompt, review_ids)
    for line in dropped:
        print('dropped text=%s' % line)

# The mentions: a token that names a finding or is reported unknown, or a range of one letter, which
# also holds the tokens at its ends. Each is (start, end, the ids it names, the tokens it reports), in
# the order they come; the ids of a range in order, its inside right after its first end.
def resolve(token):
    return token if token in ids else next((i for i in ids if i.casefold() == token.casefold()), None)


def reported(token):
    return re.match(r'[A-Za-z]+', token).group().casefold() in letters


ranges = [m for m in RANGE.finditer(reply) if m.group(1) == m.group(3)]
mentions = []
for m in ranges:
    first, last = m.group(1) + m.group(2), m.group(3) + m.group(4)
    tokens = [first] + [m.group(1) + str(k) for k in range(int(m.group(2)) + 1, int(m.group(4)))] + [last]
    ends = {first, last}
    hits = [h for h in map(resolve, tokens) if h]
    bad = [t for t in tokens if t in ends and not resolve(t) and reported(t)]
    if hits or bad:
        mentions.append((m.start(), m.end(), hits, bad))
for m in TOKEN.finditer(reply):
    if any(s <= m.start() < e for s, e, _, _ in mentions):
        continue
    token = m.group(1) + m.group(2)
    hit = resolve(token)
    if hit or reported(token):
        mentions.append((m.start(), m.end(), [hit] if hit else [], [] if hit else [token]))
mentions.sort()


def phrase(text):
    return ' '.join(w for w in (w.casefold() for w in re.findall(r'[^\W_]+', text)) if w not in FILLERS)


def words(text):
    return phrase(text) != ''


LEAVE = {phrase(p) for p in LEAVE_PHRASES}
LONGEST = max(len(p.split()) for p in LEAVE)


def head(text):
    """The words of text before the leave phrase it ends with, or None when it ends with none."""
    ws = phrase(text).split()
    for k in range(min(len(ws), LONGEST), 0, -1):
        if ' '.join(ws[-k:]) in LEAVE:
            return ws[:-k]
    return None


intro = reply[:mentions[0][0]] if mentions else ''
owns = [reply[end:mentions[n + 1][0] if n + 1 < len(mentions) else len(reply)]
        for n, (start, end, hits, bad) in enumerate(mentions)]
# A leave phrase ending the text before a mention is that mention's when the text has words before
# the phrase, or the reply has words before its first id: "fix m1, leave s1", "m1: rename. Leave s1".
# Otherwise it is the earlier id's own: "m1: leave s1" leaves m1. The intro's is the first mention's.
prefix = []
for n in range(len(mentions)):
    h = head(intro if n == 0 else owns[n - 1])
    prefix.append(h is not None and (n == 0 or bool(h) or words(intro)))
# A mention's own words for leave: its own text, less a leave phrase the next mention took.
own_words = [head(owns[n]) if n + 1 < len(mentions) and prefix[n + 1] else phrase(owns[n]).split()
             for n in range(len(mentions))]
# marked: the mention says leave - its own words are a leave phrase, or it has no words of its own and
# a leave phrase stands before it, or before the run of such mentions it ends.
marked, way, chain = [], [], False
for n in range(len(mentions)):
    said = ' '.join(own_words[n])
    chain = not said and (prefix[n] or chain)
    marked.append(said in LEAVE or chain)
    way.append(bool(said) and said not in LEAVE)
texts = {}
left = set()
spoken_way = set()
for n, (start, end, hits, bad) in enumerate(mentions):
    for hit in hits:
        if hit not in named:
            named.append(hit)
            texts[hit] = [intro] if words(intro) else []
        if words(owns[n]):
            texts[hit].append(owns[n])
        if marked[n]:
            left.add(hit)
        if way[n]:
            spoken_way.add(hit)
    for token in bad:
        if token not in unknown:
            unknown.append(token)
# An id is left when a mention of it says leave and none gives it a way; else named as before.
leaves = {i for i in named if i in left and i not in spoken_way}
if cmd == 'check-line':
    by_id = {f.id: f for f in findings if f.id}
    deferred = [i for i in named if i not in leaves and by_id[i].not_now is not None]
    for i in deferred:
        print('deferred id=%s text=%s' % (i, by_id[i].not_now))
    for t in unknown:
        print('unknown token=%s' % t)
    sys.exit(4 if deferred else 3 if unknown else 0)
for i in named:
    if i in leaves:
        print('leave id=%s' % i)
    else:
        print('named id=%s bare=%d' % (i, 0 if texts[i] else 1))
for t in unknown:
    print('unknown token=%s' % t)
sys.exit(3 if unknown else 0 if named else 1)
PY
