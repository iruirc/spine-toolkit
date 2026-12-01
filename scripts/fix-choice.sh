#!/usr/bin/env bash
# Reads the findings of a Review.md by their ids, and the owner's typed reply against them.
# How the orchestrator uses it: skills/orchestrator/SKILL.md → The fix choice.
# What a finding and its id look like: scripts/lib/review_findings.py.
#
# Usage: scripts/fix-choice.sh list <Review.md> [--only <id>…]
#          One line per finding, "finding id=<id> section=<section> ways=<N> title=<title>", then
#          one line per way its **Ways:** label lists, "way id=<id> recommended=<0|1> text=<text>"
#          (ways=0 and no way line without the label); a bold finding
#          without an id is printed with id=?, so "all" can still take it; --only keeps the findings
#          it names.
#          Exit 0; 1 no finding; 2 a finding without an id or a duplicate id (each on stderr as
#          "fix-choice: <line>: <message>", the findings still printed), usage, a missing file.
#        scripts/fix-choice.sh parse <Review.md> [--only <id>…]   (the reply on stdin)
#          "named id=<id>" for each finding the reply names as a word of its own, once, in the
#          order of its first mention: an exact id first, else the one id equal to it but for case.
#          "unknown token=<t>" for a word shaped like an id whose letters some id of the file has,
#          but which names no finding here (m7 beside m1…m3; one outside --only). Words of other
#          letters (R2, phase 2) are not ids and are not reported. A range of one letter - m1-m3,
#          m1–m3, m1…m3, m1..m3 - names every finding between its ends as well.
#          Exit 0 a finding named and nothing unknown; 1 nothing named; 3 something unknown;
#          2 usage, a missing file. The problems of the file go to stderr as for list.
set -uo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# The program is python's stdin, so the reply goes in on fd 3.
exec 3<&0
exec python3 - "$HERE/lib" "$@" <<'PY'
import os, sys
sys.path.insert(0, sys.argv[1])
import re
from review_findings import read

USAGE = 'usage: fix-choice.sh list|parse <Review.md> [--only <id>...]'


def usage():
    print(USAGE, file=sys.stderr)
    sys.exit(2)


args = sys.argv[2:]
if len(args) < 2 or args[0] not in ('list', 'parse'):
    usage()
cmd, path, rest = args[0], args[1], args[2:]
only = None
if rest:
    if rest[0] != '--only' or len(rest) < 2:
        usage()
    only = rest[1:]
if not os.path.isfile(path):
    print('fix-choice: no such file: %s' % path, file=sys.stderr)
    sys.exit(2)

with open(path, encoding='utf-8', errors='replace') as fh:
    findings, problems = read(fh.read())
for n, message in problems:
    print('fix-choice: %d: %s' % (n, message), file=sys.stderr)
letters = {re.sub(r'\d', '', f.id).casefold() for f in findings if f.id}
if only is not None:
    findings = [f for f in findings if f.id in only]

if cmd == 'list':
    for f in findings:
        print('finding id=%s section=%s ways=%d title=%s' % (f.id or '?', f.section, len(f.ways), f.title))
        for w in f.ways:
            print('way id=%s recommended=%d text=%s' % (f.id or '?', int(w.recommended), w.text))
    sys.exit(2 if problems else 0 if findings else 1)

TOKEN = re.compile(r'(?<![\w`])`?([A-Za-z]{1,2})(\d{1,3})`?(?!\w)')
RANGE = re.compile(r'(?<![\w`])`?([A-Za-z]{1,2})(\d{1,3})`?\s*(?:-|\u2013|\u2026|\.\.)\s*`?([A-Za-z]{1,2})(\d{1,3})`?(?!\w)')
ids = [f.id for f in findings if f.id]
named, unknown = [], []
with open(3, encoding='utf-8', errors='replace', closefd=False) as fh:
    reply = fh.read()

# (position, order, token, an id it does not match is unknown): the tokens in the order they are
# mentioned, the inside of a range right after its first end.
mentions = [(m.start(), 0, m.group(1) + m.group(2), True) for m in TOKEN.finditer(reply)]
for m in RANGE.finditer(reply):
    if m.group(1) != m.group(3):
        continue
    for k in range(int(m.group(2)) + 1, int(m.group(4))):
        mentions.append((m.end(2), k, m.group(1) + str(k), False))
for _, _, token, report in sorted(mentions):
    hit = token if token in ids else next((i for i in ids if i.casefold() == token.casefold()), None)
    if hit:
        if hit not in named:
            named.append(hit)
    elif report and re.match(r'[A-Za-z]+', token).group().casefold() in letters and token not in unknown:
        unknown.append(token)
for i in named:
    print('named id=%s' % i)
for t in unknown:
    print('unknown token=%s' % t)
sys.exit(3 if unknown else 0 if named else 1)
PY
