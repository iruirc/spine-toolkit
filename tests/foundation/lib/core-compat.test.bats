#!/usr/bin/env bats
# A session whose core is older than its platform needs: scripts/lib/core_compat.py reads the
# platform's spine-toolkit range, resolve-settings.sh puts the verdict into json and open, and the
# orchestrator stops on it at step 5.7.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
}

# py <code>: runs the code with scripts/lib on the path and core_compat's names imported.
py() {
  python3 -c "
import sys
sys.dont_write_bytecode = True
sys.path.insert(0, '$ROOT/scripts/lib')
from core_compat import parse_version, in_range
$1"
}

@test "a version inside >=2.44.0 <3 is in range" {
  run py "print(in_range('2.44.0', '>=2.44.0 <3'), in_range('2.45.1', '>=2.44.0 <3'))"
  [ "$output" = "True True" ] || { echo "$output"; return 1; }
}

@test "a version on either side of >=2.44.0 <3 is out of range" {
  run py "print(in_range('2.43.9', '>=2.44.0 <3'), in_range('3.0.0', '>=2.44.0 <3'))"
  [ "$output" = "False False" ] || { echo "$output"; return 1; }
}

@test "a short version is padded with zeros" {
  run py "print(parse_version('3'), in_range('2.44', '>=2.44.0'))"
  [ "$output" = "(3, 0, 0) True" ] || { echo "$output"; return 1; }
}

@test "= > <= match exactly what they say" {
  run py "print(in_range('2.44.0', '=2.44.0'), in_range('2.44.0', '>2.44.0'), in_range('2.44.0', '<=2.44.0'))"
  [ "$output" = "True False True" ] || { echo "$output"; return 1; }
}

@test "a range or version it cannot read is None, never False" {
  run py "print(in_range('2.44.0', '^2.44.0'), in_range('2.44.0', ''), in_range('2.44.0-rc1', '>=2'), in_range('2.44.0', '>=2.44.0 || <1'))"
  [ "$output" = "None None None None" ] || { echo "$output"; return 1; }
}

# ── core_compat in resolve-settings.sh json ──────────────────────────────────────────────────

# project <platform line>: a project whose config names the platform, and a task in it.
project() {
  PROJ="$BATS_TEST_TMPDIR/proj"
  TASK="$PROJ/Tasks/ACTIVE/042-a-task"
  mkdir -p "$TASK"
  printf '# SPINE.md\n\n## Platform\n\n%s\n' "$1" >"$PROJ/SPINE.md"
  printf '[TASK_TYPE] = [BUG]\n' >"$TASK/Task.md"
}

# platform_dir <name> <range|-> : an installed copy of a platform; - leaves the dependency out.
platform_dir() {
  local dir="$BATS_TEST_TMPDIR/cache/$1-$RANDOM"
  mkdir -p "$dir/.claude-plugin"
  python3 -c '
import json, sys
d = {"name": sys.argv[1], "version": "1.0.0"}
if sys.argv[2] != "-":
    d["dependencies"] = [{"name": "spine-toolkit", "version": sys.argv[2]}]
json.dump(d, open(sys.argv[3], "w"))' "$1" "$2" "$dir/.claude-plugin/plugin.json"
  echo "$dir"
}

# registry <json of plugins>: writes the registry in the shape of the real file.
registry() {
  REG="$BATS_TEST_TMPDIR/registry.json"
  printf '{"version": 2, "plugins": %s}\n' "$1" >"$REG"
}

# user_entry <installPath> <version>
user_entry() { printf '[{"scope": "user", "installPath": "%s", "version": "%s"}]' "$1" "$2"; }

compat() {
  SPINE_PLUGIN_REGISTRY="$REG" "$ROOT/scripts/resolve-settings.sh" json "$TASK" "$@" \
    | python3 -c 'import json,sys; c=json.load(sys.stdin)["core_compat"]; print(c["status"], c["core"], c["installed_core"], c["platform_version"], c["requires"])'
}

core_v() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$ROOT/.claude-plugin/plugin.json"; }

