#!/usr/bin/env bats
# changed: sweep skills workflows conventions templates commands docs runtimes
# The task root is written as the placeholder <tasks_root>, defined once in conventions/task-settings.md.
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
hits = []
for path in sys.stdin.read().split("\n"):
    if not path:
        continue
    try:
        text = open(path, encoding="utf-8").read()
    except (UnicodeDecodeError, OSError):
        continue
    for n, line in enumerate(text.splitlines(), 1):
        if pat.search(line):
            hits.append("%s:%d" % (path, n))
print("\n".join(hits))
sys.exit(1 if hits else 0)
' <<<"$files"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "the <tasks_root> placeholder is defined in the task-settings convention" {
  grep -qF '`<tasks_root>` is the task root' "$ROOT/conventions/task-settings.md"
}

@test "no <Tasks> placeholder is left" {
  cd "$ROOT"
  run grep -rlF '<Tasks>' skills conventions commands docs templates workflows workflow-src runtimes README.md AGENTS.md \
    --exclude-dir=migrations
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
}
