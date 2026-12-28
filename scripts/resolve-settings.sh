#!/usr/bin/env bash
set -euo pipefail

# Resolves every setting a task runs with: one chain, one reader of the project config
# (SPINE.md, or CLAUDE-spine-toolkit.md where a project has not migrated).
# The fields, their values and their defaults: conventions/task-settings.md.
#
# Usage: scripts/resolve-settings.sh json <task-dir> [--runtime <id>] [--set <field>[.<key>]=<value>]...
#                                                  # every field as one JSON object, plus plugin_root,
#                                                  # the core root it runs from, and roots, the folders
#                                                  # a stage may search, tasks_root, the absolute folder
#                                                  # the task folders live in (## Paths: Tasks; "" with
#                                                  # no config; exit 2 on a refused line), known_failures,
#                                                  # the path of the registry of failures outside a task
#                                                  # ("" with no config), scene_data, the path of the
#                                                  # document naming the generators of manual-check
#                                                  # scene data ("" with no line), test_scopes, the modules
#                                                  # ## TestScopes declares ([] with no block; exit 2 on a
#                                                  # refused line), project_config, the file
#                                                  # the settings came from, and runtime, the id
#                                                  # whose runtimes/<id>.json gave the model and
#                                                  # effort vocabulary (default claude-code), and
#                                                  # model_tiers, the keys that resolved through a
#                                                  # tier (fast) and what [MODEL_TIERS] made of it
#                                                  # core_compat, this session's core against the
#                                                  # spine-toolkit range of the installed platform:
#                                                  # status ok|lag|incompatible|unknown, read from
#                                                  # $SPINE_PLUGIN_REGISTRY or the registry under
#                                                  # $CLAUDE_CONFIG_DIR (~/.claude)
#        scripts/resolve-settings.sh show <task-dir> [--all] [--set ...]
#                                                  # Task.md lines, with sources
#                                                  # --all: every field, defaults included
#        scripts/resolve-settings.sh open <task-dir> --method A|B [--why <text>] --range <start>:<end>
#                                         [--progress <value>] [--run-file <path>] [--profile <type>]
#                                         [--set ...]
#                                                  # the run's opening block, in the resolved lang
#        scripts/resolve-settings.sh open --contract <file|-> --method A|B
#                                                  # the same block, every fact from the Outbound Contract
#        scripts/resolve-settings.sh write <task-dir> --to project|task [--runtime <id>] --set <field>[.<key>]=<value>
#                                                  # one setting into the project config, or into the task's
#                                                  # Task.md (a step writes its epic's); prints the file's
#                                                  # path. Exit 2, nothing changed, on a pair --set would not apply
#        scripts/resolve-settings.sh raw  <dir> <block>        # the value lines of one config block
#        scripts/resolve-settings.sh tasks-root [<dir>]        # the same tasks_root, from the project config at or
#                                                  # above <dir> (default: the current folder); builds no
#                                                  # settings. Exit 2, the message on stderr: no config, or a
#                                                  # refused Tasks or Work line, or a declared Work link the
#                                                  # disk does not hold
#        scripts/resolve-settings.sh tasks-layout [<dir>]      # which step chose that root: tasks-line, work, legacy
#                                                  # (a Tasks folder and neither line) or default; the Work
#                                                  # link is not checked. Exit 2 as tasks-root
# Exit:  0, or 2 on a usage error, or on a task folder (one holding Task.md) with no project config at or
#        above it — a path that missed its project, never the defaults. One stderr line per entry it could not
#        take at face value, and one per line that names a known field in another form than [FIELD] = [value]
#        from the first column (json, show and open).
#
# Key by key: --set, this run's own word -> Task.md [FIELD] -> for a .step/ folder, the epic's Task.md above it -> the project
# config in the nearest directory holding SPINE.md or CLAUDE-spine-toolkit.md -> the defaults below. walkthrough has one more step: off when the
# resolved scale is lite, which beats the project and loses to the task's own [WALKTHROUGH].
# walkthrough_check then follows it: auto is once at deep and off at brief, and off where no file is written.
# walkthrough_when says which stage writes the file: done, the default, only Done; stage, the implementing stage too.
# plan_check and done_check follow the final scale: auto is on at full and off at lite. [ARTIFACT_CHECK], their
# pre-split spelling, is read for both at each link after the field's own line, and said once per source
# where it says on or off: an auto there is what the split fields say by default.
# estimation follows the final scale the same way: auto is on at full and off at lite.
# report follows the profile: auto is off for QUICK, BUG and REFACTOR, off always for REVIEW, and stays auto for the rest.
ROLES="architect developer tester reviewer refactorer validator security diagnostics"
# A `platform` left by 1.11.0 reads as if its line were absent, not as `session`, so the key takes
# its runtime default: for the validator in Claude Code that is the `fast` tier.
UNSET_MODELS="platform"
# [BUDGETS] has one key, words-per-sentence, counted in words. The per-artifact line ceilings it
# once held are retired (conventions/task-scale.md, Length is not measured).
CAPS="words-per-sentence:30"

# The task root alone, or the layout that chose it: one argument is enough, and no settings are built.
if [ "${1:-}" = tasks-root ] || [ "${1:-}" = tasks-layout ]; then
  [ "$#" -le 2 ] || { echo "usage: $0 $1 [<dir>]" >&2; exit 2; }
  dir="${2:-$PWD}"
  [ -d "$dir" ] || { echo "not a directory: $dir" >&2; exit 2; }
  exec python3 - "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)" "$dir" "$1" <<'PY'
import os, sys
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(sys.argv[1], 'scripts', 'lib'))
from tasks import TasksRootError, find_config, tasks_layout, tasks_root

config = find_config(sys.argv[2])
if not config:
    print('no project config (SPINE.md) at or above %s' % os.path.abspath(sys.argv[2]), file=sys.stderr)
    sys.exit(2)
try:
    print((tasks_layout if sys.argv[3] == 'tasks-layout' else tasks_root)(config))
except TasksRootError as e:
    print(e, file=sys.stderr)
    sys.exit(2)
PY
fi

[ "$#" -ge 2 ] || { echo "usage: $0 json|show|open|write <task-dir> [--all] [--set <field>=<value>]... | raw <dir> <block> | tasks-root|tasks-layout [<dir>]" >&2; exit 2; }
if [ "$1" = open ] && [ "$2" = --contract ]; then
  [ "$#" -ge 3 ] || { echo "usage: $0 open --contract <file|-> --method A|B" >&2; exit 2; }
  # The script below is python's stdin, so a contract on stdin goes to a file first.
  if [ "$3" = - ]; then
    contract="$(mktemp)"
    trap 'rm -f "$contract"' EXIT
    cat >"$contract"
    set -- "$1" "$2" "$contract" "${@:4}"
  fi
else
  [ -d "$2" ] || { echo "not a directory: $2" >&2; exit 2; }
fi
[ "$1" != raw ] || [ "$#" -ge 3 ] || { echo "usage: $0 raw <dir> <block>" >&2; exit 2; }

# Not a setting: where this installation lives, which a Method A script cannot find for itself.
export SPINE_CORE_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

python3 - "$ROLES" "$UNSET_MODELS" "$CAPS" "$@" <<'PY'
import glob, json, os, re, shutil, subprocess, sys, tempfile

ROLES, UNSET_MODELS = (s.split() for s in sys.argv[1:3])

# The value kind of a map whose values are whole minutes rather than words.
MINUTES = 'minutes'
# The value kind of a map whose values are whole numbers, 0 included.
WHOLE = 'whole'
# The value kind of a map whose values are any token the runtime will check for itself
# (a runtime file's `"models": "any"`).
ANY = 'any'
TOKEN = re.compile(r'[A-Za-z0-9][A-Za-z0-9._:/+-]*')
# The model tiers: a [MODELS] value that stands for a model the project's [MODEL_TIERS] names
# for the runtime, so one config serves every runtime. fast is the only one.
TIERS = ('fast',)


# The value one map entry contributes, or None when the entry is not one of the map's values.
def map_value(values, raw):
    if values == MINUTES:
        return int(raw) if re.fullmatch(r'[1-9][0-9]*', raw) else None
    if values == WHOLE:
        return int(raw) if re.fullmatch(r'[0-9]+', raw) else None
    if values == ANY:
        return raw if TOKEN.fullmatch(raw) else None
    return raw if raw in values else None


CAPS = dict((n, int(v)) for n, v in (p.split(':') for p in sys.argv[3].split()))
CMD, TARGET = sys.argv[4], sys.argv[5]
BLOCK = sys.argv[6] if CMD == 'raw' else None


def usage_error(why):
    print('resolve-settings.sh: %s' % why, file=sys.stderr)
    sys.exit(2)


