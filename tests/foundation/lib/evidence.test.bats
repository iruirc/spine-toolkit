#!/usr/bin/env bats
# changed: sweep conventions workflows
# Validators and phases copied whole tool logs into the task folder, and the task folder went into
# git as it was: tokens, cookies and keys a test run printed were committed with it. keep leaves the
# raw log in a raw/ folder git never sees and commits a scrubbed excerpt in its place.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  EV="$ROOT/scripts/evidence.sh"
  FIX="$ROOT/tests/foundation/fixtures/evidence"
  PROJ="$BATS_TEST_TMPDIR/Proj"
  TASK="$PROJ/Tasks/ACTIVE/042"
  mkdir -p "$TASK"
  cp "$FIX/SPINE.md" "$PROJ/SPINE.md"
  printf '# Task\n' >"$TASK/Task.md"
  git -C "$PROJ" init -q -b main
  OUT="$TASK/validation-evidence/t"
}

keep_fixture() {
  run "$EV" keep "$FIX/secrets.log" "$OUT" --name app --match '^Executed ' --match '^JUnit XML:' --match 'error:' "$@"
}

@test "keep strips every secret form and keeps the raw log whole" {
  # The three key lines sit above the tail; a --match of their own brings them into the excerpt.
  keep_fixture --match '"token":|^Authorization: Bearer|^X-Api-Key:'
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  ! grep -n FAKE "$OUT/app.log" || return 1
  cmp "$FIX/secrets.log" "$OUT/raw/app.log"
  grep -q '"token": "\*\*\*"' "$OUT/app.log" || { cat "$OUT/app.log"; return 1; }
  grep -q '^Authorization: Bearer \*\*\*$' "$OUT/app.log" || { cat "$OUT/app.log"; return 1; }
  grep -q '^X-Api-Key: \*\*\*$' "$OUT/app.log" || { cat "$OUT/app.log"; return 1; }
  [[ "$output" =~ ^kept\ validation-evidence/t/app\.log\ redacted=([0-9]+)$ ]] || { echo "$output"; return 1; }
  [ "${BASH_REMATCH[1]}" -ge 17 ] || { echo "$output"; return 1; }
}

@test "every secret form is redacted where it stands, key kept" {
  # The excerpt of the whole log keeps only some of its lines; kept one at a time, each line is its
  # own tail, so every form is seen on its own. A key's body line alone is no key: its block is the
  # private-key test's.
  local i=0
  while IFS= read -r line; do
    i=$((i + 1))
    [[ "$line" != FAKEpem* ]] || continue
    printf '%s\n' "$line" >"$BATS_TEST_TMPDIR/one.log"
    run "$EV" keep "$BATS_TEST_TMPDIR/one.log" "$OUT" --name "l$i" --match .
    [ "$status" -eq 0 ] || { echo "line $i: $output"; return 1; }
    ! grep -q FAKE "$OUT/l$i.log" || { echo "line $i leaks: $(cat "$OUT/l$i.log")"; return 1; }
  done <"$FIX/secrets.log"
  grep -qx 'Authorization: Basic \*\*\*' "$OUT/l15.log"
  grep -qx 'Set-Cookie: \*\*\*' "$OUT/l17.log"
  grep -qx 'fetching https://user:\*\*\*@example.invalid/x' "$OUT/l18.log"
  grep -qx 'GET /cb?access_token=\*\*\*&x=1' "$OUT/l19.log"
  grep -qx 'login with password=\*\*\* user=tester' "$OUT/l13.log"
  grep -qx 'config: {"clientSecret": "\*\*\*"}' "$OUT/l12.log"
  grep -qx 'project \*\*\*' "$OUT/l26.log"
}

@test "the excerpt is the header, the matched lines in order, then the tail" {
  keep_fixture
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  diff <(head -5 "$OUT/app.log") - <<'EOF'
# evidence excerpt v1 — raw: raw/app.log
Executed 12 tests, with 0 failures
JUnit XML: 7 tests, 0 failures, 0 errors, 0 skipped in 2 files
error: build failed at step 3
# tail
EOF
  [ "$(wc -l <"$OUT/app.log")" -eq 25 ]
  diff <(tail -17 "$OUT/app.log") <(tail -17 "$FIX/secrets.log")
}

@test "a private key cut by the tail boundary leaks no line of its body" {
  keep_fixture
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  # BEGIN and the first body line are above the last 20 lines; the other two and END are in them.
  ! grep -q BEGIN "$OUT/app.log"
  ! grep -q pem0017 "$OUT/app.log"
  diff <(sed -n '6,8p' "$OUT/app.log") - <<'EOF'
***
***
-----END PRIVATE KEY-----
EOF
  [ "$(grep -c pem0017 "$OUT/raw/app.log")" -eq 3 ]
}

@test "a private key with no END line is redacted to the end of the log" {
  printf 'a\n-----BEGIN RSA PRIVATE KEY-----\nFAKEpemcut1\nFAKEpemcut2\n' >"$BATS_TEST_TMPDIR/cut.log"
  run "$EV" keep "$BATS_TEST_TMPDIR/cut.log" "$OUT"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  ! grep -q FAKE "$OUT/cut.log" || { cat "$OUT/cut.log"; return 1; }
}

@test "raw is invisible to git" {
  keep_fixture
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  run git -C "$PROJ" status --porcelain --untracked-files=all
  [[ "$output" == *"validation-evidence/t/app.log"* ]] || { echo "$output"; return 1; }
  [[ "$output" != *raw* ]] || { echo "$output"; return 1; }
  [ "$(cat "$OUT/raw/.gitignore")" = '*' ]
  [ "$(wc -l <"$OUT/raw/.gitignore")" -eq 1 ]
}

@test "no --match line still writes the tail and says so" {
  run --separate-stderr "$EV" keep "$FIX/secrets.log" "$OUT" --name app --match '^nothing here'
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$stderr" = "evidence: no line matched --match in $FIX/secrets.log" ] || { echo "$stderr"; return 1; }
  [ "$(sed -n 2p "$OUT/app.log")" = '# tail' ]
  [ "$(wc -l <"$OUT/app.log")" -eq 22 ]
}

@test "a log that is not UTF-8, has CRLF and a very long line is kept" {
  local log="$BATS_TEST_TMPDIR/xcb.log"
  { printf 'Build \xff\xfe started\r\n'
    printf 'x%.0s' $(seq 1 120000)
    printf ' token=FAKElong0001 done\r\n'
    printf 'Executed 3 tests, with 0 failures\r\n'; } >"$log"
  run "$EV" keep "$log" "$OUT" --match '^Executed '
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  cmp "$log" "$OUT/raw/xcb.log"
  ! grep -q FAKE "$OUT/xcb.log"
  grep -q ' token=\*\*\* done' "$OUT/xcb.log"
  LC_ALL=C grep -q $'^Build \xff\xfe started$' "$OUT/xcb.log"
  [ "$(sed -n 5p "$OUT/xcb.log")" = 'Executed 3 tests, with 0 failures' ]
}

@test "an empty log and a short log give an excerpt without duplicates" {
  : >"$BATS_TEST_TMPDIR/empty.log"
  run "$EV" keep "$BATS_TEST_TMPDIR/empty.log" "$OUT" --match .
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  diff "$OUT/empty.log" - <<'EOF'
# evidence excerpt v1 — raw: raw/empty.log
# tail
EOF
  printf 'one\nExecuted 2 tests, with 0 failures\nthree\n' >"$BATS_TEST_TMPDIR/short.log"
  run "$EV" keep "$BATS_TEST_TMPDIR/short.log" "$OUT" --match '^Executed '
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  diff "$OUT/short.log" - <<'EOF'
# evidence excerpt v1 — raw: raw/short.log
# tail
one
Executed 2 tests, with 0 failures
three
EOF
}

@test "keep again with the same name overwrites" {
  keep_fixture
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  printf 'second run\n' >"$BATS_TEST_TMPDIR/again.log"
  run "$EV" keep "$BATS_TEST_TMPDIR/again.log" "$OUT" --name app
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  cmp "$BATS_TEST_TMPDIR/again.log" "$OUT/raw/app.log"
  [ "$(sed -n 3p "$OUT/app.log")" = 'second run' ]
  [ "$(wc -l <"$OUT/app.log")" -eq 3 ]
  [ "$(cat "$OUT/raw/.gitignore")" = '*' ]
}

@test "a log kept from its own raw copy stays whole" {
  mkdir -p "$OUT/raw"
  cp "$FIX/secrets.log" "$OUT/raw/app.log"
  run "$EV" keep "$OUT/raw/app.log" "$OUT"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  cmp "$FIX/secrets.log" "$OUT/raw/app.log"
}

@test "keep outside a task folder is a usage error" {
  mkdir -p "$BATS_TEST_TMPDIR/loose"
  run "$EV" keep "$FIX/secrets.log" "$BATS_TEST_TMPDIR/loose/evidence"
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
  [ ! -e "$BATS_TEST_TMPDIR/loose/evidence" ]
}

@test "an unparsable Redact pattern stops with its line" {
  printf '# Project\n\n## Redact\n\n- `acme_live_\\w+`\n- `([`\n' >"$PROJ/SPINE.md"
  run --separate-stderr "$EV" keep "$FIX/secrets.log" "$OUT" --name app
  [ "$status" -eq 2 ] || { echo "$output $stderr"; return 1; }
  [[ "$stderr" == *"SPINE.md line 6:"*'([`'* ]] || { echo "$stderr"; return 1; }
  [ ! -e "$OUT/app.log" ]
}

sha1_of() {
  { shasum "$1" 2>/dev/null || sha1sum "$1"; } | cut -d' ' -f1
}

# A screenshot taken before any keep ran in its folder found no raw/.gitignore: git saw it, and the
# Done commit took it. raw makes the folder and its .gitignore before the screenshot is saved.
@test "raw creates the folder and its gitignore and prints the path" {
  run --separate-stderr "$EV" raw "$OUT"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ "$output" = "$OUT/raw" ] || { echo "$output"; return 1; }
  [ -d "$OUT/raw" ] && [ "$(cat "$OUT/raw/.gitignore")" = '*' ]
  printf 'png' >"$OUT/raw/shot.png"
  git -C "$PROJ" check-ignore -q "$OUT/raw/shot.png" || { echo "raw/shot.png is not ignored"; return 1; }
  printf 'x\n' >"$OUT/raw/.gitignore"
  run "$EV" raw "$OUT"
  [ "$status" -eq 0 ] && [ "$output" = "$OUT/raw" ] || { echo "$output"; return 1; }
  [ "$(cat "$OUT/raw/.gitignore")" = 'x' ] || { echo "raw rewrote an existing .gitignore"; return 1; }
}

@test "raw outside a task folder is a usage error" {
  mkdir -p "$BATS_TEST_TMPDIR/loose"
  run --separate-stderr "$EV" raw "$BATS_TEST_TMPDIR/loose"
  [ "$status" -eq 2 ] || { echo "$status $output $stderr"; return 1; }
  [[ "$stderr" == *"not inside a task folder"* ]] || { echo "$stderr"; return 1; }
  [ ! -e "$BATS_TEST_TMPDIR/loose/raw" ]
  run "$EV" raw "$TASK"
  [ "$status" -eq 2 ] && [ ! -e "$TASK/raw" ] || { echo "$status $output"; return 1; }
  run "$EV" raw
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  run "$EV" raw "$OUT" extra
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
}

@test "keep-image moves a viewed screenshot out of raw and lists its sha1" {
  mkdir -p "$OUT/raw"
  printf 'png home screen' >"$OUT/raw/home screen.png"
  local sum
  sum="$(sha1_of "$OUT/raw/home screen.png")"
  run "$EV" keep-image "$OUT/raw/home screen.png" "$OUT"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = "kept validation-evidence/t/home screen.png sha1=$sum" ] || { echo "$output"; return 1; }
  [ ! -e "$OUT/raw/home screen.png" ]
  [ "$(cat "$OUT/home screen.png")" = 'png home screen' ]
  [ "$(cat "$OUT/kept.txt")" = "$sum  home screen.png" ] || { cat "$OUT/kept.txt"; return 1; }
  run "$EV" check "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -z "$output" ]
}

@test "keep-image of a screenshot kept before replaces its kept.txt line" {
  mkdir -p "$OUT/raw"
  printf 'first' >"$OUT/raw/a b.PNG"
  run "$EV" keep-image "$OUT/raw/a b.PNG" "$OUT"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  printf 'second' >"$OUT/raw/a b.PNG"
  run "$EV" keep-image "$OUT/raw/a b.PNG" "$OUT"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(cat "$OUT/kept.txt")" = "$(sha1_of "$OUT/a b.PNG")  a b.PNG" ] || { cat "$OUT/kept.txt"; return 1; }
}

@test "keep-image refuses an image that is not in raw" {
  mkdir -p "$OUT/raw" "$TASK/other/raw"
  printf 'png' >"$OUT/shot.png"
  run --separate-stderr "$EV" keep-image "$OUT/shot.png" "$OUT"
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
  [[ "$stderr" == *"evidence.sh raw <evidence dir>"* ]] || { echo "$stderr"; return 1; }
  [ -e "$OUT/shot.png" ]
  printf 'png' >"$TASK/other/raw/shot.png"
  run "$EV" keep-image "$TASK/other/raw/shot.png" "$OUT"
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
  [ -e "$TASK/other/raw/shot.png" ]
  printf 'text' >"$OUT/raw/notes.txt"
  run "$EV" keep-image "$OUT/raw/notes.txt" "$OUT"
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
  [ -e "$OUT/raw/notes.txt" ]
  [ ! -e "$OUT/kept.txt" ]
}

