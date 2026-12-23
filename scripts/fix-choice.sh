#!/usr/bin/env bash
# Reads the findings of a Review.md by their ids, and the owner's typed reply against them.
# How the orchestrator uses it: skills/orchestrator/SKILL.md → The fix choice.
# What a finding and its id look like: scripts/lib/review_findings.py.
# How a reply names, leaves and gives words to ids: scripts/lib/fix_reply.py (the rules are described below).
#
# Usage: scripts/fix-choice.sh list <Review.md> [--only <id>…] [--plan <Plan.md> --round <n>]
#          One line per finding, "finding id=<id> section=<section> ways=<N> deferred=<0|1> as_is=<0|1>
#          title=<title>" (one line); deferred=1 when it carries **Not now:**, and then the next line is
#          "not_now text=<text>", the text after the label; as_is=1 when it carries **Leave as is:**, and
#          then "as_is text=<text>" follows, after the not_now line of a finding with both;
#          then one line per way its **Ways:** label lists,
#          "way id=<id> recommended=<0|1> text=<text>" (ways=0 and no way line without the label); a bold
#          finding without an id is printed with id=?, so "all" can still take it; findings that share
#          an id are printed each on its own line; --only keeps the findings it names.
#          --plan and --round come together: the mark round <n> left in Plan.md under the section
#          "Review fixes <n>" (scripts/lib/round_notes.py). The finding line then carries
#          "left=<left>" before deferred: validation, done or owner as the round marked it, "-"
#          for a finding the round did not leave, and after its way lines one line per decision
#          the round offers the owner, "decision id=<id> recommended=<0|1> text=<text>". Without
#          --plan the output has no left field and no decision line.
#          Exit 0; 1 no finding; 2 a finding without an id or a duplicate id, or a problem with
#          the marks of the round - an unticked item that opens with a finding id in a shape it
#          cannot read among them - (each on stderr as "fix-choice: <line>: <message>", the findings
#          still printed), usage, a missing file.
#          Findings that share an id each get their own marks: the items of the round with that id are
#          paired with them, each finding taking the first unpaired item whose title equals its own
#          (case, bold and code marks aside), then the findings left taking the items left in file
#          order. A finding with no item prints left=- and no decision line; an item no finding
#          takes is ignored.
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
#          the order of its first mention (an id findings share is named once and stands for each of
#          them): an exact id first, else the one id equal to it but for case.
#          " ref=1" ends the line of an id the reply names only as references: no mention of it is its own.
#          A mention's own text runs from its end to the next mention (named or unknown, a range
#          being one) or to the end of the reply; the text before the first mention belongs to every
#          id. A list is mentions with no words between them and none of ";", ".", "!", "?" or a line
#          break ("m1 m2", "m1, m2 and s1", "m1-m2 m3"); the own text of its last mention belongs to
#          every id of it, so "m1 m2: rename" gives "rename" to both, while "m1; m2: rename" gives
#          it to m2 alone; a colon is not a breaker, so "m1: m2: rename" gives "rename" to both.
#          When another list follows, a list's text runs only to the last breaker before it; the text
#          after that breaker is the next list's lead, which opens its clause as the text before the
#          first mention opens the first one's: "skip s1; fix m1" gives "fix" to m1 alone.
#          A mention that is not the first, with words before it, no breaker since the text of the mention
#          before it began and no "," right before it, alone or followed by connectors or fillers (and,
#          but, also and their Russian kin), and a word right after it - not ":", a dash, a breaker,
#          another mention or the end - is a reference: it is named, its only words the text before the
#          first mention, but it never ends or splits the earlier text and never takes a leave, so
#          "m2: apply the guard M1 has" gives m2 the whole way and names M1 bare, and "m1: do x and s1
#          leave" names s1 bare; "m1: rename, m2 fix the test" and "m1: rename, and m2 fix the test"
#          are two mentions. A reference that names no finding is unknown.
#          bare=1 when neither the text before the first mention nor the text of any list the id is
#          in holds a word: punctuation, backticks and the fillers (ok, okay, yes, too, also, and,
#          both and their Russian kin) are not words, a verb like "fix" is. A leave phrase that ends
#          the text before the first mention is that mention's, not words of the others: "leave m1;
#          m2" leaves m1 and names m2 bare, "please leave m1; m2" names m2 with "please". A lead, or
#          the text left once a leave phrase is cut from a list's own text, that holds only connectors
#          and fillers has no words: "m1; but m2" and "leave s1 but m1" name m2 and m1 bare.
#          A mention's own text loses a lone final period; "!", "?" and an ellipsis at its end are the
#          owner's (the header of run-file.sh says how a piece is trimmed).
#          "unknown token=<t>" for a word shaped like an id whose letters some id of the file has,
#          but which names no finding here (m7 beside m1…m3; one outside --only). Words of other
#          letters (R2, phase 2) are not ids and are not reported. A range of one letter - m1-m3,
#          m1–m3, m1…m3, m1..m3 - names every finding between its ends as well.
#          "leave id=<id>" in place of its named line for an id the reply leaves as it is, so no round
#          takes it: once punctuation, case and the fillers are set aside, a mention of it says one
#          phrase of LEAVE_PHRASES ("leave", "leave as is", "skip it", "don't touch" and their Russian
#          kin) and no list it is in gives it other words. A list says the phrase when its text is the
#          phrase ("s1: leave", "m1 m2: leave"), or it has no words of its own and the phrase ends
#          the text before it - the intro ("leave s1 s2"), or an earlier id's text that has words
#          before the phrase, or any text when the reply has words before its first id ("fix m1, leave
#          s1"), or a lead ("m1: rename. Leave s1"); such a phrase is then not the earlier id's. A list
#          such a phrase took that has words and no breaker before the next list gives those words to
#          the next list's lead: "leave s1, fix m1" leaves s1 and gives m1 "fix". "s1: leave, but
#          rename the test" is a way, and so is "m2: rename, leave it; m3", whose phrase stands before
#          a breaker.
#          Exit 0 a finding named or left and nothing unknown; 1 nothing named or left; 3 something unknown;
#          2 usage, a missing file, a --prompt with no value or a file that cannot be read. The
#          problems of the file go to stderr as for list.
#        scripts/fix-choice.sh check-line <Review.md> [--only <id>…] [--checked <id>…]
#          (the offered line on stdin)
#          Checks the line the orchestrator offers before it prints it. Reads it as parse does, without
#          --prompt, and prints "deferred id=<id> text=<not now>" for each finding with **Not now:**
#          the line names (an id findings share, when any of them has it, with the first one's text) - bare
#          or with a way - and "as_is id=<id> text=<why>" for each with **Leave as is:**, by the same rules;
#          an id with both marks, on one finding or across those that share it, is printed once, as
#          deferred. These lines stand in the order of each id's first mention, then parse's
#          "unknown token=<t>" lines. A finding the line leaves, or does not name, is fine. --checked
#          names the ids the owner checked: a finding with either mark whose id is among them is not
#          printed and does not make exit 4, bare or with a way, because the owner asked
#          for it. A --checked id matches only an id of the review written the same way, case included; one
#          that matches none is ignored, so a mistyped id never lets a marked finding through.
#          The flags come in any order; --checked with no id is usage, as --only is.
#          A finding the line names only as references is not printed: a round never takes it for that
#          (skills/orchestrator/SKILL.md, step 5).
#          Exit 0 no marked finding named and nothing unknown, an empty line included; 4 a deferred
#          or leave-as-is finding named, whatever else; 3 something unknown; 2 usage, a missing file.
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
#          fine. An id may repeat in the old file: its first open item is matched by id; each later one,
#          and a first one with no item of its id in the new file, by its title to a new item whose id has
#          the same letter and that nothing matched before, read under that item's id. --done closes every
#          item of a repeated id. --restore appends each lost item word for word to the new file's For
#          Done section, or writes the section before the closing block, and prints "restored id=<id>
#          title=<title>" in place of its lost line. A lost item whose id a finding of the new file holds,
#          or that an item restored before it took, goes in under a new id - its letter and the next number
#          after the highest of that letter in either file and among the new ids - and prints "restored
#          id=<new id> from=<old id> title=<title>". Exit 0 nothing lost or changed (after --restore,
#          nothing changed); 5 a lost or changed line, or a restore that would not take, because an item
#          is still lost or the new file would have a problem (the file is left as it was);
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
from fix_reply import read_reply
from prompt_echo import strip_echo
from review_findings import read
from round_notes import read as read_round, validation_pending
import for_done_carry

