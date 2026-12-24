"""Prose extraction shared by the artifact lints (lint-artifact-lang.sh, lint-walkthrough.sh).

Import with sys.path.insert(0, <scripts>/lib). Which lines are prose and which are not is
decided here once, so every lint measures the same text.

Known limit: a full stop after an abbreviation never ends a sentence, so a sentence that ends on one
("... and so on, etc. Next one.") is counted together with the sentence after it. Telling that full
stop apart needs more than the text around it; the split leans toward one long count over a false
short one.
"""
import functools
import glob
import json
import os
import re
import subprocess
import sys

# The types of conventions/commit-messages.md: a quoted subject stays English at any [LANG].
SUBJECT = re.compile(r'\b(?:feat|fix|refactor|test|docs|chore|perf|style)(?:\([^)\n]*\))?!?: .*$', re.M)
INLINE = [
    re.compile(r'`[^`\n]*`'),
    re.compile(r'\*\*[^*\n]{1,40}:\*\*'),
    re.compile(r'https?://\S+'),
    re.compile(r'\S*[/\\]\S*'),
    re.compile(r'\b\w+\.[A-Za-z][A-Za-z0-9]{0,5}\b'),
]
HEADING = re.compile(r'^ {0,3}(#{1,6})\s+(.*?)\s*#*\s*$')
FENCE = re.compile(r'^\s*(`{3,}|~{3,})(.*)$')
# A plan's "**Waits for answer:** Q1, Q3" and "**Plan again:** C1" are machine lines too, list items or not.
DROPPED_LINE = re.compile(r'^\s*(\||>|\[[A-Z_]+\]\s*=|\*\*Run:\*\*|\*\*Device:\*\*'
                          r'|(?:(?:[-*]|\d+[.)])\s+(?:\[[ xX]\]\s+)?)?\*\*(?:Waits for answer|Plan again)(?::\*\*|\*\*:))')
# DROPPED_LINE without the table and quote alternatives: the closing block's machine lines, the only
# ones the calque search skips, since a calque in a table cell or a quote is still a calque.
CLOSING_LINE = re.compile(r'^\s*(\[[A-Z_]+\]\s*=|\*\*Run:\*\*|\*\*Device:\*\*)')

# The default threshold: a sentence longer than this many words is a style finding. The threshold a
# lint applies is the budget key words-per-sentence of the task (words_per_sentence() below);
# this constant is the key's default and what the resolver falls back to.
MAX_WORDS = 30

# After these a full stop does not end the sentence; a spaced form (t. e.) holds inside it too. The
# Russian ones are \u escapes: the toolkit keeps Cyrillic out of scripts (scripts/lint-i18n.sh).
ABBREVIATIONS = (
    'e.g.', 'i.e.', 'etc.',
    '\u0442.\u0435.', '\u0442.\u0434.', '\u043d\u0430\u043f\u0440.', '\u0441\u043c.', '\u0440\u0438\u0441.',
    '\u0442. \u0435.', '\u0442. \u0434.',
)
# A terminator run followed by whitespace. A decimal point or comma has no whitespace after it,
# so 0.8 and 0,8 never match here.
BOUNDARY = re.compile('[.!?…]+\\s+')
WORD = re.compile(r'`[^`\n]*`|[^\W_]+(?:-[^\W_]+)*')

# A label line (**Files:** and its kin) is a list of names, not prose, and so is its wrapped tail.
LABEL_LINE = re.compile(r'^\s*(?:[-*+]\s+)?\*\*(?:Files|Changes|Commits|Steps):\*\*')
LIST_START = re.compile(r'^\s*(?:[-*+]|\d+[.)])\s+')
LEAD = re.compile(r'^\*\*[^*\n]{1,40}[.:]\*\*\s*')

_RESOLVE = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'resolve-settings.sh')
_BUDGETS = {}
_WARNED = set()


def _split(text, dropped, keep_headings=False):
    """(heading, lines) pairs behind chunks() and calques(): the text before the first heading,
    then the lines under each heading up to the next one of any level. Comments, fences and the
    lines `dropped` matches are left out; keep_headings puts a heading's own text first among its
    lines, with a blank one after it. A fence may be indented under a list item, and what it holds
    is code whatever the indentation."""
    text = re.sub(r'<!--.*?-->', '', text, flags=re.S)
    out, title, buf, fence = [], '(preamble)', [], None
    for line in text.split('\n'):
        m = FENCE.match(line)
        if fence:
            # CommonMark: only the run alone, at least as long as the opening one, closes a fence.
            if m and m.group(1)[0] == fence[0] and len(m.group(1)) >= len(fence) and not m.group(2).strip():
                fence = None
            continue
        # CommonMark: a backtick fence's info string holds no backtick, or the line opens nothing.
        if m and not (m.group(1)[0] == '`' and '`' in m.group(2)):
            fence = m.group(1)
            continue
        h = HEADING.match(line)
        if h:
            out.append((title, buf))
            title, buf = h.group(0).strip(), [h.group(2), ''] if keep_headings else []
            continue
        if dropped.match(line):
            continue
        buf.append(line)
    out.append((title, buf))
    return out