@test "check finds each kind of foreign evidence" {
  keep_fixture
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  printf 'password=FAKEhand0018\n' >>"$OUT/app.log"
  cp "$FIX/secrets.log" "$OUT/copy.log"
  printf 'png x' >"$OUT/x.png"
  printf 'png home' >"$OUT/raw/home screen.png"
  run "$EV" keep-image "$OUT/raw/home screen.png" "$OUT"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  printf 'png home, edited' >"$OUT/home screen.png"
  printf 'notes\n' >"$OUT/notes.txt"
  run --separate-stderr "$EV" check "$TASK"
  [ "$status" -eq 1 ] || { echo "$output $stderr"; return 1; }
  diff <(printf '%s\n' "$output") - <<'EOF2'
evidence path=validation-evidence/t/app.log reason=secret
evidence path=validation-evidence/t/copy.log reason=unmarked
evidence path=validation-evidence/t/home screen.png reason=changed
evidence path=validation-evidence/t/notes.txt reason=other
evidence path=validation-evidence/t/x.png reason=unlisted
EOF2
}

@test "check passes a clean task and its step folders" {
  local step="$TASK/a.step/validation-evidence/t"
  run "$EV" keep "$FIX/secrets.log" "$OUT" --name app --match .
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  run "$EV" keep "$FIX/secrets.log" "$step" --name app --match 'error:'
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  mkdir -p "$OUT/raw" "$step/raw" "$TASK/phase-evidence/phase-1"
  printf 'png one' >"$OUT/raw/home screen.png"
  printf 'png two' >"$step/raw/list.jpeg"
  "$EV" keep-image "$OUT/raw/home screen.png" "$OUT" >/dev/null
  "$EV" keep-image "$step/raw/list.jpeg" "$step" >/dev/null
  printf '# Notes\n' >"$TASK/phase-evidence/phase-1/notes.md"
  printf '# Summary\n' >"$step/summary.md"
  run "$EV" check "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -z "$output" ]
}

@test "check walks step folders at any depth and no other folder" {
  mkdir -p "$TASK/a.step/b.step/phase-evidence/p" "$TASK/other" "$TASK/experiment" "$TASK/a.step/scratch"
  printf 'x\n' >"$TASK/a.step/b.step/phase-evidence/p/x.txt"
  printf 'x\n' >"$TASK/notes.txt"
  printf 'x\n' >"$TASK/other/x.txt"
  printf 'x\n' >"$TASK/experiment/x.txt"
  printf 'x\n' >"$TASK/a.step/scratch/y.txt"
  run "$EV" check "$TASK"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ "$output" = 'evidence path=a.step/b.step/phase-evidence/p/x.txt reason=other' ] || { echo "$output"; return 1; }
}

@test "check never reads raw" {
  mkdir -p "$OUT/raw" "$TASK/a.step/phase-evidence/p/raw"
  cp "$FIX/secrets.log" "$OUT/raw/app.log"
  printf '*\n' >"$OUT/raw/.gitignore"
  printf 'png' >"$OUT/raw/x.png"
  cp "$FIX/secrets.log" "$TASK/a.step/phase-evidence/p/raw/x.log"
  run "$EV" check "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -z "$output" ]
}

@test "check stops on a folder that is no task, and on a Redact line that does not parse" {
  mkdir -p "$BATS_TEST_TMPDIR/loose"
  run "$EV" check "$BATS_TEST_TMPDIR/loose"
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
  printf '# Project\n\n## Redact\n\n- `([`\n' >"$PROJ/SPINE.md"
  run --separate-stderr "$EV" check "$TASK"
  [ "$status" -eq 2 ] || { echo "$output $stderr"; return 1; }
  [[ "$stderr" == *"SPINE.md line 5:"* ]] || { echo "$stderr"; return 1; }
}

@test "Authorization with any scheme, or none, loses its credential" {
  printf '%s\n' 'Authorization: Token FAKEtok0019' 'Authorization: Digest FAKEdig0020' \
    'authorization: Negotiate FAKEneg0021' 'Authorization: FAKEbare0022' \
    'Authorization: Digest username="u", response="FAKEdigresp0024"' >"$BATS_TEST_TMPDIR/auth.log"
  run "$EV" keep "$BATS_TEST_TMPDIR/auth.log" "$OUT"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = 'kept validation-evidence/t/auth.log redacted=5' ] || { echo "$output"; return 1; }
  diff "$OUT/auth.log" - <<'EOF2'
# evidence excerpt v1 — raw: raw/auth.log
# tail
Authorization: Token ***
Authorization: Digest ***
authorization: Negotiate ***
Authorization: ***
Authorization: Digest ***
EOF2
  run "$EV" check "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "a quoted value with an escaped quote is masked whole" {
  printf '%s\n' '{"token": "a\"FAKEesc0023", "user": "tester"}' >"$BATS_TEST_TMPDIR/esc.log"
  run "$EV" keep "$BATS_TEST_TMPDIR/esc.log" "$OUT"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(sed -n 3p "$OUT/esc.log")" = '{"token": "***", "user": "tester"}' ] || { cat "$OUT/esc.log"; return 1; }
}

@test "keep with no --match says nothing about matches" {
  printf 'one\n' >"$BATS_TEST_TMPDIR/one.log"
  run --separate-stderr "$EV" keep "$BATS_TEST_TMPDIR/one.log" "$OUT"
  [ "$status" -eq 0 ] || { echo "$output $stderr"; return 1; }
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
}

@test "a usage error prints the header's usage, every subcommand in it" {
  local cmd
  for cmd in "" bogus; do
    run --separate-stderr "$EV" $cmd
    [ "$status" -eq 2 ] || { echo "$cmd: $stderr"; return 1; }
    [[ "$stderr" == *"Usage: scripts/evidence.sh keep <log> <evidence dir>"* ]] || { echo "$stderr"; return 1; }
    [[ "$stderr" == *"scripts/evidence.sh keep-image <image> <evidence dir>"* ]] || { echo "$stderr"; return 1; }
    [[ "$stderr" == *"scripts/evidence.sh raw <evidence dir>"* ]] || { echo "$stderr"; return 1; }
    [[ "$stderr" == *"scripts/evidence.sh check <task dir>"* ]] || { echo "$stderr"; return 1; }
    [[ "$stderr" == *"scripts/evidence.sh hide <task dir>"* ]] || { echo "$stderr"; return 1; }
    [[ "$stderr" == *"scripts/evidence.sh local <task dir>"* ]] || { echo "$stderr"; return 1; }
    [[ "$stderr" == *"Exit:"* ]] || { echo "$stderr"; return 1; }
  done
}

@test "no project config stops keep and check with a line of their own" {
  rm "$PROJ/SPINE.md"
  run --separate-stderr "$EV" keep "$FIX/secrets.log" "$OUT" --name app
  [ "$status" -eq 2 ] || { echo "$output $stderr"; return 1; }
  [[ "$stderr" == *"evidence: "*"no project config"* ]] || { echo "$stderr"; return 1; }
  [ ! -e "$OUT/app.log" ]
  run --separate-stderr "$EV" check "$TASK"
  [ "$status" -eq 2 ] || { echo "$output $stderr"; return 1; }
  [[ "$stderr" == *"evidence: "*"no project config"* ]] || { echo "$stderr"; return 1; }
}

@test "check passes an excerpt that holds a key's BEGIN line but not its END" {
  { printf 'start\n-----BEGIN PRIVATE KEY-----\nFAKEpemorph0025\n-----END PRIVATE KEY-----\n'
    for i in $(seq 1 25); do printf 'step %02d: linking module App\n' "$i"; done; } >"$BATS_TEST_TMPDIR/pem.log"
  run "$EV" keep "$BATS_TEST_TMPDIR/pem.log" "$OUT" --match BEGIN
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  ! grep -q FAKE "$OUT/pem.log" || { cat "$OUT/pem.log"; return 1; }
  diff <(sed -n '2,4p' "$OUT/pem.log") - <<'EOF2'
-----BEGIN PRIVATE KEY-----
# private key cut: its body and END line are not in this excerpt
# tail
EOF2
  run "$EV" check "$TASK"
  [ "$status" -eq 0 ] || { cat "$OUT/pem.log"; echo "$output"; return 1; }
  # A key body written under the BEGIN line by hand is still found.
  sed -i.bak '2a\
FAKEpemhand0026' "$OUT/pem.log" && rm "$OUT/pem.log.bak"
  run "$EV" check "$TASK"
  [ "$status" -eq 1 ] || { cat "$OUT/pem.log"; echo "$output"; return 1; }
  [ "$output" = 'evidence path=validation-evidence/t/pem.log reason=secret' ]
}

@test "an Authorization value whose first word is no known scheme is masked whole" {
  printf '%s\n' 'Authorization: FAKEsecret0001 (cached)' 'Authorization: AWS4-HMAC-SHA256 Credential=FAKEaws0027' \
    'Authorization: scram-sha-256 FAKEscram0028' >"$BATS_TEST_TMPDIR/auth2.log"
  run "$EV" keep "$BATS_TEST_TMPDIR/auth2.log" "$OUT"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  diff <(sed -n '3,$p' "$OUT/auth2.log") - <<'EOF2'
Authorization: ***
Authorization: AWS4-HMAC-SHA256 ***
Authorization: scram-sha-256 ***
EOF2
  run "$EV" check "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

# A key=value whose value is a scheme word lost only the word; a single-quoted key and a Ruby hash's =>
# matched no rule at all.
@test "a scheme word after a key, a single-quoted key and a Ruby hash lose their value" {
  printf '%s\n' 'authorization=Bearer FAKEkv0029' 'headers: Authorization=Bearer FAKEab.FAKEcd0030' \
    "{'password': 'FAKEpy0031'}" "{'Authorization': 'Bearer FAKEpy0032'}" \
    '"password"=>"FAKErb0033"' ":api_key => 'FAKErb0034'" 'proxy_auth: Basic FAKEkv0035' >"$BATS_TEST_TMPDIR/forms.log"
  run "$EV" keep "$BATS_TEST_TMPDIR/forms.log" "$OUT"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = 'kept validation-evidence/t/forms.log redacted=7' ] || { echo "$output"; cat "$OUT/forms.log"; return 1; }
  diff "$OUT/forms.log" - <<'EOF2'
# evidence excerpt v1 — raw: raw/forms.log
# tail
authorization=Bearer ***
headers: Authorization=Bearer ***
{'password': '***'}
{'Authorization': '***'}
"password"=>"***"
:api_key => '***'
proxy_auth: Basic ***
EOF2
  run "$EV" check "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  # Each form written into an excerpt by hand is found.
  local line
  while IFS= read -r line; do
    printf '# evidence excerpt v1 — raw: raw/hand.log\n# tail\n%s\n' "$line" >"$OUT/hand.log"
    run "$EV" check "$TASK"
    [ "$status" -eq 1 ] && [ "$output" = 'evidence path=validation-evidence/t/hand.log reason=secret' ] \
      || { echo "not found: $line: $output"; return 1; }
  done <"$BATS_TEST_TMPDIR/forms.log"
}

# The marker keep writes under a cut BEGIN line closes a key block in an excerpt only: a raw log line
# that reads the same ended the block early and left the body lines after it in the excerpt.
@test "the cut marker in a raw log does not end a key block" {
  printf '%s\n' '-----BEGIN PRIVATE KEY-----' 'FAKEpemraw0036' \
    '# private key cut: its body and END line are not in this excerpt' 'FAKEpemraw0037' \
    '-----END PRIVATE KEY-----' >"$BATS_TEST_TMPDIR/marker.log"
  run "$EV" keep "$BATS_TEST_TMPDIR/marker.log" "$OUT"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  ! grep -q FAKE "$OUT/marker.log" || { cat "$OUT/marker.log"; return 1; }
  run "$EV" check "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "a --name that ends in .log names the excerpt without a second .log" {
  printf 'one\n' >"$BATS_TEST_TMPDIR/one.log"
  run "$EV" keep "$BATS_TEST_TMPDIR/one.log" "$OUT" --name app.log
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$output" = 'kept validation-evidence/t/app.log redacted=0' ] || { echo "$output"; return 1; }
  [ -f "$OUT/raw/app.log" ] && [ ! -e "$OUT/app.log.log" ]
  [ "$(head -1 "$OUT/app.log")" = '# evidence excerpt v1 — raw: raw/app.log' ]
}

# Exit 1 is check's findings: an error nobody expected must not read as one.
@test "an unexpected error exits 2 with an evidence line" {
  local d="$BATS_TEST_TMPDIR/broken"
  mkdir -p "$d"
  cp -R "$ROOT/scripts/evidence.sh" "$ROOT/scripts/resolve-settings.sh" "$ROOT/scripts/lib" "$d/"
  sed -i.bak 's/^def check(args):$/&\
    raise RuntimeError("boom")/' "$d/evidence.sh" && rm "$d/evidence.sh.bak"
  grep -q 'RuntimeError("boom")' "$d/evidence.sh"
  run --separate-stderr "$d/evidence.sh" check "$TASK"
  [ "$status" -eq 2 ] || { echo "$status $stderr"; return 1; }
  [[ "$stderr" == "evidence: check: "*boom* ]] || { echo "$stderr"; return 1; }
}

