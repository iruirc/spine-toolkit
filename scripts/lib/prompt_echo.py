"""The echo of a printed prompt in an owner's typed reply.

An owner who answers a prompt in a terminal often pastes it back with their own line, so the reply
holds the prompt's lines as well as the words meant for the run. `strip_echo` takes those lines out.
The prompt holds the markdown as printed and the owner copies the text the terminal rendered, so
both sides are compared without bold, underline and code marks, list markers, surrounding quotes or
doubled spaces. A list marker is a dash, an asterisk, a bullet, a quote mark or a number with a dot
or a bracket, and it counts only with whitespace (or the end of the line) after it: the "1." of
"1.5 cm" and the "-" of "-5" are not markers.

A reply line is a candidate for echo when it says what a prompt line of two words or more says, or
when it and a neighbouring non-blank reply line, joined by a space and normalized together (so a
quote or a marker at the wrap point goes), are at least four words of one prompt line, one of the
two having two words or more, as the halves of a line the terminal wrapped are. A single line that
is only a piece of a longer prompt line is not a candidate. A prompt line of one word is never
compared on its own, and a reply line of one word is echo only as half of such a wrap, a bare id
excepted: a reply line that is only a review id, with or without a colon after it, is never a
candidate, not even as half of a wrap, since it is as likely the owner's answer as the prompt's.

A candidate is dropped when it names a finding of the review, the id as a whole word, as the review
writes it; or when a neighbouring non-blank reply line, the previous or the next, is a candidate
too, since then it is part of a pasted block. A lone candidate that names no finding is kept only
when the nearest non-blank reply line before it names one: an owner who names a way by copying its
text from the prompt on a line of its own, under "m2:", wrote that line. Any other lone candidate
is the prompt's own line, pasted by itself, and is dropped. Every other line, a blank one included,
is the owner's.
The kept lines come back without their carriage returns.

Read by scripts/fix-choice.sh (parse --prompt) and scripts/run-file.sh (add-decision --prompt).
"""

import re

_MARKER = re.compile(r'^(?:[-*•>]|\d+[.)])(?:\s+|$)')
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
    """(kept, dropped): the lines of reply that are the owner's, joined by newlines in their order,
    and the echo lines of the prompt, dropped as they were. ids are the ids of the review's
    findings."""
    lines = [n for n in map(_normal, prompt.split('\n')) if n]
    said = {n for n in lines if len(n.split()) > 1}
    padded = [' ' + n + ' ' for n in lines]
    raw = reply.split('\n')
    norm = [_normal(line) for line in raw]

    def id_only(i):
        """Whether line i is only a finding's id, with or without a colon after it."""
        return norm[i].rstrip(':') in ids

    def wrapped(i):
        """Line i and the non-blank line before or after it, joined and normalized, are a piece of
        one line of the prompt, of four words or more, and one of the two has two words or more."""
        if id_only(i):
            return False
        for j in (i - 1, i + 1):
            if 0 <= j < len(norm) and norm[j] and not id_only(j) and max(len(norm[i].split()), len(norm[j].split())) >= 2:
                pair = _normal(raw[min(i, j)] + ' ' + raw[max(i, j)])
                if len(pair.split()) >= _WRAPPED_MIN_WORDS and any(' ' + pair + ' ' in line for line in padded):
                    return True
        return False

    candidate = [bool(n) and not id_only(i) and (n in said or wrapped(i)) for i, n in enumerate(norm)]

    def nearest(i, step):
        """The index of the non-blank line before (step -1) or after (step 1) line i, or None."""
        j = i + step
        while 0 <= j < len(norm) and not norm[j]:
            j += step
        return j if 0 <= j < len(norm) else None

    def pasted(i):
        """Whether a neighbouring non-blank line is a candidate too."""
        return any(j is not None and candidate[j] for j in (nearest(i, -1), nearest(i, 1)))

    def owner_way(i):
        """Whether the nearest non-blank line before line i names a finding."""
        j = nearest(i, -1)
        return j is not None and _names(norm[j], ids)

    kept, dropped = [], []
    for i, line in enumerate(raw):
        if candidate[i] and (_names(norm[i], ids) or pasted(i) or not owner_way(i)):
            dropped.append(line.rstrip('\r'))
        else:
            kept.append(line.rstrip('\r'))
    return '\n'.join(kept), dropped