USAGE = ('usage: fix-choice.sh list <Review.md> [--only <id>...] [--plan <Plan.md> --round <n>]'
         ' | parse <Review.md> [--only <id>...] [--prompt <file>]'
         ' | check-line <Review.md> [--only <id>...] [--checked <id>...] | pending <Plan.md>'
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
        result, new_ids = for_done_carry.restore(new_text, old_text, lost)
        renumbered = dict(zip(lost, new_ids))
        still = [b for kind, b in for_done_carry.compare(old_text, result, closed) if kind == 'lost']
        if still or read(result)[1]:
            print('fix-choice: the restore did not take, the file is left as it was', file=sys.stderr)
            do_restore = False
        else:
            target = files[1]
            tmp = os.path.join(os.path.dirname(os.path.abspath(target)),
                               '.%s.carry' % os.path.basename(target))
            with open(tmp, 'w', encoding='utf-8') as fh:
                fh.write(result)
            os.replace(tmp, target)
    left = False
    for kind, b in found:
        if kind == 'lost' and do_restore:
            if renumbered.get(b):
                print('restored id=%s from=%s title=%s' % (renumbered[b], b.id, b.title))
                continue
            kind = 'restored'
        else:
            left = True
        print('%s id=%s title=%s' % (kind, b.id, b.title))
    sys.exit(5 if left else 0)
if len(args) < 2 or args[0] not in ('list', 'parse', 'check-line'):
    usage()
cmd, path, rest = args[0], args[1], args[2:]
only = None
checked = set()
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
    elif flag == '--checked' and cmd == 'check-line':
        got = []
        while i < len(rest) and not rest[i].startswith('--'):
            got.append(rest[i])
            i += 1
        if not got:
            usage()
        checked.update(got)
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
# An id two findings share is one id to name; it stands for both.
review_ids = list(dict.fromkeys(f.id for f in findings if f.id))
if only is not None:
    findings = [f for f in findings if f.id in only]

if cmd == 'list':
    notes = {}
    if plan is not None:
        notes, round_problems = read_round(plan, round_n, review_ids)
        for n, message in round_problems:
            print('fix-choice: %d: %s' % (n, message), file=sys.stderr)
        problems = problems + round_problems
    # The notes of an id go to the findings that share it: each finding takes the first unpaired note
    # of its own title, then the findings left take the notes left in order. An id of one finding
    # and one note is that pair.
    def same_title(a, b):
        return a.replace('**', '').replace('`', '').strip().casefold() \
            == b.replace('**', '').replace('`', '').strip().casefold()
    marks = {}
    for fid in dict.fromkeys(f.id for f in findings if f.id):
        group = [k for k, f in enumerate(findings) if f.id == fid]
        pool = list(notes.get(fid, ()))
        for k in group:
            hit = next((n for n in pool if same_title(n.title, findings[k].title)), None)
            if hit is not None:
                marks[k] = hit
                pool.remove(hit)
        for k in group:
            if k not in marks and pool:
                marks[k] = pool.pop(0)
    for k, f in enumerate(findings):
        fid = f.id or '?'
        note = marks.get(k)
        left = '' if plan is None else ' left=%s' % (note.left if note else '-')
        print('finding id=%s section=%s ways=%d%s deferred=%d as_is=%d title=%s'
              % (fid, f.section, len(f.ways), left, int(f.not_now is not None),
                 int(f.as_is is not None), f.title))
        if f.not_now is not None:
            print('not_now text=%s' % f.not_now)
        if f.as_is is not None:
            print('as_is text=%s' % f.as_is)
        for w in f.ways:
            print('way id=%s recommended=%d text=%s' % (fid, int(w.recommended), w.text))
        for d in (note.decisions if note else ()):
            print('decision id=%s recommended=%d text=%s' % (fid, int(d.recommended), d.text))
    sys.exit(2 if problems else 0 if findings else 1)

ids = list(dict.fromkeys(f.id for f in findings if f.id))
with open(3, encoding='utf-8', errors='replace', closefd=False) as fh:
    reply = fh.read()
if prompt is not None:
    reply, dropped = strip_echo(reply, prompt, review_ids)
    for line in dropped:
        print('dropped text=%s' % line)
result = read_reply(reply, ids, letters)
if cmd == 'check-line':
    # An id is deferred when any finding with it carries **Not now:**, else as_is when any carries
    # **Leave as is:**; the first finding with that mark gives the text.
    marked = {}
    for kind, field in (('deferred', 'not_now'), ('as_is', 'as_is')):
        for f in findings:
            text = getattr(f, field)
            if f.id and text is not None:
                marked.setdefault(f.id, (kind, text))
    refused = [i for i in result.named if i not in result.leaves and i not in checked
               and i not in result.refs_only and i in marked]
    for i in refused:
        kind, text = marked[i]
        print('%s id=%s text=%s' % (kind, i, text))
    for t in result.unknown:
        print('unknown token=%s' % t)
    sys.exit(4 if refused else 3 if result.unknown else 0)
for i in result.named:
    if i in result.leaves:
        print('leave id=%s' % i)
    else:
        print('named id=%s bare=%d%s'
              % (i, 0 if result.pieces[i] else 1, ' ref=1' if i in result.refs_only else ''))
for t in result.unknown:
    print('unknown token=%s' % t)
sys.exit(3 if result.unknown else 0 if result.named else 1)
PY
