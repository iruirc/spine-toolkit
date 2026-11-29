#!/usr/bin/env bash
set -euo pipefail

# Holds the stops of each profile equal in its two forms: workflows/profile-<x>.js, which the
# Workflow tool runs (Method A), and skills/workflow-<x>/SKILL.md, which the main context follows
# (Method B). The skill's `### Stops` table under `## 5. Output Contract` is what a reader of one
# form checks the other against, so the lint compares the two as sets.
#
#   - a stop site is a line with finish('ask_user' or finish('stop', either quote; the lines of a
#     statement are joined over its unclosed brackets first, so a call split across lines is found
#     as one. The prelude block (as lint-workflows.sh finds it) is not read: it holds no stop
#   - two forms of site need no marker: one whose statement has need(, a role's handback, and one
#     that stops with status: 'error' and a reason that is prose (it has a space) or a template
#   - a site whose finish carries a literal reason: '<code>' (^[a-z][a-z0-9_-]*$) needs no marker
#     either: the code is its id, and the stop is named by it
#   - every other site needs, as the nearest non-empty line above the start of its statement,
#     exactly `// gate: <id>`, with <id> matching ^[a-z][a-z0-9-]*$
#   - a marker on a site that needs none still counts: its id is an element too
#   - each stop is an element of the profile's set: its id and the next_recommended_action of its
#     finish. One id with two actions is reported
#   - the skill's `### Stops` table (| Gate | Stage | next_recommended_action |) holds the same
#     set: no id missing, none extra, the same action for each, and every Stage is one of the
#     profile's meta.phases titles
#
# Prints one finding per line and exits 1 on any, 0 when clean, 2 when there is no workflows/.

cd "$(dirname "$0")/.."

[ -d workflows ] || exit 2

py=0
python3 - <<'PY' || py=$?
import os, re, sys

PRELUDE_BLOCK = r'^// ── prelude ─.*?^// ── end prelude ─.*?$'
GATE_ID = re.compile(r'^[a-z][a-z0-9-]*$')
REASON_CODE = re.compile(r'^[a-z][a-z0-9_-]*$')
SITE = re.compile(r'''finish\(\s*(['"])(ask_user|stop)\1''')
MARKER = re.compile(r'^\s*// gate: (.*?)\s*$')
HEADER = ['gate', 'stage', 'next_recommended_action']


def scan(src):
    """Two copies of the source, line for line: the code (comments gone, strings kept) and its
    skeleton (the same with the inside of every string blanked, so a bracket in one is not counted).
    A template literal's ${ } is code again, nested as deep as the source nests it."""
    code, skel = [], []
    stack = []   # 'tpl' inside a template literal's text; an int, the open braces, inside its ${ }
    i, n = 0, len(src)

    def emit(text, kept, blank=' '):
        for ch in text:
            code.append(ch)
            skel.append(ch if ch == '\n' else (ch if kept else blank))

    while i < n:
        c = src[i]
        if stack and stack[-1] == 'tpl':
            if c == '\\':
                emit(src[i:i + 2], False)
                i += 2
            elif c == '`':
                emit(c, True)
                stack.pop()
                i += 1
            elif src.startswith('${', i):
                emit('${', False)
                stack.append(0)
                i += 2
            else:
                emit(c, False)
                i += 1
        elif src.startswith('//', i):
            while i < n and src[i] != '\n':
                i += 1
        elif src.startswith('/*', i):
            end = src.find('*/', i + 2)
            end = n if end < 0 else end + 2
            for ch in src[i:end]:
                code.append('\n' if ch == '\n' else ' ')
                skel.append('\n' if ch == '\n' else ' ')
            i = end
        elif c == '/' and re.search(r'(^|[(,=:\[!&|?{};]|\breturn)\s*$', ''.join(code[-40:])):
            m = re.compile(r'/(?:[^/\\\n\[]|\\.|\[(?:[^\]\\\n]|\\.)*\])*/[a-z]*').match(src, i)
            if m:
                emit(m.group(0), False)
                i = m.end()
            else:
                emit(c, True)
                i += 1
        elif c == '`':
            emit(c, True)
            stack.append('tpl')
            i += 1
        elif c in '\'"':
            j = i + 1
            while j < n and src[j] != c and src[j] != '\n':
                j += 2 if src[j] == '\\' else 1
            j = min(j + 1, n)
            code.extend(src[i:j])
            skel.extend(ch if ch in (c, '\n') else ' ' for ch in src[i:j])
            i = j
        else:
            if stack and c == '{':
                stack[-1] += 1
            elif stack and c == '}':
                if stack[-1] == 0:
                    stack.pop()
                    emit(c, False)
                    i += 1
                    continue
                stack[-1] -= 1
            emit(c, True)
            i += 1
    return ''.join(code).split('\n'), ''.join(skel).split('\n')