def read_contract(path):
    """The Outbound Contract: Method A's JSON object, or Method B's key=value lines."""
    try:
        with open(path, encoding='utf-8') as fh:
            text = fh.read()
        if text.lstrip().startswith('{'):
            data = json.loads(text)
            return data if isinstance(data, dict) else None
    except (OSError, ValueError):
        return None
    data = {}
    for line in text.splitlines():
        key, sep, value = line.partition('=')
        if not sep or not re.fullmatch(r'[a-z_]+', key):
            continue
        value = value.strip()
        if value.startswith('"'):
            try:
                value = json.loads(value)
            except ValueError:
                pass
        elif key == 'run_settings' and value.startswith('{') and value.endswith('}'):
            value = dict((k.strip(), v.strip()) for k, _, v in
                         (e.partition(':') for e in value[1:-1].split(',')) if k.strip())
        elif value == 'null':
            value = None
        data[key] = value
    return data if 'task_dir' in data else None


# open --contract: every fact of the run from the dispatch's own args (hooks/opening-block), so
# nothing else may name one.
CONTRACT = None
if CMD == 'open' and TARGET == '--contract':
    CONTRACT = read_contract(sys.argv[6])
    if CONTRACT is None:
        usage_error('open: %s is not an Outbound Contract' % sys.argv[6])
    TARGET = str(CONTRACT.get('task_dir') or '')
    if not os.path.isdir(TARGET):
        usage_error("open: the contract's task_dir '%s' is not a directory" % TARGET)
SHOW_ALL = False
# open's own flags: --method, --why, --range, --progress, --run-file, --profile.
OPEN = {}
# This run's own word on a field (conventions/task-settings.md → The chain): a scalar, or one key
# of a map, in the order given; a later --set of the same field or key wins.
RUN_SET = []
# The runtime whose runtimes/<id>.json gives the model and effort vocabulary and the model
# defaults (conventions/task-settings.md → Runtime). The caller names the host it runs in;
# nothing here infers one. Absent, the Claude Code vocabulary applies, as it always did.
RUNTIME, RUNTIME_SEEN = 'claude-code', False
# write's own flag: where the pair goes, project or task.
WRITE_TO = []
rest = sys.argv[7:] if CMD == 'raw' or CONTRACT is not None else sys.argv[6:]
while rest:
    arg = rest.pop(0)
    if arg == '--all' and CMD == 'show':
        SHOW_ALL = True
    elif arg == '--to' and CMD == 'write' and rest:
        WRITE_TO.append(rest.pop(0))
    elif arg == '--runtime' and CMD in ('json', 'show', 'open', 'write') and CONTRACT is None and rest:
        if RUNTIME_SEEN:
            usage_error('--runtime: given twice')
        RUNTIME, RUNTIME_SEEN = rest.pop(0), True
    elif arg == '--set' and CONTRACT is None and rest and re.fullmatch(r'[a-z_]+(\.[A-Za-z][A-Za-z.-]*)?=\S(.*\S)?', rest[0]):
        RUN_SET.append(rest.pop(0).split('=', 1))
    elif CMD == 'open' and arg in ('--method', '--why', '--range', '--progress', '--run-file', '--profile') and rest \
            and (CONTRACT is None or arg == '--method'):
        OPEN[arg[2:]] = rest.pop(0)
    else:
        print('usage: resolve-settings.sh json|show|open <task-dir> [--all] [--set <field>[.<key>]=<value>]...'
              ' | write <task-dir> --to project|task [--runtime <id>] --set <field>[.<key>]=<value>',
              file=sys.stderr)
        sys.exit(2)
if CONTRACT is not None:
    OPEN.update((k, str(CONTRACT[f])) for k, f in (('profile', 'profile'), ('progress', 'progress'),
                                                   ('why', 'method_reason')) if CONTRACT.get(f))
    settings = CONTRACT.get('run_settings')
    RUN_SET += [[k, str(v)] for k, v in (settings.items() if isinstance(settings, dict) else [])]


def load_runtime(runtime_id):
    """runtimes/<id>.json: the id, the models list (or "any"), the model_defaults map, the
    effort list and the as_session list — model names another runtime uses, read here as session
    so one project config serves both. A missing or unreadable file is a usage error naming it."""
    if not re.fullmatch(r'[a-z0-9-]+', runtime_id):
        usage_error('--runtime %s: not a runtime id' % runtime_id)
    path = os.path.join(os.environ['SPINE_CORE_ROOT'], 'runtimes', runtime_id + '.json')
    if not os.path.isfile(path):
        usage_error('--runtime %s: no runtimes/%s.json' % (runtime_id, runtime_id))
    keys = ['light', 'walkthrough', 'done'] + ROLES
    try:
        with open(path, encoding='utf-8') as fh:
            rt = json.load(fh)
        models, effort, defaults = rt['models'], rt['effort'], rt['model_defaults']
        if models != ANY and not (isinstance(models, list) and 'session' in models):
            raise ValueError('models must be a list holding session, or "any"')
        if not (isinstance(effort, list) and 'session' in effort):
            raise ValueError('effort must be a list holding session')
        if not isinstance(defaults, dict) or set(defaults) - set(keys):
            raise ValueError('model_defaults keys must be tuning keys')
        if any(not isinstance(v, str) or (models != ANY and v not in models and v not in TIERS) or not TOKEN.fullmatch(v)
               for v in defaults.values()):
            raise ValueError('model_defaults values must be values of models or tiers')
        # A name ending in * reads every model that starts with it: claude-* covers claude-sonnet-4-6.
        as_session = rt.get('as_session', [])
        if not isinstance(as_session, list) or any(not isinstance(v, str) or not TOKEN.fullmatch(v[:-1] if v.endswith('*') else v)
                                                   for v in as_session):
            raise ValueError('as_session must be a list of model names, each may end in *')
        return models, effort, defaults, [v.lower() for v in as_session]
    except (OSError, ValueError, KeyError, TypeError) as error:
        usage_error('runtimes/%s.json: not a runtime file (%s)' % (runtime_id, error))


MODEL_VALUES, EFFORT_VALUES, MODEL_DEFAULTS, AS_SESSION = load_runtime(RUNTIME)


def runtime_vocab(runtime_id):
    """(models, as_session) of runtimes/<id>.json, or None when the file is missing or not a
    runtime file. [MODEL_TIERS] holds lines for every runtime, so another runtime's file is
    read here without the usage error load_runtime raises for the --runtime one."""
    path = os.path.join(os.environ['SPINE_CORE_ROOT'], 'runtimes', runtime_id + '.json')
    try:
        with open(path, encoding='utf-8') as fh:
            rt = json.load(fh)
        models, as_session = rt['models'], rt.get('as_session', [])
        if models != ANY and not (isinstance(models, list) and all(isinstance(v, str) for v in models)):
            return None
        if not isinstance(as_session, list) or any(not isinstance(v, str) for v in as_session):
            return None
        return models, [v.lower() for v in as_session]
    except (OSError, ValueError, KeyError, TypeError):
        return None


def read_as_session(model, names=None):
    return any(model.startswith(v[:-1]) if v.endswith('*') else model == v
               for v in (AS_SESSION if names is None else names))

# field, config/Task.md field name, values (None = open), default
# A SCALARS values slot for a whole number >= 0, taken as an int.
INT = 'int'
SCALARS = (
    ('lang', 'LANG', ['en', 'ru'], 'en'),
    ('mode', 'WORKFLOW_MODE', ['manual', 'auto'], 'manual'),
    ('progress', 'PROGRESS', ['quiet', 'normal', 'live'], 'normal'),
    ('settings_report', 'SETTINGS_REPORT', ['diff', 'full', 'off'], 'diff'),
    ('scale', 'SCALE', ['lite', 'full'], 'full'),
    ('walkthrough', 'WALKTHROUGH', ['brief', 'deep', 'off'], 'deep'),
    ('walkthrough_when', 'WALKTHROUGH_WHEN', ['stage', 'done'], 'done'),
    ('walkthrough_check', 'WALKTHROUGH_CHECK', ['auto', 'on', 'once', 'gist', 'off'], 'auto'),
    ('plan_check', 'PLAN_CHECK', ['auto', 'on', 'off'], 'auto'),
    ('done_check', 'DONE_CHECK', ['auto', 'on', 'off'], 'auto'),
    ('estimation', 'ESTIMATION', ['auto', 'on', 'off'], 'auto'),
    ('estimation_unit', 'ESTIMATION_UNIT', ['agent-run', 'days', 'both'], 'agent-run'),
    ('report', 'REPORT', ['auto', 'on', 'off'], 'auto'),
    ('drive_app', 'DRIVE_APP', ['auto', 'off'], 'auto'),
    ('questions_dialog', 'QUESTIONS_DIALOG', ['buttons', 'discuss', 'explain'], 'buttons'),
    ('manual_checks', 'MANUAL_CHECKS', ['auto', 'always'], 'auto'),
    ('manual_checks_check', 'MANUAL_CHECKS_CHECK', ['on', 'off'], 'on'),
    ('manual_checks_style', 'MANUAL_CHECKS_STYLE', ['brief', 'full'], 'brief'),
    ('manual_checks_pass', 'MANUAL_CHECKS_PASS', ['per-step', 'end'], 'per-step'),
    ('evidence_cleanup', 'EVIDENCE_CLEANUP', ['done', 'keep'], 'done'),
    ('evidence_commit', 'EVIDENCE_COMMIT', ['all', 'text', 'none'], 'all'),
    ('driver', 'DRIVER', None, 'auto'),
    ('device', 'DEVICE', None, 'auto'),
    ('phase_verification', 'PHASE_VERIFICATION', ['proportional', 'full'], 'proportional'),
    ('fix_rounds', 'FIX_ROUNDS', INT, 2),
    ('security', 'SECURITY', ['auto', 'on', 'off'], 'auto'),
    ('docs_lever', 'DOCS', ['on', 'off'], 'on'),
    ('docs_map', 'DOCS_MAP', None, 'DocsMap.md'),
    ('docs_strictness', 'DOCS_STRICTNESS', ['blocking', 'advisory', 'off'], 'advisory'),
    ('docs_freshness', 'DOCS_FRESHNESS', ['on', 'off'], 'on'),
    ('device_source', 'DEVICE_SOURCE', None, '—'),
)
# A field the config alone answers: no Task.md is read for it, which is what ## Project settings means.
PROJECT_ONLY = {'lang', 'progress', 'settings_report', 'docs_map', 'docs_strictness',
                'docs_freshness', 'device_source'}
