#!/usr/bin/env bats
# lint-driver-manifest.sh validates a driver manifest against the driver contract:
# required blocks, one well-formed namespace, targets and capability blocks that
# cover each other exactly, capabilities inside the vocabulary, and an object-form
# dependency on core. The reference fixture is the only manifest core's own suite
# runs this against — a real driver runs it from its own suite.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  LINT="$ROOT/scripts/lint-driver-manifest.sh"
  TMP="$(mktemp -d)"
  cp -R "$ROOT/tests/fixtures/fixture-driver" "$TMP/d"
  M="$TMP/d/skills/manifest/SKILL.md"
}

teardown() { rm -rf "$TMP"; }

@test "passes on the fixture driver" {
  run "$LINT" "$TMP/d"
  [ "$status" -eq 0 ]
  [[ "$output" == *"driver manifest OK"* ]] || false
}

@test "accepts hold, the finger kept at one point" {
  grep -qx 'tap type swipe gesture drag hold key' "$M" || { echo "the fixture declares no hold"; return 1; }
  run "$LINT" "$TMP/d"
  [ "$status" -eq 0 ]
}

@test "exits 2 without an argument" {
  run "$LINT"
  [ "$status" -eq 2 ]
}

@test "fails when the manifest is missing" {
  rm -f "$M"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"no manifest skill"* ]] || false
}

@test "fails when the Driver block is missing" {
  sed -i.bak '/^## Driver$/d' "$M" && rm -f "$M.bak"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Driver"* ]] || false
}

@test "fails when namespace is absent" {
  sed -i.bak '/^namespace[[:space:]]*=/d' "$M" && rm -f "$M.bak"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"namespace"* ]] || false
}

@test "fails when namespace is declared twice" {
  awk '{ print } /^namespace/{ print "namespace = second" }' "$M" > "$M.new" && mv "$M.new" "$M"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"namespace"* ]] || false
}

@test "fails when namespace is malformed" {
  sed -i.bak 's/^namespace = neutral/namespace = 9Neutral!/' "$M" && rm -f "$M.bak"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"malformed"* ]] || false
}

@test "prose inside a block is not read as a row" {
  # The fixture's ## Targets prose wraps onto a line that starts with a lowercase word.
  # An unanchored parser reports it as a malformed row, and the lint then rejects the
  # very manifest it is the copy of.
  grep -q '^what the device has in hardware' "$M" \
    || { echo "the fixture's wrapped prose line moved; this test guards nothing now"; return 1; }
  run "$LINT" "$TMP/d"
  [ "$status" -eq 0 ]
}

@test "fails when a capabilities block names an undeclared target" {
  sed -i.bak 's/^## Capabilities: android-device$/## Capabilities: gamma-tv/' "$M" && rm -f "$M.bak"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"gamma-tv"* ]] || false
}

@test "fails when a declared target has no capabilities block" {
  # The target row stays; its block is what goes. A target that declares nothing
  # is indistinguishable at runtime from one that supports nothing.
  awk '/^## Capabilities: android-device$/{skip=1} /^## Procedure$/{skip=0} !skip' "$M" > "$M.new" && mv "$M.new" "$M"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"android-device"* ]] || false
}

@test "fails when a capability is outside the vocabulary" {
  sed -i.bak 's/^launch stop install reset_state$/launch stop install teleport/' "$M" && rm -f "$M.bak"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"teleport"* ]] || false
}

@test "fails when a target is declared twice" {
  awk '{ print } /^android-device$/{ print "android-device" }' "$M" > "$M.new" && mv "$M.new" "$M"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"android-device"* ]] || false
}

@test "accepts a namespace list" {
  # The fixture ships a list; this asserts the grammar rather than the fixture.
  sed -i.bak 's/^namespace = .*/namespace = alpha, beta, gamma/' "$M" && rm -f "$M.bak"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 0 ]
}

@test "fails when a namespace list repeats a name" {
  sed -i.bak 's/^namespace = .*/namespace = alpha, alpha/' "$M" && rm -f "$M.bak"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"alpha"* ]] || false
}

@test "fails when a namespace list has an empty element" {
  sed -i.bak 's/^namespace = .*/namespace = alpha, , beta/' "$M" && rm -f "$M.bak"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"empty element"* ]] || false
}

