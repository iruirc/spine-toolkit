#!/usr/bin/env bash
set -euo pipefail

# Checks a task's Walkthrough.md against the task's history and against its own header: a commit
# ## Commits names that a reset or a squash dropped, a section the skill requires for the file's
# depth, a deep section that holds more than one commit, and a commit of a declared range that the
# body never names — what a patch that cut the file short leaves behind — and a commit reference
# whose repository does not hold it. Its classes: unreachable, section, heading, missing, count,
# range, behind, repository, style, stale.
#
# The style class reads the prose, not the history: a sentence over words-per-sentence words (the
# budget key of the task's directory, 30 unless a Task.md, an epic or the project sets it), an identifier
# in ## What changed, a sentence that starts with an identifier or holds more than two, and, at
# deep, a commit section without **In short:** (or, with sub-headings, without **How verified:** or
# without #### In the code), and one that still carries #### What appeared, the sub-heading #### In the
# code replaced. Under #### In the code the two identifier checks are skipped: the code is
# the subject there. The sentence length is still measured.
# A commit reference without its repository — `name@sha` everywhere but the [COVERS] line and the
# perimeter's Range cell — is a style line too.
# So are a ## Glossary term used in ## What changed (each word with an ending from a closed set, a
# term of several words only whole; the raw section, tables included, minus code spans and the bold
# row labels), a deep file whose ## Glossary stands above its ## Summary, and a calque: a phrase of
# the calque tables in skills/artifact-reader/languages/*.md, found anywhere in the prose but fences
# and code spans.
# What counts as prose is scripts/lib/prose.py, the same text lint-artifact-lang.sh measures.
#
# With --current it also asks whether the file is up to date: every repository's newest own commit
# named in ## Commits. Nothing to measure is then a finding, since there is nothing up to date.
# --current leaves the style class out: its verdict is the history and the coverage only.
#
# With --history-only it leaves out the coverage classes, missing, count, range and behind: what is
# named in ## Commits still has to be in the history, but a file that stops short of the newest
# commits is not a finding. A stage boundary asks that question; only Done asks the other one.
#
# With --style it runs only the style pass, on one file: no task dir, no git.
#
# With --stale it asks one other question, for a task past Done: has a record of the task —
# Done.md, ManualChecks.md, Questions.md — been committed after the walkthrough last was? The
# reference is the later of the file's last commit and the [RECORDS_CHECKED] = <sha> line a refresh
# after Done writes (task-walkthrough, ## After Done); a sha the history does not hold is ignored.
# One line per commit, newest first: "Walkthrough.md: stale: <sha> changed <files> after <ref>
# (<task-dir>)". No Walkthrough.md, no Done.md, an EPIC or a file never committed: nothing to
# measure, exit 0. Every git call reads the task folder's own repository (-C).
#
# With --words-per-sentence <n>, a positive integer, in either mode, n replaces the threshold the
# directory resolves to: the run's own budget, which a directory cannot know. Every usage text names
# it in each form; with --current, which leaves the style class out, it is accepted and changes nothing.
#
# Usage: scripts/lint-walkthrough.sh [--words-per-sentence <n>] [--current | --history-only] <task-dir>
#        scripts/lint-walkthrough.sh --style [--words-per-sentence <n>] <path-to-Walkthrough.md>
#        scripts/lint-walkthrough.sh --stale <task-dir>
# Exit:  0 nothing found, or nothing to measure (no Walkthrough.md, no Base.md, an EPIC);
#        1 one line per finding, "Walkthrough.md: <class>: <what> (<where>)";
#        2 usage (--history-only with --current or --style, --stale with any other mode included), a --style argument that is not a file,
#          task-ranges.sh could not answer, or --stale found the task folder outside git.

HERE="$(dirname -- "${BASH_SOURCE[0]}")"
# Every usage error prints both forms; n is named in each mode it works in.
usage() {
  echo "usage: $0 [--words-per-sentence <n>] [--current | --history-only] <task-dir>" >&2
  echo "       $0 --style [--words-per-sentence <n>] <path-to-Walkthrough.md>" >&2
  echo "       $0 --stale <task-dir>" >&2
  echo "       (n: a positive integer)" >&2
  exit 2
}
current=0
history=0
mode=task
# --words-per-sentence and --history-only may stand anywhere before the path; the rest of the parsing
# never sees them.
wps=
args=()
while [ "$#" -gt 0 ]; do
  if [ "$1" = --words-per-sentence ]; then
    case "${2:-}" in '' | *[!0-9]* | 0*) usage ;; esac
    wps="$2"
    shift 2
  elif [ "$1" = --history-only ]; then
    history=1
    shift
  else
    args+=("$1")
    shift
  fi