# A map's field is one bracketed, comma-separated list, in the config exactly as in a Task.md.
MAPS = (
    ('models', 'MODELS', ['light', 'walkthrough', 'done'] + ROLES, MODEL_VALUES, UNSET_MODELS,
     # Roles first, then light, walkthrough, done: show and the opening block print in this order.
     dict(dict({r: 'session' for r in ROLES}, light='session', walkthrough='session', done='session'),
          **MODEL_DEFAULTS)),
    ('effort', 'EFFORT', ['walkthrough', 'done'] + ROLES, EFFORT_VALUES, [],
     dict({r: 'session' for r in ROLES}, walkthrough='session', done='session')),
    ('long_run', 'LONG_RUN', ['stall', 'max'], MINUTES, [], {'stall': 5, 'max': 30}),
    ('task_size', 'TASK_SIZE', ['git', 'disk'], WHOLE, [], {'git': 10, 'disk': 200}),
)
# A spelling an older release wrote, still applied. Reported in words a caller can tell apart from
# a typo's, so the two get different announcements.
ALIASES = {'walkthrough': {'on': 'deep'}}
# A field name an older release wrote, read at each link after the field's own line: one line that
# said both of what two fields now say apart.
FIELD_SYNONYMS = {'plan_check': 'ARTIFACT_CHECK', 'done_check': 'ARTIFACT_CHECK'}
SPLIT_WARNED = set()


def warn_split(source, value):
    """Say once per source that it still writes the pre-split field, however many fields read it.
    An auto changes nothing the split fields do not already say by default, so it is applied silently."""
    if value != 'auto' and source not in SPLIT_WARNED:
        SPLIT_WARNED.add(source)
        print("%s: '[ARTIFACT_CHECK]' is the pre-split spelling, read as [PLAN_CHECK] and [DONE_CHECK]" % source,
              file=sys.stderr)


def warn(label, entry):
    print("%s: '%s' not recognized, skipped" % (label, entry), file=sys.stderr)


def accept(name, values, raw, label):
    """What this entry contributes, or None when it contributes nothing and the chain goes on."""
    if values is None:
        # The open fields' own words: a plugin name is one word, and a sentinel is read in any spelling.
        if name == 'driver' and re.search(r'\s', raw.strip()):
            warn(label, raw)
            return None
        if name == 'device' and raw.strip().lower() == 'auto':
            return 'auto'
        if name == 'device_source' and raw.strip() == '-':
            return '—'
        return raw
    if values == INT:
        if re.fullmatch(r'[0-9]+', raw.strip()):
            return int(raw.strip())
        warn(label, raw)
        return None
    low = raw.lower()
    if low in values:
        return low
    alias = ALIASES.get(name, {}).get(low)
    if alias:
        print("%s: '%s' is the pre-depth spelling, read as '%s'" % (label, raw, alias), file=sys.stderr)
        return alias
    # progress is the one field a bad value does not get reported for: the opening block prints
    # what it resolved to, so the mismatch with the file is visible.
    if name != 'progress':
        warn(label, raw)
    return None


def config_path(start):
    """The project config (conventions/task-settings.md → Project config): in the nearest
    directory at or above start holding either file, SPINE.md, else CLAUDE-spine-toolkit.md.
    Returns (selected, ignored): ignored is the legacy file left unread beside a SPINE.md."""
    d = os.path.abspath(start)
    while True:
        canonical = os.path.join(d, 'SPINE.md')
        legacy = os.path.join(d, 'CLAUDE-spine-toolkit.md')
        has_canonical, has_legacy = os.path.isfile(canonical), os.path.isfile(legacy)
        if has_canonical or has_legacy:
            return (canonical if has_canonical else legacy), (legacy if has_canonical and has_legacy else None)
        parent = os.path.dirname(d)
        if parent == d:
            return None, None
        d = parent


def block(cfg, name):
    """The value lines under ## <name>: non-empty, outside the parenthetical guidance a
    template block carries, which may run over several lines. `raw` and core_compat's ## Platform
    are the callers — a setting is a [FIELD] line now, and what is left is the blocks a skill reads itself."""
    if not cfg:
        return []
    out, inside, paren = [], False, False
    with open(cfg, encoding='utf-8') as fh:
        for line in fh:
            if line.startswith('## '):
                if inside:
                    break
                inside = line.strip() == '## ' + name
                continue
            if not inside or not line.strip():
                continue
            if paren or line.lstrip().startswith('('):
                paren = not line.rstrip().endswith(')')
                continue
            out.append(line.strip())
    return out


def config_fields(cfg):
    """Every [FIELD] = [value] line of the config, in file order, one list per field. Anchored at
    column 0 — a commented-out line is documentation, exactly as it is in a Task.md. A field named
    twice folds as a task file's does, which is what config_value and config_entries below apply."""
    out = {}
    if not cfg:
        return out
    with open(cfg, encoding='utf-8') as fh:
        for line in fh:
            m = FIELD_LINE.match(line)
            if m:
                out.setdefault(m.group(1), []).append(m.group(2).strip())
    return out


MOVED = ('Language', 'Mode', 'Progress', 'Scale', 'Reporting', 'Validation', 'Docs', 'Budgets',
         'Models', 'Effort')


def refuse_old_format(cfg):
    """A config in the 1.x shape is an error, not a file to guess at: every field would silently
    fall to its default and a project would run on settings nobody chose."""
    if not cfg:
        return
    with open(cfg, encoding='utf-8') as fh:
        for line in fh:
            if line.startswith('## ') and line.strip()[3:] in MOVED:
                print('%s: the %s format is 2.0-incompatible, run /setup to migrate'
                      % (cfg, line.strip()), file=sys.stderr)
                sys.exit(2)


def field_entries(raw):
    """The entries of one bracketed, comma-separated field value."""
    return [e.strip() for e in (raw or '').split(',') if e.strip()]


def config_value(field):
    """A config scalar: the first [FIELD] line, as task_value takes a Task.md's first."""
    lines = CFG_FIELDS.get(field, ())
    return lines[0] if lines else None


def config_entries(field):
    """A config map's entries: every [FIELD] line folded in file order, as task_map_entries
    folds a Task.md's."""
    return [e for raw in CFG_FIELDS.get(field, ()) for e in field_entries(raw)]


def task_value(path, name):
    """A bracketed Task.md field, anchored at column 0: a template ships every optional field
    commented out, and reading one of those would apply a value nobody chose."""
    try:
        with open(path, encoding='utf-8') as fh:
            for line in fh:
                m = re.match(r'^\[%s\]\s*=\s*\[([^\]]*)\]' % name, line)
                if m:
                    return m.group(1).strip()
    except OSError:
        pass
    return None


def task_map_entries(path, name):
    """Every entry of every matching [NAME] = [...] line, in file order: a map field folds every
    line, unlike the scalar path above, which stops at the first."""
    out = []
    try:
        with open(path, encoding='utf-8') as fh:
            for line in fh:
                m = re.match(r'^\[%s\]\s*=\s*\[([^\]]*)\]' % name, line)
                if m:
                    out.extend(field_entries(m.group(1)))
    except OSError:
        pass
    return out


FIELD_LINE = re.compile(r'^\[([A-Z_]+)\]\s*=\s*\[([^\]]*)\]')


