"""Backticked paths in a document that exist in none of the project's checkouts.

The rules are written once, in conventions/docs-components.md ("Paths in a document"):
directions.sh check runs this over direction files, docs-route.sh audit over the places of the
documentation components. A path is looked for in every base — the project root, the checkouts
`- Sibling checkouts:` names, and the folders holding `External packages` and `Roots` as seen from
each of those checkouts — because a document shared by several clones names files that may live in
any one of them.
"""

import glob
import os
import re
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from tasks import find_config, paths_values  # noqa: E402

MARKER = '<!-- missing-ok'
TOKEN = re.compile(r'`([^`\n]+)`')
LINE_SUFFIX = re.compile(r':\d+(?:-\d+)?$')
NOT_A_PATH = (' ', '\t', '*', '...', '<', '>', '{', '$', '://')
FENCES = ('```', '~~~')


def _value_base(copy, value):
    """The folder in which the first named segment of a `## Paths` value lies, seen from `copy`:
    `/../packages/*` gives `<copy>/..`. A value from the home folder is not per copy."""
    if value.startswith('~'):
        parts = value[1:].lstrip('/').split('/')
        start = os.path.expanduser('~')
    else:
        parts = value.lstrip('/').split('/')
        start = copy
    lead = []
    for part in parts:
        if part and part != '..':
            break
        if part:
            lead.append(part)
    return os.path.join(start, *lead) if lead else start


class PathChecker:
    def __init__(self, root):
        root = os.path.realpath(root)
        config = find_config(root)
        values = (lambda label: paths_values(config, label)) if config else (lambda label: [])
        copies = [root]
        for pattern in values('Sibling checkouts'):
            for p in sorted(glob.glob(os.path.join(root, pattern.lstrip('/')))):
                if os.path.isdir(p):
                    copies.append(p)
        bases = list(copies)
        for label in ('External packages', 'Roots'):
            for value in values(label):
                if value.startswith('~'):
                    bases.append(_value_base(root, value))
                else:
                    bases.extend(_value_base(c, value) for c in copies)
        self.bases = []
        for b in bases:
            real = os.path.realpath(b)
            if os.path.isdir(real) and real not in self.bases:
                self.bases.append(real)
        self.tops = set()
        for b in self.bases:
            self.tops.update(os.listdir(b))

    def _paths(self, line):
        out = []
        for raw in TOKEN.findall(line):
            if '/' not in raw or raw.startswith(('/', '~')) or any(s in raw for s in NOT_A_PATH):
                continue
            token = LINE_SUFFIX.sub('', raw)
            while token.startswith('./'):
                token = token[2:]
            head = token.split('/', 1)[0]
            if head in ('', '.', '..') or head not in self.tops:
                continue
            out.append(token)
        return out

    def _alive(self, token):
        return any(os.path.exists(os.path.join(b, token)) for b in self.bases)

    def check(self, path):
        """(line number, kind, path) for every finding of one document, in line order."""
        out, seen, fenced = [], set(), False
        with open(path, encoding='utf-8', errors='replace') as fh:
            for n, line in enumerate(fh, 1):
                if line.strip().startswith(FENCES):
                    fenced = not fenced
                    continue
                if fenced:
                    continue
                tokens = self._paths(line)
                broken = [t for t in tokens if not self._alive(t)]
                if MARKER in line:
                    if not broken:
                        out.append((n, 'stale-missing-ok', tokens[0] if tokens else ''))
                    continue
                for t in broken:
                    if t not in seen:
                        seen.add(t)
                        out.append((n, 'broken-path', t))
        return out