@test "fails when a target is not a known surface" {
  sed -i.bak 's/^android-emulator$/toaster/' "$M" && rm -f "$M.bak"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"outside the surface vocabulary: toaster"* ]] || false
}

@test "fails when a target row carries a right-hand side" {
  # The old grammar was `target = ecosystem`. A manifest written against it must be
  # rejected loudly rather than half-read, or its author debugs a silent mismatch.
  sed -i.bak 's/^android-emulator$/android-emulator = fixture/' "$M" && rm -f "$M.bak"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"retired 'target = ecosystem'"* ]] || false
}

@test "fails when the core dependency uses the string form" {
  python3 - "$TMP/d/.claude-plugin/plugin.json" <<'PY'
import json, sys
p = sys.argv[1]
d = json.load(open(p))
d["dependencies"] = ["spine-toolkit"]
json.dump(d, open(p, "w"), indent=2)
PY
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"dependenc"* ]] || false
}

@test "fails when plugin.json has no name" {
  python3 - "$TMP/d/.claude-plugin/plugin.json" <<'PY'
import json, sys
p = sys.argv[1]
d = json.load(open(p))
del d["name"]
json.dump(d, open(p, "w"), indent=2)
PY
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"name"* ]] || false
}

# A driver may ship its MCP server as .mcp.json (multi-llm milestone 4). Its keys must be
# reachable through namespace: the key itself (Codex, a client config) and its Claude Code
# plugin form plugin_<plugin>_<key>; and the published package it runs carries an exact version.

mcp() { # mcp <key> <package-spec> [bare]
  if [ "${3:-}" = bare ]; then
    printf '{"%s": {"command": "npx", "args": ["-y", "%s"]}}\n' "$1" "$2" > "$TMP/d/.mcp.json"
  else
    printf '{"mcpServers": {"%s": {"command": "npx", "args": ["-y", "%s"]}}}\n' "$1" "$2" > "$TMP/d/.mcp.json"
  fi
}
add_plugin_form() {
  sed -i.bak 's/^namespace = neutral, neutral-devices$/namespace = neutral, plugin_fixture-driver_neutral, neutral-devices/' "$M" && rm -f "$M.bak"
}

@test "passes when .mcp.json keys and their plugin form are in namespace" {
  mcp neutral pkg@1.2.3; add_plugin_form
  run "$LINT" "$TMP/d"
  [ "$status" -eq 0 ]
}

@test "passes on a scoped package with a prerelease version" {
  mcp neutral @scope/pkg@1.2.3-rc.1; add_plugin_form
  run "$LINT" "$TMP/d"
  [ "$status" -eq 0 ]
}

@test "fails when a .mcp.json key is not in namespace" {
  mcp other pkg@1.2.3; add_plugin_form
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"'other' is not in namespace"* ]] || false
}

@test "fails when the plugin form of a key is not in namespace" {
  mcp neutral pkg@1.2.3
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"plugin_fixture-driver_neutral"* ]] || false
}

@test "reads a bare server map" {
  mcp other pkg@1.2.3 bare; add_plugin_form
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"'other'"* ]] || false
}

@test "fails on a caret range" {
  mcp neutral 'pkg@^1.2.3'; add_plugin_form
  run "$LINT" "$TMP/d"; [ "$status" -eq 1 ]; [[ "$output" == *"exact version"* ]]
}

@test "fails on a tilde range" {
  mcp neutral 'pkg@~1.2.3'; add_plugin_form
  run "$LINT" "$TMP/d"; [ "$status" -eq 1 ]; [[ "$output" == *"exact version"* ]]
}

@test "fails on a major-only version" {
  mcp neutral pkg@1; add_plugin_form
  run "$LINT" "$TMP/d"; [ "$status" -eq 1 ]; [[ "$output" == *"exact version"* ]]
}

@test "fails on latest" {
  mcp neutral pkg@latest; add_plugin_form
  run "$LINT" "$TMP/d"; [ "$status" -eq 1 ]; [[ "$output" == *"exact version"* ]]
}

@test "fails on a bare package name" {
  mcp neutral pkg; add_plugin_form
  run "$LINT" "$TMP/d"; [ "$status" -eq 1 ]; [[ "$output" == *"exact version"* ]]
}

@test "fails on a bare scoped package name" {
  mcp neutral @scope/pkg; add_plugin_form
  run "$LINT" "$TMP/d"; [ "$status" -eq 1 ]; [[ "$output" == *"exact version"* ]]
}

