#!/usr/bin/env bats
# lint-workflow-stops.sh holds the stops of a profile equal in its two forms: the workflow script
# (Method A) and the skill the main context follows (Method B). The tree here is a synthetic one,
# one profile of two stages, so each test breaks one rule and expects that rule's message.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  T="$BATS_TEST_TMPDIR/tree"
  mkdir -p "$T/scripts" "$T/workflows" "$T/skills/workflow-demo"
  cp "$ROOT/scripts/lint-workflow-stops.sh" "$T/scripts/"
  cat >"$T/workflows/profile-demo.js" <<'JS'
export const meta = {
  name: 'profile-demo',
  description: 'a demo',
  phases: [
    { title: 'Edit', agent: 'developer' },
    { title: 'Done', agent: 'developer' },
  ],
}

if (runs('Edit')) {
  if (!need('Edit', 'developer')) return finish('ask_user')
  const edit = await agent('edit')
  if (!edit) return finish('stop', { status: 'error', reason: 'the Edit agent returned nothing' })
  if (!edit.ok) return finish('stop', { status: 'error', reason: `the ${edit.name} agent failed` })
  if (edit.nothing) {
    // gate: not-a-change
    return finish('ask_user', { notes: 'nothing to change' })
  }
  if (edit.broken) {
    return finish('stop', { status: 'error', reason: 'demo_code' })
  }
}
JS
  cat >"$T/skills/workflow-demo/SKILL.md" <<'MD'
## 4. Auto mode

Runs straight through.

## 5. Output Contract

The result carries `next_recommended_action`.

### Stops

| Gate | Stage | next_recommended_action |
| --- | --- | --- |
| `not-a-change` | Edit | `ask_user` |
| `demo_code` | Done | `stop` |

## 6. What workflow-demo does NOT do

Nothing.
MD
}

# Replaces one exact string in one file and fails when it is not there exactly once, so no test
# passes by mutating nothing.
mutate_at() { # $1 = path under the tree, $2 = old, $3 = new
  python3 - "$T/$1" "$2" "$3" <<'PY'
import sys
path, old, new = sys.argv[1:4]
src = open(path, encoding='utf-8').read()
if src.count(old) != 1:
    sys.exit('expected exactly one %r in %s, found %d' % (old, path, src.count(old)))
open(path, 'w', encoding='utf-8').write(src.replace(old, new))
PY
}

JS="workflows/profile-demo.js"
MD="skills/workflow-demo/SKILL.md"
MARK_NAC="    // gate: not-a-change
    return finish('ask_user', { notes: 'nothing to change' })"
STOP_LINE="    return finish('stop', { status: 'error', reason: 'demo_code' })"

expect_finding() { # $1 = the whole line of the finding
  run "$T/scripts/lint-workflow-stops.sh"
  [ "$status" -eq 1 ] || { echo "lint passed: $output"; return 1; }
  printf '%s\n' "$output" | grep -qxF -- "$1" || { echo "no '$1' in: $output"; return 1; }
}

expect_clean() {
  run "$T/scripts/lint-workflow-stops.sh"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -z "$output" ] || { echo "$output"; return 1; }
}

line_of() { grep -nF -- "$1" "$T/$JS" | head -1 | cut -d: -f1; }

@test "a clean tree passes" {
  expect_clean
}

@test "a tree with no workflows directory exits 2" {
  rm -r "$T/workflows"
  run "$T/scripts/lint-workflow-stops.sh"
  [ "$status" -eq 2 ] || { echo "$status: $output"; return 1; }
}

@test "a stop without a marker fails" {
  mutate_at "$JS" "$MARK_NAC" "    return finish('ask_user', { notes: 'nothing to change' })"
  n="$(line_of "return finish('ask_user', { notes: 'nothing to change' })")"
  expect_finding "profile-demo.js:$n: stop without a // gate: marker"
}

@test "a stop with a double-quoted action needs a marker too" {
  mutate_at "$JS" "$MARK_NAC" "    return finish(\"ask_user\", { notes: 'nothing to change' })"
  n="$(line_of 'return finish("ask_user"')"
  expect_finding "profile-demo.js:$n: stop without a // gate: marker"
}