@test "a platform whose range takes the session's core is ok" {
  project fixture-platform
  p="$(platform_dir fixture-platform '>=1.0.0 <100')"
  registry "{\"fixture-platform@m\": $(user_entry "$p" 1.0.0), \"spine-toolkit@m\": $(user_entry /x "$(core_v)")}"
  run compat
  [ "$output" = "ok $(core_v) $(core_v) 1.0.0 >=1.0.0 <100" ] || { echo "$output"; return 1; }
}

@test "a session core older than the installed one but in range is lag" {
  project fixture-platform
  p="$(platform_dir fixture-platform '>=1.0.0 <100')"
  registry "{\"fixture-platform@m\": $(user_entry "$p" 1.0.0), \"spine-toolkit@m\": $(user_entry /x 99.0.0)}"
  run compat
  [ "${output%% *}" = lag ] || { echo "$output"; return 1; }
}

@test "a session core newer than the installed one is ok" {
  project fixture-platform
  p="$(platform_dir fixture-platform '>=0.0.1 <100')"
  registry "{\"fixture-platform@m\": $(user_entry "$p" 1.0.0), \"spine-toolkit@m\": $(user_entry /x 0.0.1)}"
  run compat
  [ "${output%% *}" = ok ] || { echo "$output"; return 1; }
}

@test "a session core outside the platform's range is incompatible" {
  project fixture-platform
  p="$(platform_dir fixture-platform '>=99.0.0 <100')"
  registry "{\"fixture-platform@m\": $(user_entry "$p" 1.0.0), \"spine-toolkit@m\": $(user_entry /x 99.0.0)}"
  run compat
  [ "${output%% *}" = incompatible ] || { echo "$output"; return 1; }
}

@test "an installed core the registry does not hold leaves an in-range core ok" {
  project fixture-platform
  p="$(platform_dir fixture-platform '>=1.0.0 <100')"
  registry "{\"fixture-platform@m\": $(user_entry "$p" 1.0.0)}"
  run compat
  [ "$output" = "ok $(core_v)  1.0.0 >=1.0.0 <100" ] || { echo "$output"; return 1; }
}

@test "what cannot be read is unknown" {
  project fixture-platform
  good="$(platform_dir fixture-platform '>=1.0.0 <100')"
  expect_unknown() {  # <why> [json args...]
    local why="$1"; shift
    out="$(compat "$@")" || { echo "$why: json failed"; return 1; }
    [ "${out%% *}" = unknown ] || { echo "$why: $out"; return 1; }
  }
  REG="$BATS_TEST_TMPDIR/none.json"; expect_unknown 'no registry file'
  registry 'not json'; printf 'not json' >"$REG"; expect_unknown 'registry not JSON'
  registry "{\"other@m\": $(user_entry "$good" 1.0.0)}"; expect_unknown 'no platform key'
  registry '{"fixture-platform@m": [{"scope": "user", "version": "1.0.0"}]}'; expect_unknown 'no installPath'
  registry "{\"fixture-platform@m\": $(user_entry "$BATS_TEST_TMPDIR/nowhere" 1.0.0)}"; expect_unknown 'no plugin.json'
  p="$(platform_dir fixture-platform -)"
  registry "{\"fixture-platform@m\": $(user_entry "$p" 1.0.0)}"; expect_unknown 'no spine-toolkit dependency'
  p="$(platform_dir fixture-platform '^2.0.0')"
  registry "{\"fixture-platform@m\": $(user_entry "$p" 1.0.0)}"; expect_unknown 'unreadable range'
  registry "{\"fixture-platform@m\": $(user_entry "$good" 1.0.0)}"; expect_unknown 'codex' --runtime codex-cli
  registry "{\"fixture-platform@m\": $(user_entry "$good" 1.0.0), \"fixture-platform@n\": $(user_entry "$good" 1.0.0)}"
  expect_unknown 'two marketplaces'
  registry "{\"fixture-platform@m\": $(user_entry "$good" 1.0.0)}"
  printf '# SPINE.md\n\n## Platform\n\n' >"$PROJ/SPINE.md"; expect_unknown 'empty ## Platform'
}