def warn_form(path, known):
    """One stderr line per line of path that names a field of known and an equals sign but is not in
    the one form read here, [FIELD] = [value] from the first column. Its value applies nowhere, so it is said
    whichever source decides the field. A comment (#, <!-- -->) and a fenced code block hold examples."""
    try:
        with open(path, encoding='utf-8', errors='replace') as fh:
            lines = fh.read().split('\n')
    except OSError:
        return
    fence, comment = None, False
    for number, line in enumerate(lines, 1):
        text = line.strip()
        if comment:
            comment = '-->' not in text
            continue
        if fence:
            if re.fullmatch(r'%s{%d,}' % (re.escape(fence[0]), len(fence)), text):
                fence = None
            continue
        opening = re.match(r'`{3,}(?=[^`]*$)|~{3,}', text)
        if opening:
            fence = opening.group(0)
            continue
        if text.startswith('<!--'):
            comment = '-->' not in text[4:]
            continue
        m = re.match(r'\[([A-Z_]+)\]\s*=\s*(.*)$', text)
        if not m or m.group(1) not in known or FIELD_LINE.match(line):
            continue
        field, written = m.group(1), m.group(2)
        whole = re.match(r'\[[^\]]*\]', written)
        written = whole.group(0) if whole else re.sub(r'(^|\s+)#.*$', '', written).strip()
        print("%s:%d [%s]: '%s' is not in the form the resolver reads, skipped; write [%s] = [%s] at the start of the line"
              % (path, number, field, written, field, re.sub(r'[\[\]]', '', written).strip() or '<value>'), file=sys.stderr)


def task_files():
    """(source label, Task.md path), nearest first."""
    out = [('task', os.path.join(TARGET, 'Task.md'))]
    if os.path.basename(os.path.normpath(os.path.abspath(TARGET))).endswith('.step'):
        out.append(('epic', os.path.join(os.path.dirname(os.path.abspath(TARGET)), 'Task.md')))
    return out


CFG, IGNORED_CFG = config_path(TARGET)
# A task folder with no config above it was reached by a path that missed its project — the physical path
# behind a linked Tasks, most often. The defaults would run the task in another language on other models.
if not CFG and os.path.isfile(os.path.join(TARGET, 'Task.md')):
    print('resolve-settings.sh: no project config (SPINE.md) at or above %s' % TARGET, file=sys.stderr)
    sys.exit(2)
if IGNORED_CFG:
    print('project config: %s selected, %s ignored' % (CFG, IGNORED_CFG), file=sys.stderr)
refuse_old_format(CFG)

if CMD == 'raw':
    for line in block(CFG, BLOCK):
        print(line)
    sys.exit(0)
if CMD == 'write':
    # One pair, validated by the resolver's own json so no rule is kept twice, then one line of one file.
    if len(WRITE_TO) != 1 or WRITE_TO[0] not in ('project', 'task'):
        usage_error('write: exactly one --to project|task')
    if len(RUN_SET) != 1:
        usage_error('write: exactly one --set <field>[.<key>]=<value>')
    target, value = RUN_SET[0]
    name, _, key = target.partition('.')
    if not key and name in [s[0] for s in SCALARS]:
        field, check, map_key = [s[1] for s in SCALARS if s[0] == name][0], name, None
    elif key and name in [m[0] for m in MAPS]:
        field, check, map_key = [m[1] for m in MAPS if m[0] == name][0], '%s.%s' % (name, key.lower()), key
    elif key and name == 'budgets':
        field, check, map_key = 'BUDGETS', 'words_per_sentence', key
    else:
        usage_error("write: '%s' is not a field a run can set" % target)
    if re.search(r'[\[\]]', value):
        usage_error("write: '%s': a value cannot hold a bracket" % target)
    if WRITE_TO[0] == 'project':
        path = CFG
        if not path:
            usage_error('write: no project config (SPINE.md) at or above %s' % TARGET)
    else:
        files = task_files()
        path = files[-1][1] if files[-1][0] == 'epic' else files[0][1]
        if not os.path.isfile(path):
            usage_error('write: %s does not exist' % path)
    cmd = [os.path.join(os.environ['SPINE_CORE_ROOT'], 'scripts', 'resolve-settings.sh'), 'json', TARGET]
    if RUNTIME_SEEN:
        cmd += ['--runtime', RUNTIME]
    probe = subprocess.run(cmd + ['--set', '%s=%s' % (target, value)], capture_output=True, text=True)
    answer = {}
    if probe.returncode == 0:
        try:
            answer = json.loads(probe.stdout).get('sources', {})
        except ValueError:
            pass
    if answer.get(check) != 'run':
        # Only what the probe said about this field, or an error that stopped it: a warning about
        # another line of the same files is not why this pair was refused.
        own = re.compile(r'^resolve-settings\.sh: |\b%s\b|\[%s\]' % (re.escape(name), re.escape(field)))
        sys.stderr.writelines(line for line in probe.stderr.splitlines(True) if own.search(line))
        usage_error("write: '%s=%s' is not a value --set would apply" % (target, value))
    if map_key is None and isinstance([s[2] for s in SCALARS if s[0] == name][0], list):
        # A fixed list's value goes in as accept() reads it: lowercased, an older spelling mapped.
        # The probe already said whatever accept() has to say about it.
        stderr, sys.stderr = sys.stderr, open(os.devnull, 'w')
        try:
            value = accept(name, [s[2] for s in SCALARS if s[0] == name][0], value, target)
        finally:
            sys.stderr.close()
            sys.stderr = stderr

    live = re.compile(r'^(\[%s\]\s*=\s*\[)([^\]]*)(\].*)$' % field)
    anchor = re.compile(r'^\[[A-Z_]+\]\s*=\s*\[[^\]]*\]')
    with open(path, encoding='utf-8', newline='') as fh:
        lines = fh.readlines()

    def split_eol(line):
        body = line.rstrip('\r\n')
        return body, line[len(body):]

    def with_entry(content):
        """A map line's bracket content with map_key set: its entry replaced in place, else appended."""
        parts, found = content.split(','), False
        for i, part in enumerate(parts):
            m = re.match(r'^(\s*)(\S+?)\s*:\s*\S.*?(\s*)$', part)
            if m and m.group(2).lower() == map_key.lower():
                parts[i], found = '%s%s: %s%s' % (m.group(1), m.group(2), value, m.group(3)), True
        if found:
            return ','.join(parts), True
        return (content.rstrip() + ', ' if content.strip() else '') + '%s: %s' % (map_key, value), False

    changed = False
    live_at = [i for i, line in enumerate(lines) if live.match(split_eol(line)[0])]
    if map_key is None:
        if live_at:
            body, eol = split_eol(lines[live_at[0]])
            m = live.match(body)
            lines[live_at[0]] = m.group(1) + value + m.group(3) + eol
            changed = True
    elif live_at:
        # A later line of the same map wins, so the key is set wherever a line already names it.
        for i in live_at:
            body, eol = split_eol(lines[i])
            m = live.match(body)
            content, found = with_entry(m.group(2))
            if found:
                lines[i], changed = m.group(1) + content + m.group(3) + eol, True
        if not changed:
            body, eol = split_eol(lines[live_at[0]])
            m = live.match(body)
            lines[live_at[0]] = m.group(1) + with_entry(m.group(2))[0] + m.group(3) + eol
            changed = True
    if not changed:
        new = '[%s] = [%s]' % (field, value if map_key is None else '%s: %s' % (map_key, value))
        last = max((i for i, line in enumerate(lines) if anchor.match(line)), default=len(lines) - 1)
        eol = '\r\n' if lines and lines[last].endswith('\r\n') else '\n'
        if lines and not lines[last].endswith('\n'):
            lines[last] += eol
        lines.insert(last + 1, new + eol)

    real = os.path.realpath(path)
    fd, tmp = tempfile.mkstemp(prefix='.write-', dir=os.path.dirname(real))
    try:
        with os.fdopen(fd, 'w', encoding='utf-8', newline='') as fh:
            fh.writelines(lines)
        shutil.copymode(real, tmp)
        os.replace(tmp, real)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise
    print(os.path.abspath(path))
    sys.exit(0)
if CMD not in ('json', 'show', 'open'):
    print('unknown command "%s"' % CMD, file=sys.stderr)
    sys.exit(2)

CFG_FIELDS = config_fields(CFG)
# A Task.md is held to the fields it can set: a project-only one does nothing there in any form.
TASK_FIELDS = {s[1] for s in SCALARS if s[0] not in PROJECT_ONLY} | {m[1] for m in MAPS} | {'BUDGETS'} | set(FIELD_SYNONYMS.values())
for _, task_md in task_files():
    warn_form(os.path.abspath(task_md), TASK_FIELDS)
if CFG:
    warn_form(CFG, TASK_FIELDS | {s[1] for s in SCALARS} | {'MODEL_TIERS'})
resolved, sources, defaults = {}, {}, {}