def chunks(text):
    """(heading, prose) pairs: the text before the first heading, then the text under each
    heading up to the next one of any level."""
    return [(title, '\n'.join(buf)) for title, buf in _split(text, DROPPED_LINE)]


def prose(text):
    text = SUBJECT.sub('', text)
    for pattern in INLINE:
        text = pattern.sub(' ', text)
    return text


def _abbreviation(head):
    """True when head, the text up to and including a terminator, ends in an abbreviation."""
    low = head.lower()
    for abbr in ABBREVIATIONS:
        if low.endswith(abbr) and (len(low) == len(abbr) or not low[-len(abbr) - 1].isalnum()):
            return True
    return False


def _inside_abbreviation(head, rest):
    """True when head ends on the first part of a spaced abbreviation (t. e.) and rest, the text
    after the whitespace, carries the remainder of it."""
    low, tail = head.lower(), rest.lower()
    for abbr in ABBREVIATIONS:
        if ' ' not in abbr:
            continue
        first, remainder = abbr.split(' ', 1)
        if low.endswith(first) and (len(low) == len(first) or not low[-len(first) - 1].isalnum()) \
                and tail.startswith(remainder):
            return True
    return False


def sentences(text):
    """The sentences of text, split on . ! ? or an ellipsis followed by whitespace, except after
    an abbreviation. A decimal is never split: nothing follows its point or comma but a digit."""
    out, start = [], 0
    for m in BOUNDARY.finditer(text):
        head = text[start:m.start() + len(m.group().rstrip())]
        if _abbreviation(head) or _inside_abbreviation(head, text[m.end():]):
            continue
        out.append(text[start:m.start() + len(m.group().rstrip())])
        start = m.end()
    out.append(text[start:])
    return [s.strip() for s in out if s.strip()]


def words(sentence):
    """Runs of letters and digits, a hyphenated compound as one; an inline code span is one word."""
    return len(WORD.findall(sentence))


def units(body):
    """The lines of each paragraph, a list item or a numbered item starting a unit of its own, so
    that a list without final dots is not read as one long sentence."""
    cur, tail = [], False
    for line in body.split('\n'):
        if not line.strip():
            if cur:
                yield cur
            cur, tail = [], False
        elif LABEL_LINE.match(line):
            if cur:
                yield cur
            cur, tail = [], True
        elif tail and line[0] in ' \t' and not LIST_START.match(line):
            continue
        else:
            tail = False
            if LIST_START.match(line):
                if cur:
                    yield cur
                cur = [LIST_START.sub('', line, 1)]
            else:
                cur.append(line.strip())
    if cur:
        yield cur


def words_per_sentence(directory, lint=None):
    """The words-per-sentence limit of directory, the resolver's words_per_sentence, from scripts/resolve-settings.sh (run, Task.md,
    epic, project, default 30). Only the resolver's lines about [BUDGETS] are forwarded to stderr,
    each at most once per process; the rest are other settings' business. A resolver failure
    prints "<lint>: resolve-settings.sh failed for <directory>" and exits 2, the code every
    lint keeps for input it cannot read."""
    if directory in _BUDGETS:
        return _BUDGETS[directory]
    lint = lint or os.path.basename(sys.argv[0] if sys.argv and sys.argv[0] not in ('', '-', '-c') else 'lint')
    def fail():
        print('%s: resolve-settings.sh failed for %s' % (lint, directory), file=sys.stderr)
        sys.exit(2)

    try:
        out = subprocess.run([_RESOLVE, 'json', directory], capture_output=True, text=True)
    except OSError:
        fail()
    failed = out.returncode != 0
    for line in out.stderr.splitlines():
        if not line or line in _WARNED:
            continue
        if not failed and not line.split(": '", 1)[0].endswith('[BUDGETS]'):
            continue
        # A retired line ceiling is the owner's to delete: the orchestrator announces it once at
        # Resolution, and a writer running this lint must not read it as work of its own.
        if not failed and line.endswith('is a line ceiling, no longer read; delete the entry'):
            continue
        _WARNED.add(line)
        print(line, file=sys.stderr)
    if failed:
        fail()
    # An answer that is not the settings json is a failed resolver too, whatever its exit code said.
    try:
        value = json.loads(out.stdout).get('words_per_sentence', MAX_WORDS)
    except (ValueError, AttributeError):
        fail()
    _BUDGETS[directory] = value if isinstance(value, int) and value > 0 else MAX_WORDS
    return _BUDGETS[directory]


# The calque table of a language file: its last column is one regex in backticks, its first the label.
_LANGUAGES = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))),
                          'skills', 'artifact-reader', 'languages')