@test "a project-scoped entry beats the user one" {
  project fixture-platform
  far="$(platform_dir fixture-platform '>=99.0.0')"
  near="$(platform_dir fixture-platform '>=1.0.0 <100')"
  registry "{\"fixture-platform@m\": [{\"scope\": \"user\", \"installPath\": \"$far\", \"version\": \"1.0.0\"}, {\"scope\": \"local\", \"projectPath\": \"$PROJ\", \"installPath\": \"$near\", \"version\": \"1.0.0\"}]}"
  run compat
  [ "${output%% *}" = ok ] || { echo "$output"; return 1; }
}

# ── the lag line of the opening block ────────────────────────────────────────────────────────

body_of() { awk -v k="## $2" '$0==k{p=1;next} /^## /{p=0} p&&NF' "$ROOT/skills/orchestrator/locales/$1.md"; }

opening() { SPINE_PLUGIN_REGISTRY="$REG" "$ROOT/scripts/resolve-settings.sh" open "$TASK" --method A --range Plan:Validation; }

@test "open names a lagging core in one line" {
  project fixture-platform
  p="$(platform_dir fixture-platform '>=1.0.0 <100')"
  registry "{\"fixture-platform@m\": $(user_entry "$p" 1.0.0), \"spine-toolkit@m\": $(user_entry /x 99.0.0)}"
  run opening
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  line="$(body_of en open_core_lag | sed -e "s/{core}/$(core_v)/" -e 's/{installed}/99.0.0/' \
    -e 's/{platform}/fixture-platform/' -e 's/{platform_version}/1.0.0/')"
  [ -n "$line" ] && grep -qxF "$line" <<<"$output" || { echo "no lag line: $output"; return 1; }
}

@test "open says nothing about versions when the core is ok or unknown" {
  project fixture-platform
  p="$(platform_dir fixture-platform '>=1.0.0 <100')"
  registry "{\"fixture-platform@m\": $(user_entry "$p" 1.0.0), \"spine-toolkit@m\": $(user_entry /x "$(core_v)")}"
  run opening
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  ! grep -qF '(installed' <<<"$output" || { echo "ok printed a line: $output"; return 1; }
  REG="$BATS_TEST_TMPDIR/none.json"
  run opening
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  ! grep -qF '(installed' <<<"$output" || { echo "unknown printed a line: $output"; return 1; }
}

@test "the lag line is in both locales" {
  [ -n "$(body_of en open_core_lag)" ] && [ -n "$(body_of ru open_core_lag)" ]
}

# ── the stop at step 5.7 ─────────────────────────────────────────────────────────────────────

@test "step 5.7 stops on an incompatible core with its own key" {
  step="$(awk '/^5\.7\. /{p=1} /^6\. /{p=0} p' "$ROOT/skills/orchestrator/SKILL.md")"
  [ -n "$step" ] || { echo "no step 5.7"; return 1; }
  for s in core_compat.status incompatible error_core_older_than_platform; do
    grep -qF "$s" <<<"$step" || { echo "step 5.7 does not name $s"; return 1; }
  done
}

@test "the stop is in both locales with every placeholder" {
  for lang in en ru; do
    body="$(body_of "$lang" error_core_older_than_platform)"
    for ph in '{platform}' '{platform_version}' '{requires}' '{core}'; do
      grep -qF "$ph" <<<"$body" || { echo "$lang lacks $ph: $body"; return 1; }
    done
  done
}

# ── what a malformed registry or config folder must not do ───────────────────────────────────

@test "a registry entry whose projectPath is not a string is unknown, not a traceback" {
  project fixture-platform
  p="$(platform_dir fixture-platform '>=1.0.0 <100')"
  registry "{\"fixture-platform@m\": [{\"scope\": \"local\", \"projectPath\": 5, \"installPath\": \"$p\", \"version\": \"1.0.0\"}]}"
  run --separate-stderr compat
  [ "$status" -eq 0 ] || { echo "$stderr"; return 1; }
  [ "${output%% *}" = unknown ] || { echo "$output"; return 1; }
}

