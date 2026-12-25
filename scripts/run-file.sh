#!/usr/bin/env bash
# Keeps a run's own words in <task dir>/Run.json: the owner's free directives, each addressed to a
# stage, the owner's decisions on review findings, each keyed by the finding ids it names, the
# owner's gates ("ask me before X") with the grant, the gates the next dispatch may pass, and the
# owner's consent to a known failure or to another way of running a module in Validation. The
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
#        scripts/run-file.sh add-gate <task dir>   (the text on stdin)
#          Appends a gate. The same text is not added twice, and an empty text adds nothing and
#          creates no file. Exit 0; 2 usage, an unreadable file.
#        scripts/run-file.sh drop-gate <task dir> --gate <n>
#          Removes gate n (0-based), drops n from the grant and lowers every grant index above it by
#          one. Exit 0; 2 usage, n not an index of the gates, an unreadable file.
#        scripts/run-file.sh grant <task dir> [--gates-from <epic dir>] [--gate <n>]…
#          Sets the grant to exactly the given gate indices, sorted and unique; none is the empty
#          grant. A step's grant indexes the epic's gates: with --gates-from the indices are checked
#          against the epic's file and the grant is written into the step's own. With no --gate and
#          no gates to grant, nothing is written, so a run without words keeps no file. Exit 0; 2
#          usage, an index that names no gate, an unreadable file.
#        scripts/run-file.sh add-decision <task dir> --review <Review.md> [--only <id>…] [--prompt <file>]   (the reply on stdin)
#          Runs fix-choice.sh parse with the review, --only and --prompt, the reply on its stdin, and passes
#          its output on, the "dropped" lines of an echoed prompt included. On exit 0 the ids it names -
#          "named" and "leave" alike - leave every older decision, and a decision left with no id is dropped.
#          Each named id is then recorded with only its own words: the reply's text before its first id and,
#          for each list of ids it is in (fix-choice.sh, the list rules), the list's lead - the text after the
#          last breaker before it, "fix" in "skip m6; fix m1" - and its own text, up to the last breaker
#          before the next list; an id inside a way with words on both sides and no "," right before it, alone
#          or followed by connectors or fillers (and, but, also and their Russian kin), is a reference: named,
#          with only the text before the first id as its words, it never splits that way, which stays whole
#          ("m2: reuse the helper m6 adds"), and never takes a leave. Each part is trimmed of the ":", dash
#          and "," that join it to the id on its first line, and of a closing ";" or ",", trailing fillers
#          with the "," before them, and a list marker alone at the end (a dash right before a digit and a
#          separator after a line break stay), less a leave phrase the next id took. A piece also loses the
#          connectors (and, but and their Russian kin) it opens with while words remain, the fillers and
#          connectors it ends with, and a lone final period, the period first ("rename, and." is "rename");
#          "!", "?" and an ellipsis at the end are the owner's, and a period after one goes. Ids with the same
#          words form one decision, in order of first mention, kept beside each one's title as fix-choice.sh
#          list prints it - the list of titles for an id the review repeats; a bare id, with no words of its own, and a left id get none. A reply with no
#          decision to record - it names none, only leaves, or names only bare ids - creates no file and exits
#          0; with --prompt the words come from the lines parse kept. Exit: that of parse (0; 1 no id named; 3
#          an unknown id; 2 usage, a missing review or prompt); the file changes only on 0.
#        scripts/run-file.sh round <task dir> --review <Review.md> --n <N> --findings <id>…
#          Records the current fix round. First every decision loses each id whose kept titles the
#          review no longer gives it, the same one or the same several in order, or that it no longer lists - a re-review may reuse
#          an id - and a decision left with no id is dropped; a decision kept without titles, from
#          before they were kept, stays as it is. Exit 0; 2 usage, a missing review, an unreadable
#          file.
#        scripts/run-file.sh accept-validation <task dir> [--failures <json>] [--rerun <json>]
#          Records the owner's consent. --failures: a list of {"repository", "module", "test", "entry",
#          "message"}; --rerun: one {"repository", "module", "how", "why"}; all strings, none empty.
#          Each failure keeps the code it was seen on: "at", the commit of every repository by the
#          [FAILED_COMMIT] lines of the task's Validation.md, never the HEAD of this moment, and
#          "dirty", the repositories with uncommitted work now (task-ranges.sh dirty). A commit made
#          since that Validation thus leaves the consent void from the start. A new failure replaces
#          the one of the same repository, module and test; a new way, the one of the same repository
#          and module. Exit 0; 2 usage, neither argument, another shape, no Run.json, an unreadable
#          file, and with --failures also no Validation.md, no [FAILED_COMMIT] line in it or one that
#          cannot be read, or task-ranges.sh failing.
#        scripts/run-file.sh drop-rerun <task dir> --repository <r> --module <m>
#          Withdraws the consent to run that module another way and prints "dropped"; the rest of the
#          consent stays. Exit 0, also with no such consent or no file, and then nothing is written or
#          printed; 2 usage, an unreadable file.
#        scripts/run-file.sh contract <task dir> [--directives-from <epic dir>]
#          Prints {"directives": [{"stage", "text"}…], "decisions": [{"ids", "text"}…], "gates":
#          [{"text", "allowed"}…]}: every directive; of the decisions those with an id in the
#          round's findings, each with only those ids; every gate, "allowed" when the grant names
#          it. No round, no decision. No file is three empty lists. After "gates", only when one of its
#          lists is not empty, "validation_accepted": {"failures": [{"repository", "module", "test",
#          "entry", "message"}…], "rerun": [{"repository", "module", "how", "why"}…]} from the task's
#          own file. A failure is printed while task-ranges.sh count gives 0 for every repository of
#          its "at" and dirty names none outside its "dirty": a commit outside the tasks folder, an
#          edit in another repository, a rewritten history or a repository gone drops it. With
#          --directives-from, for a step an epic handed back, the directives and gate texts are those
#          of the epic's file, the decisions and the grant those of the step's own; either file
#          missing leaves its list empty. Exit 0; 2 usage, an unreadable file.
#        scripts/run-file.sh show <task dir> [--directives-from <epic dir>]
#          The same, plus "run_settings" and "started" after "gates", of the task's own file, for the opening
#          block and the question about resuming. Exit 0; 2 usage, an unreadable file.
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
import datetime, json, os, re, subprocess, sys, tempfile