done
set -- ${args[@]+"${args[@]}"}
if [ "${1:-}" = --stale ]; then
  [ "$history" -eq 0 ] || usage
  mode=stale
  shift
  [ "$#" -eq 1 ] || usage
  [ -d "$1" ] || { echo "not a directory: $1" >&2; exit 2; }
elif [ "${1:-}" = --style ]; then
  [ "$history" -eq 0 ] || usage
  mode=style
  shift
  [ "$#" -eq 1 ] || usage
  [ -f "$1" ] || { echo "not a file: $1" >&2; exit 2; }
else
  [ "${1:-}" = --current ] && { current=1; shift; }
  [ "$history" -eq 0 ] || [ "$current" -eq 0 ] || usage
  [ "$#" -eq 1 ] || usage
  [ -d "$1" ] || { echo "not a directory: $1" >&2; exit 2; }
fi

python3 - "$HERE/task-ranges.sh" "$1" "$current" "$HERE/lib" "$mode" "$wps" "$history" <<'PY'
import json, os, re, subprocess, sys

RANGES, TASK, CURRENT, MODE = sys.argv[1], sys.argv[2], sys.argv[3] == '1', sys.argv[5]
WPS = int(sys.argv[6]) if sys.argv[6] else None
HISTORY = sys.argv[7] == '1'
# chunks() and the sentence helpers are shared with the other artifact lints. No bytecode: a python
# without a cache prefix would otherwise leave scripts/lib/__pycache__ in the plugin.
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[4])
from prose import chunks, sentences, words, units, words_per_sentence, calques, LEAD, SUBJECT, INLINE, HEADING, FENCE as PROSE_FENCE
SHA = r'[0-9a-f]{7,40}'
# Every backticked sha or sha range on a line, wherever it sits: a heading may put a word or bold
# markup before one.
# A reference names its repository, `<name>@<sha>`: the name task-ranges.sh names prints.
NAME = r'[A-Za-z0-9._/-]+'
TOKEN = re.compile(r'`(?:(%s)@)?(%s)(?:\.\.(%s))?`' % (NAME, SHA, SHA))
NUMBER = re.compile(r'^###\s+([\d\u2013-]+)')
FENCE = re.compile(r'^\s*(`{3,}|~{3,})')
# task-walkthrough, ## Structure: the sections each depth always carries; the glossary and
# ## How it works are left out when nothing earns them.
SECTIONS = {
    'deep': ['What changed', 'Summary', 'Commit order', 'Plan vs. outcome', 'Commits', 'Out of scope', 'Follow-ups'],
    'brief': ['What changed', 'Summary', 'Plan vs. outcome', 'Commits', 'Follow-ups'],
}


def task_type():
    try:
        with open(os.path.join(TASK, 'Task.md'), encoding='utf-8') as fh:
            m = re.search(r'^\[TASK_TYPE\]\s*=\s*\[?([A-Za-z_]+)', fh.read(), re.M)
            return m.group(1).upper() if m else None
    except OSError:
        return None


RECORDS = ('Done.md', 'ManualChecks.md', 'Questions.md')