@test "a core plugin.json that is not an object is unknown, not a traceback" {
  core="$BATS_TEST_TMPDIR/core"; mkdir -p "$core/.claude-plugin"; echo '[1]' >"$core/.claude-plugin/plugin.json"
  run py "from core_compat import core_compat; print(core_compat('$core', 'fixture-platform', '', 'claude-code', '/nowhere')['status'])"
  [ "$output" = unknown ] || { echo "$output"; return 1; }
}

@test "the registry is read from CLAUDE_CONFIG_DIR when it is set" {
  project fixture-platform
  p="$(platform_dir fixture-platform '>=99.0.0 <100')"
  mkdir -p "$BATS_TEST_TMPDIR/cfg/plugins"
  printf '{"version": 2, "plugins": {"fixture-platform@m": %s}}\n' "$(user_entry "$p" 1.0.0)" >"$BATS_TEST_TMPDIR/cfg/plugins/installed_plugins.json"
  run env -u SPINE_PLUGIN_REGISTRY CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/cfg" "$ROOT/scripts/resolve-settings.sh" json "$TASK"
  [ "$(python3 -c 'import json,sys; print(json.load(sys.stdin)["core_compat"]["status"])' <<<"$output")" = incompatible ] \
    || { echo "$output"; return 1; }
}

# ── the deferred minors of the review ────────────────────────────────────────────────────────

# contract <plugin_root>: an Outbound Contract for the task, as hooks/opening-block hands it over.
contract() {
  python3 -c 'import json,sys; print(json.dumps({"task_id":"042","task_dir":sys.argv[1],"profile":"bug","start_stage":"Reproduce","end_stage":None,"stage_scope":"forward","lang":"en","progress":"normal","method_reason":"","directives":[],"decisions":[],"run_settings":{},"plugin_root":sys.argv[2]}))' "$TASK" "$1" >"$BATS_TEST_TMPDIR/c.json"
}

@test "open --contract measures the core the contract's plugin_root names, not its own" {
  project fixture-platform
  old="$BATS_TEST_TMPDIR/oldcore"; mkdir -p "$old/.claude-plugin"; echo '{"name": "spine-toolkit", "version": "0.0.1"}' >"$old/.claude-plugin/plugin.json"
  p="$(platform_dir fixture-platform '>=0.0.1 <100')"
  registry "{\"fixture-platform@m\": $(user_entry "$p" 1.0.0), \"spine-toolkit@m\": $(user_entry /x "$(core_v)")}"
  contract "$old"
  run env SPINE_PLUGIN_REGISTRY="$REG" "$ROOT/scripts/resolve-settings.sh" open --contract "$BATS_TEST_TMPDIR/c.json" --method A
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  grep -qF "core 0.0.1 (installed $(core_v))" <<<"$output" || { echo "no lag line for the contract's core: $output"; return 1; }
  contract relative/core
  run env SPINE_PLUGIN_REGISTRY="$REG" "$ROOT/scripts/resolve-settings.sh" open --contract "$BATS_TEST_TMPDIR/c.json" --method A
  ! grep -qF '(installed' <<<"$output" || { echo "a relative plugin_root was taken: $output"; return 1; }
}

@test "the nearest projectPath at or above the config folder wins, and a sibling one is ignored" {
  project fixture-platform
  far="$(platform_dir fixture-platform '>=99.0.0')"
  near="$(platform_dir fixture-platform '>=1.0.0 <100')"
  mkdir -p "$BATS_TEST_TMPDIR/sibling"
  registry "{\"fixture-platform@m\": [{\"scope\": \"user\", \"installPath\": \"$far\", \"version\": \"1.0.0\"}, {\"scope\": \"local\", \"projectPath\": \"$BATS_TEST_TMPDIR\", \"installPath\": \"$near\", \"version\": \"1.0.0\"}, {\"scope\": \"local\", \"projectPath\": \"/\", \"installPath\": \"$far\", \"version\": \"1.0.0\"}]}"
  run compat
  [ "${output%% *}" = ok ] || { echo "the nearest ancestor did not win: $output"; return 1; }
  registry "{\"fixture-platform@m\": [{\"scope\": \"user\", \"installPath\": \"$far\", \"version\": \"1.0.0\"}, {\"scope\": \"local\", \"projectPath\": \"$BATS_TEST_TMPDIR/sibling\", \"installPath\": \"$near\", \"version\": \"1.0.0\"}]}"
  run compat
  [ "${output%% *}" = incompatible ] || { echo "a sibling projectPath was taken: $output"; return 1; }
}