@test "check skips .DS_Store and takes .md in any case" {
  mkdir -p "$OUT"
  printf 'finder' >"$OUT/.DS_Store"
  printf '# Notes\n' >"$OUT/NOTES.MD"
  run "$EV" check "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -z "$output" ]
}

@test "an install without the shared module is exit 2 with the reason, not the findings code" {
  mkdir -p "$BATS_TEST_TMPDIR/scripts"; cp "$EV" "$BATS_TEST_TMPDIR/scripts/"
  run "$BATS_TEST_TMPDIR/scripts/evidence.sh" check "$TASK"
  [ "$status" -eq 2 ] && [ "${#lines[@]}" -eq 1 ] && [[ "$output" == "evidence: scripts/lib/task_git.py cannot be loaded: "* ]] \
    || { echo "$status $output"; return 1; }
}

@test "a file check cannot read stops it with exit 2, not the findings code" {
  [ "$(id -u)" -ne 0 ] || skip "root reads any file"
  mkdir -p "$OUT"
  printf 'x\n' >"$OUT/locked.log"
  chmod 000 "$OUT/locked.log"
  run --separate-stderr "$EV" check "$TASK"
  chmod 644 "$OUT/locked.log"
  [ "$status" -eq 2 ] || { echo "$output $stderr"; return 1; }
  [[ "$stderr" == evidence:*locked.log* ]] || { echo "$stderr"; return 1; }
}

# The instructions told every agent to copy a log a document cites into the task folder whole; a copy
# carries whatever the run printed. Each text that cites a log names the excerpt keep writes instead.
@test "every brief and skill that cites a log keeps it through evidence.sh" {
  for f in conventions/agent-tooling.md conventions/stage-dispatch.md workflow-src/prelude.js \
           skills/phase-verification/SKILL.md skills/task-documents/SKILL.md workflows/profile-*.js; do
    for p in "$ROOT"/$f; do
      grep -qF 'evidence.sh keep' "$p" || { echo "$p does not keep its log through evidence.sh keep"; return 1; }
      ! grep -qF 'is copied, alone' "$p" || { echo "$p still copies a log whole"; return 1; }
    done
  done
}

@test "the configuration doc says what a ## Redact line is and what stops evidence.sh" {
  sec="$(awk '$0=="## Redact"{f=1; next} f&&/^## /{exit} f' "$ROOT/docs/configuration.md")"
  for t in '- `acme_live_\w+`' '`***`' 'exit 2' 'list line'; do
    grep -qF -- "$t" <<<"$sec" || { echo "## Redact does not say: $t"; return 1; }
  done
  grep -qF '`## Redact`' "$ROOT/templates/spine-md/en.md" || { echo "the template does not list ## Redact"; return 1; }
}

# The Done commit holds an evidence folder only as evidence.sh allows; the orchestrator says so where it
# describes foreign, so nobody reads the folders as allowed whole.
@test "the orchestrator says foreign asks evidence.sh check for the evidence folders" {
  s="$(tr '\n' ' ' <"$ROOT/skills/orchestrator/SKILL.md")"
  grep -qF 'In an evidence folder and in `Attachments/` it asks `<core root>/scripts/evidence.sh check`, and a file that `check` names is foreign' <<<"$s" \
    || { echo "orchestrator does not say foreign asks evidence.sh check"; return 1; }
}

# An exit 2 that names the project's own configuration read as a usage error, and a usage error read as
# an older core: the agent told the user to restart the session instead of fixing the config.
@test "agent-tooling says an evidence.sh exit 2 about the config is no older core" {
  grep -qF 'An `evidence.sh` exit 2 whose message names `## Redact`, the project config or the task folder is a configuration' \
    "$ROOT/conventions/agent-tooling.md"
  grep -qF 'error: the step fails with that message; it is not an older core.' "$ROOT/conventions/agent-tooling.md"
}

@test "check walks the evidence folder of every stage" {
  for d in reproduce diagnose research analyze plan review acceptance done; do
    mkdir -p "$TASK/$d-evidence"; printf 'x\n' >"$TASK/$d-evidence/a.log"
    run "$EV" check "$TASK"
    [ "$status" -eq 1 ] && [ "$output" = "evidence path=$d-evidence/a.log reason=unmarked" ] || { echo "$output"; return 1; }
    rm -r "$TASK/$d-evidence"
  done
}

@test "both scripts and the profiles agree on the evidence folders" {
  list() { sed -n '/^CHECKED = (/,/)/p' "$1" | grep -oE '[a-z]+-evidence'; }
  a="$(list "$ROOT/scripts/evidence.sh")"; b="$(list "$ROOT/scripts/stage-leftovers.sh")"
  [ "$(wc -l <<<"$a")" -eq 10 ] && [ "$a" = "$b" ] || { diff <(echo "$a") <(echo "$b"); return 1; }
  for s in $(sed -n 's/^const ORDER = \[\(.*\)\]$/\1/p' "$ROOT"/workflows/profile-*.js | tr -d "',"); do
    case "$s" in Fix|Execute|Refactor|Write|Edit) d=phase ;; *) d="$(tr '[:upper:]' '[:lower:]' <<<"$s")" ;; esac
    grep -qx "$d-evidence" <<<"$a" || { echo "stage $s has no evidence folder"; return 1; }
  done
}

@test "both scripts quote a path the same way" {
  run python3 - "$ROOT/scripts/lib/task_git.py" "$ROOT/scripts/stage-leftovers.sh" <<'PY'
import ast, re, sys
def body(script):
    with open(script, encoding="utf-8") as fh:
        found = re.findall(r"^def quoted\(.*\n(?:(?:[ \t].*)?\n)+", fh.read(), re.M)
    assert len(found) == 1, "%s: %d definitions of quoted" % (script, len(found))
    func = ast.parse(found[0]).body[0]
    if ast.get_docstring(func) is not None:
        del func.body[0]
    return ast.dump(func)
sys.exit(0 if body(sys.argv[1]) == body(sys.argv[2]) else "the two bodies of quoted differ")
PY
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "check names an attachment whose secret line holds invalid UTF-8" {
  mkdir "$TASK/Attachments"
  printf 'password=FAKE\xff\n' >"$TASK/Attachments/bad.log"
  run "$EV" check "$TASK"
  [ "$status" -eq 1 ] && [ "$output" = "evidence path=Attachments/bad.log reason=secret" ] || { echo "$status $output"; return 1; }
}

@test "check reads text attachments for secrets and nothing else in Attachments" {
  mkdir -p "$TASK/Attachments" "$TASK/a.step/Attachments"
  printf 'all good\n' >"$TASK/Attachments/clean.log"
  printf 'png' >"$TASK/Attachments/shot.png"
  printf 'token=FAKE0001\0binary' >"$TASK/Attachments/dump.bin"
  printf 'caf\xe9 \xff\n' >"$TASK/Attachments/latin1.txt"
  run "$EV" check "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
  printf 'password=FAKE0002\n' >"$TASK/Attachments/app.log"
  printf 'acme_live_FAKE3\n' >"$TASK/a.step/Attachments/notes.txt"
  run "$EV" check "$TASK"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ "$output" = "evidence path=Attachments/app.log reason=secret
evidence path=a.step/Attachments/notes.txt reason=secret" ] || { echo "$output"; return 1; }
}

commit_task() { git -C "$PROJ" add -A && git -C "$PROJ" -c user.email=t@t -c user.name=t commit -qm docs; }

@test "clean removes what git ignores in the evidence folders and the folders left empty" {
  keep_fixture; mkdir -p "$TASK/1.step/phase-evidence/phase-1" "$TASK/reproduce-evidence/raw"
  "$EV" keep "$FIX/secrets.log" "$TASK/1.step/phase-evidence/phase-1" --name m >/dev/null
  commit_task
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [[ "$output" =~ ^cleaned\ files=4\ bytes=[1-9][0-9]*$ ]] || { echo "$status $output"; return 1; }
  [ -z "$(find "$TASK" -name raw)" ] && [ ! -e "$TASK/reproduce-evidence" ] || { find "$TASK"; return 1; }
  [ -f "$OUT/app.log" ] && [ -f "$TASK/1.step/phase-evidence/phase-1/m.log" ] && [ -z "$(git -C "$PROJ" status --porcelain)" ]
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "clean touches nothing outside the evidence folders" {
  mkdir -p "$TASK/Attachments" "$TASK/experiment" "$TASK/media" "$TASK/_archive" "$TASK/empty"
  printf '*.log\n*.mp4\n' >"$PROJ/.gitignore"
  : >"$TASK/Attachments/crash.log"; : >"$TASK/experiment/x.log"; : >"$TASK/media/a.mp4"; : >"$TASK/_archive/o.log"; : >"$TASK/run.log"
  commit_task; before="$(find "$TASK" | sort)"
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ "$before" = "$(find "$TASK" | sort)" ] || { echo "$output"; return 1; }
}

@test "clean keeps a tracked file in raw, a file left out of the commit and a repository inside" {
  mkdir -p "$OUT/raw"; printf 'x' >"$OUT/raw/kept.log"; git -C "$PROJ" add -f "$OUT/raw/kept.log"
  "$EV" raw "$OUT" >/dev/null; printf 'y' >"$OUT/raw/draft.log"; commit_task
  printf 'z' >"$OUT/left-out.txt"; git init -q "$OUT/raw/clone"; git init -q "$OUT/clone"
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -f "$OUT/raw/kept.log" ] && [ -f "$OUT/left-out.txt" ] && [ ! -e "$OUT/raw/draft.log" ] || { find "$OUT" -not -path '*/.git/*'; return 1; }
  [ -d "$OUT/clone/.git/refs/tags" ] && [ -d "$OUT/raw/clone/.git/refs/tags" ]
}

@test "clean removes a link, not what it points at" {
  mkdir "$BATS_TEST_TMPDIR/away"; : >"$BATS_TEST_TMPDIR/away/f"; "$EV" raw "$OUT" >/dev/null
  ln -s "$BATS_TEST_TMPDIR/away" "$OUT/raw/dir"; ln -s "$BATS_TEST_TMPDIR/away" "$TASK/plan-evidence"
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -f "$BATS_TEST_TMPDIR/away/f" ] && [ ! -L "$OUT/raw/dir" ] || { echo "$output"; return 1; }
  # A link where an evidence folder would be is no folder to clean: it stays as it is, and so does its target.
  [ -L "$TASK/plan-evidence" ] && [ "$(readlink "$TASK/plan-evidence")" = "$BATS_TEST_TMPDIR/away" ] || return 1
}

@test "clean removes nothing where no commit takes the folder" {
  keep_fixture; printf 'Tasks/\n' >"$PROJ/.gitignore"
  run --separate-stderr "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ -n "$stderr" ] && [ -f "$OUT/raw/app.log" ] || { echo "$output $stderr"; return 1; }
  rm -rf "$PROJ/.git"
  run --separate-stderr "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ -n "$stderr" ] && [ -f "$OUT/raw/app.log" ] || { echo "$output $stderr"; return 1; }
}

@test "clean takes drafts from a wholly ignored evidence folder, names with spaces and Cyrillic included" {
  # The Russian word for "screen" is spelled as UTF-8 bytes: the i18n lint keeps Cyrillic out of a .bats file.
  keep_fixture; printf '**/validation-evidence/\n' >"$PROJ/.gitignore"
  printf 'p' >"$OUT/$(printf '\321\215\320\272\321\200\320\260\320\275') 1.png"; commit_task
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ "$(ls -A "$OUT")" = app.log ] || { echo "$output"; find "$TASK"; return 1; }
}

@test "clean keeps a task folder ignored whole even when it holds a tracked file" {
  keep_fixture; printf 'Tasks/\n' >"$PROJ/.gitignore"; git -C "$PROJ" add -f "$TASK/Task.md"
  run --separate-stderr "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ -n "$stderr" ] && [ -f "$OUT/raw/app.log" ] || { echo "$status $output $stderr"; return 1; }
}

@test "clean skips a step folder ignored whole, tracked file or not, and cleans the rest" {
  keep_fixture; mkdir -p "$TASK/2.step"; : >"$TASK/2.step/notes.md"
  "$EV" keep "$FIX/secrets.log" "$TASK/2.step/phase-evidence/phase-1" --name m >/dev/null
  printf '2.step/\n' >"$PROJ/.gitignore"; git -C "$PROJ" add -f "$TASK/2.step/notes.md"
  run "$EV" clean "$TASK"
  [[ "$status" -eq 0 && "$output" =~ ^cleaned\ files=2\  ]] || { echo "$status $output"; return 1; }
  [ -f "$TASK/2.step/phase-evidence/phase-1/raw/m.log" ] && [ ! -e "$OUT/raw" ] || { find "$TASK"; return 1; }
}

