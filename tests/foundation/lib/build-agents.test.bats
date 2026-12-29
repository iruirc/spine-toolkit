#!/usr/bin/env bats
# changed: always
# A platform's validators are built: scripts/build-agents.sh puts the shared fragments, core's and the
# platform's own, into the platform's sources and writes its agents/. These tests run a copy of the
# script in a small core of its own ($C) on a small platform ($R).

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  R="$BATS_TEST_TMPDIR/repo"; S="$R/agents-src/validators"
  C="$BATS_TEST_TMPDIR/core"; F="$C/agents-src/validators/shared"
  mkdir -p "$R/agents" "$S/shared" "$C/scripts" "$F"
  cp "$ROOT/scripts/build-agents.sh" "$C/scripts/"
  printf 'top\n<!-- include: rule\napp: the server\nnote: \n-->\nend\n' >"$S/one.md"
  printf '<!-- include: rule\napp: a: `b`\nnote:  (ui)\n-->\n<!-- include: plain -->\n' >"$S/two.md"
  printf 'Run {{app}}{{note}}, then stop {{app}}.\n' >"$S/shared/rule.md"
  printf 'same\n\n' >"$S/shared/plain.md"
}

B() { run "$C/scripts/build-agents.sh" "$R" "$@"; }

# Exit 2 with the text in the output and nothing written, in both modes.
broken() {   # <text>
  B
  [ "$status" -eq 2 ] || { echo "status $status: $output"; return 1; }
  [[ "$output" == *"$1"* ]] || { echo "no '$1' in: $output"; return 1; }
  [ -z "$(ls "$R/agents")" ] || { echo "something was written"; return 1; }
  B --check
  [ "$status" -eq 2 ] || { echo "--check: status $status: $output"; return 1; }
}

@test "a source is built with its fragments, with and without slots" {
  B
  [ "$status" -eq 0 ]
  printf 'top\nRun the server, then stop the server.\nend\n' | cmp - "$R/agents/one.md"
  printf 'Run a: `b` (ui), then stop a: `b`.\nsame\n\n' | cmp - "$R/agents/two.md"
}

@test "only the files that differ are written" {
  B
  echo edit >>"$R/agents/one.md"
  B
  [ "$status" -eq 0 ]
  [ "$output" = $'built agents/one.md\nbuilt 1 of 2' ]
  B
  [ "$output" = "built 0 of 2" ]
}

@test "--check names an edited built file and leaves it alone" {
  B
  B --check
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  echo edit >>"$R/agents/one.md"
  B --check
  [ "$status" -eq 1 ]
  [ "$output" = "agents/one.md: differs from its source — run scripts/build-agents.sh" ]
  [ "$(tail -1 "$R/agents/one.md")" = edit ]
}

@test "--check names a deleted built file and the build restores it" {
  B
  rm "$R/agents/two.md"
  B --check
  [ "$status" -eq 1 ]
  [ "$output" = "agents/two.md: is missing — run scripts/build-agents.sh" ]
  [ ! -e "$R/agents/two.md" ]
  B
  [ -f "$R/agents/two.md" ]
}

@test "a slot value is taken literally" {
  printf '%s\n' '<!-- include: rule' 'app: \1 \n & \\ \g<0>' 'note: ' '-->' >"$S/one.md"
  B
  [ "$status" -eq 0 ]
  [ "$(cat "$R/agents/one.md")" = 'Run \1 \n & \\ \g<0>, then stop \1 \n & \\ \g<0>.' ]
}

@test "an empty value needs no space after the colon, which an editor may strip" {
  printf '<!-- include: rule\napp: x\nnote:\n-->\n' >"$S/one.md"
  B
  [ "$status" -eq 0 ]
  [ "$(cat "$R/agents/one.md")" = "Run x, then stop x." ]
}

@test "the script works on the platform it is given, wherever it is run from" {
  cd /
  B
  [ "$status" -eq 0 ]
  [ -f "$R/agents/one.md" ]
}

@test "one run names the errors of every source" {
  echo '<!-- include: nope -->' >>"$S/one.md"
  echo '<!-- include: nope -->' >>"$S/two.md"
  broken "one.md: no fragment 'nope'"
  broken "two.md: no fragment 'nope'"
}