def stale():
    # --stale: the task folder's own repository, never task-ranges.sh — the records live in the task
    # root, which the task's ranges leave out by design.
    if not all(os.path.isfile(os.path.join(TASK, f)) for f in ('Walkthrough.md', 'Done.md')) or task_type() == 'EPIC':
        sys.exit(0)

    def git(*args):
        return subprocess.run(['git', '-C', TASK] + list(args), capture_output=True, text=True)

    r = git('rev-parse', '--git-dir')
    if r.returncode != 0:
        sys.stderr.write(r.stderr or 'not in a git repository: %s\n' % TASK)
        sys.exit(2)
    # A file git does not track — a task root the project ignores, a file never committed — has no
    # history to measure; asking `log` would walk every commit of the project first.
    if git('ls-files', '--error-unmatch', '--', 'Walkthrough.md').returncode != 0:
        sys.exit(0)
    last = git('log', '-1', '--format=%H', '--', 'Walkthrough.md').stdout.strip()
    if not last:
        sys.exit(0)
    ref = last
    with open(os.path.join(TASK, 'Walkthrough.md'), encoding='utf-8') as fh:
        m = re.search(r'^\[RECORDS_CHECKED\]\s*=\s*([0-9a-f]{7,40})\b', fh.read(), re.M)
    if m:
        mark = git('rev-parse', '--verify', '-q', m.group(1) + '^{commit}').stdout.strip()
        if mark and git('merge-base', '--is-ancestor', mark, 'HEAD').returncode == 0 \
                and git('merge-base', '--is-ancestor', last, mark).returncode == 0:
            ref = mark
    lines = []
    for sha in git('log', '--format=%H', '%s..HEAD' % ref, '--', *RECORDS).stdout.split():
        changed = set(git('diff-tree', '--root', '--no-commit-id', '--name-only', '-r', '--relative', sha, '--', *RECORDS).stdout.split())
        files = [f for f in RECORDS if f in changed]
        lines.append('Walkthrough.md: stale: %s changed %s after %s (%s)' % (sha[:7], ', '.join(files), ref[:7], TASK))
    if lines:
        print('\n'.join(lines))
        sys.exit(1)
    sys.exit(0)


if MODE == 'stale':
    stale()


def ask_all(requests):
    # One batch run answers every question the lint will ask: the requests go in as JSON lines, the
    # answers come back in order, keyed here by the request. A duplicate is asked once.
    unique = list(dict.fromkeys(tuple(r) for r in requests))
    r = subprocess.run([RANGES, 'batch', TASK], input=''.join(json.dumps(list(q)) + '\n' for q in unique),
                       capture_output=True, text=True)
    if r.returncode != 0:
        sys.stderr.write(r.stderr)
        sys.exit(2)
    answers = [json.loads(l) for l in r.stdout.split('\n') if l.strip()]
    if len(answers) != len(unique):
        sys.stderr.write('task-ranges.sh batch answered %d of %d requests\n' % (len(answers), len(unique)))
        sys.exit(2)
    return dict(zip(unique, answers))


def ask(*request):
    a = ANSWERS[tuple(request)]
    if a['code'] != 0:
        sys.stderr.write(a['err'])
        sys.exit(2)
    return a['out']


def ranges(*args):
    return ask(*args).split()


def span(a, b, where):
    # A range the file itself spells wrong is a finding about the file, not a failure of the lint.
    r = ANSWERS[('commits', '%s..%s' % (a, b))]
    if r['code'] != 0 and 'no repository of the task holds' in r['err']:
        found.append('range: %s..%s is not a range of one repository (%s)' % (a, b, where))
        return None
    if r['code'] != 0:
        sys.stderr.write(r['err'])
        sys.exit(2)
    return r['out'].split()


def repo_names():
    """(name, path) per repository of the task, as task-ranges.sh names prints them."""
    return [tuple(line.split(' ', 1)) for line in ask('names').splitlines()]


def cells(line):
    return [c.strip() for c in line.strip().strip('|').split('|')]


# The style pass. Prose is what scripts/lib/prose.py keeps: no code, tables, quotes or headings.
SPAN = re.compile(r'`[^`\n]*`')
# A commit log line (brief ## Commits, ### Bookkeeping) starts on a sha or a range by design.
SHA_SPAN = re.compile(r'^`(?:%s@)?%s(?:\.\.%s)?`$' % (NAME, SHA, SHA))
BARE = re.compile(r'^(?:`[XS]`[\s.,;:!?]*)+$')
LOG_LINE = re.compile(r'^`(?:%s@)?%s(?:\.\.%s)?`' % (NAME, SHA, SHA))


def outline(text):
    """(level, heading line, lines outside fences) per heading, the text before the first one
    under level 0. Fences close as prose.chunks() closes them."""
    text = re.sub(r'<!--.*?-->', '', text, flags=re.S)
    out, fence = [(0, '', [])], None
    for line in text.split('\n'):
        m = PROSE_FENCE.match(line)
        if fence:
            if m and m.group(1)[0] == fence[0] and len(m.group(1)) >= len(fence) and not m.group(2).strip():
                fence = None
            continue
        if m and not (m.group(1)[0] == '`' and '`' in m.group(2)):
            fence = m.group(1)
            continue
        h = HEADING.match(line)
        if h:
            out.append((len(h.group(1)), h.group(0).strip(), []))
        else:
            out[-1][2].append(line)
    return out