@test "clean keeps a tracked file when the disk spells a folder in another case" {
  : >"$BATS_TEST_TMPDIR/Probe"; [ -e "$BATS_TEST_TMPDIR/probe" ] || skip "the disk tells Probe from probe"
  for ic in true false; do
    rm -rf "$PROJ/.git" "$PROJ/Tasks/active"; mkdir -p "$TASK"; printf '# Task\n' >"$TASK/Task.md"; git -C "$PROJ" init -q -b main
    git -C "$PROJ" config core.ignorecase "$ic"
    keep_fixture; printf 'd' >"$OUT/raw/draft.log"; git -C "$PROJ" add -f "$OUT/raw/app.log"; commit_task
    mv "$PROJ/Tasks/ACTIVE" "$PROJ/Tasks/tmp" && mv "$PROJ/Tasks/tmp" "$PROJ/Tasks/active"
    run "$EV" clean "$PROJ/Tasks/active/042"
    [ "$status" -eq 0 ] && [ -f "$PROJ/Tasks/active/042/validation-evidence/t/raw/app.log" ] || { echo "ignorecase=$ic: $status $output"; return 1; }
  done
}

@test "clean decides from the repository of the task, whatever git variables the environment holds" {
  keep_fixture; printf 'd' >"$OUT/raw/draft.log"; git -C "$PROJ" add -f "$OUT/raw/app.log"; commit_task
  git init -q "$BATS_TEST_TMPDIR/Other"
  GIT_INDEX_FILE="$BATS_TEST_TMPDIR/none" run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -f "$OUT/raw/app.log" ] && [ ! -e "$OUT/raw/draft.log" ] || { echo "$status $output"; find "$OUT"; return 1; }
  printf 'd' >"$OUT/raw/draft.log"
  GIT_DIR="$BATS_TEST_TMPDIR/Other/.git" GIT_WORK_TREE="$BATS_TEST_TMPDIR/Other" run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -f "$OUT/raw/app.log" ] && [ ! -e "$OUT/raw/draft.log" ] || { echo "$status $output"; find "$OUT"; return 1; }
}

@test "clean keeps a bare repository, in raw and beside it, empty folders included" {
  "$EV" raw "$OUT" >/dev/null; commit_task
  git init -q --bare "$OUT/raw/b.git"; git init -q --bare "$OUT/b2.git"
  before="$(find "$OUT" | sort)"
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ "$before" = "$(find "$OUT" | sort)" ] || { echo "$output"; diff <(echo "$before") <(find "$OUT" | sort); return 1; }
}

@test "clean leaves raw/.gitignore while a file it hides stays, and a second clean says nothing" {
  mkdir -p "$OUT/raw"; printf 'x' >"$OUT/raw/kept.log"; git -C "$PROJ" add -f "$OUT/raw/kept.log"
  "$EV" raw "$OUT" >/dev/null; printf 'y' >"$OUT/raw/draft.log"; commit_task
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ "$output" = "cleaned files=1 bytes=1" ] && [ -f "$OUT/raw/.gitignore" ] || { echo "$output"; find "$OUT"; return 1; }
  [ -z "$(git -C "$PROJ" status --porcelain)" ] || { git -C "$PROJ" status --porcelain; return 1; }
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ -f "$OUT/raw/.gitignore" ] || { echo "$output"; return 1; }
  rm "$OUT/raw/kept.log"; git -C "$PROJ" rm -q --cached -f "$OUT/raw/kept.log"; git init -q "$OUT/raw/clone"
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -f "$OUT/raw/.gitignore" ] && [ -z "$(git -C "$PROJ" status --porcelain | grep -v '^D ')" ] || { echo "$output"; git -C "$PROJ" status --porcelain; return 1; }
}

@test "clean leaves raw/.gitignore where a file cannot be removed, and exits 2" {
  [ "$(id -u)" -ne 0 ] || skip "root removes a file in a read-only folder"
  "$EV" raw "$OUT" >/dev/null; mkdir "$OUT/raw/sub"; printf 'u' >"$OUT/raw/sub/u.log"; printf 'd' >"$OUT/raw/d.log"; commit_task
  chmod 555 "$OUT/raw/sub"
  run --separate-stderr "$EV" clean "$TASK"
  chmod 755 "$OUT/raw/sub"
  [ "$status" -eq 2 ] && [ -f "$OUT/raw/.gitignore" ] && [ -f "$OUT/raw/sub/u.log" ] && [ ! -e "$OUT/raw/d.log" ] || { echo "$status $output $stderr"; find "$OUT"; return 1; }
  [ -z "$(git -C "$PROJ" status --porcelain)" ]
}

@test "clean keeps the folder of a submodule that is not initialised" {
  mkdir -p "$TASK/plan-evidence/mod"
  git -C "$PROJ" update-index --add --cacheinfo "160000,1111111111111111111111111111111111111111,Tasks/ACTIVE/042/plan-evidence/mod"
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -d "$TASK/plan-evidence/mod" ] || { echo "$output"; find "$TASK"; return 1; }
}

@test "clean does not enter a step folder that is a repository of its own" {
  git init -q "$TASK/2.step"; mkdir -p "$TASK/2.step/phase-evidence/raw"
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -d "$TASK/2.step/phase-evidence/raw" ] || { echo "$output"; find "$TASK/2.step" -not -path '*/.git/*'; return 1; }
}

step_drafts() { "$EV" keep "$FIX/secrets.log" "$TASK/$1/phase-evidence/phase-1" --name m >/dev/null; }

@test "clean skips a step whose own Task.md says keep, and cleans the rest" {
  keep_fixture; mkdir -p "$TASK/2.step" "$TASK/3.step"
  printf '# Task\n[EVIDENCE_CLEANUP] = [keep]\n' >"$TASK/2.step/Task.md"; printf '# Task\n' >"$TASK/3.step/Task.md"
  step_drafts 2.step; step_drafts 3.step
  run --separate-stderr "$EV" clean "$TASK"
  [[ "$status" -eq 0 && "$output" =~ ^cleaned\ files=4\  && -z "$stderr" ]] || { echo "$status $output $stderr"; return 1; }
  [ -f "$TASK/2.step/phase-evidence/phase-1/raw/m.log" ] && [ ! -e "$TASK/3.step/phase-evidence/phase-1/raw" ] \
    && [ ! -e "$OUT/raw" ] || { find "$TASK"; return 1; }
}

@test "clean skips the steps below a step that keeps, whatever they say themselves" {
  keep_fixture; mkdir -p "$TASK/2.step/4.step"
  printf '# Task\n[EVIDENCE_CLEANUP] = [keep]\n' >"$TASK/2.step/Task.md"
  printf '# Task\n[EVIDENCE_CLEANUP] = [done]\n' >"$TASK/2.step/4.step/Task.md"
  step_drafts 2.step; step_drafts 2.step/4.step
  run "$EV" clean "$TASK"
  [[ "$status" -eq 0 && "$output" =~ ^cleaned\ files=2\  ]] || { echo "$status $output"; return 1; }
  [ -f "$TASK/2.step/phase-evidence/phase-1/raw/m.log" ] && [ -f "$TASK/2.step/4.step/phase-evidence/phase-1/raw/m.log" ] \
    || { find "$TASK"; return 1; }
}

@test "clean cleans a step that only inherits keep, from the project or from the epic" {
  printf '# Project\n\n[EVIDENCE_CLEANUP] = [keep]\n\n## Redact\n\n- `acme_live_\\w+`\n' >"$PROJ/SPINE.md"
  keep_fixture; mkdir -p "$TASK/2.step"; printf '# Task\n' >"$TASK/2.step/Task.md"; step_drafts 2.step
  run --separate-stderr "$EV" clean "$TASK"
  [[ "$status" -eq 0 && "$output" =~ ^cleaned\ files=4\  && -z "$stderr" ]] || { echo "$status $output $stderr"; return 1; }
  [ ! -e "$TASK/2.step/phase-evidence/phase-1/raw" ] || { find "$TASK"; return 1; }
  cp "$FIX/SPINE.md" "$PROJ/SPINE.md"; printf '# Task\n[EVIDENCE_CLEANUP] = [keep]\n' >"$TASK/Task.md"
  keep_fixture; step_drafts 2.step
  run "$EV" clean "$TASK"
  [[ "$status" -eq 0 && "$output" =~ ^cleaned\ files=4\  ]] || { echo "$status $output"; return 1; }
}

# The resolver reads the project config for the folder given too: what stops it for a step stops it there.
@test "clean removes nothing when the settings of the folder given cannot be read, says why, and exits 0" {
  keep_fixture; mkdir -p "$TASK/2.step"; printf '# Task\n' >"$TASK/2.step/Task.md"; step_drafts 2.step
  cp "$PROJ/SPINE.md" "$BATS_TEST_TMPDIR/good.md"; printf '\n## TestScopes\n\n- not a row\n' >>"$PROJ/SPINE.md"
  before="$(find "$TASK" | sort)"
  run --separate-stderr "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ "$before" = "$(find "$TASK" | sort)" ] || { echo "$status $output $stderr"; find "$TASK"; return 1; }
  grep -qF "the settings of $TASK cannot be read" <<<"$stderr" && grep -qF 'TestScopes' <<<"$stderr" || { echo "stderr: $stderr"; return 1; }
  # No project config above the task folder: the same.
  rm "$PROJ/SPINE.md"
  run --separate-stderr "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ "$before" = "$(find "$TASK" | sort)" ] || { echo "no config: $status $output $stderr"; return 1; }
  grep -qF "the settings of $TASK cannot be read" <<<"$stderr" && grep -qF 'no project config' <<<"$stderr" || { echo "stderr: $stderr"; return 1; }
  cp "$BATS_TEST_TMPDIR/good.md" "$PROJ/SPINE.md"
  run --separate-stderr "$EV" clean "$TASK"
  [[ "$status" -eq 0 && "$output" =~ ^cleaned\ files=4\  && -z "$stderr" ]] || { echo "good again: $status $output $stderr"; return 1; }
}

@test "clean removes nothing when the Task.md of the folder given cannot be read" {
  [ "$(id -u)" -ne 0 ] || skip "root reads any file"
  keep_fixture; chmod 000 "$TASK/Task.md"
  run --separate-stderr "$EV" clean "$TASK"
  chmod 600 "$TASK/Task.md"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ -n "$stderr" ] && [ -f "$OUT/raw/app.log" ] || { echo "$status $output $stderr"; return 1; }
}

# A line such as *.log in a project's .gitignore says nothing about evidence, and the committed documents
# cite the excerpts and screenshots it hides: clean must not take the only copy of one.
@test "clean keeps an excerpt a general *.log line ignores, takes raw and an unmarked log, and is then silent" {
  printf '*.log\n' >"$PROJ/.gitignore"; keep_fixture; printf 'plain\n' >"$OUT/plain.log"
  # In raw/ even a log that begins with the header goes.
  cp "$OUT/app.log" "$OUT/raw/copy.log"; mkdir "$OUT/raw/sub"; cp "$OUT/app.log" "$OUT/raw/sub/deep.log"
  mkdir -p "$TASK/1.step"; printf '# Task\n' >"$TASK/1.step/Task.md"; step_drafts 1.step
  commit_task; git -C "$PROJ" check-ignore -q "$OUT/app.log"
  run --separate-stderr "$EV" clean "$TASK"
  [[ "$status" -eq 0 && "$output" =~ ^cleaned\ files=7\  && -z "$stderr" ]] || { echo "$status $output $stderr"; find "$TASK"; return 1; }
  [ -f "$OUT/app.log" ] && [ -f "$TASK/1.step/phase-evidence/phase-1/m.log" ] && [ ! -e "$OUT/plain.log" ] \
    && [ -z "$(find "$TASK" -name raw)" ] || { find "$TASK"; return 1; }
  run --separate-stderr "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ -z "$stderr" ] || { echo "$status $output $stderr"; return 1; }
}

@test "clean keeps a listed image a general line ignores and its kept.txt, and takes an unlisted one" {
  printf '*.png\n*.txt\n' >"$PROJ/.gitignore"
  "$EV" raw "$OUT" >/dev/null; printf 'a' >"$OUT/raw/seen.png"; "$EV" keep-image "$OUT/raw/seen.png" "$OUT" >/dev/null
  printf 'b' >"$OUT/unseen.png"; printf 'c' >"$OUT/raw/draft.png"; cp "$OUT/kept.txt" "$OUT/raw/kept.txt"
  # A kept.txt is no draft, even one that lists no image of its folder.
  mkdir "$TASK/plan-evidence"; cp "$OUT/kept.txt" "$TASK/plan-evidence/kept.txt"; commit_task
  run "$EV" clean "$TASK"
  [[ "$status" -eq 0 && "$output" =~ ^cleaned\ files=4\  ]] || { echo "$status $output"; find "$TASK"; return 1; }
  [ -f "$OUT/seen.png" ] && [ -f "$OUT/kept.txt" ] && [ ! -e "$OUT/unseen.png" ] && [ ! -e "$OUT/raw" ] \
    && [ -f "$TASK/plan-evidence/kept.txt" ] || { find "$TASK"; return 1; }
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

@test "clean keeps an ignored kept.txt whose image is committed" {
  printf '*.txt\n' >"$PROJ/.gitignore"
  "$EV" raw "$OUT" >/dev/null; printf 'a' >"$OUT/raw/seen.png"; "$EV" keep-image "$OUT/raw/seen.png" "$OUT" >/dev/null
  commit_task
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -f "$OUT/seen.png" ] && [ -f "$OUT/kept.txt" ] && [ ! -e "$OUT/raw" ] || { echo "$status $output"; find "$OUT"; return 1; }
}

