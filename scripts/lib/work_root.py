"""The Work root of a project: check the link its config declares, create it, lay a new one out.

The command line is scripts/work-root.sh. The reading of the config is tasks.py's; this file only
acts on it. Standard library only.
"""
import os
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from tasks import (TasksRootError, WorkLinkError, _under, check_under_work, find_config,  # noqa: E402
                   link_target_path, tasks_layout, with_paths_line, work_decl, work_link_state)

USAGE = ('usage: work-root.sh check <project-root> | link <project-root> | '
         'init <project-root> folder|folder-ignored|<path> [commit|ignore]')


def _usage():
    print(USAGE, file=sys.stderr)
    return 2


def _config(root):
    """The config of `root`, or None after saying so on stderr."""
    config = find_config(root)
    if config is None:
        print('no SPINE.md or CLAUDE-spine-toolkit.md in or above %s' % root, file=sys.stderr)
    return config


def cmd_check(config):
    print(work_link_state(config))
    return 0


def cmd_link(config):
    decl = work_decl(config)
    if not decl or decl[1] is None:
        print('refused: ## Paths declares no Work link')
        return 1
    work, target = decl
    try:
        check_under_work(config, work)
    except WorkLinkError as err:
        if err.kind != 'missing-link':
            print('refused: %s' % err)
            return 1
    else:
        print('ok')
        return 0
    try:
        os.makedirs(os.path.dirname(work), exist_ok=True)
        os.symlink(target, work)
    except OSError as err:
        print('refused: %s' % err)
        return 1
    print('linked Work -> %s' % target)
    return 0


def ignore_path(home, rel):
    """Add `/<rel>` to the project's .gitignore unless an entry for it is there (`<rel>`,
    `/<rel>`, `<rel>/` or `/<rel>/`); True when added. The entry is anchored, so a folder of the
    same name deeper in the project is not ignored with it."""
    rel = rel.strip('/')
    names = (rel, '/' + rel, rel + '/', '/' + rel + '/')
    path = os.path.join(home, '.gitignore')
    text = ''
    if os.path.exists(path):
        with open(path, encoding='utf-8', newline='') as fh:
            text = fh.read()
    if any(line.strip() in names for line in text.splitlines()):
        return False
    eol = '\r\n' if '\r\n' in text else '\n'
    with open(path, 'w', encoding='utf-8', newline='') as fh:
        fh.write(text + ('' if not text or text.endswith(('\n', '\r')) else eol) + '/' + rel + eol)
    return True


def cmd_init(config, how, keep):
    layout = tasks_layout(config)
    if layout != 'default':
        print('refused: the task root is already set (%s)' % layout)
        return 1
    home = os.path.dirname(os.path.abspath(config))
    if how in ('folder', 'folder-ignored'):
        if keep is not None:
            return _usage()
        target = None
    else:
        if keep not in ('commit', 'ignore'):
            return _usage()
        # A relative path is read from the project, where the link goes, and kept as given; an
        # absolute one is written relative to the physical project, as the kernel reads a link.
        if os.path.isabs(how):
            target = os.path.relpath(os.path.realpath(how), os.path.realpath(home))
        else:
            target = os.path.normpath(how)
        reached = link_target_path(os.path.join(home, 'Work'), target)
        if not os.path.isdir(reached):
            print('refused: no task repository at %s' % how)
            return 1
        if _under(os.path.realpath(home), os.path.realpath(reached)):
            print('refused: %s is the project folder or a folder that holds it; '
                  'the link would loop' % how)
            return 1
        if os.path.lexists(os.path.join(home, 'Work')):
            print('refused: %s already exists' % os.path.join(home, 'Work'))
            return 1
    line = '- Work: /Work' + (' -> %s' % target if target else '')
    with open(config, encoding='utf-8', newline='') as fh:
        text = fh.read()
    out = []
    try:
        if target:
            os.symlink(target, os.path.join(home, 'Work'))
            out.append('linked Work -> %s' % target)
        with open(config, 'w', encoding='utf-8', newline='') as fh:
            fh.write(with_paths_line(text, line, 'Work'))
        out.append('wrote %s' % line)
        if how == 'folder-ignored' or keep == 'ignore':
            if ignore_path(home, 'Work'):
                out.append('ignored /Work in .gitignore')
    except OSError as err:
        print('\n'.join(out))
        print('refused: %s' % err)
        return 1
    print('\n'.join(out))
    return 0


def main(argv):
    if len(argv) < 2 or argv[0] not in ('check', 'link', 'init'):
        return _usage()
    command, root, rest = argv[0], argv[1], argv[2:]
    if command == 'init':
        if not 1 <= len(rest) <= 2:
            return _usage()
    elif rest:
        return _usage()
    config = _config(root)
    if config is None:
        return 2
    try:
        if command == 'check':
            return cmd_check(config)
        if command == 'link':
            return cmd_link(config)
        return cmd_init(config, rest[0], rest[1] if len(rest) > 1 else None)
    except TasksRootError as err:
        print(err, file=sys.stderr)
        return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