# What a run may set is what a task may say about itself: every field with a Task.md line.
RUN_SCALARS, RUN_MAPS, RUN_BUDGETS = {}, {}, {}
RUN_SYNONYMS = {}
for target, raw in RUN_SET:
    name, _, key = target.partition('.')
    if not key and name.upper() in FIELD_SYNONYMS.values():
        RUN_SYNONYMS[name.upper()] = raw
    elif not key and name in [s[0] for s in SCALARS] and name not in PROJECT_ONLY:
        RUN_SCALARS[name] = raw
    elif key and name in [m[0] for m in MAPS]:
        RUN_MAPS.setdefault(name, {})[key.lower()] = raw
    elif key and name == 'budgets':
        # The key keeps its case: a retired ceiling's name is a file name.
        RUN_BUDGETS[key] = raw
    else:
        print('--set %s: not a field a run can set, skipped' % name, file=sys.stderr)
# A pre-split --set fills each field it stands for that has no --set of its own, whichever came first.
SYNONYM_RUN = set()
for name, synonym in FIELD_SYNONYMS.items():
    if synonym in RUN_SYNONYMS and name not in RUN_SCALARS:
        RUN_SCALARS[name] = RUN_SYNONYMS[synonym]
        SYNONYM_RUN.add(name)


def task_scale():
    """(label, value) of the nearest task file that names a usable [SCALE], or (None, None)."""
    for label, path in task_files():
        raw = (task_value(path, 'SCALE') or '').lower()
        if raw in ('lite', 'full'):
            return label, raw
    return None, None


show_source = {}
for name, field, values, default in SCALARS:
    value, source, synonym = None, 'default', FIELD_SYNONYMS.get(name)
    if name in RUN_SCALARS:
        via = name in SYNONYM_RUN
        value = accept(name, values, RUN_SCALARS[name], '--set %s' % (synonym.lower() if via else name))
        if via and value is not None:
            warn_split('--set', value)
            show_source[name] = 'run: artifact_check'
        # A run may raise the size of a task, never lower one a task file already raised
        # (conventions/task-scale.md → The ratchet): the file cannot say whose word it was.
        if name == 'scale' and value == 'lite' and task_scale()[1] == 'full':
            print("--set scale: 'lite' does not lower %sTask.md [SCALE] = [full], kept"
                  % ("the epic's " if task_scale()[0] == 'epic' else ''), file=sys.stderr)
            value = None
        if value is not None:
            source = 'run'
    for label, path in ([] if value is not None or name in PROJECT_ONLY else task_files()):
        # The field's own line, then the pre-split one, before the next link down.
        for spelling in (field, synonym) if synonym else (field,):
            raw = task_value(path, spelling)
            if not raw:
                continue
            value = accept(name, values, raw, 'Task.md [%s]' % spelling)
            if value is not None:
                break
        if value is None:
            continue
        source = label
        if spelling != field:
            warn_split("the epic's Task.md" if label == 'epic' else 'Task.md', value)
            show_source[name] = '%s: artifact_check' % label
        break
    if value is None:
        for spelling in (field, synonym) if synonym else (field,):
            raw = config_value(spelling)
            if raw:
                value = accept(name, values, raw, '%s [%s]' % (CFG, spelling))
                if value is not None:
                    source = 'project'
                    if spelling != field:
                        warn_split(CFG, value)
                        show_source[name] = 'project: artifact_check'
                    break
    resolved[name], sources[name], defaults[name] = (default if value is None else value), source, default

# walkthrough: off on a lite task, above the project and below the task's own field.
# show_source, opened above the chain, holds what the column says where that is more than the source's bare name.

# A QUICK task has one shape, and it is lite's (conventions/task-scale.md → QUICK).
if (task_value(os.path.join(TARGET, 'Task.md'), 'TASK_TYPE') or '').upper() == 'QUICK':
    if sources['scale'] in ('task', 'run') and resolved['scale'] != 'lite':
        print("%s: '%s' ignored, a QUICK task is always lite"
              % ('--set scale' if sources['scale'] == 'run' else 'Task.md [SCALE]', resolved['scale']),
              file=sys.stderr)
    resolved['scale'], sources['scale'] = 'lite', 'type'
    show_source['scale'] = 'type: QUICK'

if resolved['scale'] == 'lite' and sources['walkthrough'] in ('default', 'project'):
    displaced = resolved['walkthrough'] if sources['walkthrough'] == 'project' else None
    resolved['walkthrough'], sources['walkthrough'] = 'off', 'scale'
    show_source['walkthrough'] = 'scale: lite' + (' (project: %s)' % displaced if displaced else '')

# walkthrough_check follows the depth it checks. CHOSEN keeps what the chain picked, so show can
# tell a value derived from auto from one somebody wrote down.
CHOSEN = {'walkthrough_check': resolved['walkthrough_check'], 'plan_check': resolved['plan_check'],
          'done_check': resolved['done_check'], 'estimation': resolved['estimation'],
          'report': resolved['report']}
chosen, depth = CHOSEN['walkthrough_check'], resolved['walkthrough']
check = 'off' if depth == 'off' else ('once' if depth == 'deep' else 'off') if chosen == 'auto' else chosen
if check != chosen:
    show_source['walkthrough_check'] = ('walkthrough: %s' % depth if chosen == 'auto' else
                                        'walkthrough: off (%s: %s)' % (sources['walkthrough_check'], chosen))
    resolved['walkthrough_check'], sources['walkthrough_check'] = check, 'walkthrough'

# plan_check, done_check and estimation follow the scale, read after the QUICK rule above. An explicit on or off stands.
for name in ('plan_check', 'done_check', 'estimation'):
    if CHOSEN[name] == 'auto':
        resolved[name], sources[name] = ('on' if resolved['scale'] == 'full' else 'off'), 'scale'
        show_source[name] = 'scale: %s' % resolved['scale']

# report follows the profile. REVIEW has no Plan to decide a report, so it is off whatever was chosen;
# QUICK, BUG and REFACTOR leave an auto at off; for the rest auto stays and the Plan stage decides
# (skills/task-report -> ## When). An explicit on or off stands everywhere but REVIEW.
task_type = (task_value(os.path.join(TARGET, 'Task.md'), 'TASK_TYPE') or '').upper()
if task_type == 'REVIEW' and CHOSEN['report'] != 'off':
    if CHOSEN['report'] == 'on':
        label = {'run': '--set report', 'task': 'Task.md [REPORT]', 'epic': "the epic's Task.md [REPORT]"
                 }.get(sources['report'], '%s [REPORT]' % CFG)
        print("%s: 'on' ignored, a REVIEW task has no Plan to decide a report" % label, file=sys.stderr)
    resolved['report'], sources['report'] = 'off', 'type'
    show_source['report'] = 'type: REVIEW'
elif task_type in ('QUICK', 'BUG', 'REFACTOR') and CHOSEN['report'] == 'auto':
    resolved['report'], sources['report'] = 'off', 'type'
    show_source['report'] = 'type: %s' % task_type

# [MODEL_TIERS]: what a tier is in each runtime. The project config alone says it: a Task.md, an
# epic and --set never do. Every line is checked against its own runtime's file, whichever runtime
# this run is for, so a bad line for another runtime is reported on every run. A later line for
# the same tier and runtime wins, as a map entry does.
MODEL_TIERS = {}
for entry in config_entries('MODEL_TIERS'):
    m = re.fullmatch(r'([A-Za-z]+)@([A-Za-z0-9-]+)\s*:\s*(\S+)', entry)
    vocab = runtime_vocab(m.group(2).lower()) if m and m.group(1).lower() in TIERS else None
    if vocab is None:
        warn('%s [MODEL_TIERS]' % CFG, entry)
        continue
    tier, runtime, models = m.group(1).lower(), m.group(2).lower(), vocab[0]
    # An open vocabulary keeps the token as written; session is this script's own word.
    model = m.group(3) if models == ANY and m.group(3).lower() != 'session' else m.group(3).lower()
    if model != 'session' and (model.lower() in TIERS or read_as_session(model.lower(), vocab[1])
                               or map_value(models, model) is None):
        warn('%s [MODEL_TIERS]' % CFG, entry)
        continue
    MODEL_TIERS[(tier, runtime)] = model
# Every models key whose chain ended at a tier, and what it came to: the final model, and whether
# a project line gave it ('project') or none did, so it reads as session ('unset').
MODEL_TIER_OF = {}
# Every models key decided by a name this runtime reads as session (as_session), and the value as
# written: the settings column always names such a key, as it names a tier with no line.
AS_SESSION_OF = {}