@test "clean keeps the excerpts of a folder ignored whole and of one that is not" {
  printf '*.log\n**/validation-evidence/\n' >"$PROJ/.gitignore"; keep_fixture
  "$EV" keep "$FIX/secrets.log" "$TASK/phase-evidence/phase-1" --name m >/dev/null; commit_task
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -f "$OUT/app.log" ] && [ -f "$TASK/phase-evidence/phase-1/m.log" ] \
    && [ -z "$(find "$TASK" -name raw)" ] || { echo "$status $output"; find "$TASK"; return 1; }
}

@test "clean keeps an excerpt where the ignore line names what the evidence folder holds, not the folder" {
  printf '**/validation-evidence/*\n' >"$PROJ/.gitignore"; keep_fixture; commit_task
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -f "$OUT/app.log" ] && [ ! -e "$OUT/raw" ] || { echo "$status $output"; find "$OUT"; return 1; }
}

@test "clean keeps an ignored log and image it cannot judge, and says so" {
  [ "$(id -u)" -ne 0 ] || skip "root reads any file"
  printf '*.log\n*.png\n*.txt\n' >"$PROJ/.gitignore"; mkdir -p "$OUT"
  printf 'x' >"$OUT/a.log"; printf 'y' >"$OUT/b.png"; : >"$OUT/kept.txt"; chmod 000 "$OUT/a.log" "$OUT/kept.txt"
  run --separate-stderr "$EV" clean "$TASK"
  chmod 600 "$OUT/a.log" "$OUT/kept.txt"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ -f "$OUT/a.log" ] && [ -f "$OUT/b.png" ] && [ -f "$OUT/kept.txt" ] || { echo "$status $output $stderr"; find "$OUT"; return 1; }
  grep -qF 'validation-evidence/t/a.log' <<<"$stderr" && grep -qF 'validation-evidence/t/kept.txt' <<<"$stderr" || { echo "stderr: $stderr"; return 1; }
}

@test "clean keeps a step whose settings cannot be read, says so, and leaves the exit code alone" {
  keep_fixture; mkdir -p "$TASK/2.step"; printf '# Task\n' >"$TASK/2.step/Task.md"; step_drafts 2.step
  # A config of the step's own stops the resolver for the step alone.
  printf '# Project\n\n## TestScopes\n\n- not a row\n' >"$TASK/2.step/SPINE.md"
  run --separate-stderr "$EV" clean "$TASK"
  [[ "$status" -eq 0 && "$output" =~ ^cleaned\ files=2\  ]] || { echo "$status $output $stderr"; return 1; }
  grep -qF '2.step' <<<"$stderr" || { echo "stderr: $stderr"; return 1; }
  [ -f "$TASK/2.step/phase-evidence/phase-1/raw/m.log" ] && [ ! -e "$OUT/raw" ] || { find "$TASK"; return 1; }
}

@test "clean keeps a step whose Task.md cannot be read" {
  [ "$(id -u)" -ne 0 ] || skip "root reads any file"
  keep_fixture; mkdir -p "$TASK/2.step"; printf '# Task\n' >"$TASK/2.step/Task.md"; step_drafts 2.step
  chmod 000 "$TASK/2.step/Task.md"
  run --separate-stderr "$EV" clean "$TASK"
  chmod 600 "$TASK/2.step/Task.md"
  [[ "$status" -eq 0 && "$output" =~ ^cleaned\ files=2\  ]] || { echo "$status $output $stderr"; return 1; }
  grep -qF '2.step' <<<"$stderr" && [ -f "$TASK/2.step/phase-evidence/phase-1/raw/m.log" ] || { echo "$stderr"; return 1; }
}

@test "clean leaves raw/.gitignore and exits 2 when a folder below raw cannot be listed" {
  [ "$(id -u)" -ne 0 ] || skip "root lists any folder"
  "$EV" raw "$OUT" >/dev/null; mkdir "$OUT/raw/sub"; printf 'u' >"$OUT/raw/sub/u.log"; printf 'd' >"$OUT/raw/d.log"; commit_task
  chmod 000 "$OUT/raw/sub"
  run --separate-stderr "$EV" clean "$TASK"
  chmod 755 "$OUT/raw/sub"
  [ "$status" -eq 2 ] && [[ "$output" =~ ^cleaned\ files=1\  ]] || { echo "$status $output $stderr"; return 1; }
  [ -f "$OUT/raw/.gitignore" ] && [ -f "$OUT/raw/sub/u.log" ] && [ ! -e "$OUT/raw/d.log" ] || { find "$OUT"; return 1; }
  grep -qF 'validation-evidence/t/raw/sub' <<<"$stderr" && [[ "$stderr" != *"$TASK"* && "$stderr" != *Traceback* ]] || { echo "$stderr"; return 1; }
}

@test "clean cleans a step folder whose name the disk holds decomposed" {
  step="$TASK/$(printf 'e\314\201').step"
  mkdir -p "$step"
  ls "$TASK" | grep -qF "$(printf 'e\314\201')" || skip "the disk composes a decomposed name"
  printf '# Task\n' >"$step/Task.md"
  "$EV" keep "$FIX/secrets.log" "$step/phase-evidence/phase-1" --name m >/dev/null
  ln -s nowhere "$step/phase-evidence/phase-1/raw/dangling"
  commit_task
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [[ "$output" =~ ^cleaned\ files=3\  ]] && [ ! -e "$step/phase-evidence/phase-1/raw" ] || { echo "$status $output"; find "$TASK"; return 1; }
}

@test "clean keeps a step whose own keep is written in a word the resolver does not know, and says so" {
  keep_fixture; mkdir -p "$TASK/2.step"
  printf '# Task\n[EVIDENCE_CLEANUP] = [kept]\n' >"$TASK/2.step/Task.md"; step_drafts 2.step
  run --separate-stderr "$EV" clean "$TASK"
  [[ "$status" -eq 0 && "$output" =~ ^cleaned\ files=2\  ]] || { echo "$status $output $stderr"; return 1; }
  [ -f "$TASK/2.step/phase-evidence/phase-1/raw/m.log" ] && [ ! -e "$OUT/raw" ] || { find "$TASK"; return 1; }
  grep -qF "2.step" <<<"$stderr" && grep -qF "'kept' not recognized" <<<"$stderr" || { echo "stderr: $stderr"; return 1; }
}

@test "check probes an attachment for a NUL in its first 8192 bytes only" {
  mkdir "$TASK/Attachments"
  # NUL at byte 8193 (offset 8192): past the probe, so the file is text and its secret line is found.
  { printf 'password=FAKE0001\n'; head -c 8174 /dev/zero | tr '\0' 'a'; printf '\0tail\n'; } >"$TASK/Attachments/edge.log"
  [ "$(od -An -tx1 -j8192 -N1 "$TASK/Attachments/edge.log" | tr -d ' ')" = 00 ] || { echo "fixture: no NUL at offset 8192"; return 1; }
  run "$EV" check "$TASK"
  [ "$status" -eq 1 ] && [ "$output" = "evidence path=Attachments/edge.log reason=secret" ] || { echo "$status $output"; return 1; }
  # NUL at byte 8192 (offset 8191): inside the probe, so the file is binary and is not read.
  { printf 'password=FAKE0001\n'; head -c 8173 /dev/zero | tr '\0' 'a'; printf '\0tail\n'; } >"$TASK/Attachments/edge.log"
  [ "$(od -An -tx1 -j8191 -N1 "$TASK/Attachments/edge.log" | tr -d ' ')" = 00 ] || { echo "fixture: no NUL at offset 8191"; return 1; }
  run "$EV" check "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

@test "clean keeps a step whose own keep has no brackets or is indented, and cleans one whose line is commented out" {
  keep_fixture; mkdir -p "$TASK/2.step" "$TASK/3.step" "$TASK/4.step"
  printf '# Task\n[EVIDENCE_CLEANUP] = keep\n' >"$TASK/2.step/Task.md"
  printf '# Task\n  [EVIDENCE_CLEANUP] = [keep]\n' >"$TASK/3.step/Task.md"
  printf '# Task\n<!-- [EVIDENCE_CLEANUP] = [keep] -->\n# [EVIDENCE_CLEANUP] = [keep]\n' >"$TASK/4.step/Task.md"
  step_drafts 2.step; step_drafts 3.step; step_drafts 4.step
  run --separate-stderr "$EV" clean "$TASK"
  [[ "$status" -eq 0 && "$output" =~ ^cleaned\ files=4\  ]] || { echo "$status $output $stderr"; return 1; }
  [ -f "$TASK/2.step/phase-evidence/phase-1/raw/m.log" ] && [ -f "$TASK/3.step/phase-evidence/phase-1/raw/m.log" ] \
    && [ ! -e "$TASK/4.step/phase-evidence/phase-1/raw" ] || { find "$TASK"; return 1; }
  grep -qF '2.step' <<<"$stderr" && grep -qF '3.step' <<<"$stderr" && ! grep -qF '4.step' <<<"$stderr" || { echo "stderr: $stderr"; return 1; }
}

@test "clean removes nothing in the folder given when its own line gives the resolver no value, and says why" {
  keep_fixture; printf '# Task\n[EVIDENCE_CLEANUP] = [kept]\n' >"$TASK/Task.md"
  run --separate-stderr "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ -f "$OUT/raw/app.log" ] || { echo "$status $output $stderr"; find "$OUT"; return 1; }
  grep -qF "$TASK/Task.md" <<<"$stderr" || { echo "stderr: $stderr"; return 1; }
  printf '# Task\n[EVIDENCE_CLEANUP] = keep\n' >"$TASK/Task.md"
  run --separate-stderr "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ -f "$OUT/raw/app.log" ] && [ -n "$stderr" ] || { echo "$status $output $stderr"; return 1; }
  # A keep the resolver took is the caller's decision, as before: the folder is cleaned.
  printf '# Task\n[EVIDENCE_CLEANUP] = [keep]\n' >"$TASK/Task.md"
  run --separate-stderr "$EV" clean "$TASK"
  [[ "$status" -eq 0 && "$output" =~ ^cleaned\ files= && -z "$stderr" ]] && [ ! -e "$OUT/raw" ] || { echo "$status $output $stderr"; return 1; }
}

@test "clean takes the step whose name is spelled as git prints it, not its sibling that composes to the same name" {
  nfc="$TASK/$(printf '\303\251').step"; nfd="$TASK/$(printf 'e\314\201').step"
  mkdir -p "$nfc" "$nfd"
  [ "$(ls "$TASK" | grep -c '\.step$')" -eq 2 ] || skip "the disk does not tell a decomposed name from a composed one"
  printf '# Task\n[EVIDENCE_CLEANUP] = [keep]\n' >"$nfc/Task.md"; printf '# Task\n' >"$nfd/Task.md"
  for d in "$nfc" "$nfd"; do "$EV" keep "$FIX/secrets.log" "$d/phase-evidence/phase-1" --name m >/dev/null; done
  commit_task
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -f "$nfc/phase-evidence/phase-1/raw/m.log" ] && [ ! -e "$nfd/phase-evidence/phase-1/raw" ] || { echo "$output"; find "$TASK"; return 1; }
}

image() { "$EV" raw "$1" >/dev/null; printf '%s' "$2" >"$1/raw/$2"; "$EV" keep-image "$1/raw/$2" "$1" >/dev/null; }
setting() { printf '# Task\n[EVIDENCE_COMMIT] = [%s]\n' "$1" >"${2:-$TASK}/Task.md"; }
seen() { git -C "$TASK" -c core.quotePath=false ls-files --others --exclude-standard | sort; }

