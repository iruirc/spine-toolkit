#!/usr/bin/env bats
# A blocked estimation gate holds Execute until the owner answers every pending_user row of
# `### Estimation conditions` in Plan.md (conventions/estimation-gate.md). The orchestrator asks row
# by row and writes each answer into its row; scripts/estimation-conditions.sh is the one reader and
# writer of that table, so an answer lands in its own row and nowhere else.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  S="$ROOT/scripts/estimation-conditions.sh"
  P="$BATS_TEST_TMPDIR/Plan.md"
  cat >"$P" <<'MD'
# Plan

## Estimation

### Estimate maturity
Conditional

### Estimation conditions
| Condition | Owner | Status | Evidence / next action |
|---|---|---|---|
| Backend contract frozen | Backend | pending_user | Ask user before Execute |
| Fixtures overlap by `d` | Owner | accepted | owner, 2026-12-01: fine |
| Payload size known | Product | deferred | moved to task 12 |
| Offline sync decided | Product | resolved | Research.md, u1 |

## Phases
- 1. Do it
MD
}

# setin <evidence> <row> <status>: set with the evidence on stdin, as the orchestrator sends it.
setin() { printf '%s' "$1" | "$S" set "$P" "$2" "$3"; }

# One field of every row, one line each: $1 is a python expression over `r`.
field() { python3 -c 'import json,sys; [print(eval(sys.argv[1])) for r in json.load(sys.stdin)]' "$1"; }

@test "list prints every row with its cells, rows counted from 1" {
  run --separate-stderr "$S" list "$P"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$(field 'len([1])' <<<"$output" | wc -l | tr -d ' ')" = 4 ] || { echo "$output"; return 1; }
  [ "$(field '"%d|%s|%s|%s|%s" % (r["row"], r["condition"], r["owner"], r["status"], r["evidence"])' <<<"$output" | head -1)" \
    = "1|Backend contract frozen|Backend|pending_user|Ask user before Execute" ] || { echo "$output"; return 1; }
  [ "$(field 'r["status"]' <<<"$output" | tr '\n' ' ')" = "pending_user accepted deferred resolved " ] || { echo "$output"; return 1; }
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}

@test "list skips a row with a missing cell and names its line on stderr" {
  python3 - "$P" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
s = s.replace("| Payload size known | Product | deferred | moved to task 12 |", "| Payload size known | Product | deferred |")
open(p, "w").write(s)
PY
  run --separate-stderr "$S" list "$P"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$(field 'r["row"]' <<<"$output" | tr '\n' ' ')" = "1 2 4 " ] || { echo "$output"; return 1; }
  grep -qE "^estimation-conditions: .*Plan\.md:13: " <<<"$stderr" || { echo "$stderr"; return 1; }
}

@test "a pipe inside backticks does not split a cell" {
  python3 - "$P" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
s = s.replace("| Backend contract frozen |", "| `a | b` frozen |")
open(p, "w").write(s)
PY
  run --separate-stderr "$S" list "$P"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$(field 'r["condition"]' <<<"$output" | head -1)" = '`a | b` frozen' ] || { echo "$output"; return 1; }
  [ "$(field 'r["owner"]' <<<"$output" | head -1)" = 'Backend' ] || { echo "$output"; return 1; }
}

@test "list exits 2 when there is no table, and on a missing file" {
  printf '# Plan\n\n## Estimation\nCommittable\n' >"$P"
  run "$S" list "$P"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  run "$S" list "$BATS_TEST_TMPDIR/none.md"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  run "$S"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
}

@test "set rewrites one row and leaves every other byte" {
  cp "$P" "$BATS_TEST_TMPDIR/before.md"
  run setin 'owner, 2026-12-16: fine' 1 accepted
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  run diff "$BATS_TEST_TMPDIR/before.md" "$P"
  [ "$(grep -c '^[<>]' <<<"$output")" = 2 ] || { echo "$output"; return 1; }
  grep -qxF '| Backend contract frozen | Backend | accepted | owner, 2026-12-16: fine |' "$P" || { cat "$P"; return 1; }
}

@test "set keeps CRLF line ends and a missing final newline" {
  python3 - "$P" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read().rstrip("\n")
open(p, "w", newline="").write(s.replace("\n", "\r\n"))
PY
  cp "$P" "$BATS_TEST_TMPDIR/before.md"
  run setin 'owner, 2026-12-16: done' 4 resolved
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  python3 - "$BATS_TEST_TMPDIR/before.md" "$P" <<'PY'
import sys
a = open(sys.argv[1], "rb").read().split(b"\r\n"); b = open(sys.argv[2], "rb").read().split(b"\r\n")
assert len(a) == len(b), (len(a), len(b))
diff = [i for i in range(len(a)) if a[i] != b[i]]
assert len(diff) == 1, diff
assert b[diff[0]] == b"| Offline sync decided | Product | resolved | owner, 2026-12-16: done |", b[diff[0]]
assert not open(sys.argv[2], "rb").read().endswith(b"\n")
PY
}

