#!/usr/bin/env bash
set -euo pipefail

# Builds agents/<name>.md of a platform plugin from every agents-src/validators/<name>.md in it.
#
# An agent is a static file: the host has no include for it, so a rule the validators share would be
# written out in each. The rule lives once, as a fragment, and a source takes it in with a block that
# starts at the beginning of a line:
#
#   <!-- include: plain-rule -->
#
#   <!-- include: rule-with-slots
#   app: the server module
#   note:
#   -->
#
# The fragment replaces the block, final newline included. `{{app}}` in it becomes the value of `app`:
# the rest of the line after `app: `, untouched, possibly empty.
#
# Fragments live in two places, and one name may be in one of them only:
#   agents-src/validators/shared/ here, in core     what validators of different platforms share; it
#                                                   includes nothing and names no platform's tool
#   agents-src/validators/shared/ in the platform   what only its own validators share; it may include
#                                                   core's fragments, and a value it gives them may
#                                                   hold a `{{slot}}` of its own, which a source fills
#
# The built files stay in the platform's git, because the plugin is installed straight from it, and
# carry no mark: they are an agent's instructions. Edit the source or the fragment, never the built
# file. A platform runs this through its own scripts/build-agents.sh, which finds the core checkout.
#
# Usage: build-agents.sh <platform root> [--check]
#   (no flag)  write every built file that differs from its source
#   --check    write nothing; list the files that differ or are missing
#
# Exit: 0 in sync (or written), 1 --check found a difference, 2 usage or an error in the sources. On
# 2 nothing is written: everything is built before the first file is touched. A core fragment the
# platform does not use is no error: another platform may.

usage() { echo "usage: build-agents.sh <platform root> [--check]" >&2; exit 2; }
[ $# -ge 1 ] && [ $# -le 2 ] || usage
root="$1"
case "$root" in ""|-*) usage ;; esac
mode=write
case "${2-}" in
  "") [ $# -eq 1 ] || usage ;;
  --check) mode=check ;;
  *) usage ;;
esac
core="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
[ -d "$root" ] || { echo "build-agents: $root: not a folder" >&2; exit 2; }
cd -- "$root"

python3 - "$mode" "$core" <<'PY'
import glob, os, re, sys

mode, core = sys.argv[1:]
SRC = 'agents-src/validators'
SHARED = f'{SRC}/shared'
MARK = '<!-- include'
OPEN = re.compile(r'<!-- include: ([a-z0-9-]+)( -->)?')
VALUE = re.compile(r'([a-z0-9_]+):(?: (.*))?')
INCLUDE = re.compile(r'<!--\s*include')
SLOT = re.compile(r'\{\{([a-z0-9_]+)\}\}')

errors = []

def error(path, reason):
    errors.append(f'build-agents: {path}: {reason}')

def stop():
    print('\n'.join(errors), file=sys.stderr)
    sys.exit(2)

def read(path):
    """The text of a fragment or a source, or None after an error."""
    try:
        with open(path, encoding='utf-8', newline='') as f:
            return f.read()
    except UnicodeDecodeError:
        error(path, 'not UTF-8')
    except OSError as e:
        error(path, f'cannot be read: {e.strerror}')

def differs(path, text):
    if not os.path.exists(path):
        return True
    with open(path, 'rb') as f:
        return f.read() != text.encode('utf-8')

def read_fragments(folder):
    """{name: (path, text)}"""
    found = {}
    for path in sorted(glob.glob(f'{glob.escape(folder)}/*.md')):
        text = read(path)
        if text is None:
            continue
        if not text.endswith('\n'):
            error(path, 'no newline at the end')
        found[os.path.basename(path)[:-3]] = (path, text)
    return found

def fill(path, name, values, fragments):
    """The fragment with its slots filled, or '' after an error."""
    if name not in fragments:
        error(path, f"'{name}' is a platform fragment" if name in own else f"no fragment '{name}' here or in {core}/{SHARED}")
        return ''
    slots = set(SLOT.findall(fragments[name]))
    for slot in sorted(slots - values.keys()):
        error(path, f"slot '{slot}' has no value")
    for slot in sorted(values.keys() - slots):
        error(path, f"'{slot}' is not a slot of '{name}'")
    return SLOT.sub(lambda m: values.get(m.group(1), ''), fragments[name])

def expand(path, text, fragments):
    """The text with its includes replaced, and the names it includes."""
    out, names, lines, i = [], set(), text.split('\n'), 0
    while i < len(lines):
        line, at = lines[i], i + 1
        i += 1
        if not line.startswith(MARK):
            out.append(line + ('\n' if i < len(lines) else ''))
            continue
        m = OPEN.fullmatch(line)
        if not m:
            error(path, f'unreadable include, line {at}: {line}')
            continue
        names.add(m.group(1))
        values = {}
        if not m.group(2):
            while i < len(lines) and lines[i] != '-->' and not lines[i].startswith(MARK):
                v = VALUE.fullmatch(lines[i])
                if not v:
                    # The empty string after the last newline is the end of the file, not a line.
                    if i < len(lines) - 1 or lines[i]:
                        error(path, f'unreadable include, line {i + 1}: {lines[i]}')
                elif v.group(1) in values:
                    error(path, f"'{v.group(1)}' is given twice")
                else:
                    values[v.group(1)] = v.group(2) or ''
                i += 1
            if i == len(lines) or lines[i] != '-->':
                error(path, f'include is not closed, line {at}')
                continue
            i += 1
        out.append(fill(path, m.group(1), values, fragments))
    return ''.join(out), names

shared = read_fragments(f'{core}/{SHARED}')
own = read_fragments(SHARED)
sources = {path: read(path) for path in sorted(glob.glob(f'{SRC}/*.md'))}
# A file that cannot be read would only bring errors about what it holds after it.
if errors:
    stop()
for name, (path, text) in shared.items():
    if any(line.startswith(MARK) for line in text.split('\n')):
        error(path, 'include inside a core fragment')
    # A misspelled one would pass here and be blamed on the source that takes the fragment in.
    elif INCLUDE.search(text):
        error(path, 'an include is left in the text')
    if '{{' in SLOT.sub('', text):
        error(path, 'unreadable slot')
for name in sorted(own.keys() & shared.keys()):
    error(own[name][0], f"'{name}' is in core too")

# Core's fragments go into the platform's first, then both into the sources: one level, no deeper.
core_texts = {name: text for name, (_, text) in shared.items()}
texts = dict(core_texts)
for name, (path, text) in own.items():
    texts[name] = expand(path, text, core_texts)[0]

used = set()

def build(path):
    text, names = expand(path, sources[path], texts)
    used.update(names)
    if '{{' in text:
        error(path, '{{ left in the text')
    # A misspelled or indented include is no include: without this the agent would lose the rule.
    if INCLUDE.search(text):
        error(path, 'an include is left in the text')
    return text

if not sources:
    error(SRC, 'no sources')
built = {f'agents/{os.path.basename(path)}': build(path) for path in sources}
for name in sorted(own.keys() - used):
    error(own[name][0], 'is included nowhere')
if errors:
    stop()

plan = [p for p, text in built.items() if differs(p, text)]
if mode == 'check':
    for path in plan:
        why = 'differs from its source' if os.path.exists(path) else 'is missing'
        print(f'{path}: {why} — run scripts/build-agents.sh')
    sys.exit(1 if plan else 0)
for path in plan:
    with open(path, 'w', encoding='utf-8', newline='') as f:
        f.write(built[path])
    print(f'built {path}')
print(f'built {len(plan)} of {len(built)}')
PY