@test "does not check the version of a command other than npx" {
  printf '{"mcpServers": {"neutral": {"command": "neutral-server", "args": ["mcp"]}}}\n' > "$TMP/d/.mcp.json"; add_plugin_form
  run "$LINT" "$TMP/d"
  [ "$status" -eq 0 ]
}

@test "fails on unreadable .mcp.json" {
  printf '{' > "$TMP/d/.mcp.json"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *".mcp.json"* ]] || false
}

@test "fails on a \${…} reference in env (Codex passes it literally)" {
  printf '{"mcpServers": {"neutral": {"command": "npx", "args": ["-y", "pkg@1.2.3"], "env": {"X": "${X:-}"}, "env_vars": ["X"]}}}\n' > "$TMP/d/.mcp.json"; add_plugin_form
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"env_vars"* ]] || false
}

# The resolver reads the first prefix in namespace as the server key (conventions/driver-contract.md,
# "The key is the first prefix in namespace"); a key listed later is found by nothing that reads it.
@test "fails when the first namespace prefix is not a .mcp.json key" {
  mcp neutral pkg@1.2.3
  sed -i.bak 's/^namespace = neutral, neutral-devices$/namespace = plugin_fixture-driver_neutral, neutral, neutral-devices/' "$M" && rm -f "$M.bak"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"namespace must start with a .mcp.json server key"* ]] || { echo "$output"; false; }
}

# ## Daemons — the optional block that declares the processes a server keeps between calls.
# A manifest without it stays valid; the rules below hold when it is there.

daemons_block() { # daemons_block <row>... — replace the fixture's block with the given rows
  local f="$M.new"
  awk '/^## Daemons$/{skip=1; next} /^## /{skip=0} !skip' "$M" > "$f"
  { printf '## Daemons\n\n'; printf '%s\n' "$@"; printf '\n'; } > "$M.block"
  awk -v blk="$M.block" '/^## Procedure$/{ while ((getline l < blk) > 0) print l } { print }' "$f" > "$M"
  rm -f "$f" "$M.block"
}

@test "the fixture declares the Daemons block" {
  grep -qx 'process = neutral-devices/dist/daemon.js' "$M" || { echo "the fixture lost its process row"; return 1; }
  grep -qx 'ends = session' "$M" || { echo "the fixture lost its ends row"; return 1; }
  grep -qx 'status = neutral-devices status' "$M" || { echo "the fixture lost its status row"; return 1; }
}

@test "passes when the manifest has no Daemons block" {
  awk '/^## Daemons$/{skip=1; next} /^## /{skip=0} !skip' "$M" > "$M.new" && mv "$M.new" "$M"
  ! grep -q '^## Daemons' "$M"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 0 ]
}

@test "passes on ends = kill without status" {
  daemons_block 'process = neutral-devices/dist/daemon.js' 'ends = kill'
  run "$LINT" "$TMP/d"
  [ "$status" -eq 0 ]
}

@test "passes on several process rows" {
  daemons_block 'process = neutral-devices/dist/daemon.js' 'process = -scheme NeutralRunner' 'ends = kill'
  run "$LINT" "$TMP/d"
  [ "$status" -eq 0 ]
}

@test "allows prose lines in the Daemons block" {
  daemons_block 'Processes the server keeps between calls.' 'process = neutral-devices/dist/daemon.js' 'ends = kill'
  run "$LINT" "$TMP/d"
  [ "$status" -eq 0 ]
}

@test "fails on a process pattern shorter than 12 characters" {
  daemons_block 'process = node' 'ends = kill'
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"process pattern shorter than 12 characters"* ]] || { echo "$output"; false; }
}

@test "accepts a process pattern of exactly 12 characters" {
  daemons_block 'process = abcdefghijkl' 'ends = kill'
  run "$LINT" "$TMP/d"
  [ "$status" -eq 0 ]
}

@test "fails when the Daemons block lists no process" {
  daemons_block 'ends = kill'
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"## Daemons lists no process"* ]] || { echo "$output"; false; }
}

@test "fails when the Daemons block has no ends row" {
  daemons_block 'process = neutral-devices/dist/daemon.js'
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"expected exactly one 'ends =' row in ## Daemons"* ]] || { echo "$output"; false; }
}