def place(title):
    m = NUMBER.match(title)
    return '### ' + m.group(1) if m else title


def is_deep(entries):
    commits = False
    for level, title, _ in entries:
        if level == 2:
            commits = title[3:].strip() == 'Commits'
            if title[3:].strip() == 'Glossary':
                return True
        elif level == 3 and commits and (NUMBER.match(title) or TOKEN.search(title)) and title != '### Bookkeeping':
            return True
    return False


# ## What changed holds no code span, so a commit there is named bare: `name@sha`, or a lone sha.
BARE_REF = re.compile(r'(?<![\w@./-])(?:(%s)@)?(%s)(?:\.\.(%s))?(?![\w@]|\.\w)' % (NAME, SHA, SHA))
HEX_WORD = re.compile(r'^(?=.*[0-9])(?=.*[a-f])')


def references(text):
    """(name, a, b, where) per commit reference outside fences: name None when the reference
    carries none. The [COVERS] line and the perimeter's rows need none: the anchor's shape is fixed,
    and a perimeter row names its repository in its first cell."""
    out, section = [], None
    for level, title, lines in outline(text):
        if level == 2:
            section = title[3:].strip()
        if level <= 1:
            where, lines = 'header', [l for l in lines if not l.startswith('[COVERS]') and not l.lstrip().startswith('|')]
        elif section == 'Commits' and level == 2:
            where = 'brief'
        elif section == 'Commits' and title == '### Bookkeeping':
            where = 'Bookkeeping'
        elif section == 'Commits' and level == 3:
            where = place(title)
        elif section == 'Commits' and level > 3:
            pass  # a sub-heading belongs to the commit section above it
        else:
            where = '## ' + section if section else 'header'
        for line in ([title] if level else []) + lines:
            out += [(m.group(1), m.group(2), m.group(3), where) for m in TOKEN.finditer(line)]
            if section == 'What changed':
                plain = SPAN.sub(' ', line)
                out += [(m.group(1), m.group(2), m.group(3), where) for m in BARE_REF.finditer(plain)
                        if m.group(1) or HEX_WORD.match(m.group(2))]
    return out


GLOSSARY_HEAD = re.compile(r'^\*\*(.+?)\*\*')
GLOSSARY_ITEM = re.compile(r'^[-*+]\s+|^\d+\.\s+')


def glossary_terms(text):
    """The terms of ## Glossary: the bold head of every line, or list item, that opens with one, code spans removed,
    cut at the first ' (', trailing '.', ':' and spaces stripped, 'X, or Y' and its Russian form giving two."""
    out, section = [], None
    for level, title, lines in outline(text):
        if level == 2:
            section = title[3:].strip()
        if section != 'Glossary':
            continue
        for line in lines:
            m = GLOSSARY_HEAD.match(GLOSSARY_ITEM.sub('', line.strip(), 1))
            if not m:
                continue
            head = SPAN.sub('', m.group(1)).split(' (', 1)[0].rstrip('.: ')
            for term in re.split(r', (?:\u0438\u043b\u0438|or) ', head):
                term = term.strip().rstrip('.: ')
                if term and term not in out:
                    out.append(term)
    return out


CYRILLIC = re.compile('[\u0400-\u04ff]')
LATIN_ENDINGS = ['s', 'es', 'ed', 'ing', 'ies', 'd']
# The closed sets of Russian endings a term's word may take: a noun's, and an adjective's.
NOUN_ENDINGS = ['\u0430', '\u044f', '\u043e', '\u0435', '\u0438', '\u044b', '\u0443', '\u044e',
                '\u044c', '\u0439', '\u043e\u043c', '\u0435\u043c', '\u043e\u0439', '\u0435\u0439',
                '\u0430\u043c', '\u044f\u043c', '\u0430\u0445', '\u044f\u0445', '\u0430\u043c\u0438',
                '\u044f\u043c\u0438', '\u043e\u0432', '\u0435\u0432', '\u044c\u044e', '\u0438\u044f',
                '\u0438\u0435', '\u0438\u0438', '\u0438\u044e', '\u0438\u0435\u043c']
ADJ_ENDINGS = ['\u043e\u0435', '\u0430\u044f', '\u044b\u0439', '\u0438\u0439', '\u043e\u0439',
               '\u044b\u0435', '\u0438\u0435', '\u043e\u0433\u043e', '\u043e\u043c\u0443',
               '\u044b\u043c', '\u043e\u043c', '\u044b\u0445', '\u044b\u043c\u0438']