CALQUES_HEADING = re.compile(r'^##\s+Calques\s*$')
CHOICE_HEADING = re.compile(r'^##\s+Choice\s*$')
# The English pair of connectives: English is the repository's source language and has no language file.
# "either" must open a clause: at the start of the searched unit, or after a full stop, colon, semicolon or
# dash and a space, or after a closing bold title or label (two asterisks) and a space; mid-sentence ("crashes when either the cart or the total is empty") it only describes.
CHOICE_EN = [('either \u2026 or', r'(?:^|(?<=[.:;\u2014\u2013]\s)|(?<=\*\*\s))either\s.{1,200}?\sor\s')]
TABLE_SEPARATOR = re.compile(r'^:?-{1,}:?$')


def _rows(path, heading=CALQUES_HEADING):
    """(label, pattern source) per row of the table under the heading `heading` matches, in a language file."""
    out, inside, header = [], False, False
    with open(path, encoding='utf-8') as fh:
        for line in fh:
            line = line.rstrip('\n')
            h = HEADING.match(line)
            if h:
                inside, header = bool(heading.match(line)), False
                continue
            if not inside:
                continue
            if not line.lstrip().startswith('|'):
                header = False
                continue
            row = line.strip()[1:]
            if row.endswith('|'):
                row = row[:-1]
            cells = [c.strip() for c in row.split('|')]
            if not header:
                header = True
            elif not all(TABLE_SEPARATOR.match(c) for c in cells if c):
                out.append((cells[0], cells[-1].strip('`')))
    return out


def _compile(pattern):
    return re.compile(r'(?<!\w)(?:' + pattern + ')', re.I)


def _load(directory, heading=CALQUES_HEADING):
    out = []
    for path in sorted(glob.glob(os.path.join(directory, '*.md'))):
        for label, pattern in _rows(path, heading):
            out.append((label, _compile(pattern)))
    return out


@functools.lru_cache(maxsize=None)
def _default_patterns():
    return tuple(_load(_LANGUAGES))


def calque_patterns(languages_dir=None):
    """(label, compiled pattern) per row of every languages/*.md of the artifact-reader skill, in
    file order; languages_dir replaces the default folder, and a folder that is not there gives []."""
    if languages_dir is None:
        return list(_default_patterns())
    return _load(languages_dir)


@functools.lru_cache(maxsize=None)
def _default_choice():
    return tuple(_load(_LANGUAGES, CHOICE_HEADING) + [(label, _compile(p)) for label, p in CHOICE_EN])


def choice_patterns(languages_dir=None):
    """(label, compiled pattern) per row of every languages/*.md `## Choice` table, then CHOICE_EN,
    compiled as the calques are: the paired connectives of a choice between ways. languages_dir
    replaces the default folder; the English pair is always last."""
    if languages_dir is None:
        return list(_default_choice())
    return _load(languages_dir, CHOICE_HEADING) + [(label, _compile(p)) for label, p in CHOICE_EN]


def calques(text, patterns=None):
    """(label, heading) per calque in text, in file order, one per label per heading. The search
    skips comments, fences, code spans and the closing block's machine lines; tables and quotes
    are searched, a table cell on its own, and a heading's own text belongs to that heading. The
    lines of one paragraph or list item are joined with a space, so a phrase may cross a line
    break. heading is the nearest heading line, stripped ('(preamble)' before the first)."""
    if patterns is None:
        patterns = calque_patterns()
    if not patterns:
        return []
    out, seen = [], set()
    for title, lines in _split(text, CLOSING_LINE, keep_headings=True):
        parts, rest = [], []

        def flush():
            # A paragraph, or a list item, per part; unlike units(), no label line is skipped.
            unit = []
            for line in rest + ['']:
                if not line.strip():
                    if unit:
                        parts.append(' '.join(unit))
                    unit = []
                elif LIST_START.match(line):
                    if unit:
                        parts.append(' '.join(unit))
                    unit = [LIST_START.sub('', line, 1).strip()]
                else:
                    unit.append(line.strip())
            rest.clear()

        for line in lines:
            if line.lstrip().startswith('|'):
                flush()
                row = re.sub(r'`[^`]*`', ' ', line.strip()[1:])
                parts += [c.strip() for c in re.split(r'(?<!\\)\|', row[:-1] if row.endswith('|') else row)]
            else:
                rest.append(re.sub(r'^\s*(?:>\s?)+', '', line))
        flush()
        for part in parts:
            part = re.sub(r'`[^`]*`', ' ', part).lower()
            found = sorted((m.start(), i) for i, (_, pattern) in enumerate(patterns)
                           for m in [pattern.search(part)] if m)
            for _, i in found:
                if (patterns[i][0], title) not in seen:
                    seen.add((patterns[i][0], title))
                    out.append((patterns[i][0], title))
    return out