@test "set refuses a bad status and a row out of range with exit 1, file unchanged" {
  cp "$P" "$BATS_TEST_TMPDIR/before.md"
  run setin 'x' 1 pending_user
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  run setin 'x' 5 accepted
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  run setin 'x' 0 accepted
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  cmp -s "$BATS_TEST_TMPDIR/before.md" "$P" || { diff "$BATS_TEST_TMPDIR/before.md" "$P"; return 1; }
}

@test "a pipe in the evidence is escaped so the row keeps four cells" {
  run setin 'owner, 2026-12-16: a | b' 1 resolved
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  run --separate-stderr "$S" list "$P"
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
  [ "$(field 'r["evidence"]' <<<"$output" | head -1)" = 'owner, 2026-12-16: a \| b' ] || { echo "$output"; return 1; }
}

@test "set reads the evidence from stdin, so backticks and dollars reach the row verbatim" {
  printf '%s' 'owner, 2026-12-16: keep `d` and $(whoami) "as is"' | "$S" set "$P" 1 resolved
  grep -qxF '| Backend contract frozen | Backend | resolved | owner, 2026-12-16: keep `d` and $(whoami) "as is" |' "$P" || { cat "$P"; return 1; }
}

@test "set with the evidence as an argument is a usage error" {
  run "$S" set "$P" 1 accepted "owner: fine"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
}

@test "a heading inside a code fence is an example, not the table" {
  python3 - "$P" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
example = "```markdown\n### Estimation conditions\n| Condition | Owner | Status | Evidence / next action |\n|---|---|---|---|\n| Example | Backend | pending_user | Ask |\n```\n\n"
open(p, "w").write(s.replace("## Estimation\n", "## Estimation\n\n" + example, 1))
PY
  run --separate-stderr "$S" list "$P"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$(field 'r["condition"]' <<<"$output" | head -1)" = 'Backend contract frozen' ] || { echo "$output"; return 1; }
  run setin 'owner, 2026-12-17: ok' 1 accepted
  grep -qxF '| Example | Backend | pending_user | Ask |' "$P" || { echo "the example was rewritten"; return 1; }
}

@test "a heading with words after it and prose before the table still finds the table" {
  python3 - "$P" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
s = s.replace("### Estimation conditions\n", "### Estimation conditions (blocking)\n\nEach row holds Execute.\n\n", 1)
open(p, "w").write(s)
PY
  run --separate-stderr "$S" list "$P"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$(field 'r["row"]' <<<"$output" | tr '\n' ' ')" = "1 2 3 4 " ] || { echo "$output"; return 1; }
}

@test "a table without its separator row is no table" {
  python3 - "$P" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
open(p, "w").write(s.replace("|---|---|---|---|\n", "", 1))
PY
  run "$S" list "$P"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
}

@test "a status in another case is read in lower case" {
  sed -i.bak 's/| pending_user |/| Pending_User |/' "$P"
  run --separate-stderr "$S" list "$P"
  [ "$(field 'r["status"]' <<<"$output" | head -1)" = pending_user ] || { echo "$output"; return 1; }
}

@test "a file that is not UTF-8 is exit 2 with a message, not a traceback" {
  printf '### Estimation conditions\n| C | O | S | E |\n|---|---|---|---|\n| \xff | o | pending_user | e |\n' >"$P"
  run --separate-stderr "$S" list "$P"
  [ "$status" -eq 2 ] || { echo "$status $stderr"; return 1; }
  grep -qF 'estimation-conditions:' <<<"$stderr" || { echo "$stderr"; return 1; }
  ! grep -qF 'Traceback' <<<"$stderr" || { echo "$stderr"; return 1; }
}

@test "set writes through a temporary file it then renames, and leaves no temporary file" {
  run setin 'owner, 2026-12-17: ok' 1 accepted
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(ls -A "$BATS_TEST_TMPDIR" | grep -c '^\.Plan\.md\.')" = 0 ] || { ls -A "$BATS_TEST_TMPDIR"; return 1; }
  grep -qF 'os.replace' "$ROOT/scripts/estimation-conditions.sh" "$ROOT/scripts/lib/estimation_conditions.py" \
    || { echo "the write is not a rename"; return 1; }
}