HERE = sys.argv[1]
sys.path.insert(0, os.path.join(HERE, 'lib'))
from fix_reply import read_reply
from prompt_echo import strip_echo
from review_findings import read as read_findings
USAGE = ('usage: run-file.sh init|set-range|add-directive|add-gate|drop-gate|grant|add-decision|round|'
         'accept-validation|drop-rerun|contract|show|delete <task dir> ...')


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
if len(args) < 2 or args[0] not in ('init', 'set-range', 'add-directive', 'add-gate', 'drop-gate',
                                    'grant', 'add-decision', 'round', 'accept-validation', 'drop-rerun',
                                    'contract', 'show', 'delete'):
    usage()
cmd, task, rest = args[0], args[1], args[2:]
path = os.path.join(task, 'Run.json')


def strings(value):
    return isinstance(value, list) and all(isinstance(v, str) for v in value)


# What a consent holds, by list of "accepted", and which of it names the thing consented to.
ACCEPTED = {'failures': ('repository', 'module', 'test', 'entry', 'message'),
            'rerun': ('repository', 'module', 'how', 'why')}
SAME = {'failures': ('repository', 'module', 'test'), 'rerun': ('repository', 'module')}


def texts(value, keys):
    """Whether value is an object holding a non-empty string under each of keys."""
    return isinstance(value, dict) and all(isinstance(value.get(k), str) and value[k] for k in keys)


def readable_accepted(value):
    if not isinstance(value, dict):
        return False
    for name, keys in ACCEPTED.items():
        entries = value.get(name, [])
        if not (isinstance(entries, list) and all(texts(e, keys) for e in entries)):
            return False
    return all(isinstance(f.get('at'), dict) and strings(list(f['at'].values()))
               and strings(f.get('dirty')) for f in value.get('failures', []))


