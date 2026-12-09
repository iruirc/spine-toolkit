"""The links a project declares in `## Paths`: `- Link: /<path> -> <target>`, repeatable, and
`- Work: /Work -> <target>`. One check for all of them, the four cases of tasks.link_problem; the
command line is scripts/links.sh. The reading of the config is tasks.py's. Standard library only.
"""
import json
import os
import re
import subprocess
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from tasks import (LinkError, TasksRootError, _under, _work_link_error, find_config,  # noqa: E402
                   link_problem, link_target_path, paths_value, paths_values, with_paths_line,
                   work_decl)
from work_root import ignore_path  # noqa: E402

USAGE = ('usage: links.sh check <project-root> | link <project-root> [<path>] | scan <project-root> | '
         'declare <project-root> <path> ignore|commit')
SCRIPTS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


class LinkDeclError(ValueError):
    """A `- Link:` line of ## Paths is refused. `str(e)` starts `## Paths: Link '<value>' ` and
    says why; a line that clashes with another names both."""


def _decls(config):
    """Every declared link as (abs_path, target, label, value): Work first when it has an arrow,
    then every `Link:` line in file order; `value` is the line as written. LinkDeclError for a
    refused `Link:` line; WorkRootError for a refused `Work:` line, as work_decl raises it."""
    if config is None:
        return []
    home = os.path.dirname(os.path.abspath(config))
    work = work_decl(config)
    out = []
    if work and work[1] is not None:
        out.append((work[0], work[1], 'Work', paths_value(config, 'Work')))
    for value in paths_values(config, 'Link'):
        def refuse(why, value=value):
            raise LinkDeclError("## Paths: Link '%s' %s" % (value, why))

        path, arrow, target = value.partition('->')
        path, target = path.strip(), target.strip()
        if not arrow:
            refuse('has no arrow; write it as /<path> -> <target>')
        if not target:
            refuse('has an arrow and no target; write it as /<path> -> <target>')
        if path.startswith('~'):
            refuse('starts with ~; write it from the project folder, as /Docs')
        abs_path = os.path.normpath(os.path.join(home, path.lstrip('/')))
        if abs_path == home:
            refuse('is the project folder itself')
        if not _under(abs_path, home):
            refuse('is outside the project folder')
        if work and abs_path == work[0] and work[1] is None:
            refuse('is the path of Work')
        for other, _, label, other_value in out:
            named = "%s '%s'" % (label, other_value)
            if abs_path == other:
                refuse('declares the same path as %s' % named)
            if _under(abs_path, other):
                refuse('lies under %s' % named)
            if _under(other, abs_path):
                refuse('holds %s' % named)
        out.append((abs_path, target, 'Link', value))
    return out


def declared_links(config):
    """The declared links as (abs_path, target, label): every `Link:` line in file order, and Work
    (first) when its line has an arrow; `label` is 'Work' or 'Link'. Paths are absolute and
    normalized, targets as written. [] with no config. LinkDeclError for a refused `Link:` line:
    no arrow, no target, a path that starts with ~, is the project folder or leaves it, repeats
    another declared path (Work's included) or lies under or over one."""
    return [(path, target, label) for path, target, label, _ in _decls(config)]


def link_error(config, path, target):
    """The LinkError the declared link at `path` earns on disk, or None when it reaches its target.
    For Work it is tasks._work_link_error's WorkLinkError, text and all; for a Link the message is
    `## Paths: Link '<value>': <why>`."""
    for p, t, label, value in _decls(config):
        if p != path:
            continue
        if label == 'Work':
            return _work_link_error(config)
        problem = link_problem(path, target, 'the target')
        if problem is None:
            return None
        return LinkError(problem[0], path, target, "## Paths: Link '%s': %s" % (value, problem[1]))
    problem = link_problem(path, target, 'the target')
    if problem is None:
        return None
    return LinkError(problem[0], path, target,
                     "## Paths: Link '%s -> %s': %s" % (path, target, problem[1]))


def check_under_links(config, path):
    """Raises the LinkError of the declared link that `path` equals or lies under, when that link
    is not what it declares. A path outside every declared link is never checked."""
    norm = os.path.normpath(os.path.abspath(path))
    for p, t, _ in declared_links(config):
        if _under(norm, p):
            err = link_error(config, p, t)
            if err:
                raise err