@test "a stop split across lines is still found" {
  mutate_at "$JS" "$MARK_NAC" "    return
      finish('ask_user', { notes: 'nothing to change' })"
  run "$T/scripts/lint-workflow-stops.sh"
  [ "$status" -eq 1 ] || { echo "lint passed: $output"; return 1; }
  case "$output" in *"profile-demo.js:"*": stop without a // gate: marker"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a stop split inside its parentheses is read with the marker above it" {
  mutate_at "$JS" "$MARK_NAC" "    // gate: not-a-change
    return finish(
      'ask_user',
      { notes: 'nothing to change' },
    )"
  expect_clean
}

@test "a stop split inside its parentheses and left unmarked fails" {
  mutate_at "$JS" "$MARK_NAC" "    return finish(
      'ask_user',
      { notes: 'nothing to change' },
    )"
  n="$(line_of "    return finish(")"
  expect_finding "profile-demo.js:$n: stop without a // gate: marker"
}

@test "a need() handback needs no marker" {
  mutate_at "$JS" "  const edit = await agent('edit')" "  if (!need('Done', 'developer')) return finish('stop')
  const edit = await agent('edit')"
  expect_clean
}

@test "an error with a prose reason needs no marker" {
  mutate_at "$JS" "  const edit = await agent('edit')" "  const edit = await agent('edit')
  if (!edit) return finish('stop', { status: 'error', reason: 'two words' })"
  expect_clean
}