def load(at=None):
    """The object of the Run.json in folder at (the task's by default), {} for no file; exit 2 for
    one that is not ours to read."""
    file = path if at is None else os.path.join(at, 'Run.json')
    if not os.path.isfile(file):
        return {}
    try:
        with open(file, encoding='utf-8') as fh:
            doc = json.load(fh)
    except (OSError, ValueError) as e:
        die(2, '%s: unreadable: %s' % (file, e))
    if not isinstance(doc, dict):
        die(2, '%s: unreadable: not a json object' % file)
    for key in ('directives', 'decisions'):
        if key in doc and not isinstance(doc[key], list):
            die(2, '%s: unreadable: "%s" is not a list' % (file, key))
    if 'accepted' in doc and not readable_accepted(doc['accepted']):
        die(2, '%s: unreadable: "accepted" is not the lists of a consent' % file)
    gates_of(doc, file)
    grant_of(doc, None, file)
    for d in doc.get('decisions', []):
        if isinstance(d, dict) and 'ids' in d and not strings(d['ids']):
            die(2, '%s: unreadable: a decision\'s "ids" is not a list of strings' % file)
        titles = d.get('titles') if isinstance(d, dict) else None
        if isinstance(d, dict) and 'titles' in d and not (
                isinstance(titles, dict) and all(
                    isinstance(v, str)
                    or (isinstance(v, list) and v and all(isinstance(x, str) for x in v))
                    for v in titles.values())):
            die(2, '%s: unreadable: a decision\'s "titles" is not a map of strings or lists of strings'
                % file)
    if 'round' in doc:
        rnd = doc['round']
        if not isinstance(rnd, dict):
            die(2, '%s: unreadable: "round" is not an object' % file)
        if 'findings' in rnd and not strings(rnd['findings']):
            die(2, '%s: unreadable: "round.findings" is not a list of strings' % file)
    return doc


def directives_of(doc, file=None):
    """The directives of doc; file names the Run.json doc was read from, for the error (the task's
    by default)."""
    old = doc.get('user_directive')
    head = [{'stage': '*', 'text': old}] if isinstance(old, str) and old.strip() else []
    try:
        return head + [{'stage': d['stage'], 'text': d['text']} for d in doc.get('directives', [])]
    except (TypeError, KeyError):
        die(2, '%s: unreadable: a directive without stage and text' % (file or path))


def gates_of(doc, file=None):
    """The gate texts of doc; file names the Run.json doc was read from, for the error (the task's
    by default)."""
    gates = doc.get('gates', [])
    if not (isinstance(gates, list) and all(
            isinstance(g, dict) and isinstance(g.get('text'), str) for g in gates)):
        die(2, '%s: unreadable: "gates" is not a list of texts' % (file or path))
    return [g['text'] for g in gates]


def grant_of(doc, n_gates=None, file=None):
    """The granted gate indices of doc, sorted; with n_gates, only those that name one of that many
    gates. file as in gates_of."""
    grant = doc.get('grant', [])
    if not (isinstance(grant, list) and all(
            isinstance(i, int) and not isinstance(i, bool) for i in grant)):
        die(2, '%s: unreadable: "grant" is not a list of numbers' % (file or path))
    return sorted(i for i in set(grant) if n_gates is None or 0 <= i < n_gates)


def decision(ids, text, titles=None):
    """One decision as the file keeps it: titles, when kept, only for its ids."""
    if titles is None:
        return {'ids': ids, 'text': text}
    return {'ids': ids, 'titles': {i: titles[i] for i in ids if i in titles}, 'text': text}


def decisions_of(doc):
    try:
        return [decision(list(d['ids']), d['text'], d.get('titles')) for d in doc.get('decisions', [])]
    except (TypeError, KeyError, AttributeError):
        die(2, '%s: unreadable: a decision without ids and text' % path)


def review_titles(review):
    """{id: [title, ...]} of the findings Review.md lists, as fix-choice.sh list prints them."""
    if not os.path.isfile(review):
        die(2, 'no such file: %s' % review)
    with open(review, encoding='utf-8', errors='replace') as fh:
        findings, _ = read_findings(fh.read())
    titles = {}
    for f in findings:
        if f.id:
            titles.setdefault(f.id, []).append(f.title)
    return titles


ORDER = ('request', 'run_settings', 'directives', 'decisions', 'gates', 'grant', 'accepted', 'round',
         'range', 'started')