CUT = set('\u0430\u0435\u0451\u0438\u043e\u0443\u044b\u044d\u044e\u044f\u044c\u0439')


def _alt(endings):
    return '(?:' + '|'.join(sorted(endings, key=len, reverse=True)) + ')'


def term_pattern(term):
    """A term's words matched with their endings, from closed sets, never by a bare stem.
    A Latin word drops a final e or y and takes an English ending. A Russian word cuts a final vowel,
    soft sign or short i and takes a noun ending, required once a letter was cut; one ending in an
    adjective's ending may take an adjective's instead. A word of two letters or fewer stands whole.
    The words stand together, in order."""
    parts = []
    for word in term.lower().split():
        if len(word) <= 2:
            parts.append(re.escape(word) + r'(?!\w)')
        elif not CYRILLIC.search(word):
            base, endings = word, list(LATIN_ENDINGS)
            if word[-1] in 'ey':
                base, endings = word[:-1], endings + [word[-1]]
            parts.append(re.escape(base) + _alt(endings) + ('?' if base == word else '') + r'(?!\w)')
        else:
            cut = word[-1] in CUT
            base = word[:-1] if cut else word
            alts = [re.escape(base) + _alt(NOUN_ENDINGS) + ('' if cut else '?')]
            if len(word) >= 4 and word[-2:] in ADJ_ENDINGS:
                alts.append(re.escape(word[:-2]) + _alt(ADJ_ENDINGS))
            parts.append('(?:' + '|'.join(alts) + r')(?!\w)')
    return re.compile(r'(?<!\w)' + r'\s+'.join(parts), re.I)


# Bold row labels of ## What changed: the frame of a before/after item, not its prose.
ROW_LABEL = re.compile(r'\*\*(?:Before|After|Commits|Behaviour|Steps):\*\*')


def style(text, deep, limit):
    out, code = [], False
    for title, body in chunks(text):
        where = place(title)
        # Under #### In the code the code is the subject: names may open a sentence and crowd it.
        # The exemption holds down to the next heading of level four or above.
        level = len(title) - len(title.lstrip('#')) if title.startswith('#') else 0
        if 0 < level <= 4:
            code = title == '#### In the code'
        for unit in units(body):
            joined = ' '.join(unit)
            # **How verified:** is a label of the frame, not part of the code: it ends the exemption.
            if joined.lstrip().startswith('**How verified:**'):
                code = False
            joined = LEAD.sub('', joined.strip(), 1)
            log_line = bool(LOG_LINE.match(joined))
            lines = []
            for line in unit:
                cut = SUBJECT.sub('', line)
                # A subject quoted in backticks loses its closing backtick with the rest of the line.
                if cut != line and cut.count('`') % 2:
                    i = cut.rindex('`')
                    cut = cut[:i] + cut[i + 1:]
                lines.append(cut.strip())
            # A sha or a range is a reference to a commit, not an identifier: masked as `S`.
            masked = SPAN.sub(lambda m: '`S`' if SHA_SPAN.match(m.group()) else '`X`',
                              LEAD.sub('', ' '.join(lines).strip(), 1))
            for i, sentence in enumerate(sentences(masked)):
                n = sentence.count('`X`')
                plain = sentence
                for pattern in INLINE[1:]:
                    plain = pattern.sub(' ', plain)
                count = words(plain)
                if count > limit:
                    out.append('style: sentence of %d words (%s)' % (count, where))
                # A sentence that is only a reference (a path closing a log line) has no subject to be.
                if BARE.match(sentence):
                    pass
                elif code:
                    pass
                elif sentence.startswith('`X`') or (sentence.startswith('`S`') and not (i == 0 and log_line)):
                    out.append('style: sentence starts with an identifier (%s)' % where)
                if n > 2 and not code:
                    out.append('style: %d identifiers in one sentence (%s)' % (n, where))
    entries = outline(text)
    for k, (level, title, lines) in enumerate(entries):
        if level == 2 and title[3:].strip() == 'What changed':
            # Raw text, tables included, down to the next ## heading.
            raw = list(lines)
            for sub in entries[k + 1:]:
                if sub[0] <= 2:
                    break
                raw += [sub[1]] + sub[2]
            if any(SPAN.search(line) for line in raw):
                out.append('style: identifier in ## What changed (## What changed)')
            plain = ROW_LABEL.sub(' ', SPAN.sub(' ', '\n'.join(raw)))
            out += ['style: glossary term in ## What changed (%s)' % term
                    for term in glossary_terms(text) if term_pattern(term).search(plain)]
    order = [title[3:].strip() for level, title, _ in entries if level == 2]
    if deep and 'Glossary' in order and 'Summary' in order and order.index('Glossary') < order.index('Summary'):
        out.append('style: ## Glossary above ## Summary')
    if deep:
        commits = False
        for k, (level, title, lines) in enumerate(entries):
            if level == 2:
                commits = title[3:].strip() == 'Commits'
            if not (commits and level == 3 and NUMBER.match(title)):
                continue
            body, subs = list(lines), False
            for sub in entries[k + 1:]:
                if sub[0] <= 3:
                    break
                subs = True
                body += [sub[1]] + sub[2]
            where = place(title)
            if not any('**In short:**' in line for line in body):
                out.append('style: missing **In short:** (%s)' % where)
            if subs and not any('**How verified:**' in line for line in body):
                out.append('style: missing **How verified:** (%s)' % where)
            if subs and not any(line.strip() == '#### In the code' for line in body):
                out.append('style: missing #### In the code (%s)' % where)
            if any(line.strip() == '#### What appeared' for line in body):
                out.append('style: #### What appeared is retired (%s)' % where)
    out += ['style: commit reference without repository (%s)' % where
            for name, _, _, where in references(text) if name is None]
    out += ['style: calque (%s) (%s)' % (label, place(heading)) for label, heading in calques(text)]
    return out