for name, field, keys, values, unset, map_defaults in MAPS:
    out, decided = dict(map_defaults), set()
    found = [('--set %s' % name, 'run', ['%s: %s' % kv for kv in RUN_MAPS.get(name, {}).items()])]
    found += [(('Task.md [%s]' % field), label, task_map_entries(path, field))
              for label, path in task_files()]
    found.append((('%s [%s]' % (CFG, field)), 'project', config_entries(field)))
    key_source, tier_said = {}, {}
    for label, source, entries in found:
        seen, as_session_entries, tier_entries = {}, {}, {}
        for entry in entries:
            m = re.fullmatch(r'([A-Za-z]+)\s*:\s*(\S+)', entry)
            k, raw = (m.group(1).lower(), m.group(2).lower()) if m else (None, None)
            if k in keys and raw in unset:
                continue
            # A later entry for the same key in the same source wins, and takes the earlier one's
            # tier or read-as-session line with it: only what decided the key is reported.
            if name == 'models' and k in keys and raw in TIERS:
                seen[k] = raw
                as_session_entries.pop(k, None)
                tier_entries[k] = entry
                continue
            if name == 'models' and k in keys and read_as_session(raw):
                seen[k] = 'session'
                tier_entries.pop(k, None)
                as_session_entries[k] = (entry, m.group(2))
                continue
            # An open vocabulary keeps the token as written — the runtime reads it, not this script —
            # except session, which is this script's own word in every runtime.
            v = map_value(values, m.group(2) if values == ANY and raw != 'session' else raw) if k in keys else None
            if v is None:
                warn(label, entry)
                continue
            seen[k] = v
            as_session_entries.pop(k, None)
            tier_entries.pop(k, None)
        for k, v in seen.items():
            if k not in decided:
                # Said only by the source that decides the key: a farther one changed nothing.
                if k in as_session_entries:
                    print("%s: '%s' is not a %s model, read as session"
                          % (label, as_session_entries[k][0], RUNTIME), file=sys.stderr)
                    AS_SESSION_OF[k] = as_session_entries[k][1]
                if k in tier_entries:
                    tier_said[k] = (label, tier_entries[k])
                out[k], decided = v, decided | {k}
                key_source[k] = source
                sources.setdefault('%s.%s' % (name, k), source)
    if name == 'models':
        for k in [k for k, v in out.items() if v in TIERS]:
            tier = out[k]
            if (tier, RUNTIME) in MODEL_TIERS:
                out[k], tier_source = MODEL_TIERS[(tier, RUNTIME)], 'project'
            else:
                out[k], tier_source = 'session', 'unset'
                # Said only by the source that decides the key; a default is nobody's entry.
                if k in tier_said:
                    print("%s: '%s' has no %s@%s in [MODEL_TIERS], read as session"
                          % (tier_said[k] + (tier, RUNTIME)), file=sys.stderr)
            MODEL_TIER_OF[k] = {'tier': tier, 'model': out[k], 'source': tier_source}
    resolved[name], defaults[name] = out, dict(map_defaults)
    # The map's own source is the nearest label among the keys that were actually decided:
    # run beats task beats epic beats project, so a task-chosen key is never reported as the project's.
    order = ['run', 'task', 'epic', 'project']
    sources[name] = min((key_source.values()), key=order.index, default='default')

lr = resolved['long_run']
if lr['stall'] >= lr['max']:
    print('long_run: stall %d is not below max %d, the budget fires first' % (lr['stall'], lr['max']),
          file=sys.stderr)

# [BUDGETS] walks the chain as the maps above do. Its one key is words-per-sentence, a positive whole
# number; the nearest source that names it decides, and a later entry in the same source wins. An
# entry naming a retired line ceiling is said once per source and entry, whatever its value: the
# owner can delete it, and nothing reads it.
RETIRED_CEILINGS = ('Plan.md', 'Reproduce.md', 'Review.md', 'Validation.md', 'Done.md', 'Task.md')
RETIRED_WARNED = set()
wps, wps_source = CAPS['words-per-sentence'], None
found = [('--set budgets', 'run', ['%s: %s' % kv for kv in RUN_BUDGETS.items()])]
# A bad entry names the file it came from: the step's own Task.md, or its epic's.
found += [(('epic Task.md [BUDGETS]' if label == 'epic' else 'Task.md [BUDGETS]'), label, task_map_entries(path, 'BUDGETS')) for label, path in task_files()]
found.append((('%s [BUDGETS]' % CFG), 'project', config_entries('BUDGETS')))
for label, source, entries in found:
    for entry in entries:
        m = re.fullmatch(r'(\S+)\s*:\s*(\S+)', entry)
        name, value = (m.group(1), m.group(2)) if m else (entry, '')
        if name in RETIRED_CEILINGS:
            if (label, entry) not in RETIRED_WARNED:
                RETIRED_WARNED.add((label, entry))
                print("%s: '%s' is a line ceiling, no longer read; delete the entry" % (label, entry), file=sys.stderr)
        elif name in CAPS and re.fullmatch(r'[0-9]+', value) and int(value) > 0:
            if wps_source in (None, source):
                wps, wps_source = int(value), source
        else:
            warn(label, entry)
resolved['words_per_sentence'], defaults['words_per_sentence'] = wps, CAPS['words-per-sentence']
sources['words_per_sentence'] = wps_source or 'default'



def tidy(found):
    """A folder the filesystem found, written without its `..`. The filesystem follows a link
    before it reads the `..` after it, and a lexical normpath deletes `Tasks/..` instead: through a
    linked Tasks folder that names a folder that does not exist. The lexical form is kept where it
    names the same folder, so a project with no links reads as it always did; elsewhere, the
    physical one."""
    lexical = os.path.normpath(found)
    try:
        if os.path.isdir(lexical) and os.path.samefile(lexical, found):
            return lexical
    except OSError:
        pass
    return os.path.realpath(found)


def search_roots():
    """Not a setting either: where a stage may look for a file, the core root aside
    (conventions/agent-tooling.md → Finding files). The project root, then every folder
    ## Paths names under External packages or Roots; one inside a listed root adds nothing."""
    if not CFG:
        return []
    home = os.path.dirname(CFG)
    roots = [home]
    # Nesting is judged on the physical folders: through a link, the project root keeps its
    # logical spelling while a hit is spelled physically, and the same folder must not count twice.
    seen = [os.path.realpath(home)]
    for line in block(CFG, 'Paths'):
        m = re.match(r'^-\s*(External packages|Roots):\s*(.+?)\s*$', line)
        if not m:
            continue
        key, pat = m.groups()
        # External packages is written from the project root, as docs-route.sh reads it; Roots
        # names folders outside it, so an absolute path there means what it says.
        rel = pat.lstrip('/') if key == 'External packages' else os.path.expanduser(pat)
        hits = [tidy(p) for p in sorted(glob.glob(os.path.join(home, rel))) if os.path.isdir(p)]
        if not hits and key == 'Roots':
            print("%s ## Paths: Roots '%s' names no folder, skipped" % (CFG, pat), file=sys.stderr)
        for p in hits:
            real = os.path.realpath(p)
            if not any(real == r or real.startswith(r.rstrip(os.sep) + os.sep) for r in seen):
                roots.append(p)
                seen.append(real)
    return roots


def paths_line(label):
    """The absolute path a `- <label>: <path>` line of ## Paths names: from the project root, a
    leading / included, as External packages is written, or from the home folder with ~. None when
    the line is absent or empty, and when there is no config."""
    if not CFG:
        return None
    home = os.path.dirname(CFG)
    for line in block(CFG, 'Paths'):
        m = re.match(r'^-\s*' + re.escape(label) + r':\s*(.+?)\s*$', line)
        if m:
            p = m.group(1)
            p = os.path.expanduser(p) if p.startswith('~') else p.lstrip('/')
            return os.path.normpath(os.path.join(home, p))
    return None


def configured_tasks_root():
    """Not a setting either: the folder the task folders live in, from the config this run selected
    (scripts/lib/tasks.py, which every other reader of the line shares). Empty with no config. A
    refused ## Paths: Tasks line ends the run: the default is never what the owner meant."""
    if not CFG:
        return ''
    sys.dont_write_bytecode = True
    sys.path.insert(0, os.path.join(os.environ['SPINE_CORE_ROOT'], 'scripts', 'lib'))
    from tasks import TasksRootError, tasks_root
    try:
        return tasks_root(CFG)
    except TasksRootError as e:
        print(e, file=sys.stderr)
        sys.exit(2)


def known_failures(root):
    """Not a setting either: where the project keeps its failures outside a task
    (conventions/known-failures.md). ## Paths names it under Known failures; else
    KnownFailures.md in the tasks root. A path, whether or not the file exists: no
    config, no path."""
    if not CFG:
        return ''
    return paths_line('Known failures') or os.path.join(root, 'KnownFailures.md')


