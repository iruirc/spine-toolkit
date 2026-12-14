#!/usr/bin/env bats
# One language file per language that has calques of its own: skills/artifact-reader/languages/prose.<lang>.md.
# The file holds a calque table whose last column is a machine-readable phrase pattern.
# This suite holds the four general rules and the shape of the table.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SKILL="$ROOT/skills/artifact-reader/SKILL.md"
  LANGDIR="$ROOT/skills/artifact-reader/languages"
}

@test "artifact-reader states the four general rules" {
  for lead in '**The domain word, otherwise the code name.**' '**A verb and an actor.**' \
    '**Code is not animate.**' '**The link between facts is named.**' 'languages/prose.<lang>.md'; do
    grep -qF -- "$lead" "$SKILL" || { echo "SKILL.md lacks $lead"; return 1; }
  done
  awk '$0=="## Anti-patterns"{f=1;next} f&&/^## /{exit} f' "$SKILL" | grep -qF '**A coined term.**' \
    || { echo "## Anti-patterns lacks **A coined term.**"; return 1; }
}

@test "every language file has a calque table whose patterns compile" {
  run python3 -I - "$LANGDIR" <<'PY'
import glob, os, re, sys
files = sorted(glob.glob(os.path.join(sys.argv[1], '*.md')))
assert files, 'no language file'
for path in files:
    lines = open(path, encoding='utf-8').read().split('\n')
    assert '## Calques' in lines, path + ': no ## Calques'
    i = lines.index('## Calques') + 1
    while i < len(lines) and not lines[i].startswith('|'):
        assert not lines[i].startswith('## '), path + ': no table under ## Calques'
        i += 1
    table = []
    while i < len(lines) and lines[i].startswith('|'):
        table.append([c.strip() for c in lines[i].strip().strip('|').split('|')])
        i += 1
    assert table[0][-1] == 'Pattern', path + ': the last header cell is ' + table[0][-1]
    rows = table[2:]
    assert rows, path + ': no rows'
    for row in rows:
        m = re.fullmatch(r'`([^`]+)`', row[-1])
        assert m, path + ': last cell is not one backticked pattern: ' + row[-1]
        re.compile(m.group(1))
        assert re.search(r'\s', m.group(1)), path + ': a lone word: ' + m.group(1)
PY
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "the Russian file covers the calques the case found" {
  run python3 -I - "$LANGDIR/prose.ru.md" <<'PY'
import re, sys
lines = open(sys.argv[1], encoding='utf-8').read().split('\n')
i = lines.index('## Calques') + 1
patterns = []
for line in lines[i:]:
    if line.startswith('## '):
        break
    if line.startswith('|'):
        cells = [c.strip() for c in line.strip().strip('|').split('|')]
        m = re.fullmatch(r'`([^`]+)`', cells[-1])
        if m:
            patterns.append(m.group(1))
# The phrases are written as escapes: the i18n lint keeps cyrillic out of a bats file.
for phrase in ['\u043f\u0435\u0440\u0435\u0436\u0438\u0432\u0430\u0435\u0442 \u0437\u0430\u043a\u0440\u044b\u0442\u0438\u0435', '\u043a\u0440\u0443\u0433 \u0445\u0440\u0430\u043d\u0438\u043b\u0438\u0449', '\u0447\u0438\u0442\u0430\u0435\u0442 \u043c\u044f\u0433\u043a\u043e', '\u0440\u043e\u043d\u044f\u0435\u0442 \u0442\u0435\u0441\u0442', '\u0437\u0430\u043a\u0440\u0435\u043f\u043b\u044f\u0435\u0442 \u0442\u0435\u0441\u0442\u043e\u043c', '\u0434\u0435\u0440\u0436\u0438\u0442 \u0441\u0432\u043e\u0438\u043c']:
    assert any(re.search(r'(?<!\w)(?:' + p + ')', phrase.lower(), re.I) for p in patterns), 'no row matches: ' + phrase
PY
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "the Russian patterns leave ordinary Russian alone" {
  run python3 -I - "$LANGDIR/prose.ru.md" <<'PY'
import re, sys
lines = open(sys.argv[1], encoding='utf-8').read().split('\n')
i = lines.index('## Calques') + 1
patterns = []
for line in lines[i:]:
    if line.startswith('## '):
        break
    if line.startswith('|'):
        m = re.fullmatch(r'`([^`]+)`', line.strip().strip('|').split('|')[-1].strip())
        if m:
            patterns.append(m.group(1))
assert patterns, 'no patterns'
# The lint wraps every pattern like this. The phrases are escapes: the i18n lint keeps cyrillic out of a bats file.
for phrase in ['\u0430\u0441\u0438\u043d\u0445\u0440\u043e\u043d\u043d\u044b\u0439 \u0442\u0435\u0441\u0442', '\u043d\u0430 \u0441\u0442\u043e\u0440\u043e\u043d\u0435 \u0442\u0435\u0441\u0442\u0430', '\u043f\u043e\u0434\u0434\u0435\u0440\u0436\u0438\u0432\u0430\u0435\u0442 \u0441\u0432\u043e\u0438\u0445 \u043a\u043b\u0438\u0435\u043d\u0442\u043e\u0432', '\u0441\u043e\u0434\u0435\u0440\u0436\u0438\u0442 \u0441\u0432\u043e\u0438\u0445', '\u0447\u0438\u0442\u0430\u0435\u0442 \u043c\u044f\u0433\u043a\u0438\u0439 \u043b\u0438\u043c\u0438\u0442', '\u0434\u0435\u0440\u0436\u0438\u0442\u0441\u044f\u0020\u0441\u0432\u043e\u0438\u043c\u0438\u0020\u0441\u0438\u043b\u0430\u043c\u0438']:
    for p in patterns:
        assert not re.search(r'(?<!\w)(?:' + p + ')', phrase.lower(), re.I), p + ' matches ' + phrase
PY
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "the Russian file shows bad and good pairs on neutral material" {
  [ -f "$LANGDIR/prose.ru.md" ] || { echo "no prose.ru.md"; return 1; }
  # Written as escapes: the i18n lint keeps cyrillic out of a bats file.
  run python3 -I - "$LANGDIR/prose.ru.md" <<'PY'
import sys
lines = open(sys.argv[1], encoding='utf-8').read().split('\n')
text = '\n'.join(lines).lower()
assert '## Pairs' in lines, 'no ## Pairs'
bad = sum(1 for l in lines if l.startswith('**\u041f\u043b\u043e\u0445\u043e:**'))
good = sum(1 for l in lines if l.startswith('**\u0425\u043e\u0440\u043e\u0448\u043e:**'))
assert bad >= 5, 'fewer than five bad lines: %d' % bad
assert good >= 5, 'fewer than five good lines: %d' % good
for w in ['\u0440\u0435\u043f\u043b\u0438\u043a', '\u0434\u043e\u0440\u043e\u0436\u043a', '\u0441\u0443\u0431\u0442\u0438\u0442\u0440']:
    assert w not in text, 'prose.ru.md holds ' + w
PY
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}