def to_link_form(config, rel):
    """`rel`, a path from the project folder that may hold globs or `..`, in the form through the
    declared link: when its realpath lies at or under the realpath of a declared target, the link's
    path plus the rest, from the project folder; else `rel` as it came. Declared paths never nest,
    so at most one link fits."""
    home = os.path.dirname(os.path.abspath(config)) if config else None
    real = os.path.realpath(os.path.join(home, rel.lstrip('/'))) if home else None
    for path, target, _ in declared_links(config):
        reached = os.path.realpath(link_target_path(path, target))
        if _under(real, reached):
            rest = os.path.relpath(real, reached)
            link = os.path.relpath(path, home)
            return link if rest == '.' else os.path.join(link, rest)
    return rel


def _usage():
    print(USAGE, file=sys.stderr)
    return 2


def _config(root):
    """The config of `root`, or None after saying so on stderr."""
    config = find_config(root)
    if config is None:
        print('no SPINE.md or CLAUDE-spine-toolkit.md in or above %s' % root, file=sys.stderr)
    return config


def _links(config):
    """The declared `Link:` lines as (abs_path, target); Work is work-root.sh's."""
    return [(p, t) for p, t, label in declared_links(config) if label == 'Link']


def cmd_check(config):
    home = os.path.dirname(os.path.abspath(config))
    for path, target in _links(config):
        err = link_error(config, path, target)
        print('%s %s' % (os.path.relpath(path, home), err.kind if err else 'ok'))
    return 0


def cmd_link(config, only):
    home = os.path.dirname(os.path.abspath(config))
    links = _links(config)
    if only is not None:
        wanted = os.path.normpath(os.path.join(home, only.lstrip('/')))
        links = [(p, t) for p, t in links if p == wanted]
        if not links:
            print('refused: ## Paths declares no Link %s' % only)
            return 1
    status = 0
    for path, target in links:
        rel = os.path.relpath(path, home)
        err = link_error(config, path, target)
        if err is None:
            if only is not None:
                print('ok')
            continue
        if err.kind != 'missing-link':
            print('refused: %s' % err)
            status = 1
            continue
        try:
            os.makedirs(os.path.dirname(path), exist_ok=True)
            os.symlink(target, path)
        except OSError as oserr:
            print('refused: %s' % oserr)
            status = 1
            continue
        print('linked %s -> %s' % (rel, target))
    return status


def _tracked(home, rel):
    """True when git of the project folder tracks `rel`."""
    out = subprocess.run(['git', '-C', home, 'ls-files', '--error-unmatch', '--', rel],
                         capture_output=True, text=True)
    return out.returncode == 0


def _docs_map(home):
    """The `[DOCS_MAP]` path of the project, as docs-route.sh reads it: resolve-settings.sh's
    `docs_map`, `DocsMap.md` when it says none."""
    out = subprocess.run([os.path.join(SCRIPTS, 'resolve-settings.sh'), 'json', home],
                         capture_output=True, text=True)
    if out.returncode == 0:
        try:
            return json.loads(out.stdout).get('docs_map') or 'DocsMap.md'
        except ValueError:
            pass
    return 'DocsMap.md'


def _places(home):
    """The `places` entries of the registry, as written. A registry docs-route.sh refuses (exit 2)
    is no places: scan is not the one to fail on it."""
    out = subprocess.run([os.path.join(SCRIPTS, 'docs-route.sh'), 'registry', home, '--paths'],
                         capture_output=True, text=True)
    if out.returncode != 0:
        return []
    rows = (line.split('\t') for line in out.stdout.splitlines())
    return [row[2] for row in rows if len(row) == 3 and not row[0] and row[1] == 'places']


def _first_link(home, candidate):
    """The first folder or file walking down from the project folder along the literal prefix of
    `candidate` (up to its first glob) that is a symlink, as a path from the project folder; None
    when there is none or the candidate leaves the project."""
    walked = home
    for part in os.path.normpath(candidate.strip().lstrip('/')).split(os.sep):
        if re.search(r'[*?\[{]', part):
            break
        walked = os.path.normpath(os.path.join(walked, part))
        if not _under(walked, home) or walked == home:
            return None
        if os.path.islink(walked):
            return os.path.relpath(walked, home)
    return None