def statements(code, skel):
    """(first line, last line) pairs, 0-based. A statement runs on while a ( or [ is open, and past
    a line that ends in `return`, whose value is on the next one."""
    out, i = [], 0
    while i < len(code):
        if not code[i].strip():
            i += 1
            continue
        start, depth = i, 0
        while True:
            depth += sum(skel[i].count(o) for o in '([') - sum(skel[i].count(o) for o in ')]')
            if i + 1 >= len(code) or (depth <= 0 and not re.search(r'\breturn\s*$', skel[i])):
                break
            i += 1
        out.append((start, i))
        i += 1
    return out


def blank_prelude(raw):
    m = re.search(PRELUDE_BLOCK, raw, flags=re.M | re.S)
    if not m:
        return raw
    return raw[:m.start()] + re.sub(r'[^\n]', ' ', m.group(0)) + raw[m.end():]


def stops_of(raw, name, findings):
    """The profile's stops as {id: {action, ...}}, and the findings the sites themselves give."""
    raw = blank_prelude(raw)
    lines = raw.split('\n')
    code, skel = scan(raw)
    stops = {}
    for first, last in statements(code, skel):
        text = '\n'.join(code[first:last + 1])
        for site in SITE.finditer(text):
            action = site.group(2)
            codes = [rm.group(2) for rm in re.finditer(r'''\breason\s*:\s*(['"])([^'"]*)\1''', text)
                     if REASON_CODE.match(rm.group(2))]
            for code_id in codes:
                stops.setdefault(code_id, set()).add(action)
            exempt = bool(codes) or 'need(' in text
            if not exempt and action == 'stop' and re.search(r'''\bstatus\s*:\s*['"]error['"]''', text):
                reason = re.search(r'''\breason\s*:\s*(['"`])(.*?)\1''', text, flags=re.S)
                exempt = bool(reason) and (reason.group(1) == '`' or ' ' in reason.group(2))
            above = next((lines[j] for j in range(first - 1, -1, -1) if lines[j].strip()), '')
            marker = MARKER.match(above)
            if not marker:
                if not exempt:
                    findings.append(f'{name}:{first + 1}: stop without a // gate: marker')
            elif not GATE_ID.match(marker.group(1)):
                findings.append(f'{name}:{first + 1}: malformed gate id "{marker.group(1)}"')
            else:
                stops.setdefault(marker.group(1), set()).add(action)
    return stops


def stops_table(text):
    """The rows of `### Stops` under `## 5. Output Contract` as (gate, stage, action), or None."""
    section = re.search(r'^## 5\. Output Contract[^\n]*\n(.*?)(?=^## |\Z)', text, flags=re.M | re.S)
    if not section:
        return None
    table = re.search(r'^### Stops[ \t]*\n(.*?)(?=^#{1,3} |\Z)', section.group(1), flags=re.M | re.S)
    if not table:
        return None
    rows, header = [], False
    for line in table.group(1).split('\n'):
        if not line.lstrip().startswith('|'):
            if header:
                break
            continue
        cells = [c.strip().strip('`').strip() for c in line.strip().strip('|').split('|')]
        if not header:
            if [c.lower() for c in cells] != HEADER:
                return None
            header = True
        elif not re.fullmatch(r'[\s:|-]*', line) and len(cells) == 3:
            rows.append(tuple(cells))
    return rows if header else None


findings = []
files = sorted(f for f in os.listdir('workflows') if re.fullmatch(r'profile-.+\.js', f))
for fname in files:
    profile = fname[len('profile-'):-len('.js')]
    raw = open(f'workflows/{fname}', encoding='utf-8').read()
    stops = stops_of(raw, fname, findings)
    for gate in sorted(stops):
        if len(stops[gate]) > 1:
            a, b = sorted(stops[gate])[:2]
            findings.append(f'{fname}: gate {gate} stops with both {a} and {b}')

    skill = f'workflow-{profile}/SKILL.md'
    path = f'skills/{skill}'
    if not os.path.isfile(path):
        findings.append(f'{skill}: missing')
        continue
    rows = stops_table(open(path, encoding='utf-8').read())
    if rows is None:
        findings.append(f'{skill}: no ### Stops table under ## 5. Output Contract')
        continue

    meta = re.search(r'export const meta\s*=\s*\{(.*?)^\}', raw, flags=re.M | re.S)
    phases = re.findall(r"title:\s*'([^']+)'", meta.group(1)) if meta else []
    table = {}
    for gate, stage, action in rows:
        table[gate] = action
        if stage not in phases:
            findings.append(f'{skill}: {gate} names stage {stage}, which is not a phase of {fname}')
    for gate in sorted(stops):
        actions = sorted(stops[gate])
        if gate not in table:
            findings.append(f'{skill}: ### Stops lacks {gate} ({actions[0]}), which {fname} stops on')
        elif len(actions) == 1 and table[gate] != actions[0]:
            findings.append(f'{skill}: {gate} is {table[gate]} in ### Stops but {actions[0]} in {fname}')
    for gate in table:
        if gate not in stops:
            findings.append(f'{skill}: ### Stops names {gate}, which {fname} never stops on')

for f in findings:
    print(f)
sys.exit(1 if findings else 0)
PY

exit "$py"