@test "hide at text leaves excerpts to git and hides kept screenshots and itself" {
  setting text; keep_fixture; image "$OUT" shot.png
  run "$EV" hide "$TASK"
  [ "$status" -eq 0 ] && [ "$output" = "hidden files=1" ] || { echo "$status $output"; return 1; }
  [ "$(seen)" = "Task.md
validation-evidence/t/app.log
validation-evidence/t/kept.txt" ] || { seen; return 1; }
  commit_task; [ -z "$(git -C "$PROJ" status --porcelain)" ]
}

@test "hide at none hides every checked file" {
  setting none; keep_fixture; image "$OUT" shot.png; printf 'n\n' >"$OUT/notes.md"
  run "$EV" hide "$TASK"
  [ "$output" = "hidden files=4" ] && [ "$(seen)" = Task.md ] || { echo "$output"; seen; return 1; }
}

@test "hide at all writes nothing" {
  keep_fixture; image "$OUT" shot.png; before="$(find "$TASK" | sort)"
  run "$EV" hide "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ "$before" = "$(find "$TASK" | sort)" ] || { echo "$output"; return 1; }
}

@test "hide leaves what check names to the foreign question" {
  for v in text none; do
    setting "$v"; image "$OUT" shot.png; printf 'x' >"$OUT/unseen.png"; printf 'plain\n' >"$OUT/plain.log"; printf 'x' >"$OUT/run.sh"
    "$EV" hide "$TASK" >/dev/null
    run "$ROOT/scripts/stage-leftovers.sh" foreign "$TASK"
    [ "$status" -eq 1 ] && [ "$output" = "foreign path=validation-evidence/t/plain.log
foreign path=validation-evidence/t/run.sh
foreign path=validation-evidence/t/unseen.png" ] || { echo "$v: $output"; return 1; }
  done
  printf 'changed' >"$OUT/shot.png"; "$EV" hide "$TASK" >/dev/null
  run "$ROOT/scripts/stage-leftovers.sh" foreign "$TASK"
  grep -qxF 'foreign path=validation-evidence/t/shot.png' <<<"$output"
}

@test "hide follows a changed value, and a second run rewrites nothing" {
  gi="$TASK/validation-evidence/.gitignore"; keep_fixture; image "$OUT" shot.png
  setting text; "$EV" hide "$TASK" >/dev/null; touch -t 202001010000 "$gi"; "$EV" hide "$TASK" >/dev/null
  [ -z "$(find "$gi" -newermt 2021-01-01)" ] || { echo "rewritten"; return 1; }
  setting none; run "$EV" hide "$TASK"; [ "$output" = "hidden files=3" ] || { echo "$output"; return 1; }
  setting all; run "$EV" hide "$TASK"; [ -z "$output" ] && [ ! -e "$gi" ]
}

@test "hide keeps the owner's lines, skips tracked files and survives a move" {
  setting text; image "$OUT" old.png; commit_task; image "$OUT" new.png
  gi="$TASK/validation-evidence/.gitignore"; printf '*.tmp\n' >"$gi"
  run "$EV" hide "$TASK"
  [ "$output" = "hidden files=1" ] && head -1 "$gi" | grep -qxF '*.tmp' && ! grep -qE 'old\.png|^/\.gitignore$' "$gi" || { cat "$gi"; return 1; }
  mkdir -p "$PROJ/Tasks/DONE"; mv "$TASK" "$PROJ/Tasks/DONE/042"
  git -C "$PROJ" check-ignore -q Tasks/DONE/042/validation-evidence/t/new.png || return 1
  TASK="$PROJ/Tasks/DONE/042"; setting all; "$EV" hide "$TASK"; [ "$(cat "$TASK/validation-evidence/.gitignore")" = '*.tmp' ]
}

@test "hide escapes names and hides a decomposed one" {
  setting text
  for n in 'a b.png' 'x[1].png' 'st*r.png' 'q?.png' '#h.png' '!n.png' "$(printf 'e\314\201.png')"; do image "$OUT" "$n"; done
  run "$EV" hide "$TASK"
  [ "$output" = "hidden files=7" ] && [ "$(seen)" = "Task.md
validation-evidence/t/kept.txt" ] || { echo "$output"; seen; return 1; }
}

@test "hide reads each step's own value and enters no repository and no link" {
  setting text; for s in 1 2 3; do mkdir -p "$TASK/$s.step"; printf '# Task\n' >"$TASK/$s.step/Task.md"; image "$TASK/$s.step/phase-evidence/p" s.png; done
  setting all "$TASK/2.step"; git init -q "$TASK/3.step"
  mkdir "$BATS_TEST_TMPDIR/away"; ln -s "$BATS_TEST_TMPDIR/away" "$TASK/plan-evidence"
  run "$EV" hide "$TASK"
  [ "$output" = "hidden files=1" ] && [ -f "$TASK/1.step/phase-evidence/.gitignore" ] || { echo "$output"; return 1; }
  [ ! -e "$TASK/2.step/phase-evidence/.gitignore" ] && [ ! -e "$TASK/3.step/phase-evidence/.gitignore" ] && [ -z "$(ls -A "$BATS_TEST_TMPDIR/away")" ]
}

@test "hide does nothing outside git and in an ignored task folder" {
  setting none; keep_fixture; printf 'Tasks/\n' >"$PROJ/.gitignore"; before="$(find "$TASK" | sort)"
  run --separate-stderr "$EV" hide "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output$stderr" ] && [ "$before" = "$(find "$TASK" | sort)" ] || { echo "$status $output $stderr"; return 1; }
  rm "$PROJ/.gitignore"; mv "$PROJ/.git" "$BATS_TEST_TMPDIR/away.git"
  GIT_CEILING_DIRECTORIES= run --separate-stderr "$EV" hide "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output$stderr" ] && [ "$before" = "$(find "$TASK" | sort)" ] || { echo "$status $output $stderr"; return 1; }
}

@test "hide writes nothing when any settings cannot be read" {
  setting none; keep_fixture; printf '\n## TestScopes\n\n- not a row\n' >>"$PROJ/SPINE.md"
  run --separate-stderr "$EV" hide "$TASK"
  [ "$status" -eq 2 ] && [ -z "$output" ] && grep -qF "$TASK" <<<"$stderr" || { echo "$status $output $stderr"; return 1; }
  [ ! -e "$TASK/validation-evidence/.gitignore" ] || return 1
  cp "$FIX/SPINE.md" "$PROJ/SPINE.md"; mkdir "$TASK/9.step"; printf '# Task\n' >"$TASK/9.step/Task.md"; chmod 000 "$TASK/9.step/Task.md"
  [ ! -r "$TASK/9.step/Task.md" ] || skip "this user reads every file"
  run --separate-stderr "$EV" hide "$TASK"
  [ "$status" -eq 2 ] && grep -qF 9.step <<<"$stderr" && [ ! -e "$TASK/validation-evidence/.gitignore" ] || { echo "$status $output $stderr"; return 1; }
}

@test "hide leaves a name with a line break to git and says so" {
  setting none; mkdir -p "$OUT"; printf 'n\n' >"$OUT/$(printf 'a\nb.md')"; printf 'n\n' >"$OUT/c.md"
  run --separate-stderr "$EV" hide "$TASK"
  [ "$status" -eq 0 ] && [ "$output" = "hidden files=1" ] && grep -qF 'a\nb.md' <<<"$stderr" || { echo "$status $output $stderr"; return 1; }
  [ "$(seen | grep -c 'b\.md')" -eq 1 ]
}

@test "hide enters an evidence folder whose lines git ignores but not all of them, and no folder ignored whole" {
  printf 'validation-evidence/*\n!validation-evidence/t/\n**/phase-evidence/\n' >"$TASK/.gitignore"
  setting text; image "$OUT" shot.png; image "$TASK/phase-evidence/p" s.png
  run "$EV" hide "$TASK"
  [ "$output" = "hidden files=1" ] && [ ! -e "$TASK/phase-evidence/.gitignore" ] || { echo "$output"; return 1; }
  ! grep -qF shot.png <<<"$(seen)"
}

@test "hide replaces its block alone, wherever the owner wrote around it" {
  setting text; image "$OUT" shot.png; gi="$TASK/validation-evidence/.gitignore"
  "$EV" hide "$TASK" >/dev/null; { printf '*.a\r\n'; cat "$gi"; printf '*.b'; } >"$gi.new"; mv "$gi.new" "$gi"
  "$EV" hide "$TASK" >/dev/null
  printf '*.a\r\n*.b\n# spine evidence_commit: begin\n/t/shot.png\n# spine evidence_commit: end\n' | cmp - "$gi" || { cat "$gi"; return 1; }
  # A begin line that lost its end takes no line of the owner's with it.
  printf '# spine evidence_commit: begin\n*.c\n' >"$gi"; "$EV" hide "$TASK" >/dev/null; "$EV" hide "$TASK" >/dev/null
  setting all; "$EV" hide "$TASK"; grep -qxF '*.c' "$gi" && ! grep -qF shot.png "$gi"
}

@test "hide refuses a .gitignore that is a link, and check still names it" {
  setting text; image "$OUT" shot.png; printf '*.x\n' >"$BATS_TEST_TMPDIR/theirs"
  ln -s "$BATS_TEST_TMPDIR/theirs" "$TASK/validation-evidence/.gitignore"
  run --separate-stderr "$EV" hide "$TASK"
  [ "$status" -eq 2 ] && grep -qF 'is not a regular file' <<<"$stderr" && [ -L "$TASK/validation-evidence/.gitignore" ] && [ "$(cat "$BATS_TEST_TMPDIR/theirs")" = '*.x' ] || { echo "$status $stderr"; return 1; }
  run "$EV" check "$TASK"
  [ "$output" = "evidence path=validation-evidence/.gitignore reason=other" ]
}

@test "check passes a .gitignore that holds only the block of hide" {
  setting text; image "$OUT" shot.png; "$EV" hide "$TASK" >/dev/null
  run "$EV" check "$TASK"; [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  printf '*.tmp\n' >>"$TASK/validation-evidence/.gitignore"
  run "$EV" check "$TASK"; [ "$output" = "evidence path=validation-evidence/.gitignore reason=other" ]
}

@test "check names a .gitignore it cannot read, and hide refuses it" {
  [ "$(id -u)" -ne 0 ] || skip "root reads any file"
  setting text; image "$OUT" shot.png; gi="$TASK/validation-evidence/.gitignore"; printf '*.tmp\n' >"$gi"; chmod 000 "$gi"
  run --separate-stderr "$EV" check "$TASK"
  checked="$status $output"
  run --separate-stderr "$EV" hide "$TASK"
  chmod 644 "$gi"
  [ "$checked" = "1 evidence path=validation-evidence/.gitignore reason=other" ] || { echo "$checked"; return 1; }
  [ "$status" -eq 2 ] && [ -z "$output" ] && grep -qF '.gitignore' <<<"$stderr" && [ "$(cat "$gi")" = '*.tmp' ] || { echo "$status $output $stderr"; return 1; }
}

@test "hide empties a .gitignore the index holds instead of deleting it" {
  setting text; image "$OUT" shot.png; "$EV" hide "$TASK" >/dev/null; gi="$TASK/validation-evidence/.gitignore"
  git -C "$PROJ" add -f "$gi"; setting all
  run "$EV" hide "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ -f "$gi" ] && [ ! -s "$gi" ] || { echo "$status $output"; ls -la "$TASK/validation-evidence"; return 1; }
  # The same with no file left to hide.
  setting text; "$EV" hide "$TASK" >/dev/null; [ -s "$gi" ] || return 1
  rm -r "$OUT"; run "$EV" hide "$TASK"
  [ "$status" -eq 0 ] && [ -f "$gi" ] && [ ! -s "$gi" ] || { echo "$status $output"; return 1; }
}

@test "clean in a folder ignored whole keeps documents, scripts and kept files" {
  printf '**/validation-evidence/\n' >"$PROJ/.gitignore"; keep_fixture; image "$OUT" shot.png
  printf 'n\n' >"$OUT/notes.md"; printf 'x' >"$OUT/run.sh"; printf 'x' >"$OUT/clip.mp4"
  printf 'plain\n' >"$OUT/plain.log"; printf 'x' >"$OUT/unseen.png"; commit_task
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(cd "$OUT" && ls -A | LC_ALL=C sort | tr '\n' ' ')" = "app.log clip.mp4 kept.txt notes.md run.sh shot.png " ] || { ls -A "$OUT"; return 1; }
}

@test "clean keeps everything hide hid" {
  setting none; keep_fixture; image "$OUT" shot.png; printf 'n\n' >"$OUT/notes.md"
  "$EV" hide "$TASK" >/dev/null; commit_task
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ ! -e "$OUT/raw" ] && [ -f "$TASK/validation-evidence/.gitignore" ] || { echo "$output"; return 1; }
  [ -f "$OUT/app.log" ] && [ -f "$OUT/shot.png" ] && [ -f "$OUT/kept.txt" ] && [ -f "$OUT/notes.md" ] && [ -z "$(git -C "$PROJ" status --porcelain)" ]
}

@test "clean takes the .gitignore of hide once nothing it hides is left" {
  setting none; mkdir -p "$OUT"; printf 'n\n' >"$OUT/notes.md"; "$EV" hide "$TASK" >/dev/null; commit_task
  rm "$OUT/notes.md"
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ ! -e "$TASK/validation-evidence" ] || { echo "$status $output"; find "$TASK"; return 1; }
}

@test "clean takes a .log link to nothing and keeps one whose target it cannot reach" {
  [ "$(id -u)" -ne 0 ] || skip "root reaches any file"
  printf '*.log\n' >"$PROJ/.gitignore"; mkdir -p "$OUT" "$BATS_TEST_TMPDIR/shut"; printf 'x' >"$BATS_TEST_TMPDIR/shut/f"
  ln -s nowhere "$OUT/gone.log"; ln -s "$BATS_TEST_TMPDIR/shut/f" "$OUT/shut.log"; chmod 000 "$BATS_TEST_TMPDIR/shut"
  run --separate-stderr "$EV" clean "$TASK"
  chmod 755 "$BATS_TEST_TMPDIR/shut"
  [ "$status" -eq 0 ] && [ ! -L "$OUT/gone.log" ] && [ -L "$OUT/shut.log" ] && grep -qF 'shut.log' <<<"$stderr" || { echo "$status $output $stderr"; ls -la "$OUT"; return 1; }
}