def save(doc, directives, decisions):
    """Writes the whole file anew; the old string directive is already among the directives. The
    gates, the grant and the consent are those of doc, written only when not empty."""
    doc = {k: v for k, v in doc.items() if k != 'user_directive' and not (
        k in ('gates', 'grant') and not v) and not (k == 'accepted' and not any(v.values()))}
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


def task_ranges(*args, stdin=''):
    """(exit code, stdout, stderr) of task-ranges.sh <args[0]> <task dir> <args[1:]>."""
    call = [os.path.join(HERE, 'task-ranges.sh'), args[0], task] + list(args[1:])
    done = subprocess.run(call, input=stdin, capture_output=True, text=True, errors='replace')
    return done.returncode, done.stdout, done.stderr


def failed_commits():
    """{repository: sha} of the [FAILED_COMMIT] lines of the task's Validation.md, the first line of a
    repository winning, as task-ranges.sh reads them; exit 2 when there is none to read."""
    file = os.path.join(task, 'Validation.md')
    try:
        with open(file, encoding='utf-8', errors='replace') as fh:
            lines = [line for line in map(str.strip, fh) if line.startswith('[FAILED_COMMIT]')]
    except OSError as e:
        die(2, '%s: unreadable: %s' % (file, e.strerror))
    if not lines:
        die(2, '%s: no [FAILED_COMMIT] line, so nothing says which code failed' % file)
    out = {}
    for line in lines:
        m = re.fullmatch(r'\[FAILED_COMMIT\]\s*=\s*(.+?):\s+([0-9a-f]{7,40})', line)
        if not m:
            die(2, '%s: cannot read "%s"' % (file, line))
        out.setdefault(m.group(1), m.group(2))
    return out


def still_holds(failures):
    """Those of the accepted failures whose code is as the failed Validation saw it. What task-ranges.sh
    cannot answer - a repository gone among it - drops the failure."""
    if not failures:
        return []
    counts = list(dict.fromkeys(pair for f in failures for pair in f['at'].items()))
    asked = [['dirty']] + [['count', repo, sha] for repo, sha in counts]
    code, out, _ = task_ranges('batch', stdin=''.join(json.dumps(r) + '\n' for r in asked))
    answers = [json.loads(line) for line in out.splitlines()] if code == 0 else []
    if len(answers) != len(asked) or answers[0]['code'] != 0:
        return []
    dirty = set(answers[0]['out'].splitlines())
    same = {pair for pair, a in zip(counts, answers[1:]) if (a['code'], a['out']) == (0, '0\n')}
    return [f for f in failures if dirty <= set(f['dirty']) and same.issuperset(f['at'].items())]


def accepted_of(doc):
    """The consent of doc as the contract carries it, None when nothing of it is left."""
    held = doc.get('accepted', {})
    lists = {'failures': still_holds(held.get('failures', [])), 'rerun': held.get('rerun', [])}
    out = {name: [{k: e[k] for k in ACCEPTED[name]} for e in entries] for name, entries in lists.items()}
    return out if any(out.values()) else None


def contract(doc, words=None, words_file=None):
    """The three lists; the directives and gates of words (the epic's file, read from words_file)
    when given, else of doc. A gate is allowed by the grant of doc."""
    rnd = doc.get('round')
    live = rnd.get('findings', []) if isinstance(rnd, dict) else []
    decisions = []
    for d in decisions_of(doc):
        ids = [i for i in d['ids'] if i in live]
        if ids:
            decisions.append({'ids': ids, 'text': d['text']})
    gates = gates_of(doc, path) if words is None else gates_of(words, words_file)
    granted = grant_of(doc, len(gates), path)
    out = {'directives': directives_of(doc, path) if words is None else directives_of(words, words_file),
           'decisions': decisions,
           'gates': [{'text': g, 'allowed': n in granted} for n, g in enumerate(gates)]}
    accepted = accepted_of(doc)
    if accepted:
        out['validation_accepted'] = accepted
    return out


def say(obj):
    print(json.dumps(obj, ensure_ascii=False))


def need_range(value):
    try:
        return json.loads(value)
    except ValueError:
        usage('--range is not json')