# What --history-only leaves out: the classes that ask whether the file reaches the newest commits.
COVERAGE = ('missing', 'count', 'range', 'behind')


def report(found):
    if HISTORY:
        found = [f for f in found if f.split(':', 1)[0] not in COVERAGE]
    if found:
        print('\n'.join('Walkthrough.md: ' + f for f in found))
        sys.exit(1)
    sys.exit(0)


if MODE == 'style':
    with open(TASK, encoding='utf-8') as fh:
        text = fh.read()
    report(style(text, is_deep(outline(text)), WPS or words_per_sentence(os.path.dirname(os.path.abspath(TASK)), 'lint-walkthrough.sh')))

path = os.path.join(TASK, 'Walkthrough.md')
# An epic's ## Commits holds a section per step, not per commit.
if not os.path.isfile(path) or not os.path.isfile(os.path.join(TASK, 'Base.md')) or task_type() == 'EPIC':
    if CURRENT:
        print('Walkthrough.md: behind: no file, no Base.md, or an EPIC (%s)' % TASK)
        sys.exit(1)
    sys.exit(0)

headings, named, headers, perimeter, columns = [], [], [], [], None
where, fence, part, table, bullet = None, None, 'header', False, None
for line in open(path, encoding='utf-8'):
    m = FENCE.match(line)
    if m:
        # Only a run of the same character, at least as long, closes a fence.
        if fence is None:
            fence = m.group(1)
        elif m.group(1)[0] == fence[0] and len(m.group(1)) >= len(fence) and not line.strip()[len(m.group(1)):]:
            fence = None
        continue
    if fence:
        continue
    if line.startswith('## '):
        part, where = line[3:].strip(), None
        headings.append(part)
        continue
    if part == 'header':
        # The perimeter ends where its table does; a later table in the header is not its rows.
        row = cells(line) if line.startswith('|') else None
        if row and columns is None and 'Range' in row and 'Commits' in row:
            columns, table = (row.index('Range'), row.index('Commits')), True
        elif row and table and not set(''.join(row)) <= set('-: '):
            perimeter.append(row)
        elif not row:
            table = False
        continue
    if part != 'Commits':
        continue
    if line.startswith('### '):
        if line.strip() == '### Bookkeeping':
            where = 'Bookkeeping'
            continue
        m = NUMBER.match(line)
        where = '### ' + m.group(1) if m else '###'
        found = [t.group(2, 3) for t in TOKEN.finditer(line)]
        headers.append((where, len(found), bool(m)))
        named += [(t, where) for t in found]
    elif where in (None, 'Bookkeeping') and (line.startswith('- ') or (bullet and line.startswith('  ') and line.strip())):
        # Bullets inside a commit's own section are its prose, not the log; a wrapped bullet is one.
        bullet = where or 'brief'
        named += [(t.group(2, 3), bullet) for t in TOKEN.finditer(line)]
        continue
    bullet = None