@test "local names what stayed on disk, by cause" {
  printf '*.mp4\nbuild/\n**/phase-evidence/\n' >"$PROJ/.gitignore"
  setting text; keep_fixture; image "$OUT" shot.png; "$EV" keep "$FIX/secrets.log" "$TASK/phase-evidence/p" --name m >/dev/null
  mkdir -p "$TASK/build/deep"; for i in 1 2 3; do : >"$TASK/build/deep/$i.o"; done; : >"$TASK/demo.mp4"
  "$EV" hide "$TASK" >/dev/null; commit_task
  mkdir "$TASK/tools"; printf 'x' >"$TASK/tools/scan.py"; printf 'x' >"$OUT/unseen.png"; printf '{}' >"$TASK/Run.json"
  before="$(find "$TASK" | sort)"
  run "$EV" local "$TASK"
  [ "$status" -eq 0 ] && [ "$output" = "local evidence files=1 by=setting
local evidence files=1 by=.gitignore:3:**/phase-evidence/
local path=build/ by=.gitignore:2:build/
local path=demo.mp4 by=.gitignore:1:*.mp4
local path=tools/scan.py by=uncommitted reason=other
local path=validation-evidence/t/unseen.png by=uncommitted reason=unlisted" ] || { echo "$output"; return 1; }
  [ "$before" = "$(find "$TASK" | sort)" ]
}

@test "local says nothing when everything is in git, outside git and in an ignored task folder" {
  keep_fixture; commit_task
  run "$EV" local "$TASK"; [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
  printf 'Tasks/\n' >"$PROJ/.gitignore"; run "$EV" local "$TASK"; [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
  rm -rf "$PROJ/.git"; run "$EV" local "$TASK"; [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "local lists an excluded attachment with a secret and not the files of a step's own repository" {
  commit_task; mkdir "$TASK/Attachments"; printf 'password=FAKE1\n' >"$TASK/Attachments/a.log"
  git init -q "$TASK/3.step"; : >"$TASK/3.step/x.py"
  run "$EV" local "$TASK"
  [ "$output" = "local path=3.step/ by=uncommitted reason=other
local path=Attachments/a.log by=uncommitted reason=secret" ] || { echo "$output"; return 1; }
}

@test "local names an ignored step folder once and does not count the evidence in it" {
  printf '1.step/\n' >"$PROJ/.gitignore"; "$EV" keep "$FIX/secrets.log" "$TASK/1.step/phase-evidence/p" --name m >/dev/null; commit_task
  run "$EV" local "$TASK"
  [ "$status" -eq 0 ] && [ "$output" = "local path=1.step/ by=.gitignore:1:1.step/" ] || { echo "$output"; return 1; }
}

@test "local tells the setting's block from the owner's lines, and names files of a folder that is not ignored itself" {
  setting text; image "$OUT" shot.png; mkdir -p "$TASK/media" "$TASK/void" "$TASK/m/n"; : >"$TASK/media/a.mp4"; : >"$TASK/m/n/b.mp4"; printf 'n\n' >"$OUT/x.tmp"
  printf '*.mp4\n!media/\nvoid/\n' >"$PROJ/.gitignore"; printf '*.tmp\n' >"$TASK/validation-evidence/.gitignore"
  "$EV" hide "$TASK" >/dev/null; commit_task
  run "$EV" local "$TASK"
  [ "$output" = "local evidence files=1 by=setting
local evidence files=1 by=Tasks/ACTIVE/042/validation-evidence/.gitignore:1:*.tmp
local path=m/n/b.mp4 by=.gitignore:1:*.mp4
local path=media/a.mp4 by=.gitignore:1:*.mp4" ] || { echo "$output"; return 1; }
}

@test "local quotes a name with a control character, leaves others as they are, and enters no repository and no link" {
  printf 'clone/\nlink\n' >"$PROJ/.gitignore"; commit_task; mkdir "$BATS_TEST_TMPDIR/away"; : >"$BATS_TEST_TMPDIR/away/f"
  git init -q "$TASK/clone"; : >"$TASK/clone/f"; ln -s "$BATS_TEST_TMPDIR/away" "$TASK/link"
  : >"$TASK/$(printf 'a\nb.txt')"; : >"$TASK/$(printf 'e\314\201 c.txt')"
  run "$EV" local "$TASK"
  [ "$output" = "local path=clone/ by=.gitignore:1:clone/
local path=link by=.gitignore:2:link
local path=\"a\\nb.txt\" by=uncommitted reason=other
$(git -C "$PROJ" -c core.quotePath=false ls-files --others --exclude-standard | sed -n 's/^.*042\/\(.* c\.txt\)$/local path=\1 by=uncommitted reason=other/p')" ] || { echo "$output"; return 1; }
}

@test "local gives the reason of check for a file whose name the disk holds decomposed" {
  commit_task; mkdir -p "$OUT"; printf 'x' >"$OUT/$(printf 'e\314\201.png')"
  run "$EV" local "$TASK"
  [ "$status" -eq 0 ] && [[ "$output" == "local path=validation-evidence/t/"*".png by=uncommitted reason=unlisted" ]] || { echo "$output"; return 1; }
}

@test "local leaves out a tracked file the disk spells in another case, and the index as it was" {
  printf 'n\n' >"$TASK/Notes.txt"; commit_task; mv "$TASK/Notes.txt" "$TASK/n.tmp"; mv "$TASK/n.tmp" "$TASK/notes.txt"
  [ -e "$TASK/Notes.txt" ] || skip "this disk tells case apart"
  git -C "$PROJ" config core.ignorecase false; before="$(sha1_of "$PROJ/.git/index")"
  run "$EV" local "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ "$before" = "$(sha1_of "$PROJ/.git/index")" ] || { echo "$output"; return 1; }
}

# In auto the commit leaves out what foreign names without asking, and the report of local is the only word of it.
@test "local names every file foreign names, once a commit left them out" {
  keep_fixture; image "$OUT" changed.png; printf 'more' >>"$OUT/changed.png"; printf 'x' >"$OUT/unlisted.png"
  printf 'plain\n' >"$OUT/unmarked.log"; : >"$OUT/job.log.pid"
  "$EV" keep "$FIX/secrets.log" "$OUT" --name leaked >/dev/null; printf 'password=FAKE1\n' >>"$OUT/leaked.log"
  mkdir -p "$TASK/phase-evidence/phase-1/raw" "$TASK/tools" "$TASK/Attachments"
  printf 'x\n' >"$TASK/phase-evidence/phase-1/raw/hand.log"; printf '*.tmp\n' >"$TASK/.gitignore"
  : >"$TASK/tools/scan.py"; : >"$TASK/stray.txt"; printf 'password=FAKE1\n' >"$TASK/Attachments/a.txt"
  git init -q "$TASK/clone"; : >"$TASK/clone/f"
  run "$ROOT/scripts/stage-leftovers.sh" foreign "$TASK"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  named="$(sed 's/^foreign path=//' <<<"$output" | LC_ALL=C sort)"
  [ "$named" = ".gitignore
Attachments/a.txt
clone/
phase-evidence/phase-1/raw/hand.log
stray.txt
tools/scan.py
validation-evidence/t/changed.png
validation-evidence/t/job.log.pid
validation-evidence/t/leaked.log
validation-evidence/t/unlisted.png
validation-evidence/t/unmarked.log" ] || { echo "$named"; return 1; }
  X=(-- . ':(exclude,glob)**/Run.json'); named_paths=(); while IFS= read -r path; do named_paths+=("$path"); done <<<"$named"
  while IFS= read -r path; do X+=("$path"); done < <("$ROOT/scripts/task-size.sh" exclude "$TASK" "${named_paths[@]}")
  [ "${#X[@]}" -eq $((3 + ${#named_paths[@]})) ] || { printf '%s\n' "${X[@]}"; return 1; }
  git -C "$TASK" add -A "${X[@]}"; git -C "$TASK" -c user.email=t@t -c user.name=t commit -qm docs "${X[@]}"
  run "$EV" local "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ "$(sed 's/^local path=\(.*\) by=uncommitted reason=[a-z]*$/\1/' <<<"$output" | LC_ALL=C sort)" = "$named" ] || { echo "$output"; return 1; }
  for l in '.gitignore by=uncommitted reason=other' 'raw/hand.log by=uncommitted reason=other' 'changed.png by=uncommitted reason=changed' \
           'unlisted.png by=uncommitted reason=unlisted' 'leaked.log by=uncommitted reason=secret' \
           'unmarked.log by=uncommitted reason=unmarked' 'Attachments/a.txt by=uncommitted reason=secret'; do
    grep -qF -- "$l" <<<"$output" || { echo "no line ends in: $l"; echo "$output"; return 1; }
  done
}

@test "local names a committed file whose new version a commit left out, and no longer once it is committed" {
  keep_fixture; mkdir "$TASK/Attachments"; printf 'fine\n' >"$TASK/Attachments/a b.txt"; : >"$OUT/run.sh"
  printf 'password=FAKE0\n' >"$TASK/Attachments/old.txt"; commit_task
  printf 'password=FAKE1\n' >>"$OUT/app.log"; printf 'token=FAKE9\n' >>"$TASK/Attachments/a b.txt"; printf 'ls\n' >>"$OUT/run.sh"
  : >"$TASK/stray.txt"
  run "$EV" local "$TASK"
  [ "$status" -eq 0 ] && [ "$output" = "local path=stray.txt by=uncommitted reason=other
local path=Attachments/a b.txt by=changed reason=secret
local path=validation-evidence/t/app.log by=changed reason=secret" ] || { echo "$status $output"; return 1; }
  rm "$TASK/stray.txt"; commit_task
  run "$EV" local "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

@test "local leaves out raw/ and .gitignore that git ignores, and Run.json and .DS_Store always" {
  keep_fixture; commit_task
  printf '.gitignore\n' >"$TASK/.gitignore"; printf '{}' >"$TASK/Run.json"; : >"$TASK/.DS_Store"
  [ -f "$OUT/raw/app.log" ]
  run "$EV" local "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

@test "local stops on a folder that is no task" {
  mkdir "$BATS_TEST_TMPDIR/loose"
  run "$EV" local "$BATS_TEST_TMPDIR/loose"; [ "$status" -eq 2 ] && [[ "$output" == *"not a task folder"* ]] || { echo "$output"; return 1; }
  run "$EV" local; [ "$status" -eq 2 ]
}

@test "clean keeps the images beside a kept.txt that is a link to nothing, and says so" {
  printf '*.png\n' >"$PROJ/.gitignore"; mkdir -p "$OUT"; printf 'x' >"$OUT/a.png"; ln -s nowhere "$OUT/kept.txt"
  run --separate-stderr "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -f "$OUT/a.png" ] && [ -L "$OUT/kept.txt" ] && grep -qF 'validation-evidence/t/kept.txt cannot be read' <<<"$stderr" || { echo "$status $output $stderr"; return 1; }
}

@test "hide takes the run's own value over the task's and over a step's" {
  setting none; image "$OUT" shot.png; printf 'n\n' >"$OUT/notes.md"
  for s in 1 2; do mkdir -p "$TASK/$s.step"; image "$TASK/$s.step/phase-evidence/p" s.png; done
  setting all "$TASK/1.step"
  run --separate-stderr "$EV" hide "$TASK" --set evidence_commit=text
  [ "$status" -eq 0 ] && [ "$output" = "hidden files=3" ] && [ -z "$stderr" ] || { echo "$status $output $stderr"; return 1; }
  [ "$(seen | grep -c 'notes\.md$')" -eq 1 ] && ! seen | grep -q '\.png$' || { seen; return 1; }
  # The run's all beats the project's, the task's and a step's own value, and takes the blocks away.
  setting none "$TASK/1.step"
  run "$EV" hide --set evidence_commit=all "$TASK"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ "$(seen | grep -c '\.png$')" -eq 3 ] || { echo "$status $output"; seen; return 1; }
}

@test "hide refuses another --set and a value the resolver does not take" {
  setting text; image "$OUT" shot.png
  for pair in evidence_cleanup=keep evidence_commit=txt evidence_commit= evidence_commit 'evidence_commit.x=text'; do
    run "$EV" hide "$TASK" --set "$pair"
    [ "$status" -eq 2 ] && grep -qF -- "--set $pair" <<<"$output" && [ ! -e "$TASK/validation-evidence/.gitignore" ] || { echo "$pair: $status $output"; return 1; }
  done
  run "$EV" hide "$TASK" --set; [ "$status" -eq 2 ] || return 1
  run "$EV" hide "$TASK" --all; [ "$status" -eq 2 ]
}

@test "hide says which Task.md line gave no value, once, and the resolver's value applies" {
  image "$OUT" shot.png; mkdir "$TASK/1.step"; image "$TASK/1.step/phase-evidence/p" s.png; setting text
  for line in '[EVIDENCE_COMMIT] = none' '  [EVIDENCE_COMMIT] = [none]'; do
    printf '# Task\n%s\n' "$line" >"$TASK/1.step/Task.md"
    run --separate-stderr "$EV" hide "$TASK"
    [ "$status" -eq 0 ] && [ "$output" = "hidden files=2" ] || { echo "$line: $status $output"; return 1; }
    [ "$(wc -l <<<"$stderr")" -eq 1 ] && [[ "$stderr" == "$TASK/1.step/Task.md:2 [EVIDENCE_COMMIT]: '"*"is not in the form the resolver reads, skipped; write [EVIDENCE_COMMIT] = [none] at the start of the line" ]] || { echo "$line: $stderr"; return 1; }
    run --separate-stderr "$EV" hide "$TASK" --set evidence_commit=none
    [ "$status" -eq 0 ] && [ -z "$stderr" ] || { echo "$line, --set: $status $stderr"; return 1; }
  done
}

@test "hide says an epic's bad line once for the epic and its steps, and names the file of an unknown word" {
  for s in 1 2; do mkdir "$TASK/$s.step"; printf '# Task\n' >"$TASK/$s.step/Task.md"; done
  printf '# Task\n[EVIDENCE_COMMIT] = none\n' >"$TASK/Task.md"
  run --separate-stderr "$EV" hide "$TASK"
  [ "$status" -eq 0 ] && [ "$(wc -l <<<"$stderr")" -eq 1 ] || { echo "$status $stderr"; return 1; }
  # The resolver calls every task file Task.md when it names an unknown word, so hide says which one it is.
  setting text; for s in 1 2; do setting txt "$TASK/$s.step"; done
  run --separate-stderr "$EV" hide "$TASK"
  for s in 1 2; do
    grep -qF "[EVIDENCE_COMMIT] in $TASK/$s.step/Task.md is no value the resolver takes, so text applies" <<<"$stderr" || { echo "$s: $stderr"; return 1; }
  done
}

# The files of a refused commit stay in the index, and hide leaves alone what the index holds.
@test "after a refused commit a reset lets hide take the images out of the next one" {
  printf '#!/bin/sh\n! git diff --cached --name-only | grep -q "\\.png$"\n' >"$PROJ/.git/hooks/pre-commit"; chmod +x "$PROJ/.git/hooks/pre-commit"
  git -C "$PROJ" config core.hooksPath "$PROJ/.git/hooks"
  image "$OUT" shot.png
  docs() { git -C "$TASK" add -A -- .; git -C "$TASK" -c user.email=t@t -c user.name=t commit -qm docs -- .; }
  staged() { git -C "$TASK" diff --cached --quiet -- .; }   # 1: something is staged in the task folder
  # Once in a repository with no commit yet, once with one.
  for n in 1 2; do
    staged || { echo "$n: staged before the commit"; return 1; }
    setting all; "$EV" hide "$TASK"; ! docs || { echo "$n: the hook let the image in"; return 1; }
    setting text
    run "$EV" hide "$TASK"; [ -z "$output" ] || { echo "$n: hide took a staged file without the reset"; return 1; }
    run staged; [ "$status" -eq 1 ] || { echo "$n: the staged files are not seen: $status"; return 1; }
    git -C "$TASK" reset -q -- . && staged || { echo "$n: reset failed"; return 1; }
    run "$EV" hide "$TASK"; [ "$output" = "hidden files=$n" ] || { echo "$n: $output"; return 1; }
    docs || { echo "$n: the commit was refused"; return 1; }
    ! git -C "$PROJ" log --name-only --format= | grep -q '\.png$' && [ -f "$OUT/shot.png" ] && [ -z "$(git -C "$TASK" status --porcelain -- .)" ] || { echo "$n:"; git -C "$PROJ" log --name-only --format=; git -C "$PROJ" status --porcelain; return 1; }
    image "$OUT" two.png
  done
}

@test "local counts by rule more than five entries of one rule, and names up to five" {
  printf '*.mp4\nbuild/\n*.tmp\n' >"$PROJ/.gitignore"; mkdir -p "$TASK/build"; : >"$TASK/build/x.o"
  for i in 1 2 3 4 5; do : >"$TASK/$i.mp4"; done; mkdir -p "$OUT"; : >"$OUT/e.tmp"; printf 'n\n' >"$TASK/Done.md"; commit_task
  for i in 1 2 3 4 5 6 7; do : >"$TASK/n$i.txt"; done
  run "$EV" local "$TASK"
  [ "$status" -eq 0 ] && [ "$(grep -c '^local path=[1-5]\.mp4 by=\.gitignore:1:\*\.mp4$' <<<"$output")" -eq 5 ] && ! grep -q '^local files=' <<<"$output" || { echo "$output"; return 1; }
  : >"$TASK/6.mp4"
  run "$EV" local "$TASK"
  [ "$status" -eq 0 ] && [ "$output" = "local evidence files=1 by=.gitignore:3:*.tmp
local files=6 by=.gitignore:1:*.mp4
local path=build/ by=.gitignore:2:build/
$(for i in 1 2 3 4 5 6 7; do echo "local path=n$i.txt by=uncommitted reason=other"; done)" ] || { echo "$output"; return 1; }
}

@test "clean keeps an unkept screenshot the size limit holds, and local names it" {
  mkdir -p "$OUT"; printf 'x' >"$OUT/unseen.png"; printf 'x' >"$TASK/demo.mov"
  "$ROOT/scripts/task-size.sh" hold "$TASK" validation-evidence/t/unseen.png demo.mov; commit_task
  "$EV" clean "$TASK"; [ -f "$OUT/unseen.png" ] || return 1
  run "$EV" local "$TASK"
  [ "$output" = "local path=demo.mov by=size
local path=validation-evidence/t/unseen.png by=size" ] || { echo "$output"; return 1; }
}

@test "clean keeps what the size limit holds in a step and in raw, takes the drafts beside, and local names it" {
  mkdir -p "$TASK/1.step/phase-evidence/raw"; cd "$TASK/1.step/phase-evidence"; : >raw/a.log; : >b.png; : >c.png; cd "$ROOT"
  "$ROOT/scripts/task-size.sh" hold "$TASK" 1.step/phase-evidence/raw/a.log 1.step/phase-evidence/b.png
  "$EV" raw "$TASK/1.step/phase-evidence" >/dev/null; : >"$TASK/1.step/phase-evidence/raw/d.log"; printf 'c.png\n' >"$PROJ/.gitignore"; commit_task
  run "$EV" clean "$TASK"
  [ "$(cd "$TASK/1.step" && find . -type f | LC_ALL=C sort | tr '\n' ' ')" = "./.gitignore ./phase-evidence/b.png ./phase-evidence/raw/.gitignore ./phase-evidence/raw/a.log " ] || { echo "$output"; find "$TASK"; return 1; }
  run "$EV" local "$TASK"
  [ "$output" = "local path=1.step/phase-evidence/b.png by=size
local path=1.step/phase-evidence/raw/a.log by=size" ] || { echo "$output"; return 1; }
}

@test "local names each file the size limit holds, however many, and counts none of them by rule" {
  printf '*.mp4\n' >"$PROJ/.gitignore"; for i in 1 2 3 4 5 6; do : >"$TASK/$i.mp4"; done
  mkdir -p "$OUT"; for i in 1 2 3 4 5 6 7; do : >"$TASK/h$i.mov"; done; : >"$OUT/e.mp4"; : >"$TASK/a.txt"
  "$ROOT/scripts/task-size.sh" hold "$TASK" h1.mov h2.mov h3.mov h4.mov h5.mov h6.mov h7.mov 6.mp4 validation-evidence/t/e.mp4
  run "$EV" local "$TASK"
  [ "$status" -eq 0 ] && [ "$output" = "local path=6.mp4 by=size
$(for i in 1 2 3 4 5 6 7; do echo "local path=h$i.mov by=size"; done)
local path=validation-evidence/t/e.mp4 by=size
$(for i in 1 2 3 4 5; do echo "local path=$i.mp4 by=.gitignore:1:*.mp4"; done)
local path=Task.md by=uncommitted reason=other
local path=a.txt by=uncommitted reason=other" ] || { echo "$output"; return 1; }
}

@test "clean removes nothing and exits 2 when it cannot read what the size limit holds, and local still answers" {
  [ "$(id -u)" -ne 0 ] || skip "root reads any file"
  keep_fixture; : >"$TASK/demo.mov"; "$ROOT/scripts/task-size.sh" hold "$TASK" demo.mov; commit_task; chmod 000 "$TASK/.gitignore"
  run "$EV" clean "$TASK"; local cleaned=$status
  run "$EV" local "$TASK"
  chmod 644 "$TASK/.gitignore"
  [ "$cleaned" -eq 2 ] && [ -f "$OUT/raw/app.log" ] && [ "$status" -eq 0 ] || { echo "$cleaned $status $output"; return 1; }
}

# The size limit's block in <folder>'s .gitignore, its lines as the owner wrote them; the end line only without `open`.
size_block() {   # <folder> <open|closed> <line>...
  local at="$1" end="$2"; shift 2
  { printf '%s\n' '# spine task_size: begin' "$@"; [ "$end" = open ] || echo '# spine task_size: end'; } >"$at/.gitignore"
}

@test "clean keeps what a line the owner wrote in the size limit's block hides, takes the draft beside, and local names it" {
  local e=validation-evidence/t case line end
  for case in "closed /$e/a*.png" "closed /$e/a.png " "closed a.png" "open /$e/a.png" "open /$e/a*.png"; do
    end="${case%% *}" line="${case#* }"
    mkdir -p "$OUT"; printf 'x' >"$OUT/a.png"; printf 'x' >"$OUT/b.png"
    printf 'b.png\n' >"$PROJ/.gitignore"; size_block "$TASK" "$end" "$line"; commit_task
    run "$EV" clean "$TASK"
    [ "$status" -eq 0 ] && [ -f "$OUT/a.png" ] && [ ! -e "$OUT/b.png" ] || { echo "[$case] $output"; ls "$OUT"; return 1; }
    run "$EV" local "$TASK"
    [ "$output" = "local path=$e/a.png by=size" ] || { echo "[$case] $output"; return 1; }
  done
}

@test "clean keeps a folder the size limit's block names, raw logs in it too, and local names the files" {
  mkdir -p "$TASK/plan-evidence" "$TASK/shots"; keep_fixture; printf 'x' >"$OUT/a.png"; printf 'x' >"$TASK/plan-evidence/b.png"; : >"$TASK/shots/v.mov"
  : >"$OUT/raw/.DS_Store"; printf 'b.png\n' >"$PROJ/.gitignore"; size_block "$TASK" closed /validation-evidence/t/ /shots/; commit_task
  "$EV" clean "$TASK"
  [ -f "$OUT/a.png" ] && [ -f "$OUT/raw/app.log" ] && [ ! -e "$TASK/plan-evidence" ] || { find "$TASK"; return 1; }
  run "$EV" local "$TASK"
  [ "$output" = "local path=shots/ by=size
local path=validation-evidence/t/a.png by=size
local path=validation-evidence/t/app.log by=size
local path=validation-evidence/t/raw/app.log by=size" ] || { echo "$output"; return 1; }
}

@test "clean keeps what the size limit's block hides when a line of another file wins in git, and a step's file its epic's block hides" {
  mkdir -p "$OUT/raw" "$TASK/1.step/phase-evidence"; printf '*\n' >"$OUT/raw/.gitignore"; : >"$OUT/raw/a.log"; : >"$OUT/raw/b.log"
  : >"$TASK/1.step/phase-evidence/s.png"; : >"$TASK/1.step/phase-evidence/d.png"; printf 'd.png\n' >"$PROJ/.gitignore"
  size_block "$TASK" closed '/validation-evidence/t/raw/a*' '/1.step/*/s.png'; commit_task
  run "$EV" clean "$TASK"
  [ "$(cd "$TASK" && find . -name '*.log' -o -name '*.png' | LC_ALL=C sort | tr '\n' ' ')" = "./1.step/phase-evidence/s.png ./validation-evidence/t/raw/a.log " ] || { echo "$output"; find "$TASK"; return 1; }
}

@test "clean takes a draft the size limit's block takes back with a negated line" {
  mkdir -p "$OUT"; : >"$OUT/a.png"; : >"$OUT/b.png"; mkdir -p "$TASK/validation-evidence"; printf 'b.png\n' >"$TASK/validation-evidence/.gitignore"
  size_block "$TASK" closed '/validation-evidence/t/*.png' '!/validation-evidence/t/b.png'; commit_task
  "$EV" clean "$TASK"; [ -f "$OUT/a.png" ] && [ ! -e "$OUT/b.png" ]
}

@test "clean removes nothing and exits 2 when git does not say where the size limit's block lies, and local still answers" {
  local e="$TASK/1.step/phase-evidence" real; real="$(command -v git)"
  mkdir -p "$e" "$BATS_TEST_TMPDIR/bin"; : >"$e/a.png"; : >"$e/b.png"; printf '*.png\n' >"$PROJ/.gitignore"
  size_block "$TASK/1.step" closed '/phase-evidence/a*.png'; commit_task
  # Fails the one question about the step's place in the work tree; every other call is git's own.
  printf '#!/bin/sh\ncase "$*" in *"/1.step rev-parse --is-inside-work-tree"*) exit 128 ;; esac\nexec "%s" "$@"\n' "$real" >"$BATS_TEST_TMPDIR/bin/git"
  chmod +x "$BATS_TEST_TMPDIR/bin/git"
  PATH="$BATS_TEST_TMPDIR/bin:$PATH" run --separate-stderr "$EV" clean "$TASK"
  [ "$status" -eq 2 ] && [ -f "$e/a.png" ] && [ -f "$e/b.png" ] && [[ "$stderr" == "evidence: clean: "*1.step* ]] || { echo "$status $output $stderr"; ls "$e"; return 1; }
  PATH="$BATS_TEST_TMPDIR/bin:$PATH" run "$EV" local "$TASK"
  [ "$status" -eq 0 ] && [ "$output" = "local evidence files=1 by=.gitignore:1:*.png
local evidence files=1 by=Tasks/ACTIVE/042/1.step/.gitignore:2:/phase-evidence/a*.png" ] || { echo "$status $output"; return 1; }
  run "$EV" clean "$TASK"
  [ "$status" -eq 0 ] && [ -f "$e/a.png" ] && [ ! -e "$e/b.png" ]
}