@test "an incompatible core with no installed core names the range, not a question mark" {
  project fixture-platform
  p="$(platform_dir fixture-platform '>=99.0.0 <100')"
  registry "{\"fixture-platform@m\": $(user_entry "$p" 1.0.0)}"
  run opening
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  line="$(body_of en open_core_incompatible | sed -e "s/{core}/$(core_v)/" -e 's/{platform}/fixture-platform/' \
    -e 's/{platform_version}/1.0.0/' -e 's/{requires}/>=99.0.0 <100/')"
  [ -n "$line" ] && grep -qxF "$line" <<<"$output" || { echo "no incompatible line: $output"; return 1; }
  ! grep -qF '?' <<<"$output" || { echo "$output"; return 1; }
  [ -n "$(body_of ru open_core_incompatible)" ]
}

# ── stale_core: a core older than the installed one ──────────────────────────────────────────

# stale <core version|-> : writes the core's plugin.json (- writes none) and prints stale_core
# for it against $REG.
stale() {
  local core="$BATS_TEST_TMPDIR/core"
  mkdir -p "$core/.claude-plugin" "$BATS_TEST_TMPDIR/proj"
  rm -f "$core/.claude-plugin/plugin.json"
  [ "$1" = - ] || printf '{"name": "spine-toolkit", "version": "%s"}\n' "$1" >"$core/.claude-plugin/plugin.json"
  py "
from core_compat import stale_core
print(stale_core('$core', '$BATS_TEST_TMPDIR/proj', '$REG'))"
}

@test "stale_core names an older core with the installed version and path" {
  registry "{\"spine-toolkit@m\": $(user_entry /inst 2.64.0)}"
  run stale 2.55.0
  [ "$output" = "('2.55.0', '2.64.0', '/inst')" ] || { echo "$output"; return 1; }
}

@test "stale_core is None for an equal or a newer core" {
  registry "{\"spine-toolkit@m\": $(user_entry /inst 2.64.0)}"
  run stale 2.64.0
  [ "$output" = None ] || { echo "equal: $output"; return 1; }
  run stale 2.65.0
  [ "$output" = None ] || { echo "newer: $output"; return 1; }
}

@test "stale_core is None for what it cannot read" {
  REG="$BATS_TEST_TMPDIR/none.json"
  run --separate-stderr stale 2.55.0
  [ "$output" = None ] && [ -z "$stderr" ] || { echo "no registry: $output $stderr"; return 1; }
  registry x; printf '{not json' >"$REG"
  run --separate-stderr stale 2.55.0
  [ "$output" = None ] && [ -z "$stderr" ] || { echo "bad json: $output $stderr"; return 1; }
  registry "{\"other@m\": $(user_entry /inst 2.64.0)}"
  run --separate-stderr stale 2.55.0
  [ "$output" = None ] && [ -z "$stderr" ] || { echo "no entry: $output $stderr"; return 1; }
  registry "{\"spine-toolkit@m\": $(user_entry /inst 2.64.0)}"
  run --separate-stderr stale -
  [ "$output" = None ] && [ -z "$stderr" ] || { echo "no plugin.json: $output $stderr"; return 1; }
  registry "{\"spine-toolkit@m\": $(user_entry /inst 2.64.1)}"
  run --separate-stderr stale 2.64.0-dev
  [ "$output" = None ] && [ -z "$stderr" ] || { echo "unparsable: $output $stderr"; return 1; }
}

@test "stale_core takes the project entry over the user one" {
  registry "{\"spine-toolkit@m\": [{\"scope\": \"user\", \"installPath\": \"/old\", \"version\": \"2.50.0\"}, {\"scope\": \"local\", \"projectPath\": \"$BATS_TEST_TMPDIR/proj\", \"installPath\": \"/inst\", \"version\": \"2.64.0\"}]}"
  run stale 2.55.0
  [ "$output" = "('2.55.0', '2.64.0', '/inst')" ] || { echo "$output"; return 1; }
}
