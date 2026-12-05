"""The echo of a printed prompt in an owner's typed reply.

An owner who answers a prompt in a terminal often pastes it back with their own line, so the reply
holds the prompt's lines as well as the words meant for the run. `strip_echo` takes those lines out.
The prompt holds the markdown as printed and the owner copies the text the terminal rendered, so
both sides are compared without bold, underline and code marks, list markers, surrounding quotes or
doubled spaces. A reply line that says what a prompt line says is echo; so is a reply line of at
least four words that the prompt says somewhere, as the halves of a line the terminal wrapped do.
A prompt line of one word is never compared on its own: a bare id is as likely the owner's answer as
the prompt's. Every other line, a blank one included, is the owner's.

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


def strip_echo(reply, prompt):
    """(kept, dropped): the lines of reply that prompt does not say, joined by newlines in their
    order, and the lines it does say, as they were."""
    lines = [n for n in map(_normal, prompt.split('\n')) if n]
    said = {n for n in lines if len(n.split()) > 1}
    whole = ' ' + ' '.join(lines) + ' '
    kept, dropped = [], []
    for line in reply.split('\n'):
        n = _normal(line)
        if n in said or (len(n.split()) >= _WRAPPED_MIN_WORDS and ' ' + n + ' ' in whole):
            dropped.append(line.rstrip('\r'))
        else:
            kept.append(line)
    return '\n'.join(kept), dropped