@test "an error with a template reason needs no marker" {
  mutate_at "$JS" "  const edit = await agent('edit')" "  const edit = await agent('edit')
  if (!edit) return finish('stop', { status: 'error', reason: \`\${stage}_failed\` })"
  expect_clean
}

@test "a reason-code site needs no marker" {
  mutate_at "$JS" "  const edit = await agent('edit')" "  const edit = await agent('edit')
  if (!edit) return finish('ask_user', { status: 'blocked', reason: 'other-code' })"
  mutate_at "$MD" '| `demo_code` | Done | `stop` |' '| `demo_code` | Done | `stop` |
| `other-code` | Edit | `ask_user` |'
  expect_clean
}

@test "a reason-code site is a stop the table has to hold" {
  mutate_at "$JS" "  const edit = await agent('edit')" "  const edit = await agent('edit')
  if (!edit) return finish('ask_user', { status: 'blocked', reason: 'other-code' })"
  expect_finding "workflow-demo/SKILL.md: ### Stops lacks other-code (ask_user), which profile-demo.js stops on"
}

@test "a marker on a reason-code site adds its id too" {
  mutate_at "$JS" "$STOP_LINE" "    // gate: demo-stop
$STOP_LINE"
  expect_finding "workflow-demo/SKILL.md: ### Stops lacks demo-stop (stop), which profile-demo.js stops on"
  mutate_at "$MD" '| `demo_code` | Done | `stop` |' '| `demo_code` | Done | `stop` |
| `demo-stop` | Edit | `stop` |'
  expect_clean
}

@test "a malformed marker on a reason-code site is reported" {
  mutate_at "$JS" "$STOP_LINE" "    // gate: Demo_Stop
$STOP_LINE"
  expect_finding "profile-demo.js:$(( $(line_of '// gate: Demo_Stop') + 1 )): malformed gate id \"Demo_Stop\""
}

@test "a prose reason on a stop that is not an error still needs a marker" {
  mutate_at "$JS" "  const edit = await agent('edit')" "  const edit = await agent('edit')
  if (!edit) return finish('stop', { status: 'ok', reason: 'two words' })"
  n="$(line_of "status: 'ok', reason: 'two words'")"
  expect_finding "profile-demo.js:$n: stop without a // gate: marker"
}

@test "a marker above another statement does not count" {
  mutate_at "$JS" "$MARK_NAC" "    // gate: not-a-change
    const note = 'nothing to change'
    return finish('ask_user', { notes: note })"
  n="$(line_of "return finish('ask_user', { notes: note })")"
  expect_finding "profile-demo.js:$n: stop without a // gate: marker"
}

@test "a blank line between the marker and its statement does not hide it" {
  mutate_at "$JS" "$MARK_NAC" "    // gate: not-a-change

    return finish('ask_user', { notes: 'nothing to change' })"
  expect_clean
}

@test "a gate id with a capital or an underscore is malformed" {
  mutate_at "$JS" "// gate: not-a-change" "// gate: Not_A_Change"
  n="$(( $(line_of '// gate: Not_A_Change') + 1 ))"
  expect_finding "profile-demo.js:$n: malformed gate id \"Not_A_Change\""
}

@test "one gate with two actions is reported" {
  mutate_at "$JS" "$STOP_LINE" "    // gate: not-a-change
$STOP_LINE"
  expect_finding "profile-demo.js: gate not-a-change stops with both ask_user and stop"
}

@test "a stop in the prelude is not read" {
  mutate_at "$JS" "if (runs('Edit')) {" "// ── prelude ──────────────
const bail = () => finish('ask_user')
// ── end prelude ──────────

if (runs('Edit')) {"
  expect_clean
}

@test "a stop in a comment is not read" {
  mutate_at "$JS" "  const edit = await agent('edit')" "  // was: finish('ask_user') here
  const edit = await agent('edit')"
  expect_clean
}

@test "a skill with no Stops table fails" {
  python3 - "$T/$MD" <<'PY'
import re, sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
s, n = re.subn(r'### Stops\n.*?(?=^## )', '', s, flags=re.S | re.M)
assert n == 1
open(p, 'w', encoding='utf-8').write(s)
PY
  expect_finding "workflow-demo/SKILL.md: no ### Stops table under ## 5. Output Contract"
}

@test "a Stops table outside the Output Contract does not count" {
  python3 - "$T/$MD" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
s = s.replace('## 5. Output Contract', '## 4b. Output Contract')
open(p, 'w', encoding='utf-8').write(s)
PY
  expect_finding "workflow-demo/SKILL.md: no ### Stops table under ## 5. Output Contract"
}

@test "a stop the table lacks is reported with its action" {
  mutate_at "$MD" '| `not-a-change` | Edit | `ask_user` |
' ""
  expect_finding "workflow-demo/SKILL.md: ### Stops lacks not-a-change (ask_user), which profile-demo.js stops on"
}

@test "a reason code the table lacks is reported" {
  mutate_at "$MD" '| `demo_code` | Done | `stop` |
' ""
  expect_finding "workflow-demo/SKILL.md: ### Stops lacks demo_code (stop), which profile-demo.js stops on"
}

@test "a row for a stop the script never makes is reported" {
  mutate_at "$MD" '| `demo_code` | Done | `stop` |' '| `demo_code` | Done | `stop` |
| `ghost` | Edit | `ask_user` |'
  expect_finding "workflow-demo/SKILL.md: ### Stops names ghost, which profile-demo.js never stops on"
}

@test "an action that differs between the forms is reported" {
  mutate_at "$MD" '| `not-a-change` | Edit | `ask_user` |' '| `not-a-change` | Edit | `stop` |'
  expect_finding "workflow-demo/SKILL.md: not-a-change is stop in ### Stops but ask_user in profile-demo.js"
}

@test "a stage that is no phase of the profile is reported" {
  mutate_at "$MD" '| `not-a-change` | Edit | `ask_user` |' '| `not-a-change` | Nowhere | `ask_user` |'
  expect_finding "workflow-demo/SKILL.md: not-a-change names stage Nowhere, which is not a phase of profile-demo.js"
}

@test "a table that ends at the next heading does not take its rows" {
  mutate_at "$MD" '## 6. What workflow-demo does NOT do' '## 6. What workflow-demo does NOT do

| `late` | Edit | `stop` |'
  expect_clean
}

@test "a script with no skill is reported" {
  rm -r "$T/skills/workflow-demo"
  expect_finding "workflow-demo/SKILL.md: missing"
}

@test "the real tree passes" {
  run "$ROOT/scripts/lint-workflow-stops.sh"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}
