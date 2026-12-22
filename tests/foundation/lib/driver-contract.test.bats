#!/usr/bin/env bats
# changed: sweep skills workflows
# The driver contract is prose, and prose drifts from the lint that enforces it.
# These tests bind the two: one compares the convention's vocabulary block against
# the lint's VOCAB literal directly, and the rest check the fixture against the
# vocabulary this file owns. Without this the three copies diverge silently and the
# first symptom is a legal driver rejected, or an illegal one accepted.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  DOC="$ROOT/conventions/driver-contract.md"
  LINT="$ROOT/scripts/lint-driver-manifest.sh"
}

# The 34 capabilities, in the six groups the convention declares. Written out here
# rather than parsed from the doc: a test that reads its subject cannot catch the
# subject losing a line.
ALL_CAPS="launch stop install reset_state
ui_tree find assert screenshot video logs
tap type swipe gesture drag hold key
deeplink background permissions alerts push biometrics camera location network_conditions viewport locale webview
a11y_audit visual_baseline performance
record_replay multi_device"

@test "the convention exists" {
  [ -f "$DOC" ]
}

@test "the convention names every capability of the vocabulary" {
  block="$(sed -n '/^<!-- vocabulary:start -->$/,/^<!-- vocabulary:end -->$/p' "$DOC")"
  missing=""
  for cap in $ALL_CAPS; do
    grep -qF "\`$cap\`" <<<"$block" || missing="$missing $cap"
  done
  [ -z "$missing" ] || { echo "capabilities the vocabulary block does not name:$missing"; return 1; }
}

@test "the convention declares exactly 34 capabilities and no more" {
  # Counted from the vocabulary block alone, not the whole document: the prose
  # below it legitimately mentions capability names while explaining them.
  n="$(sed -n '/^<!-- vocabulary:start -->$/,/^<!-- vocabulary:end -->$/p' "$DOC" \
       | grep -oE '`[a-z][a-z0-9_]*`' | sort -u | wc -l | tr -d ' ')"
  [ "$n" -eq 34 ] || { echo "vocabulary block holds $n capabilities, expected 34"; return 1; }
}

@test "the convention defines hold as a finger kept at one point, read during the hold through video" {
  grep -qF '`hold` presses one point, keeps the finger there for a duration the scenario sets' "$DOC" || { echo "no hold definition"; return 1; }
  grep -qF 'A driver whose long press runs for a fixed time does not claim it.' "$DOC" || { echo "no fixed-time rule"; return 1; }
  grep -qF 'which needs `video` as well' "$DOC" || { echo "no video rule"; return 1; }
}