@test "fails when the Daemons block has two ends rows" {
  daemons_block 'process = neutral-devices/dist/daemon.js' 'ends = kill' 'ends = kill'
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"expected exactly one 'ends =' row in ## Daemons"* ]] || { echo "$output"; false; }
}

@test "fails on an ends value outside session and kill" {
  daemons_block 'process = neutral-devices/dist/daemon.js' 'ends = stop'
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"ends outside session, kill: stop"* ]] || { echo "$output"; false; }
}

@test "fails on status with ends = kill" {
  daemons_block 'process = neutral-devices/dist/daemon.js' 'ends = kill' 'status = neutral-devices status'
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"status is read only with ends = session"* ]] || { echo "$output"; false; }
}

@test "fails on two status rows" {
  daemons_block 'process = neutral-devices/dist/daemon.js' 'ends = session' 'status = neutral-devices status' 'status = neutral-devices list'
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"## Daemons lists two status rows"* ]] || { echo "$output"; false; }
}

@test "fails on an unknown row in the Daemons block" {
  daemons_block 'process = neutral-devices/dist/daemon.js' 'ends = kill' 'stops = never'
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"unknown row in ## Daemons: stops"* ]] || { echo "$output"; false; }
}

@test "fails on two Daemons blocks" {
  printf '\n## Daemons\n\nprocess = neutral-devices/dist/daemon.js\nends = kill\n' >> "$M"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"two ## Daemons blocks"* ]] || { echo "$output"; false; }
}

@test "fails when status runs another version of the package than .mcp.json pins" {
  mcp neutral-devices neutral-devices@1.2.3
  sed -i.bak 's/^namespace = neutral, neutral-devices$/namespace = neutral-devices, plugin_fixture-driver_neutral-devices/' "$M" && rm -f "$M.bak"
  daemons_block 'process = neutral-devices/dist/daemon.js' 'ends = session' 'status = npx -y neutral-devices@1.2.4 status'
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"status runs neutral-devices@1.2.4, .mcp.json pins neutral-devices@1.2.3"* ]] || { echo "$output"; false; }
}

@test "passes when status and .mcp.json name the same version" {
  mcp neutral-devices neutral-devices@1.2.3
  sed -i.bak 's/^namespace = neutral, neutral-devices$/namespace = neutral-devices, plugin_fixture-driver_neutral-devices/' "$M" && rm -f "$M.bak"
  daemons_block 'process = neutral-devices/dist/daemon.js' 'ends = session' 'status = npx -y neutral-devices@1.2.3 status'
  run "$LINT" "$TMP/d"
  [ "$status" -eq 0 ]
}

@test "does not compare a status that does not start with npx" {
  mcp neutral-devices neutral-devices@1.2.3
  sed -i.bak 's/^namespace = neutral, neutral-devices$/namespace = neutral-devices, plugin_fixture-driver_neutral-devices/' "$M" && rm -f "$M.bak"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 0 ]
}

@test "fails when status runs an npx package with no version against a pinned .mcp.json" {
  mcp neutral-devices neutral-devices@1.2.3
  sed -i.bak 's/^namespace = neutral, neutral-devices$/namespace = neutral-devices, plugin_fixture-driver_neutral-devices/' "$M" && rm -f "$M.bak"
  daemons_block 'process = neutral-devices/dist/daemon.js' 'ends = session' 'status = npx -y neutral-devices status'
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"status runs neutral-devices, .mcp.json pins neutral-devices@1.2.3"* ]] || { echo "$output"; false; }
}

@test "passes an npx status when the plugin ships no .mcp.json" {
  [ ! -e "$TMP/d/.mcp.json" ]
  daemons_block 'process = neutral-devices/dist/daemon.js' 'ends = session' 'status = npx -y neutral-devices@1.2.4 status'
  run "$LINT" "$TMP/d"
  [ "$status" -eq 0 ]
}

@test "reads only the first Daemons block, whatever the second one holds" {
  printf '\n## Daemons\n\nprocess = another-process-text\nends = kill\nstatus = x\n' >> "$M"
  run "$LINT" "$TMP/d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"two ## Daemons blocks"* ]] || { echo "$output"; false; }
  [[ "$output" != *"status is read only"* && "$output" != *"two status rows"* && "$output" != *"expected exactly one 'ends =' row"* ]] || { echo "$output"; false; }
}
