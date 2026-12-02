#!/usr/bin/env bats
# changed: sweep skills workflows conventions templates commands docs runtimes
# The task root is written as the placeholder <Tasks>, defined once in conventions/task-settings.md.
# A bare Tasks/ path in a text sends an agent to <project>/Tasks even when the project configures
# another root, so the texts are held to the placeholder.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
}

@test "bare Tasks/ paths are gone from the texts" {
  cd "$ROOT"
  files="$(find skills conventions commands docs templates workflows workflow-src runtimes -type f ! -path 'docs/migrations/*')"
  files="$files"$'\n'"README.md"$'\n'"AGENTS.md"
  run python3 -c '
import re, sys
sys.dont_write_bytecode = True
pat = re.compile(r"(?<![<\w-])Tasks/")
# The legacy spelling a fed_by pattern keeps matching is named on purpose.
legacy = re.compile(r"Tasks/(<status>/<slug>|\*/)")
hits = []
for path in sys.stdin.read().split("\n"):
    if not path:
        continue
    try:
        text = open(path, encoding="utf-8").read()
    except (UnicodeDecodeError, OSError):
        continue
    for n, line in enumerate(text.splitlines(), 1):
        if pat.search(legacy.sub("", line)):
            hits.append("%s:%d" % (path, n))
print("\n".join(hits))
sys.exit(1 if hits else 0)
' <<<"$files"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "the <Tasks> placeholder is defined in the task-settings convention" {
  grep -qF '`<Tasks>` is the task root' "$ROOT/conventions/task-settings.md"
}