def need_consent(name, value):
    """The entries of --failures (a list) or --rerun (one object), from its json."""
    try:
        got = json.loads(value)
    except ValueError:
        usage('--%s is not json' % name)
    entries = got if name == 'failures' else [got]
    keys = ACCEPTED[name]
    if not (isinstance(entries, list) and all(texts(e, keys) and set(e) == set(keys) for e in entries)):
        usage('--%s takes %s of {%s}, all non-empty strings'
              % (name, 'a list' if name == 'failures' else 'one object', ', '.join(keys)))
    return entries


def need_index(value):
    """A gate index from its --gate text."""
    if not re.fullmatch(r'\d+', value):
        usage('--gate is not an index: %s' % value)
    return int(value)


if cmd == 'delete':
    parse(rest, {})
    try:
        os.unlink(path)
    except FileNotFoundError:
        pass
    sys.exit(0)

if cmd in ('contract', 'show'):
    opt = parse(rest, {'--directives-from': 'one'})
    doc = load()
    epic = opt.get('--directives-from')
    out = contract(doc, load(epic) if epic else None, os.path.join(epic, 'Run.json') if epic else None)
    if cmd == 'show':
        out['run_settings'] = doc.get('run_settings') or {}
        out['started'] = doc.get('started') or ''
    say(out)
    sys.exit(0)

if cmd == 'accept-validation':
    opt = parse(rest, {'--failures': 'one', '--rerun': 'one'})
    new = {name: need_consent(name, opt['--' + name]) if '--' + name in opt else []
           for name in ACCEPTED}
    if not any(new.values()):
        usage('accept-validation needs --failures or --rerun')
    if not os.path.isfile(path):
        die(2, 'no such file: %s' % path)
    doc = load()
    if new['failures']:
        at = failed_commits()
        code, out, err = task_ranges('dirty')
        if code != 0:
            die(2, 'task-ranges.sh dirty failed: %s' % err.strip())
        new['failures'] = [dict(f, at=at, dirty=out.splitlines()) for f in new['failures']]
    held = doc.get('accepted', {})
    for name, entries in new.items():
        kept = held.get(name, [])
        for entry in entries:
            kept = [e for e in kept if any(e[k] != entry[k] for k in SAME[name])] + [entry]
        held[name] = kept
    doc['accepted'] = held
    save(doc, directives_of(doc), decisions_of(doc))

elif cmd == 'drop-rerun':
    opt = parse(rest, {'--repository': 'one', '--module': 'one'})
    if not opt.get('--repository') or not opt.get('--module'):
        usage('drop-rerun needs --repository and --module')
    doc = load()
    held = doc.get('accepted', {}).get('rerun', [])
    kept = [e for e in held if (e['repository'], e['module']) != (opt['--repository'], opt['--module'])]
    if len(kept) != len(held):
        doc['accepted']['rerun'] = kept
        save(doc, directives_of(doc), decisions_of(doc))
        print('dropped')

elif cmd == 'init':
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

elif cmd == 'add-gate':
    parse(rest, {})
    text = typed()
    doc = load()
    gates = gates_of(doc)
    if text.strip() and text not in gates:
        doc['gates'] = [{'text': g} for g in gates + [text]]
        save(doc, directives_of(doc), decisions_of(doc))

elif cmd == 'drop-gate':
    opt = parse(rest, {'--gate': 'one'})
    if '--gate' not in opt:
        usage('drop-gate needs --gate')
    n = need_index(opt['--gate'])
    doc = load()
    gates = gates_of(doc)
    if n >= len(gates):
        die(2, 'no gate %d: the file has %d' % (n, len(gates)))
    doc['gates'] = [{'text': g} for i, g in enumerate(gates) if i != n]
    doc['grant'] = [i - 1 if i > n else i for i in grant_of(doc) if i != n]
    save(doc, directives_of(doc), decisions_of(doc))

elif cmd == 'grant':
    opt = parse(rest, {'--gate': 'repeat', '--gates-from': 'one'})
    doc = load()
    source = opt.get('--gates-from')
    count = len(gates_of(load(source), os.path.join(source, 'Run.json')) if source else gates_of(doc))
    chosen = sorted({need_index(v) for v in opt.get('--gate', [])})
    for i in chosen:
        if i >= count:
            die(2, 'no gate %d: there are %d' % (i, count))
    # A run without words keeps no file: nothing to grant, nothing to clear, nothing written.
    if not chosen and (count == 0 or not doc.get('grant')):
        sys.exit(0)
    doc['grant'] = chosen
    save(doc, directives_of(doc), decisions_of(doc))