def cmd_scan(config):
    """Every undeclared symlink the registry reads through, once: `<path> -> <readlink>
    tracked|untracked`. Candidates are the `[DOCS_MAP]` path and the literal prefix of every
    `places` entry."""
    home = os.path.dirname(os.path.abspath(config))
    declared = {path for path, _, _ in declared_links(config)}
    seen = set()
    for candidate in [_docs_map(home)] + _places(home):
        rel = _first_link(home, candidate)
        if rel is None or rel in seen or os.path.join(home, rel) in declared:
            continue
        seen.add(rel)
        print('%s -> %s %s' % (rel, os.readlink(os.path.join(home, rel)),
                               'tracked' if _tracked(home, rel) else 'untracked'))
    return 0


def _same_target(path, a, b):
    return a == b or os.path.realpath(link_target_path(path, a)) == \
        os.path.realpath(link_target_path(path, b))


def cmd_declare(config, raw, keep):
    """Declare the symlink at `raw` as a Link: write the line, and with `ignore` take it out of the
    index and into .gitignore. A refusal prints `refused: <reason>` and changes nothing."""
    home = os.path.dirname(os.path.abspath(config))

    def refuse(why):
        print('refused: %s' % why)
        return 1

    if raw.startswith('~') or '->' in raw:
        return refuse("%s is not a path from the project folder; write it as /Docs" % raw)
    path = os.path.normpath(os.path.join(home, raw.lstrip('/')))
    if path == home or not _under(path, home):
        return refuse('%s is outside the project folder' % raw)
    rel = os.path.relpath(path, home)
    work = work_decl(config)
    if work and path == work[0]:
        return refuse('/%s is the path of Work; work-root.sh keeps it' % rel)
    for other, target, _, value in _decls(config):
        named = "Link '%s'" % value
        if path == other:
            if not os.path.islink(path):
                return refuse('/%s is not a symlink' % rel)
            if _same_target(path, target, os.readlink(path)):
                print('ok')
                return 0
            return refuse('## Paths declares %s for /%s, with another target than the link' %
                          (named, rel))
        if _under(path, other):
            return refuse('/%s lies under %s' % (rel, named))
        if _under(other, path):
            return refuse('/%s would hold %s' % (rel, named))
    if not os.path.islink(path):
        return refuse('/%s is not a symlink' % rel)
    line = '- Link: /%s -> %s' % (rel, os.readlink(path))
    out = ['wrote %s' % line]
    try:
        if not os.access(config, os.W_OK):
            raise OSError('%s is not writable' % config)
        with open(config, encoding='utf-8', newline='') as fh:
            text = fh.read()
        new_text = with_paths_line(text, line, 'Link', repeat=True)
        # Everything that can refuse comes before the config is written: a refusal changes nothing.
        if keep == 'ignore':
            if _tracked(home, rel):
                run = subprocess.run(['git', '-C', home, 'rm', '--cached', '-q', '--', rel],
                                     capture_output=True, text=True)
                if run.returncode != 0:
                    raise OSError(run.stderr.strip() or 'git rm --cached failed for %s' % rel)
                out.append('untracked %s' % rel)
            if ignore_path(home, rel):
                out.append('ignored /%s in .gitignore' % rel)
        with open(config, 'w', encoding='utf-8', newline='') as fh:
            fh.write(new_text)
    except OSError as err:
        return refuse(err)
    print('\n'.join(out))
    return 0


def main(argv):
    if len(argv) < 2 or argv[0] not in ('check', 'link', 'scan', 'declare'):
        return _usage()
    command, root, rest = argv[0], argv[1], argv[2:]
    if command == 'declare':
        if len(rest) != 2 or rest[1] not in ('ignore', 'commit'):
            return _usage()
    elif len(rest) > (1 if command == 'link' else 0):
        return _usage()
    config = _config(root)
    if config is None:
        return 2
    try:
        if command == 'check':
            return cmd_check(config)
        if command == 'scan':
            return cmd_scan(config)
        if command == 'declare':
            return cmd_declare(config, rest[0], rest[1])
        return cmd_link(config, rest[0] if rest else None)
    except (TasksRootError, LinkDeclError) as err:
        print(err, file=sys.stderr)
        return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
