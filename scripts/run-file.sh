#!/usr/bin/env bash
# Keeps a run's own words in <task dir>/Run.json: the owner's free directives, each addressed to a
# stage, and the owner's decisions on review findings, each keyed by the finding ids it names. The
# one reader and writer of that file; the orchestrator never edits it by hand.
# How the orchestrator uses it: skills/orchestrator/SKILL.md → The run's own words.
#
# Usage: scripts/run-file.sh init <task dir> --request <text> --range <json> [--set <k>=<v>]…
#          Writes request, range, run_settings and started; the directives, decisions and round of a
#          live file stay. Exit 0; 2 usage, a range that is not json, an unreadable file.
#        scripts/run-file.sh set-range <task dir> --range <json>
#          Rewrites the range. Exit 0; 2 usage, an unreadable file.
#        scripts/run-file.sh add-directive <task dir> --stage <name|*>   (the text on stdin)
#          Appends a directive for the stage, or for every stage with "*". The same stage and text
#          is not added twice, and an empty text adds nothing. Exit 0; 2 usage, an unreadable file.
#        scripts/run-file.sh add-decision <task dir> --review <Review.md> [--only <id>…]   (the reply on stdin)
#          Runs fix-choice.sh parse with the review and --only, the reply on its stdin, and passes
#          its output on. On exit 0 the ids it names leave every older decision, a decision left
#          with no id is dropped, and the reply is appended with those ids. Exit: that of parse
#          (0; 1 no id named; 3 an unknown id; 2 usage, a missing review); the file changes only on 0.
#        scripts/run-file.sh round <task dir> --n <N> --findings <id>…
#          Records the current fix round. Exit 0; 2 usage, an unreadable file.
#        scripts/run-file.sh contract <task dir>
#          Prints {"directives": [{"stage", "text"}…], "decisions": [{"ids", "text"}…]}: every
#          directive; of the decisions those with an id in the round's findings, each with only
#          those ids. No round, no decision. No file is two empty lists. Exit 0; 2 an unreadable file.
#        scripts/run-file.sh show <task dir>
#          The same, plus "run_settings" and "started", for the opening block and the question
#          about resuming. Exit 0; 2 an unreadable file.
#        scripts/run-file.sh delete <task dir>
#          Removes the file. Exit 0.
#
# A text is kept as typed, but for the newlines that end it. A file is written whole into a
# temporary file beside it and renamed over it, so a reader never sees half of one. An old
# "user_directive" string reads as a directive for "*", and the next write leaves the key out.
# Whether git tracks Run.json is not asked here; that check is the orchestrator's.
set -uo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# The program is python's stdin, so the typed text goes in on fd 3.
exec 3<&0
exec python3 - "$HERE" "$@" <<'PY'
import datetime, json, os, subprocess, sys, tempfile

HERE = sys.argv[1]
USAGE = ('usage: run-file.sh init|set-range|add-directive|add-decision|round|contract|show|delete '
         '<task dir> ...')


def die(code, message):
    print('run-file: %s' % message, file=sys.stderr)
    sys.exit(code)


def usage(message=None):
    print(USAGE if message is None else 'run-file: %s\n%s' % (message, USAGE), file=sys.stderr)
    sys.exit(2)


def parse(tokens, flags):
    """{flag: value} for flags = {name: 'one' | 'many' | 'repeat'}; a flag the command lacks is usage.
    'one' takes the next token as it is, 'many' every token up to the next flag, 'repeat' one token,
    as often as it comes."""
    got = {}
    i = 0
    while i < len(tokens):
        name = tokens[i]
        kind = flags.get(name)
        if kind is None:
            usage('unexpected %s' % name)
        i += 1
        if kind == 'many':
            values = []
            while i < len(tokens) and not tokens[i].startswith('--'):
                values.append(tokens[i])
                i += 1
            got[name] = values
        else:
            if i >= len(tokens):
                usage('%s needs a value' % name)
            if kind == 'repeat':
                got.setdefault(name, []).append(tokens[i])
            else:
                got[name] = tokens[i]
            i += 1
    return got


def typed():
    with open(3, 'rb', closefd=False) as fh:
        return fh.read().decode('utf-8', errors='replace').rstrip('\r\n')


args = sys.argv[2:]
if len(args) < 2 or args[0] not in ('init', 'set-range', 'add-directive', 'add-decision', 'round',
                                    'contract', 'show', 'delete'):
    usage()
cmd, task, rest = args[0], args[1], args[2:]
path = os.path.join(task, 'Run.json')


def load():
    """The file's object, {} for no file; exit 2 for one that is not ours to read."""
    if not os.path.isfile(path):
        return {}
    try:
        with open(path, encoding='utf-8') as fh:
            doc = json.load(fh)
    except (OSError, ValueError) as e:
        die(2, '%s: unreadable: %s' % (path, e))
    if not isinstance(doc, dict):
        die(2, '%s: unreadable: not a json object' % path)
    for key in ('directives', 'decisions'):
        if key in doc and not isinstance(doc[key], list):
            die(2, '%s: unreadable: "%s" is not a list' % (path, key))
    return doc


def directives_of(doc):
    old = doc.get('user_directive')
    head = [{'stage': '*', 'text': old}] if isinstance(old, str) and old.strip() else []
    try:
        return head + [{'stage': d['stage'], 'text': d['text']} for d in doc.get('directives', [])]
    except (TypeError, KeyError):
        die(2, '%s: unreadable: a directive without stage and text' % path)