with open(path, encoding='utf-8') as fh:
    text = fh.read()
deep = is_deep(outline(text))
declared = []
for row in perimeter:
    m = TOKEN.search(row[columns[0]]) if len(row) > max(columns) else None
    if m:
        declared.append((row[0].strip('`'), m.group(2), m.group(3) or m.group(2), row[columns[1]]))

ends = sorted({s for (a, b), _ in named for s in (a, b) if s} | {s for _, a, b, _ in declared for s in (a, b)})
# A reference names the repository that holds its commit. A sha no repository holds is not a wrong
# name: ## Commits reports it as unreachable, and elsewhere it is left alone — `lodash@1234567` is a
# version, not a commit.
refs = [r for r in references(text) if r[0] is not None]
ref_ends = sorted({s for _, a, b, _ in refs for s in (a, b) if s})

# Everything the rest asks of task-ranges.sh goes in one batch. An answer for a range whose end is
# unreachable is never read: only the unreachable finding is made for it.
requests = [['unreachable'] + ends] if ends else []
requests += [['commits', '%s..%s' % (a, b)] for (a, b), _ in named if b]
requests += [['commits', '%s..%s' % (a, b)] for _, a, b, _ in declared]
requests.append(['names'])
if ref_ends:
    requests.append(['owners'] + ref_ends)
if CURRENT:
    requests.append(['last'])
ANSWERS = ask_all(requests)
gone = set(ranges('unreachable', *ends)) if ends else set()

found = []
for (a, b), w in named:
    found += ['unreachable: %s is not in the task\'s history (%s)' % (s, w) for s in (a, b) if s in gone]
for repo, a, b, _ in declared:
    found += ['unreachable: %s is not in the task\'s history (header %s)' % (s, repo) for s in dict.fromkeys((a, b)) if s in gone]
if columns is None:
    found.append('section: no perimeter table with Range and Commits (header)')
found += ['section: missing (## %s)' % s for s in SECTIONS['deep' if deep else 'brief'] if s not in headings]
if deep:
    found += ['heading: %d commits in one section (%s)' % (n, w) for w, n, numbered in headers if n > 1 or (numbered and not n)]

covered = set()
for (a, b), w in named:
    if a in gone or b in gone:
        continue
    covered.update((span(a, b, w) or []) if b else [a])
for repo, a, b, count in declared:
    if a in gone or b in gone:
        continue
    listed = span(a, b, 'header ' + repo)
    if listed is None:
        continue
    found += ['missing: %s is not named in ## Commits (%s)' % (c[:7], repo)
              for c in listed if not any(c.startswith(s) for s in covered)]
    if count.strip() != str(len(listed)):
        found.append('count: the header says %s, the range holds %d (%s)' % (count.strip(), len(listed), repo))

known = {name for name, _ in repo_names()}
held = {}
if ref_ends:
    held = {line.split()[0]: set(line.split()[1:]) for line in ask('owners', *ref_ends).splitlines()}
found += ['repository: %s is not a repository of the task (%s)' % (name, w) for name, a, b, w in refs
          if name not in known and any(held.get(s) for s in (a, b) if s)]
for name, a, b, w in refs:
    if name in known:
        found += ['repository: %s is not in %s (%s)' % (s, name, w) for s in (a, b) if s and held.get(s) and name not in held[s]]

# Style findings go to the writer once (spec D-7). --current decides whether the writer runs again,
# so it judges the history and the coverage only: a style finding never makes a file stale.
if not CURRENT:
    # A perimeter row from before repositories were named by folder (`.`, `app`) is the file's form,
    # not its facts: it never makes the file stale.
    found += ['style: %s is not a repository of the task (header %s)' % (repo, repo) for repo, _, _, _ in declared if repo not in known]
    found += style(text, deep, WPS or words_per_sentence(TASK, 'lint-walkthrough.sh'))

if CURRENT:
    by_path = {rel: name for name, rel in repo_names()}
    for repo, sha in (line.rsplit(' ', 1) for line in ask('last').splitlines()):
        repo = by_path.get(repo, repo)
        if sha == 'unknown':
            found.append('behind: no base to find the newest commit by (%s)' % repo)
        elif not any(sha.startswith(s) for s in covered):
            found.append('behind: %s is not named in ## Commits (%s)' % (sha[:7], repo))

report(found)
PY