@test "the convention's vocabulary and the lint's VOCAB are the same set" {
  # The lint deliberately hardcodes VOCAB rather than parsing the convention (see the
  # lint's own header comment) — so nothing but a test that reads both sides catches
  # them drifting apart. Fails in both directions: a name only in one file is real
  # duplication rotting, not a formatting difference this diff would smooth over.
  conv_caps="$(sed -n '/^<!-- vocabulary:start -->$/,/^<!-- vocabulary:end -->$/p' "$DOC" \
       | grep -oE '`[a-z][a-z0-9_]*`' | tr -d '`' | sort -u)"
  lint_caps="$(sed -n '/^VOCAB = set("""$/,/^"""\.split())$/p' "$LINT" \
       | sed '1d;$d' | tr -s ' \t\n' '\n' | grep -v '^$' | sort -u)"
  only_convention="$(comm -23 <(echo "$conv_caps") <(echo "$lint_caps") | tr '\n' ' ')"
  only_lint="$(comm -13 <(echo "$conv_caps") <(echo "$lint_caps") | tr '\n' ' ')"
  if [ -n "$only_convention" ] || [ -n "$only_lint" ]; then
    echo "in the convention but not the lint's VOCAB: ${only_convention:-none}"
    echo "in the lint's VOCAB but not the convention: ${only_lint:-none}"
    return 1
  fi
}

@test "the convention names all four blocks of a driver manifest" {
  for block in "## Driver" "## Targets" "## Capabilities:" "## Procedure"; do
    grep -qF "$block" "$DOC" || { echo "block not documented: $block"; return 1; }
  done
}

@test "the convention names all four driver states" {
  for state in ok none unavailable incompatible; do
    grep -qF "\`$state\`" "$DOC" || { echo "state not documented: $state"; return 1; }
  done
}

@test "the convention names no real MCP server" {
  # dispatch-vocabulary.test.bats scans conventions/*.md for the retired tool name
  # already; this catches the two servers that motivated the contract, which that
  # guard does not know about.
  hits="$(grep -ioE 'agent-device|claude-in-mobile|mcp__[a-z_]+' "$DOC" | sort -u | tr '\n' ' ')"
  [ -z "$hits" ] || { echo "the convention names a concrete server: $hits"; return 1; }
}

@test "the fixture driver uses only vocabulary the convention declares" {
  fixture="$ROOT/tests/fixtures/fixture-driver/skills/manifest/SKILL.md"
  [ -f "$fixture" ] || { echo "no fixture manifest at $fixture"; return 1; }
  # Every token of every capabilities block, against the list this file owns.
  bad=""
  while IFS= read -r tok; do
    [ -n "$tok" ] || continue
    grep -qw "$tok" <<<"$ALL_CAPS" || bad="$bad $tok"
  done < <(awk '/^## Capabilities:/{c=1;next} /^## /{c=0} c' "$fixture" | tr -s ' \t' '\n')
  [ -z "$bad" ] || { echo "fixture names capabilities outside the vocabulary:$bad"; return 1; }
}

@test "the fixture driver names no real MCP server" {
  fixture="$ROOT/tests/fixtures/fixture-driver/skills/manifest/SKILL.md"
  hits="$(grep -ioE 'agent-device|claude-in-mobile|mcp__[a-z_]+' "$fixture" | sort -u | tr '\n' ' ')"
  [ -z "$hits" ] || { echo "the fixture names a concrete server: $hits"; return 1; }
}

@test "every workflow with a driving stage points at the driver contract" {
  # Four profiles have a Validation stage that may drive; each has to say what a
  # non-working driver means, and none may say it in its own words — that is how
  # four paragraphs drift into four different rules.
  for wf in feature bug refactor test; do
    f="$ROOT/skills/workflow-$wf/SKILL.md"
    grep -q 'driver-contract' "$f" || { echo "workflow-$wf does not reference the driver contract"; return 1; }
    grep -q 'driver_status' "$f" || { echo "workflow-$wf does not name driver_status"; return 1; }
  done
}

@test "no workflow names an individual driver state" {
  # The states live in the convention and in the validator's digest. A workflow
  # spelling them out is a fifth copy that no test binds to the other four.
  for wf in feature bug refactor test; do
    f="$ROOT/skills/workflow-$wf/SKILL.md"
    hits="$(grep -oE '\bdriver_status: (ok|none|unavailable|incompatible)\b' "$f" | sort -u | tr '\n' ' ')"
    [ -z "$hits" ] || { echo "workflow-$wf spells out a state: $hits"; return 1; }
  done
}

@test "every profile script with a driving Validation stage points at the driver contract" {
  # Method A (the workflow script) carries the prose that actually reaches the validator agent
  # on a scripted run. Method B naming the four causes and Method A staying on the old two-cause
  # story is a silent split: lint-workflows.sh only checks structural parity, and this is a text
  # difference that structural parity cannot see.
  for wf in feature bug refactor test; do
    f="$ROOT/workflows/profile-$wf.js"
    grep -q 'driver-contract' "$f" || { echo "profile-$wf.js does not reference the driver contract"; return 1; }
    grep -q 'driver_status' "$f" || { echo "profile-$wf.js does not name driver_status"; return 1; }
  done
}

@test "every driving surface scopes cause two to a platform inside the driver contract" {
  # No platform declares a `## Driver` block yet, so "no driver resolving at all" is true
  # everywhere: without this clause the release stops driving on every installed project.
  # Method A carries it; Method B points at the driver contract, which holds the claim.
  for wf in feature bug refactor test; do
    f="$ROOT/workflows/profile-$wf.js"
    grep -qE 'declares no .?## Driver.? block' "$f" \
      || { echo "$f: no clause exempting a platform that declares no ## Driver block"; return 1; }
  done
}

@test "every driving profile's VALIDATION schema declares driver_status" {
  # additionalProperties: false — a field the prose asks for and the schema omits is
  # rejected on the scripted path, so the four-way distinction never leaves the agent.
  for wf in feature bug refactor test; do
    f="$ROOT/workflows/profile-$wf.js"
    schema="$(awk '/^const VALIDATION = \{/,/^\}$/' "$f")"
    grep -q 'driver_status' <<<"$schema" \
      || { echo "profile-$wf.js: VALIDATION has no driver_status property"; return 1; }
    for state in ok none unavailable incompatible; do
      grep -qF "'$state'" <<<"$schema" \
        || { echo "profile-$wf.js: the driver_status enum omits $state"; return 1; }
    done
  done
}

@test "every driving profile pushes driver_status into the stage report" {
  # Returned and then dropped is the same as never returned, which is how manual_checks
  # earned its own push.
  for wf in feature bug refactor test; do
    f="$ROOT/workflows/profile-$wf.js"
    grep -q 'result.notes.push(`driver_status' "$f" \
      || { echo "profile-$wf.js: driver_status never reaches result.notes"; return 1; }
  done
}

# The eight drivable surfaces. Written out here rather than parsed from the
# convention: a test that reads its subject cannot catch the subject losing a line.
ALL_SURFACES="ios-simulator ios-device
android-emulator android-device
macos windows linux
browser"

@test "the convention declares exactly the eight surfaces" {
  block="$(sed -n '/^<!-- surfaces:start -->$/,/^<!-- surfaces:end -->$/p' "$DOC")"
  [ -n "$block" ] || { echo "no surfaces block in the convention"; return 1; }
  missing=""
  for s in $ALL_SURFACES; do
    grep -qF "\`$s\`" <<<"$block" || missing="$missing $s"
  done
  [ -z "$missing" ] || { echo "surfaces the convention does not name:$missing"; return 1; }
  n="$(grep -oE '`[a-z][a-z0-9-]*`' <<<"$block" | sort -u | wc -l | tr -d ' ')"
  [ "$n" -eq 8 ] || { echo "surfaces block holds $n names, expected 8"; return 1; }
}

@test "the convention's surfaces and the driver lint's SURFACES are the same set" {
  # Third copy of a list, bound the way the capability vocabulary already is: the
  # lint hardcodes rather than parsing its own specification, so only a test that
  # reads both sides catches them drifting.
  conv="$(sed -n '/^<!-- surfaces:start -->$/,/^<!-- surfaces:end -->$/p' "$DOC" \
       | grep -oE '`[a-z][a-z0-9-]*`' | tr -d '`' | sort -u)"
  lint="$(sed -n '/^SURFACES = set("""$/,/^"""\.split())$/p' "$LINT" \
       | sed '1d;$d' | tr -s ' \t\n' '\n' | grep -v '^$' | sort -u)"
  only_conv="$(comm -23 <(echo "$conv") <(echo "$lint") | tr '\n' ' ')"
  only_lint="$(comm -13 <(echo "$conv") <(echo "$lint") | tr '\n' ' ')"
  if [ -n "$only_conv" ] || [ -n "$only_lint" ]; then
    echo "in the convention but not the lint's SURFACES: ${only_conv:-none}"
    echo "in the lint's SURFACES but not the convention: ${only_lint:-none}"
    return 1
  fi
}

@test "the platform lint's surface list matches the convention" {
  # Third copy. Same reasoning as the driver lint's: hardcoded on purpose, bound by test.
  PLINT="$ROOT/scripts/lint-manifest.sh"
  conv="$(sed -n '/^<!-- surfaces:start -->$/,/^<!-- surfaces:end -->$/p' "$DOC" \
       | grep -oE '`[a-z][a-z0-9-]*`' | tr -d '`' | sort -u)"
  plint="$(sed -n '/^SURFACES="/,/"$/p' "$PLINT" | sed '1d;$d' | tr -s ' \t\n' '\n' \
       | grep -v '^$' | sort -u)"
  only_conv="$(comm -23 <(echo "$conv") <(echo "$plint") | tr '\n' ' ')"
  only_plint="$(comm -13 <(echo "$conv") <(echo "$plint") | tr '\n' ' ')"
  if [ -n "$only_conv" ] || [ -n "$only_plint" ]; then
    echo "in the convention but not lint-manifest.sh: ${only_conv:-none}"
    echo "in lint-manifest.sh but not the convention: ${only_plint:-none}"
    return 1
  fi
}

@test "the states table defines unavailable by surface, not by server" {
  # The whole point of broadening it: a server that is connected but lacks the module
  # for this run's surface used to fall into `ok` and fail mid-scenario.
  row="$(grep -E '^\| `unavailable` \|' "$DOC")"
  [ -n "$row" ] || { echo "no unavailable row in the states table"; return 1; }
  grep -q 'surface' <<<"$row" \
    || { echo "the unavailable row still speaks only of the server: $row"; return 1; }
}

@test "the convention says the table is a ceiling" {
  # Extract only the Capabilities section from its heading to the next ### section.
  # The rule is: runtime answers may narrow but may never widen.
  section="$(awk '/^## .*Capabilities:/{flag=1} /^### /{if(flag) exit} flag' "$DOC")"
  grep -q 'may narrow' <<<"$section" \
    || { echo "the Capabilities section does not state that runtime may narrow"; return 1; }
  grep -q 'may never widen' <<<"$section" \
    || { echo "the Capabilities section does not state that runtime may never widen"; return 1; }
}

@test "no profile script still describes the third cause as a server-only condition" {
  # Task 4 broadened the verdict; the briefs that tell the validator what it means have to
  # say the same thing as the reference, or they disagree.
  bad=""
  for f in "$ROOT"/workflows/profile-{feature,bug,refactor,test}.js; do
    grep -q 'whose server is not connected in this session' "$f" \
      && bad="$bad ${f#"$ROOT/"}"
  done
  [ -z "$bad" ] || { echo "still on the old wording:$bad"; return 1; }
}

@test "all four profile scripts describe the third cause by surface" {
  # Not a bare 'surface' grep: that word already occurs in profile-feature.js before any edit,
  # so it would pass reverted. This pins the exact cause-3 phrasing instead.
  bad=""
  for f in "$ROOT"/workflows/profile-{feature,bug,refactor,test}.js; do
    grep -qF "cannot be reached for this run's surface" "$f" || bad="$bad ${f#"$ROOT/"}"
  done
  [ -z "$bad" ] || { echo "no cause-3 surface wording in:$bad"; return 1; }
}

@test "all four profile scripts name all three causes of unreachable" {
  # Scoped to the cause-3/4 clause itself, not the whole file: a bare grep for
  # "surface" or "not connected" over the whole paragraph would pass on
  # unrelated sentences nearby. The convention (driver-contract.md:214-219)
  # gives three causes; this pins that the aside names all three, not two.
  bad=""
  for f in "$ROOT"/workflows/profile-{feature,bug,refactor,test}.js; do
    clause="$(grep -o "a driver that cannot be reached for this run's surface[^.]*\." "$f")"
    missing=""
    grep -qF 'server not connected' <<<"$clause" || missing="$missing server"
    grep -qF 'module for that surface not installed' <<<"$clause" || missing="$missing module"
    grep -qF 'surface absent from this machine' <<<"$clause" || missing="$missing absent-surface"
    [ -z "$missing" ] || bad="$bad ${f#"$ROOT/"}(missing:$missing)"
  done
  [ -z "$bad" ] || { echo "cause-3/4 clause missing a cause in:$bad"; return 1; }
}

@test "all four profile scripts gloss driver_status with the same three conditions" {
  # The three causes of unreachable are pinned above; the gloss that introduces the whole
  # vocabulary was not, and it was reworded twice in one release. Anchored to
  # `driver_status` and matched as a literal phrase, so no stray word can satisfy it.
  bad=""
  for f in "$ROOT"/workflows/profile-{feature,bug,refactor,test}.js; do
    grep -qE 'driver_status.? — no driver, one that cannot be reached, or a mismatched one' "$f" \
      || bad="$bad ${f#"$ROOT/"}"
  done
  [ -z "$bad" ] || { echo "driver_status gloss missing or reworded in:$bad"; return 1; }
}

@test "every reference copy of the core dependency names the current core floor" {
  # Nothing pinned this floor and all three copies sat a release behind: a driver copied
  # from them loaded on a core whose lint rejected its own grammar, and the user was told
  # the MCP server was not connected. Equality, so forgetting to raise it fails here.
  core="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' \
          "$ROOT/.claude-plugin/plugin.json")"
  want=">=$core <$(( ${core%%.*} + 1 ))"
  bad=""
  for f in "$ROOT/tests/fixtures/fixture-driver/.claude-plugin/plugin.json" \
           "$ROOT/conventions/driver-contract.md" \
           "$ROOT/docs/building-a-driver.md"; do
    got="$(grep -oE '"name": "spine-toolkit", "version": "[^"]*"' "$f" \
           | sed 's/.*"version": "//; s/"$//' | sort -u | tr '\n' ' ')"
    got="${got% }"
    [ "$got" = "$want" ] || bad="$bad ${f#"$ROOT/"}:[${got:-none}]"
  done
  [ -z "$bad" ] || {
    echo "expected '$want', found:$bad"
    echo "raise all three in the same commit as the version: apart, one of the two commits is red"
    return 1
  }
}

@test "the convention and the how-to describe the Daemons block" {
  grep -q '^## `## Daemons`' "$DOC" || { echo "the convention has no ## Daemons section"; return 1; }
  grep -qF '## Daemons' "$ROOT/docs/building-a-driver.md" || { echo "the how-to does not mention ## Daemons"; return 1; }
}

@test "the Daemons block has two rows, process and ends, in every copy" {
  sect="$(awk '/^## `## Daemons`/{f=1;next} f&&/^## `/{exit} f' "$DOC")"
  [ "$(grep -oE '^\| `[a-z]+ =' <<<"$sect" | sort -u | tr -d '|`= ' | tr '\n' ' ')" = 'ends process ' ] || { echo "$sect"; return 1; }
  for f in "$DOC" "$ROOT/docs/building-a-driver.md" "$ROOT/tests/fixtures/fixture-driver/skills/manifest/SKILL.md"; do
    ! grep -nE '^status = |`status`' "$f" || { echo "$f still has the status row"; return 1; }
  done
}

@test "the convention's first Daemons example is the fixture's block" {
  conv="$(awk '/^```/ && !inside {buf=""; inside=1; next} /^```$/ && inside {inside=0; if (buf ~ /^## Daemons\n/) {printf "%s", buf; exit} next} inside {buf = buf $0 "\n"}' "$DOC")"
  fix="$(awk '/^## Daemons$/{f=1} f && /^## / && !/^## Daemons$/{exit} f' "$ROOT/tests/fixtures/fixture-driver/skills/manifest/SKILL.md")"
  [ -n "$conv" ] || { echo "no ## Daemons example in the convention"; return 1; }
  [ "$(printf '%s' "$conv")" = "$(printf '%s' "$fix")" ] || {
    echo "the convention's example differs from the fixture's block:"; diff <(printf '%s\n' "$conv") <(printf '%s\n' "$fix"); return 1; }
}

@test "the contract describes the server a driver ships" {
  grep -q '^## The server$' "$DOC"
  grep -qF '.mcp.json' "$DOC"
  grep -qF 'exact version' "$DOC"
  grep -qF 'plugin_<plugin>_<key>' "$DOC"
  grep -qF 'both servers run' "$DOC"
  ! grep -q '/Volumes/' "$DOC"
}

@test "the conformance section names the .mcp.json checks" {
  sed -n '/^## Conformance$/,$p' "$DOC" | grep -qF '.mcp.json'
}

@test "the contract says when Claude Code suppresses a plugin's server" {
  grep -qF 'same command and arguments' "$DOC"
}

@test "the contract passes variables by name through env_vars only" {
  ! grep -qF 'env` with `${VAR:-default}' "$DOC"
  grep -qF 'never in `env`' "$DOC"
}
