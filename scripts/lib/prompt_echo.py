"""The echo of a printed prompt in an owner's typed reply.

An owner who answers a prompt in a terminal often pastes it back with their own line, so the reply
holds the prompt's lines as well as the words meant for the run. `strip_echo` takes those lines out.
The prompt holds the markdown as printed and the owner copies the text the terminal rendered, so
both sides are compared without bold, underline and code marks, list markers, surrounding quotes or
doubled spaces.

A reply line is a candidate for echo when it says what a prompt line of two words or more says, or
when it has at least four words that the prompt says somewhere and it sits in a run of at least two
consecutive non-blank reply lines that the prompt says together, as the halves of a line the
terminal wrapped do. A single line that is only a piece of a longer prompt line is not a candidate.
A prompt line of one word is never compared on its own: a bare id is as likely the owner's answer as
the prompt's.

A candidate is dropped when it names a finding of the review, the id as a whole word, as the review
writes it; or when it names none and a neighbouring non-blank reply line, the previous or the next,
is a candidate too, since then it is part of a pasted block. A lone candidate that names no finding
is kept: an owner who names a way by copying its text from the prompt on a line of its own, under
"m2:", wrote that line. Every other line, a blank one included, is the owner's.

Read by scripts/fix-choice.sh (parse --prompt) and scripts/run-file.sh (add-decision --prompt).
"""

import re

_MARKER = re.compile(r'^(?:[-*•>]|\d+[.)])\s*')
_EMPHASIS = re.compile(r'\*\*|__|`')
_QUOTES = '"\'`«»“”'
_WRAPPED_MIN_WORDS = 4


def _normal(line):
    """The line without emphasis and code marks, list markers, surrounding quotes and doubled
    spaces, stripped until nothing changes, so a quote around a marker goes as well."""
    line = _EMPHASIS.sub('', line)
    while True:
        bare = _MARKER.sub('', line.strip(), count=1).strip(_QUOTES).strip()
        if bare == line:
            break
        line = bare
    return ' '.join(line.split())


def _names(text, ids):
    """Whether text holds one of ids as a whole word, case as written."""
    return any(re.search(r'(?<!\w)' + re.escape(i) + r'(?!\w)', text) for i in ids)


def strip_echo(reply, prompt, ids=()):
    """(kept, dropped): the lines of reply that prompt says, joined by newlines in their order,
    dropped as they were, and the rest. ids are the ids of the review's findings."""
    lines = [n for n in map(_normal, prompt.split('\n')) if n]
    said = {n for n in lines if len(n.split()) > 1}
    whole = ' ' + ' '.join(lines) + ' '
    raw = reply.split('\n')
    norm = [_normal(line) for line in raw]

    def in_prompt(n):
        return len(n.split()) >= _WRAPPED_MIN_WORDS and ' ' + n + ' ' in whole

    def wrapped(i):
        """Line i is said by the prompt together with the non-blank line before or after it."""
        if not in_prompt(norm[i]):
            return False
        for j in (i - 1, i + 1):
            if 0 <= j < len(norm) and norm[j]:
                pair = norm[min(i, j)] + ' ' + norm[max(i, j)]
                if ' ' + pair + ' ' in whole:
                    return True
        return False

    candidate = [bool(n) and (n in said or wrapped(i)) for i, n in enumerate(norm)]

    def neighbour(i):
        """Whether the previous or the next non-blank line of the reply is a candidate."""
        for step in (-1, 1):
            j = i + step
            while 0 <= j < len(norm) and not norm[j]:
                j += step
            if 0 <= j < len(norm) and candidate[j]:
                return True
        return False

    kept, dropped = [], []
    for i, line in enumerate(raw):
        if candidate[i] and (_names(norm[i], ids) or neighbour(i)):
            dropped.append(line.rstrip('\r'))
        else:
            kept.append(line)
    return '\n'.join(kept), dropped