elif cmd == 'add-decision':
    opt = parse(rest, {'--review': 'one', '--only': 'many', '--prompt': 'one'})
    if '--review' not in opt or ('--only' in opt and not opt['--only']):
        usage('add-decision needs --review and, with --only, ids')
    reply = typed()
    call = [os.path.join(HERE, 'fix-choice.sh'), 'parse', opt['--review']]
    if '--only' in opt:
        call += ['--only'] + opt['--only']
    if '--prompt' in opt:
        call += ['--prompt', opt['--prompt']]
    done = subprocess.run(call, input=reply.encode('utf-8'), stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE)
    sys.stdout.write(done.stdout.decode('utf-8', errors='replace'))
    sys.stderr.write(done.stderr.decode('utf-8', errors='replace'))
    if done.returncode != 0:
        sys.exit(done.returncode)
    out = done.stdout.decode('utf-8', errors='replace').splitlines()
    named = [line.split()[1][len('id='):] for line in out if line.startswith('named ')]
    left = [line.split()[1][len('id='):] for line in out if line.startswith('leave ')]
    # A reply that names nothing starts no round: it takes the left ids off older decisions, records
    # nothing new, and creates no file.
    if not named and not os.path.exists(path):
        sys.exit(0)
    # Read after parse, so an unreadable file never hides what parse said of the reply.
    doc = load()
    kept = []
    for d in decisions_of(doc):
        ids = [i for i in d['ids'] if i not in named and i not in left]
        if ids:
            kept.append(decision(ids, d['text'], d.get('titles')))
    if not named:
        save(doc, directives_of(doc), kept)
        sys.exit(0)
    listed = review_titles(opt['--review'])
    # An id the review repeats keeps the titles of all its findings, so the decision names them all.
    titles = {i: listed[i][0] if len(listed[i]) == 1 else listed[i] for i in named if i in listed}
    # The reading below must stay in step with fix-choice.sh, whose parse printed the lines above:
    # the scope after --only (findings with an id, in --only), the letters of every id of the review,
    # and the echo strip (strip_echo with every id of the review) - else a piece would disagree with
    # what parse reported.
    # Each named id is recorded with only its own words: the reply's text before the first id and the
    # text of each list of ids it is in. Ids with the same words share one decision, in order of first
    # mention; an id with no words of its own, or left, gets none.
    scope = [i for i in listed if '--only' not in opt or i in opt['--only']]
    text = reply
    if '--prompt' in opt:
        with open(opt['--prompt'], encoding='utf-8', errors='replace') as fh:
            text = strip_echo(reply, fh.read(), list(listed))[0]
    letters = {re.sub(r'\d', '', i).casefold() for i in listed}
    read = read_reply(text, scope, letters)
    groups = {}
    for i in read.named:
        if i not in read.leaves and read.pieces[i]:
            groups.setdefault('\n'.join(read.pieces[i]), []).append(i)
    made = [decision(group, words, titles) for words, group in groups.items()]
    if not made and not os.path.exists(path):
        sys.exit(0)
    save(doc, directives_of(doc), kept + made)

elif cmd == 'round':
    opt = parse(rest, {'--review': 'one', '--n': 'one', '--findings': 'many'})
    if '--review' not in opt or '--n' not in opt or '--findings' not in opt:
        usage('round needs --review, --n and --findings')
    try:
        n = int(opt['--n'])
    except ValueError:
        usage('--n is not a number')
    listed = review_titles(opt['--review'])
    doc = load()
    kept = []
    for d in decisions_of(doc):
        titles = d.get('titles')
        # An id keeps its decision while the review gives it the same titles, one or a repeat's
        # several, in order.
        ids = d['ids'] if titles is None else \
            [i for i in d['ids'] if i in titles and listed.get(i) == (
                [titles[i]] if isinstance(titles[i], str) else titles[i])]
        if ids:
            kept.append(decision(ids, d['text'], titles))
    doc['round'] = {'n': n, 'findings': opt['--findings']}
    save(doc, directives_of(doc), kept)
PY