@test "no sources is an error" {
  rm "$S"/*.md
  broken "no sources"
}

@test "a slot with no value is an error" {
  printf '<!-- include: rule\nnote: \n-->\n' >"$S/one.md"
  broken "one.md: slot 'app' has no value"
}

@test "a value for no slot is an error" {
  printf '<!-- include: rule\napp: x\nnote: \nextra: x\n-->\n' >"$S/one.md"
  broken "one.md: 'extra' is not a slot of 'rule'"
}

@test "a slot given twice is an error" {
  printf '<!-- include: rule\napp: x\nnote: \napp: y\n-->\n' >"$S/one.md"
  broken "one.md: 'app' is given twice"
}

@test "an include that is not closed is an error" {
  printf '<!-- include: rule\napp: x\nnote: \n' >"$S/one.md"
  broken "one.md: include is not closed"
}

@test "an include not closed before the next one is named, not the lines after it" {
  printf '<!-- include: rule\napp: x\nnote: \n<!-- include: rule\napp: y\nnote: \n-->\n' >"$S/one.md"
  broken "one.md: include is not closed, line 1"
  [ "$(grep -c 'one.md' <<<"$output")" -eq 1 ] || { echo "$output"; return 1; }
}

@test "a misspelled or indented include does not reach the agent as text" {
  for line in '<!--include: plain -->' '  <!-- include: plain -->'; do
    printf '%s\n' "$line" >"$S/one.md"
    broken "one.md: an include is left in the text"
  done
  printf 'top\n' >"$S/one.md"
  echo '  <!-- include: plain -->' >>"$S/shared/rule.md"
  broken "two.md: an include is left in the text"
}

@test "an include that cannot be read is an error" {
  printf '<!-- include rule -->\n' >"$S/one.md"
  broken "one.md: unreadable include"
  printf '<!-- include: Rule -->\n' >"$S/one.md"
  broken "one.md: unreadable include"
  printf '<!-- include: rule\napp x\nnote: \n-->\n' >"$S/one.md"
  broken "one.md: unreadable include"
}

@test "a fragment no source includes is an error" {
  echo x >"$S/shared/lost.md"
  broken "shared/lost.md: is included nowhere"
}

@test "a slot left in the text is an error" {
  echo 'the {{app}}' >>"$S/one.md"
  broken "one.md: {{ left in the text"
  printf '<!-- include: rule\napp: {{x\nnote: \n-->\n' >"$S/one.md"
  broken "one.md: {{ left in the text"
}

@test "a fragment with no final newline is an error" {
  printf 'same' >"$S/shared/plain.md"
  broken "shared/plain.md: no newline at the end"
}

@test "a wrong command line prints the usage" {
  usage="usage: build-agents.sh <platform root> [--check]"
  for args in "" "--check" "$R --nope" "$R --check --check"; do
    # shellcheck disable=SC2086
    run "$C/scripts/build-agents.sh" $args
    [ "$status" -eq 2 ] || { echo "'$args': status $status"; return 1; }
    [ "$output" = "$usage" ] || { echo "'$args': $output"; return 1; }
  done
}

@test "a root that is not a folder is named" {
  run "$C/scripts/build-agents.sh" "$BATS_TEST_TMPDIR/nowhere"
  [ "$status" -eq 2 ]
  [ "$output" = "build-agents: $BATS_TEST_TMPDIR/nowhere: not a folder" ] || { echo "$output"; return 1; }
}

@test "a root given relative to the current folder works" {
  cd "$BATS_TEST_TMPDIR"
  run "$C/scripts/build-agents.sh" repo
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -f "$R/agents/one.md" ]
}

@test "a file that cannot be read is named, with no traceback" {
  printf 'bad \377\n' >"$S/shared/plain.md"
  mkdir "$F/folder.md"
  printf 'bad \377\n' >"$S/two.md"
  broken "agents-src/validators/shared/plain.md: not UTF-8"
  broken "$F/folder.md: cannot be read"
  broken "agents-src/validators/two.md: not UTF-8"
  [ "$(wc -l <<<"$output")" -eq 3 ] || { echo "$output"; return 1; }
}

@test "a built file that is not UTF-8 differs from its source and is written anew" {
  B
  printf 'bad \377\n' >"$R/agents/one.md"
  B --check
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  B
  [ "$output" = $'built agents/one.md\nbuilt 1 of 2' ] || { echo "$output"; return 1; }
}

@test "a missing fragment is reported with the core folder it was looked for in" {
  printf '<!-- include: nope -->\n' >"$S/one.md"
  broken "one.md: no fragment 'nope' here or in $F"
}

# --- core's fragments ------------------------------------------------------

core_rule() { printf 'Use {{tool}}.\n' >"$F/core-rule.md"; }

# A platform fragment that includes core's and passes a slot of its own through.
wrap() {   # <the value one.md gives>
  core_rule
  printf '<!-- include: core-rule\ntool: {{name}} build\n-->\nEnd {{name}}.\n' >"$S/shared/wrap.md"
  printf '%s\n' 'top' '<!-- include: wrap' "name: $1" '-->' >"$S/one.md"
}

@test "a source includes a fragment of core" {
  core_rule
  printf '<!-- include: core-rule\ntool: x\n-->\n' >"$S/one.md"
  B
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(cat "$R/agents/one.md")" = "Use x." ]
}

@test "a platform fragment includes core's and passes its own slot through, literally" {
  wrap '\1 &'
  B
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  printf '%s\n' 'top' 'Use \1 & build.' 'End \1 &.' | cmp - "$R/agents/one.md"
}

@test "a value from a source is not filled a second time" {
  printf '<!-- include: rule\napp: {{note}}\nnote: x\n-->\n' >"$S/one.md"
  broken "one.md: {{ left in the text"
  wrap '{{tool}}'
  broken "one.md: {{ left in the text"
}

@test "a slot of a wrapping fragment with no value is an error" {
  wrap x
  printf '<!-- include: wrap -->\n' >"$S/one.md"
  broken "one.md: slot 'name' has no value"
}

@test "an error in a wrapping fragment's include names that fragment, once" {
  wrap x
  printf '<!-- include: wrap\nname: y\n-->\n' >>"$S/two.md"
  printf '<!-- include: core-rule -->\nEnd {{name}}.\n' >"$S/shared/wrap.md"
  broken "shared/wrap.md: slot 'tool' has no value"
  [ "$(grep -c "slot 'tool'" <<<"$output")" -eq 1 ] || { echo "$output"; return 1; }
}

@test "one fragment name in core and in the platform is an error" {
  printf 'other\n' >"$F/plain.md"
  broken "shared/plain.md: 'plain' is in core too"
}

@test "an include inside a core fragment is an error, named by its path in core" {
  printf '<!-- include: other -->\n' >"$F/core-rule.md"
  printf 'x\n' >"$F/other.md"
  broken "$C/agents-src/validators/shared/core-rule.md: include inside a core fragment"
}

@test "a platform fragment cannot include a platform fragment" {
  echo '<!-- include: plain -->' >>"$S/shared/rule.md"
  broken "shared/rule.md: 'plain' is a platform fragment"
}

@test "a core fragment with no final newline is named by its path in core" {
  printf 'same' >"$F/core-rule.md"
  broken "$C/agents-src/validators/shared/core-rule.md: no newline at the end"
}

@test "a misspelled slot or include in a core fragment is named by its path in core" {
  for line in 'Use {{Tool}}.' 'Use {{ tool }}.' '  <!-- include: other -->' '<!--include: other -->'; do
    printf '%s\n' "$line" >"$F/core-rule.md"
    broken "$C/agents-src/validators/shared/core-rule.md: " || { echo "for: $line"; return 1; }
  done
}

@test "core's own fragments are whole" {
  rm -r "$S/shared" "$S/two.md"
  printf '<!-- include: output-language -->\n' >"$S/one.md"
  run "$ROOT/scripts/build-agents.sh" "$R"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "a core fragment this platform does not use is not an error" {
  core_rule
  B
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "a core fragment used only by a platform fragment nobody includes leaves that fragment named" {
  wrap x
  printf 'top\n' >"$S/one.md"
  broken "shared/wrap.md: is included nowhere"
}

@test "a platform without fragments of its own builds" {
  core_rule
  rm -r "$S/shared" "$S/two.md"
  printf '<!-- include: core-rule\ntool: x\n-->\n' >"$S/one.md"
  B
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(cat "$R/agents/one.md")" = "Use x." ]
}

@test "core's own fragments name no platform tool" {
  D="$ROOT/agents-src/validators/shared"
  [ "$(ls "$D"/*.md | wc -l)" -ge 1 ]
  if grep -rnE 'Xcode|xcodebuild|test_sim|build_sim|[Ss]imulator|Swift|[Gg]radle|Maven|\badb\b|JUnit|[Ee]mulator|Kotlin' "$D"; then
    echo "a platform's word in a fragment every platform gets"; return 1
  fi
}
