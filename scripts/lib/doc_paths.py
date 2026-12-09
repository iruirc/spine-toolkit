"""Backticked paths in a document that exist in none of the project's checkouts.

The rules are written once, in conventions/docs-components.md ("Paths in a document"):
directions.sh check runs this over direction files, docs-route.sh audit over the places of the
documentation components. A path is looked for in every base — the project root, the checkouts
`- Sibling checkouts:` names, and the folders holding `External packages` and `Roots` as seen from
each of those checkouts — because a document shared by several clones names files that may live in
any one of them. A token under a `- Not paths:` pattern of `## Paths` is not a path while the segment
the pattern's first `*` stands for names nothing in those bases.
"""

import glob
import os
import re
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from tasks import TasksRootError, find_config, paths_values  # noqa: E402
from links import LinkDeclError, declared_links, link_error  # noqa: E402

MARKER = '<!-- missing-ok'
TOKEN = re.compile(r'`([^`\n]+)`')
LINE_SUFFIX = re.compile(r':\d+(?:-\d+)?$')
NOT_A_PATH = (' ', '\t', '*', '...', '<', '>', '{', '$', '://')
# A fence as CommonMark has it: three or more of one character, up to three spaces in; a backtick
# fence's info string holds no backtick, so ```code``` opening a line is inline code, not a fence.
FENCE = re.compile(r'^ {0,3}(`{3,}(?!.*`)|~{3,})')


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
        # `- Not paths:` patterns, each a list of segments; `*` stands for one whole segment. One
        # that starts with `*`, holds `**` or an empty segment silences nothing and is dropped.
        self.not_paths = []
        for value in values('Not paths'):
            pat = value.split('/')
            if len(pat) > 1 and all(pat) and pat[0] != '*' and '**' not in pat:
                self.not_paths.append(pat)
        # The `- Link:` paths of ## Paths: from the project folder, with the message of each one the
        # disk does not hold. A path in a document under such a link is a finding of its own, not
        # a missing file. The first segment is a top even where the link is gone, so that the
        # path is looked at at all. A refused line is the business of the commands that read it.
        self.links = []
        try:
            decls = declared_links(config) if config else []
        except (LinkDeclError, TasksRootError):
            decls = []
        home = os.path.dirname(os.path.abspath(config)) if config else root
        for path, target, label in decls:
            if label != 'Link':
                continue
            rel = os.path.relpath(path, home)
            err = link_error(config, path, target)
            self.tops.add(rel.split(os.sep, 1)[0])
            if err:
                self.links.append((rel, str(err)))

    def _link_of(self, token):
        """(link path, message) of the broken declared link that `token` equals or lies under."""
        norm = os.path.normpath(token)
        for rel, message in self.links:
            if norm == rel or norm.startswith(rel + os.sep):
                return rel, message
        return None

    def _not_a_path(self, token, bases):
        """Whether `token` matches a `Not paths` pattern and the segment of its first `*`, with all
        before it, exists in none of `bases`. A pattern without `*` takes its one token."""
        parts = token.split('/')
        for pat in self.not_paths:
            if len(pat) != len(parts):
                continue
            if any(p != t if p != '*' else not t for p, t in zip(pat, parts)):
                continue
            if '*' not in pat:
                return True
            prefix = os.path.join(*parts[:pat.index('*') + 1])
            if not any(os.path.exists(os.path.join(b, prefix)) for b in bases):
                return True
        return False

    def _paths(self, line, tops, bases):
        out = []
        for raw in TOKEN.findall(line):
            if '/' not in raw or raw.startswith(('/', '~')) or any(s in raw for s in NOT_A_PATH):
                continue
            token = LINE_SUFFIX.sub('', raw)
            while token.startswith('./'):
                token = token[2:]
            head = token.split('/', 1)[0]
            if head in ('', '.', '..') or head not in tops:
                continue
            if not self._link_of(token) and self._not_a_path(token, bases):
                continue
            out.append(token)
        return out

    def check(self, path, base=None):
        """(line number, kind, path) for every finding of one document, in line order. `base` is
        one more folder to look in for this document alone: the root of the package it belongs to,
        whose documents name their files from there."""
        bases, tops = self.bases, self.tops
        if base and os.path.isdir(base):
            bases = bases + [os.path.realpath(base)]
            tops = tops | set(os.listdir(base))
        out, seen, linked, fence = [], set(), set(), None
        with open(path, encoding='utf-8', errors='replace') as fh:
            for n, line in enumerate(fh, 1):
                m = FENCE.match(line.rstrip('\r\n'))
                if fence is None and m:
                    fence = m.group(1)
                    continue
                if fence is not None:
                    if m and m.group(1)[0] == fence[0] and len(m.group(1)) >= len(fence) \
                            and not line.strip().lstrip(fence[0]):
                        fence = None
                    continue
                tokens = self._paths(line, tops, bases)
                broken = [t for t in tokens
                          if self._link_of(t)
                          or not any(os.path.exists(os.path.join(b, t)) for b in bases)]
                if MARKER in line:
                    if not broken:
                        out.append((n, 'stale-missing-ok', tokens[0] if tokens else ''))
                    continue
                for t in broken:
                    link = self._link_of(t)
                    if link:
                        if link[0] not in linked:
                            linked.add(link[0])
                            out.append((n, 'broken-link', '%s: %s' % link))
                    elif t not in seen:
                        seen.add(t)
                        out.append((n, 'broken-path', t))
        return out