def test_scopes():
    """Not a setting either: the modules whose phase check runs by parts
    (skills/phase-verification/SKILL.md, ## Module parts), from the table under ## TestScopes:
    | Module | Parts below | Always |. Empty with no block. A line the reader cannot take ends
    the run: a module checked whole when the owner declared parts, or by parts the owner never
    meant, is worse than a stop."""
    def refuse_line(why, line):
        print('%s: ## TestScopes: %s: %s' % (CFG, why, line), file=sys.stderr)
        sys.exit(2)
    def raw_lines():
        # Not block(): it skips a line opening with "(" up to the next one closing with ")", and a
        # note left open would hide every row below it. Here every non-empty line is a row or a refusal.
        if not CFG:
            return []
        out, inside = [], False
        with open(CFG, encoding='utf-8') as fh:
            for line in fh:
                if line.startswith('## '):
                    if inside:
                        break
                    inside = line.strip() == '## TestScopes'
                    continue
                if inside and line.strip():
                    out.append(line.strip())
        return out
    def unquote(cell):
        return cell[1:-1].strip() if len(cell) > 1 and cell.startswith('`') and cell.endswith('`') else cell
    def cells_of(line):
        if not (line.startswith('|') and line.endswith('|') and len(line) > 1):
            refuse_line('a row starts and ends with |', line)
        cells = [c.strip() for c in line[1:-1].split('|')]
        if len(cells) != 3:
            refuse_line('a row has three cells: Module, Parts below, Always', line)
        return cells
    def separator(cells):
        return all(re.fullmatch(r':?-+:?', c) for c in cells)
    rows = [(line, cells_of(line)) for line in raw_lines()]
    out, seen = [], set()
    for i, (line, cells) in enumerate(rows):
        # The header is the row above the separator, whatever its words; with no separator,
        # only the expected words make one.
        if i + 1 < len(rows) and separator(rows[i + 1][1]):
            continue
        if [c.lower() for c in cells] == ['module', 'parts below', 'always']:
            continue
        if separator(cells):
            continue
        module, below, always = unquote(cells[0]), unquote(cells[1]), cells[2]
        if not module or not below:
            refuse_line('Module and Parts below are required', line)
        if any(seg in ('', '.', '..') or seg.startswith('~') for seg in below.split('/')):
            refuse_line('Parts below is a path from the source root, with no leading, trailing or doubled /, no . or .. and no ~', line)
        if module in seen:
            refuse_line('a module is declared twice', line)
        seen.add(module)
        out.append(dict(module=module, parts_below=below,
                        always=[unquote(a.strip()) for a in always.split(',') if a.strip()]))
    return out


def scene_data():
    """Not a setting either: the project's document of the generators and presets that give a
    manual-check scene its data (skills/manual-checks). ## Paths names it under Scene data; with no
    line there is none, and the path is empty, as it is with no config."""
    return paths_line('Scene data') or ''


def session_core_compat(core_root=None):
    """Not a setting: the session's core against the range of the installed platform
    (scripts/lib/core_compat.py). The registry is SPINE_PLUGIN_REGISTRY, else the one of the Claude
    Code profile this runs under ($CLAUDE_CONFIG_DIR, ~/.claude by default). Whatever goes wrong on the
    way is unknown: a version check must never be what stops a run it cannot read."""
    platform = next(iter(block(CFG, 'Platform')), '')
    config_dir = os.environ.get('CLAUDE_CONFIG_DIR') or os.path.expanduser('~/.claude')
    registry = os.environ.get('SPINE_PLUGIN_REGISTRY') or os.path.join(config_dir, 'plugins', 'installed_plugins.json')
    try:
        sys.dont_write_bytecode = True
        sys.path.insert(0, os.path.join(os.environ['SPINE_CORE_ROOT'], 'scripts', 'lib'))
        from core_compat import core_compat
        return core_compat(core_root or os.environ['SPINE_CORE_ROOT'], platform, os.path.dirname(CFG) if CFG else '', RUNTIME, registry)
    except Exception:
        return dict(core='', installed_core='', platform=platform, platform_version='', requires='', status='unknown')


if CMD == 'json':
    TASKS_ROOT = configured_tasks_root()
    TEST_SCOPES = test_scopes()
    print(json.dumps(dict(resolved, sources=sources, plugin_root=os.environ['SPINE_CORE_ROOT'],
                          core_compat=session_core_compat(),
                          roots=search_roots(), tasks_root=TASKS_ROOT, known_failures=known_failures(TASKS_ROOT), scene_data=scene_data(), test_scopes=TEST_SCOPES, project_config=CFG, runtime=RUNTIME,
                          model_tiers=MODEL_TIER_OF),
                     ensure_ascii=False, sort_keys=True))
    sys.exit(0)

# show: the column a human reads. Task.md spells a map as one bracketed list, so that is how
# the column spells it too. A field is in the column when somebody chose it AND the value they
# chose differs from the built-in default: the shipped config template writes every field down at
# its default, and a column repeating those is one nobody reads. A value the run set is in it
# whatever it is: the owner said it for this run. --all names every field and every map key —
# defaults included — and never prints the "more" line.
FIELD_OF = dict((s[0], s[1]) for s in SCALARS)


def show_rows(show_all):
    """The column's lines, and how many fields it left out."""
    rows, rest = [], 0
    for name in [s[0] for s in SCALARS] + ['models', 'effort', 'long_run', 'task_size']:
        value = resolved[name]
        if isinstance(value, dict):
            # A models key whose chain ended at a tier is compared by what was written (the tier),
            # not by what it became: defaults[] holds the raw default, resolved[] the final model.
            tiers = MODEL_TIER_OF if name == 'models' else {}
            raw = lambda k: tiers[k]['tier'] if k in tiers else value[k]
            chosen = [k for k in value
                      if sources.get('%s.%s' % (name, k)) == 'run'
                      or (sources.get('%s.%s' % (name, k)) and raw(k) != defaults[name][k])
                      or tiers.get(k, {}).get('source') == 'unset'
                      or (name == 'models' and k in AS_SESSION_OF)]
            keys = list(value) if show_all else chosen

            def spell(k):
                if name == 'models' and k in AS_SESSION_OF:
                    return '%s: %s → session' % (k, AS_SESSION_OF[k])
                if k not in tiers:
                    return '%s: %s' % (k, value[k])
                if tiers[k]['source'] == 'unset':
                    return '%s: %s → session, no %s@%s' % (k, tiers[k]['tier'], tiers[k]['tier'], RUNTIME)
                return '%s: %s → %s' % (k, tiers[k]['tier'], tiers[k]['model'])
            if not keys:
                rest += 1
                continue
            text = ', '.join(spell(k) for k in keys)
        else:
            # A value derived from the default (walkthrough_check's, plan_check's, done_check's, estimation's or report's auto) is nobody's choice either.
            if not show_all and sources[name] != 'run' and (sources[name] == 'default' or value == defaults[name]
                                                            or CHOSEN.get(name) == defaults[name]):
                rest += 1
                continue
            text = value
        rows.append(('[%s]' % FIELD_OF.get(name, name.upper()), text,
                     show_source.get(name, sources[name])))
    # [BUDGETS] keeps its field's spelling: one key, shown as a map row by the same rule.
    if show_all or sources['words_per_sentence'] == 'run' or (
            sources['words_per_sentence'] != 'default' and resolved['words_per_sentence'] != defaults['words_per_sentence']):
        rows.append(('[BUDGETS]', 'words-per-sentence: %d' % resolved['words_per_sentence'], sources['words_per_sentence']))
    else:
        rest += 1
    width = max(len(r[0]) for r in rows) if rows else 0
    return ['%-*s = [%s]  # %s' % (width, label, text, source) for label, text, source in rows], rest


if CMD == 'show':
    lines, rest = show_rows(SHOW_ALL)
    for line in lines:
        print(line)
    if rest:
        print('# %d more at their default' % rest)
    sys.exit(0)

# open: the opening block, which the orchestrator shows as it is. One line per fact, in this order:
# profile, task, range, Progress, method (under B, its skill and why); every stage of the range and
# its role, from the profile script's meta; under A, /workflows; every setting this run set, from
# json without --set to what it resolved to; the owner's directive, verbatim, from Run.json (the
# epic's, through --run-file, for a step it handed back, with the step's own decisions; the
# contract's own, under --contract), each directive whose address names no stage followed by a
# warning; under
# B, the roles whose effort does not travel; at live, the token panel; the settings column, sized
# by settings_report. Nothing at quiet. After the stages, a session core older than the installed one
# (core_compat lag) is one line of its own, and so is one the platform does not take (incompatible,
# should the run get this far).
CORE = os.environ['SPINE_CORE_ROOT']


def refuse(why):
    print('open: %s' % why, file=sys.stderr)
    sys.exit(2)


method, why, progress = OPEN.get('method'), OPEN.get('why'), OPEN.get('progress', resolved['progress'])
if method not in ('A', 'B'):
    refuse('--method A|B is required')
if (method == 'B') != bool(why):
    refuse('--why goes with --method B, and only with it')
if progress not in ('quiet', 'normal', 'live'):
    refuse("--progress '%s' is not quiet, normal or live" % progress)
if progress == 'quiet':
    sys.exit(0)

# --profile: a type the owner picked because Task.md names none.
profile = (OPEN.get('profile') or task_value(os.path.join(TARGET, 'Task.md'), 'TASK_TYPE') or '').lower()
script = os.path.join(CORE, 'workflows', 'profile-%s.js' % profile)
if not re.fullmatch(r'[a-z]+', profile) or not os.path.isfile(script):
    refuse("no workflow script for [TASK_TYPE] = [%s]" % profile.upper())


