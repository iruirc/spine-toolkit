"""The echo of a printed prompt in an owner's typed reply.

An owner who answers a prompt in a terminal often pastes it back with their own line, so the reply
holds the prompt's lines as well as the words meant for the run. `strip_echo` takes those lines out:
a reply line that says what a prompt line says, whatever its list marker, quotes or spacing, is
echo; every other line, a blank one included, is the owner's.

Read by scripts/fix-choice.sh (parse --prompt) and scripts/run-file.sh (add-decision --prompt).
"""

import re

_MARKER = re.compile(r'^(?:[-*•>]|\d+[.)])\s*')
_QUOTES = '"\'`«»“”'


def _normal(line):
    """The line without its list markers, surrounding quotes and doubled spaces."""
    line = line.strip()
    while True:
        bare = _MARKER.sub('', line, count=1)
        if bare == line:
            break
        line = bare
    return ' '.join(line.strip(_QUOTES).split())


def strip_echo(reply, prompt):
    """(kept, dropped): the lines of reply that prompt does not say, joined by newlines in their
    order, and the lines it does say, as they were."""
    said = {n for n in map(_normal, prompt.split('\n')) if n}
    kept, dropped = [], []
    for line in reply.split('\n'):
        if _normal(line) in said:
            dropped.append(line.rstrip('\r'))
        else:
            kept.append(line)
    return '\n'.join(kept), dropped