def decisions_of(doc):
    try:
        return [{'ids': list(d['ids']), 'text': d['text']} for d in doc.get('decisions', [])]
    except (TypeError, KeyError):
        die(2, '%s: unreadable: a decision without ids and text' % path)


ORDER = ('request', 'run_settings', 'directives', 'decisions', 'round', 'range', 'started')


def save(doc, directives, decisions):
    """Writes the whole file anew; the old string directive is already among the directives."""
    doc = {k: v for k, v in doc.items() if k != 'user_directive'}
    doc['directives'], doc['decisions'] = directives, decisions
    out = {k: doc[k] for k in ORDER if k in doc}
    out.update({k: v for k, v in doc.items() if k not in out})
    if not os.path.isdir(task):
        die(2, 'no such folder: %s' % task)
    fd, tmp = tempfile.mkstemp(prefix='.Run.json.', dir=task)
    try:
        with os.fdopen(fd, 'w', encoding='utf-8') as fh:
            json.dump(out, fh, ensure_ascii=False, indent=2)
            fh.write('\n')
        umask = os.umask(0)
        os.umask(umask)
        os.chmod(tmp, 0o666 & ~umask)
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def contract(doc):
    rnd = doc.get('round')
    live = rnd.get('findings', []) if isinstance(rnd, dict) else []
    decisions = []
    for d in decisions_of(doc):
        ids = [i for i in d['ids'] if i in live]
        if ids:
            decisions.append({'ids': ids, 'text': d['text']})
    return {'directives': directives_of(doc), 'decisions': decisions}


def say(obj):
    print(json.dumps(obj, ensure_ascii=False))


def need_range(value):
    try:
        return json.loads(value)
    except ValueError:
        usage('--range is not json')


if cmd == 'delete':
    parse(rest, {})
    try:
        os.unlink(path)
    except FileNotFoundError:
        pass
    sys.exit(0)

if cmd in ('contract', 'show'):
    parse(rest, {})
    doc = load()
    out = contract(doc)
    if cmd == 'show':
        out['run_settings'] = doc.get('run_settings') or {}
        out['started'] = doc.get('started') or ''
    say(out)
    sys.exit(0)

if cmd == 'init':
    opt = parse(rest, {'--request': 'one', '--range': 'one', '--set': 'repeat'})
    if '--request' not in opt or '--range' not in opt:
        usage('init needs --request and --range')
    settings = {}
    for pair in opt.get('--set', []):
        key, eq, value = pair.partition('=')
        if not key or not eq:
            usage('--set takes <key>=<value>')
        settings[key] = value
    rng = need_range(opt['--range'])
    doc = load()
    doc.update({'request': opt['--request'], 'run_settings': settings, 'range': rng,
                'started': datetime.datetime.now().astimezone().isoformat(timespec='seconds')})
    save(doc, directives_of(doc), decisions_of(doc))

elif cmd == 'set-range':
    opt = parse(rest, {'--range': 'one'})
    if '--range' not in opt:
        usage('set-range needs --range')
    rng = need_range(opt['--range'])
    doc = load()
    doc['range'] = rng
    save(doc, directives_of(doc), decisions_of(doc))

elif cmd == 'add-directive':
    opt = parse(rest, {'--stage': 'one'})
    if not opt.get('--stage'):
        usage('add-directive needs --stage')
    text = typed()
    doc = load()
    directives = directives_of(doc)
    entry = {'stage': opt['--stage'], 'text': text}
    if text.strip() and entry not in directives:
        save(doc, directives + [entry], decisions_of(doc))

elif cmd == 'add-decision':
    opt = parse(rest, {'--review': 'one', '--only': 'many'})
    if '--review' not in opt or ('--only' in opt and not opt['--only']):
        usage('add-decision needs --review and, with --only, ids')
    reply = typed()
    doc = load()
    call = [os.path.join(HERE, 'fix-choice.sh'), 'parse', opt['--review']]
    if '--only' in opt:
        call += ['--only'] + opt['--only']
    done = subprocess.run(call, input=reply.encode('utf-8'), stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE)
    sys.stdout.write(done.stdout.decode('utf-8', errors='replace'))
    sys.stderr.write(done.stderr.decode('utf-8', errors='replace'))
    if done.returncode != 0:
        sys.exit(done.returncode)
    named = [line.split()[1][len('id='):] for line in done.stdout.decode('utf-8', errors='replace').splitlines()
             if line.startswith('named ')]
    kept = []
    for d in decisions_of(doc):
        ids = [i for i in d['ids'] if i not in named]
        if ids:
            kept.append({'ids': ids, 'text': d['text']})
    save(doc, directives_of(doc), kept + [{'ids': named, 'text': reply}])

elif cmd == 'round':
    opt = parse(rest, {'--n': 'one', '--findings': 'many'})
    if '--n' not in opt or '--findings' not in opt:
        usage('round needs --n and --findings')
    try:
        n = int(opt['--n'])
    except ValueError:
        usage('--n is not a number')
    doc = load()
    doc['round'] = {'n': n, 'findings': opt['--findings']}
    save(doc, directives_of(doc), decisions_of(doc))
PY