def meta_phases(script):
    """[(title, agent)] of a profile script's meta: the same reading as scripts/lint-workflows.sh."""
    with open(script, encoding='utf-8') as fh:
        meta = re.search(r'export const meta\s*=\s*\{(.*?)^\}', fh.read(), flags=re.M | re.S)
    return re.findall(r"title:\s*'([^']+)'[^}]*?agent:\s*'([^']+)'", meta.group(1) if meta else '')


phases = meta_phases(script)
titles = [t for t, _ in phases]
if CONTRACT is not None and titles:
    scope = CONTRACT.get('stage_scope')
    first = titles[0] if scope == 'all' else CONTRACT.get('start_stage') or titles[0]
    last = first if scope == 'single' else titles[-1] if scope == 'all' else CONTRACT.get('end_stage') or titles[-1]
    OPEN['range'] = '%s:%s' % (first, last)
start, _, end = OPEN.get('range', '').partition(':')
if start not in titles or end not in titles or titles.index(start) > titles.index(end):
    refuse("--range '%s' is not <start>:<end> of %s" % (OPEN.get('range', ''), ', '.join(titles)))

lang = str((CONTRACT or {}).get('lang') or resolved['lang'])
locale = os.path.join(CORE, 'skills', 'orchestrator', 'locales', '%s.md' % lang)
if not re.fullmatch(r'[a-z]+', lang) or not os.path.isfile(locale):
    refuse("no orchestrator locale for lang '%s'" % lang)
LOCALE = {}
with open(locale, encoding='utf-8') as fh:
    for part in re.split(r'^## ', fh.read(), flags=re.M)[1:]:
        key, _, body = part.partition('\n')
        LOCALE[key.strip()] = body.strip()


def say(key, **values):
    text = LOCALE[key]
    for k, v in values.items():
        text = text.replace('{%s}' % k, str(v))
    return text


def task_label(path):
    """The id a user types: 042 for 042-a-task, 042/02 for its step 02-login.step, 042/02/01 below."""
    ids, path = [], os.path.normpath(os.path.abspath(path))
    while True:
        ids.insert(0, re.match(r'[^-.]*', os.path.basename(path)).group(0))
        if not path.endswith('.step'):
            return '/'.join(ids)
        path = os.path.dirname(path)


# from: the chain without this run's word, so a value the run did not change never shows.
plain = subprocess.run([os.path.join(CORE, 'scripts', 'resolve-settings.sh'), 'json', TARGET, '--runtime', RUNTIME],
                       capture_output=True, text=True)
if plain.returncode:
    refuse('json without --set failed: %s' % plain.stderr.strip())
before = json.loads(plain.stdout)
changed = [(n, before[n], resolved[n]) for n in [s[0] for s in SCALARS] if sources[n] == 'run']
for name in ('models', 'effort', 'long_run', 'task_size'):
    changed += [('%s.%s' % (name, k), before[name][k], v) for k, v in resolved[name].items()
                if sources.get('%s.%s' % (name, k)) == 'run']

# The run's own words: the contract's two fields under --contract (an old one carries a user_directive
# string, one directive for every stage), else run-file.sh show. A Run.json is the owner's word only
# while git does not track it (SKILL.md → The run's own words).
def json_field(value):
    if isinstance(value, str) and value.strip()[:1] in ('[', '{'):
        try:
            return json.loads(value)
        except ValueError:
            return value
    return value


def contract_words(contract):
    directives, decisions = json_field(contract.get('directives')), json_field(contract.get('decisions'))
    gates = json_field(contract.get('gates'))
    if directives is None:
        legacy = str(contract.get('user_directive') or '').strip()
        directives = [{'stage': '*', 'text': legacy}] if legacy else []
    return (directives if isinstance(directives, list) else []), (decisions if isinstance(decisions, list) else []), \
        (gates if isinstance(gates, list) else [])


def untracked(file):
    return os.path.isfile(file) and subprocess.run(
        ['git', '-C', os.path.dirname(file), 'ls-files', '--error-unmatch', os.path.basename(file)],
        capture_output=True).returncode != 0


# --run-file names the epic's file for a step it handed back: its directives are the epic's, its
# decisions those of the step's own round (run-file.sh show --directives-from).
directives, decisions, gates = [], [], []
own_file = os.path.join(os.path.abspath(TARGET), 'Run.json')
run_file = os.path.abspath(OPEN.get('run-file', own_file))
epic_dir = os.path.dirname(run_file) if run_file != own_file else None
if CONTRACT is not None:
    directives, decisions, gates = contract_words(CONTRACT)
else:
    own_ok = untracked(own_file)
    words_ok = untracked(run_file) if epic_dir else own_ok
    if own_ok or words_ok:
        shown = subprocess.run([os.path.join(CORE, 'scripts', 'run-file.sh'), 'show', os.path.abspath(TARGET)]
                               + (['--directives-from', epic_dir] if epic_dir else []),
                               capture_output=True, text=True)
        try:
            if shown.returncode:
                raise ValueError
            words = json.loads(shown.stdout)
            directives = words['directives'] if words_ok else []
            decisions = words['decisions'] if own_ok else []
            gates = words['gates'] if words_ok else []
        except (ValueError, KeyError, TypeError):
            directives, decisions, gates = [], [], []
            print('open: %s is not a readable JSON object, no directive in the block' % run_file,
                  file=sys.stderr)

# The stages a directive may be addressed to. An epic's steps may be of any profile, and before its
# decomposition the script sees no step's profile, so under an epic - and for a step it handed back,
# which carries the epic's directives - a stage of any profile counts; only an address no profile
# has is warned about there.
known = set(titles)
if profile == 'epic' or os.path.basename(os.path.abspath(TARGET)).endswith('.step'):
    for other in os.listdir(os.path.join(CORE, 'workflows')):
        if re.fullmatch(r'profile-[a-z]+\.js', other):
            known.update(t for t, _ in meta_phases(os.path.join(CORE, 'workflows', other)))


def word_lines():
    lines = []
    for d in directives:
        if not isinstance(d, dict) or not str(d.get('text') or '').strip():
            continue
        text, stage = str(d['text']).strip(), str(d.get('stage') or '*')
        lines.append(say('open_directive_all', directive=text) if stage == '*'
                     else say('open_directive', stage=stage, directive=text))
        # The workflow matches the address exactly; one it does not know reaches no stage.
        if stage.strip() != '*' and stage.strip() not in known:
            lines.append(say('warn_directive_stage_unknown', stage=stage))
    for d in decisions:
        ids = d.get('ids') if isinstance(d, dict) else None
        if isinstance(ids, list) and ids and str(d.get('text') or '').strip():
            lines.append(say('open_decision', ids=', '.join(str(i) for i in ids), text=str(d['text']).strip()))
    for g in gates:
        if isinstance(g, dict) and str(g.get('text') or '').strip():
            lines.append(say('open_gate', gate=str(g['text']).strip()))
    return lines


out = [say('open_header', profile=profile.upper(), task=task_label(TARGET), start=start, end=end,
           progress=progress,
           method=say('open_method_a') if method == 'A' else
           say('open_method_b', skill='spine-toolkit:workflow-%s' % profile, why=why)),
       say('open_stages')]
out += ['  %s — %s' % p for p in phases[titles.index(start):titles.index(end) + 1]]
# Under --contract this runs from the hook's own core, which may not be the session's: the contract's
# plugin_root is, when it is there and absolute.
session_root = str((CONTRACT or {}).get('plugin_root') or '')
compat = session_core_compat(session_root if os.path.isabs(session_root) and os.path.isdir(session_root) else None)
if compat['status'] == 'lag':
    out.append(say('open_core_lag', core=compat['core'], installed=compat['installed_core'],
                   platform=compat['platform'], platform_version=compat['platform_version']))
elif compat['status'] == 'incompatible':
    out.append(say('open_core_incompatible', core=compat['core'], requires=compat['requires'],
                   platform=compat['platform'], platform_version=compat['platform_version']))
if method == 'A':
    out.append(say('open_workflows', workflow='profile-%s' % profile))
out += [say('open_run_setting', field=f, **{'from': a, 'to': b}) if a != b else
        say('open_run_setting_kept', field=f, to=b) for f, a, b in changed]
out += word_lines()
slow = [k for k, v in resolved['effort'].items() if v != 'session']
if method == 'B' and slow:
    out.append(say('warn_effort_method_b', roles=', '.join(slow)))
if progress == 'live':
    session = os.environ.get('CLAUDE_CODE_SESSION_ID')
    if method == 'A' and session:
        out.append(say('open_live_a', script=os.path.join(CORE, 'scripts', 'agent-monitor.sh'), session=session))
    if method == 'B':
        out.append(say('open_live_b'))
if resolved['settings_report'] != 'off':
    lines, rest = show_rows(resolved['settings_report'] == 'full')
    out += [say('open_settings')] + ['  ' + line for line in lines]
    if rest:
        out.append('  ' + say('open_settings_rest', n=rest))
print('\n'.join(out))
PY
