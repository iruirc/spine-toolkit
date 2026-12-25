#!/usr/bin/env bats
# A run's own words live in <task dir>/Run.json: free directives, each addressed to a stage, and the
# owner's decisions on review findings, each keyed by the finding ids it names. scripts/run-file.sh
# is the only thing that reads and writes that file, so what a stage is handed is the script's
# output and never a model's retelling. These hold its commands. Russian words never appear in this
# file: lint-i18n.sh keeps Cyrillic out of it.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  RF="$ROOT/scripts/run-file.sh"
  TASK="$BATS_TEST_TMPDIR/task"
  RUN="$TASK/Run.json"
  R="$BATS_TEST_TMPDIR/Review.md"
  mkdir -p "$TASK"
  cat >"$R" <<'MD'
[REVIEW_STATUS] = APPROVED

## Summary

The cart screen is nearly right.

## Findings

### Major

**D4. Total goes below zero**

**Impact:** a shopper who removes the last item sees a negative total.

### Minor

- **m1 — Label overlaps the price**
- **m2 — Icon is a pixel off**
- **m6 — Title is 12 pt**
- **m7 — Subtitle is 12 pt**
MD
}

# jv <file> <python expression over d>: the expression's value as compact JSON. dec(d) is the
# decisions without the titles the file keeps beside them.
jv() {
  python3 -c 'import json,sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
dec = lambda d: [{k: x[k] for k in ("ids", "text")} for x in d["decisions"]]
print(json.dumps(eval(sys.argv[2]), ensure_ascii=False, separators=(",", ":")))' "$1" "$2"
}

# decide <reply> [<--only ids>...]: the typed reply to add-decision.
decide() {
  local reply="$1"; shift
  printf '%s' "$reply" | "$RF" add-decision "$TASK" --review "$R" "$@"
}

unescape() { python3 -c 'import sys; print(sys.argv[1].encode("ascii").decode("unicode_escape"))' "$1"; }

directive() { printf '%s' "$2" | "$RF" add-directive "$TASK" --stage "$1"; }
gate() { printf '%s' "$1" | "$RF" add-gate "$TASK"; }

@test "a decision holds only the words said of its ids" {
  decide 'fix m1 m2: add a test; m6; m7: leave'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1","m2"],"text":"fix\nadd a test"},{"ids":["m6"],"text":"fix"}]' ] \
    || { jv "$RUN" 'dec(d)'; return 1; }
}

@test "a bare id gets no decision and a left id's words reach none" {
  decide 'm1; m2: rename; m6: leave'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m2"],"text":"rename"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
}

@test "an id in two lists gets both pieces, each list its own decision" {
  decide 'm1 m2: a; m1: b'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1"],"text":"a\nb"},{"ids":["m2"],"text":"a"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
}

@test "a leave phrase the next id took is not the earlier id's" {
  decide 'm1: rename. Leave m2'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1"],"text":"rename"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
}

@test "a list with a decimal way records it once for both ids" {
  decide 'm1 m2: move it 1.5 cm'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1","m2"],"text":"move it 1.5 cm"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
}

@test "a sign before a digit stays and a leading separator after a line break stays" {
  decide 'm1: -5 pt'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1"],"text":"-5 pt"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
  decide "$(printf 'm2:\n- raise it\n- and lower')"
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1"],"text":"-5 pt"},{"ids":["m2"],"text":"- raise it\n- and lower"}]' ] \
    || { jv "$RUN" 'dec(d)'; return 1; }
  rm "$RUN"
  decide 'm1 — rename'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1"],"text":"rename"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
}

@test "a reply of only bare ids takes them off older decisions and records nothing" {
  decide 'm1 m2: a'
  decide 'm1'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m2"],"text":"a"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
}

@test "a reply of only bare ids with no file creates none and exits 0" {
  run decide 'm1 m2'
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ ! -e "$RUN" ]
}

@test "a leave phrase a mention took reaches no piece, the reply's opening one included" {
  decide 'leave m1 m2; m6: rename'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m6"],"text":"rename"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
}

@test "words after a left id go to the next id, never to the left one" {
  for reply in 'skip m6; fix m1' 'leave m6. fix m1' 'leave m6, fix m1'; do
    rm -f "$RUN"
    decide "$reply"
    [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1"],"text":"fix"}]' ] || { echo "$reply"; jv "$RUN" 'dec(d)'; return 1; }
  done
}

@test "a leave phrase before a breaker stays in the earlier id's way" {
  decide 'm2: rename the helper, the test can stay, leave it; m6'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m2"],"text":"rename the helper, the test can stay, leave it"}]' ] \
    || { jv "$RUN" 'dec(d)'; return 1; }
}

@test "a way that names another finding is recorded whole" {
  decide 'm2: apply the same guard as D4 in the parser; m6'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m2"],"text":"apply the same guard as D4 in the parser"}]' ] \
    || { jv "$RUN" 'dec(d)'; return 1; }
  rm "$RUN"
  decide 'm2: reuse the helper m6 adds, then drop the copy'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m2"],"text":"reuse the helper m6 adds, then drop the copy"}]' ] \
    || { jv "$RUN" 'dec(d)'; return 1; }
}

@test "a reference is named but records only the way it stands in" {
  run decide 'm2: apply the same guard as D4 in the parser; m6'
  [ "$output" = "$(printf '%s\n' 'named id=m2 bare=0' 'named id=D4 bare=1 ref=1' 'named id=m6 bare=1')" ] || { echo "$output"; return 1; }
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m2"],"text":"apply the same guard as D4 in the parser"}]' ] \
    || { jv "$RUN" 'dec(d)'; return 1; }
  rm "$RUN"
  run decide 'fix m1 and then also m2 please'
  [ "$output" = "$(printf '%s\n' 'named id=m1 bare=0' 'named id=m2 bare=0 ref=1')" ] || { echo "$output"; return 1; }
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1"],"text":"fix\nthen also m2 please"},{"ids":["m2"],"text":"fix"}]' ] \
    || { jv "$RUN" 'dec(d)'; return 1; }
}

@test "a piece loses the connectors it opens or ends with and a lone final period" {
  decide 'skip m2 and fix m1'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1"],"text":"fix"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
  rm "$RUN"; decide 'leave m2 but fix m1'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1"],"text":"fix"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
  rm "$RUN"; decide "leave m2 $(unescape '\u043d\u043e') fix m1"
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1"],"text":"fix"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
  rm "$RUN"; decide 'm1: rename. Leave m2'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1"],"text":"rename"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
  rm "$RUN"; decide 'm1: rename, and m2 fix the test'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1"],"text":"rename"},{"ids":["m2"],"text":"fix the test"}]' ] \
    || { jv "$RUN" 'dec(d)'; return 1; }
  rm "$RUN"; decide "m1: rename, $(unescape '\u0430') m2 fix the test"
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1"],"text":"rename"},{"ids":["m2"],"text":"fix the test"}]' ] \
    || { jv "$RUN" 'dec(d)'; return 1; }
  rm "$RUN"; decide 'm1: rename. m2: rename'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1","m2"],"text":"rename"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
}

@test "a connector alone in a lead or after a leave phrase is no piece of the id" {
  decide 'fix m1 but leave m2'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1"],"text":"fix"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
  rm "$RUN"; decide "$(unescape '\u0438\u0441\u043f\u0440\u0430\u0432\u044c') m1, $(unescape '\u043d\u043e \u043e\u0441\u0442\u0430\u0432\u044c') m2"
  [ "$(jv "$RUN" 'dec(d)')" = "[{\"ids\":[\"m1\"],\"text\":\"$(unescape '\u0438\u0441\u043f\u0440\u0430\u0432\u044c')\"}]" ] \
    || { jv "$RUN" 'dec(d)'; return 1; }
  rm "$RUN"; run decide 'leave m2 but m1'
  [ "$output" = "$(printf '%s\n' 'leave id=m2' 'named id=m1 bare=1')" ] || { echo "$output"; return 1; }
  [ ! -e "$RUN" ]
  run decide 'm1; but m2'
  [ "$output" = "$(printf '%s\n' 'named id=m1 bare=1' 'named id=m2 bare=1')" ] || { echo "$output"; return 1; }
  [ ! -e "$RUN" ]
  decide 'm1: rename. But m2: rename'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1","m2"],"text":"rename"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
}

@test "a piece keeps an ellipsis, ! and ?, an inner period, a lone connector and a leading filler" {
  for reply in 'm1: too verbose, cut it' 'm1: both need it' 'm1: rename...' 'm1: rename..' 'm1: rename!' 'm1: rename?' 'm1: use v1.2 api' 'm1: rename and move' 'm1: but'; do
    rm -f "$RUN"; decide "$reply"
    [ "$(jv "$RUN" 'dec(d)[0]["text"]')" = "\"${reply#m1: }\"" ] || { echo "$reply"; jv "$RUN" 'dec(d)'; return 1; }
  done
  rm -f "$RUN"; decide "$(unescape 'm1: rename\u2026')"
  [ "$(jv "$RUN" 'dec(d)[0]["text"]')" = "\"$(unescape 'rename\u2026')\"" ] || { jv "$RUN" 'dec(d)'; return 1; }
}

# The period goes first, so a joining word before it goes too; after "!", "?" or an ellipsis the
# period goes and the mark stays.
@test "a piece loses a final period before the words that join it, and one after ! or ?" {
  for pair in 'm1: rename, and.|rename' 'm1: fix, ok.|fix' 'm1: rename?.|rename?' 'm1: rename!.|rename!'; do
    rm -f "$RUN"; decide "${pair%%|*}"
    [ "$(jv "$RUN" 'dec(d)[0]["text"]')" = "\"${pair#*|}\"" ] || { echo "$pair"; jv "$RUN" 'dec(d)'; return 1; }
  done
  rm -f "$RUN"; decide "$(unescape 'm1: rename\u2026.')"
  [ "$(jv "$RUN" 'dec(d)[0]["text"]')" = "\"$(unescape 'rename\u2026')\"" ] || { jv "$RUN" 'dec(d)'; return 1; }
}

@test "an id right after a comma names its finding, not a reference" {
  decide 'm1: rename, m2 fix the test'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1"],"text":"rename"},{"ids":["m2"],"text":"fix the test"}]' ] \
    || { jv "$RUN" 'dec(d)'; return 1; }
  rm "$RUN"
  run decide 'm1: rename, m2 leave'
  [ "$output" = "$(printf '%s\n' 'named id=m1 bare=0' 'leave id=m2')" ] || { echo "$output"; return 1; }
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1"],"text":"rename"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
}

@test "a piece loses a trailing filler and a trailing list marker" {
  decide 'm2 and m6: rename, and m7: leave'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m2","m6"],"text":"rename"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
  rm "$RUN"
  decide "$(printf 'm1: foo\n- m2: bar')"
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1"],"text":"foo"},{"ids":["m2"],"text":"bar"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
  rm "$RUN"
  decide 'm1: rename it -'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1"],"text":"rename it"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
}

@test "a new decision on an id takes it off the older one" {
  decide 'm1 m2: a'
  decide 'm1: b'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m2"],"text":"a"},{"ids":["m1"],"text":"b"}]' ]
}

@test "a decision left with no id is dropped" {
  decide 'm1: a'
  decide 'm1 m2: b'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1","m2"],"text":"b"}]' ]
}

@test "contract keeps only the decisions of the round, each with its live ids" {
  decide 'm1: a'
  decide 'm6 m7: c'
  "$RF" round "$TASK" --review "$R" --n 3 --findings m6
  run "$RF" contract "$TASK"
  [ "$status" -eq 0 ]
  printf '%s' "$output" >"$BATS_TEST_TMPDIR/c.json"
  [ "$(jv "$BATS_TEST_TMPDIR/c.json" 'd["decisions"]')" = '[{"ids":["m6"],"text":"c"}]' ]
  [ "$(jv "$BATS_TEST_TMPDIR/c.json" 'd["directives"]')" = '[]' ]
}

@test "without a round contract carries no decision" {
  decide 'm1: a'
  run "$RF" contract "$TASK"
  [ "$status" -eq 0 ]
  [ "$output" = '{"directives": [], "decisions": [], "gates": []}' ]
}

@test "an unknown or missing id leaves the file as it was" {
  decide 'm1: a'
  before="$(shasum "$RUN")"
  run decide 'm9: x'
  [ "$status" -eq 3 ]
  run decide 'just words'
  [ "$status" -eq 1 ]
  [ "$(shasum "$RUN")" = "$before" ]
}

@test "a left id leaves its older decision" {
  decide 'm1 m2: a'
  decide 'm1: leave. m2: b'
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m2"],"text":"b"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
}

@test "a reply that only leaves takes its ids off older decisions and records nothing new" {
  decide 'm1 m2: a'
  run decide 'm1: leave'
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m2"],"text":"a"}]' ] || { jv "$RUN" 'dec(d)'; return 1; }
}

@test "a reply that only leaves creates no file" {
  run decide 'm1: leave'
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
  [ ! -e "$RUN" ] || { cat "$RUN"; return 1; }
}

@test "a failed add-decision creates no file" {
  run decide 'm9: x'
  [ "$status" -eq 3 ]
  [ ! -e "$RUN" ]
}

@test "--only limits the ids a decision can name" {
  run decide 'm1 m2: a' --only m1
  [ "$status" -eq 3 ]
  run decide 'm1: a' --only m1 m2
  [ "$status" -eq 0 ]
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m1"],"text":"a"}]' ]
}

@test "the same directive at the same stage is not added twice; another stage is" {
  directive Validation 'no build'
  directive Validation 'no build'
  directive Review 'no build'
  [ "$(jv "$RUN" 'd["directives"]')" = '[{"stage":"Validation","text":"no build"},{"stage":"Review","text":"no build"}]' ]
}

@test "an empty directive adds nothing" {
  run directive '*' ''
  [ "$status" -eq 0 ]
  [ ! -e "$RUN" ]
}

@test "directives keep the order they were typed in" {
  directive '*' 'first'
  directive Review 'second'
  directive '*' 'third'
  [ "$(jv "$RUN" '[x["text"] for x in d["directives"]]')" = '["first","second","third"]' ]
}

@test "an old string directive reads as one for every stage, and the next write drops the old key" {
  printf '%s' '{"user_directive":"leave Net"}' >"$RUN"
  run "$RF" contract "$TASK"
  [ "$status" -eq 0 ]
  printf '%s' "$output" >"$BATS_TEST_TMPDIR/c.json"
  [ "$(jv "$BATS_TEST_TMPDIR/c.json" 'd["directives"]')" = '[{"stage":"*","text":"leave Net"}]' ]
  directive Review 'look at the cache'
  [ "$(jv "$RUN" '"user_directive" in d')" = 'false' ]
  [ "$(jv "$RUN" 'd["directives"]')" = '[{"stage":"*","text":"leave Net"},{"stage":"Review","text":"look at the cache"}]' ]
}

@test "an empty old string directive reads as none" {
  printf '%s' '{"user_directive":""}' >"$RUN"
  run "$RF" contract "$TASK"
  [ "$output" = '{"directives": [], "decisions": [], "gates": []}' ]
}

@test "init writes the request, range, settings and start" {
  run "$RF" init "$TASK" --request 'fix review 001' --range '{"action":"fix-review","end_stage":null}' --set drive_app=off --set docs=on
  [ "$status" -eq 0 ]
  [ "$(jv "$RUN" 'd["request"]')" = '"fix review 001"' ]
  [ "$(jv "$RUN" 'd["range"]')" = '{"action":"fix-review","end_stage":null}' ]
  [ "$(jv "$RUN" 'd["run_settings"]')" = '{"drive_app":"off","docs":"on"}' ]
  [[ "$(jv "$RUN" 'd["started"]')" =~ ^\"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}[+-][0-9:]{4,5}\"$ ]] || { echo "started: $(jv "$RUN" 'd["started"]')"; return 1; }
}

@test "init over a live file keeps its words" {
  "$RF" init "$TASK" --request first --range '{"a":1}'
  directive Validation 'no build'
  decide 'm6 m7: c'
  "$RF" round "$TASK" --review "$R" --n 2 --findings m6 m7
  "$RF" init "$TASK" --request second --range '{"a":2}' --set drive_app=off
  [ "$(jv "$RUN" 'd["request"]')" = '"second"' ]
  [ "$(jv "$RUN" 'd["range"]')" = '{"a":2}' ]
  [ "$(jv "$RUN" 'd["run_settings"]')" = '{"drive_app":"off"}' ]
  [ "$(jv "$RUN" 'd["directives"]')" = '[{"stage":"Validation","text":"no build"}]' ]
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m6","m7"],"text":"c"}]' ]
  [ "$(jv "$RUN" 'd["round"]')" = '{"n":2,"findings":["m6","m7"]}' ]
}

@test "init needs a request and a range, and a range that is json" {
  run "$RF" init "$TASK" --range '{}'
  [ "$status" -eq 2 ]
  run "$RF" init "$TASK" --request x
  [ "$status" -eq 2 ]
  run "$RF" init "$TASK" --request x --range 'not json'
  [ "$status" -eq 2 ]
  run "$RF" init "$TASK" --request x --range '{}' --set nokey
  [ "$status" -eq 2 ]
  [ ! -e "$RUN" ]
}

@test "set-range rewrites the range and nothing else" {
  "$RF" init "$TASK" --request first --range '{"a":1}' --set drive_app=off
  directive '*' 'keep'
  "$RF" set-range "$TASK" --range '{"a":3}'
  [ "$(jv "$RUN" 'd["range"]')" = '{"a":3}' ]
  [ "$(jv "$RUN" 'd["request"]')" = '"first"' ]
  [ "$(jv "$RUN" 'd["directives"]')" = '[{"stage":"*","text":"keep"}]' ]
  run "$RF" set-range "$TASK"
  [ "$status" -eq 2 ]
}

@test "round records the number and the finding ids" {
  "$RF" round "$TASK" --review "$R" --n 3 --findings m6 D4
  [ "$(jv "$RUN" 'd["round"]')" = '{"n":3,"findings":["m6","D4"]}' ]
  run "$RF" round "$TASK" --review "$R" --n three --findings m6
  [ "$status" -eq 2 ]
  run "$RF" round "$TASK" --findings m6
  [ "$status" -eq 2 ]
}

@test "a later round replaces the earlier one and the decisions of both stay in the file" {
  decide 'm1: a'
  decide 'm6: b'
  "$RF" round "$TASK" --review "$R" --n 1 --findings m1
  "$RF" round "$TASK" --review "$R" --n 2 --findings m6
  run "$RF" contract "$TASK"
  printf '%s' "$output" >"$BATS_TEST_TMPDIR/c.json"
  [ "$(jv "$BATS_TEST_TMPDIR/c.json" 'd["decisions"]')" = '[{"ids":["m6"],"text":"b"}]' ]
  [ "$(jv "$RUN" 'len(d["decisions"])')" = '2' ]
}

@test "no file is empty lists; an unreadable one is exit 2" {
  run "$RF" contract "$TASK"
  [ "$status" -eq 0 ]
  [ "$output" = '{"directives": [], "decisions": [], "gates": []}' ]
  run "$RF" show "$TASK"
  [ "$status" -eq 0 ]
  [ "$output" = '{"directives": [], "decisions": [], "gates": [], "run_settings": {}, "started": ""}' ]
  printf '%s' 'not json {' >"$RUN"
  run --separate-stderr "$RF" contract "$TASK"
  [ "$status" -eq 2 ]
  [ -z "$output" ]
  [[ "$stderr" == run-file:* ]] || { echo "stderr: $stderr"; return 1; }
  run "$RF" show "$TASK"
  [ "$status" -eq 2 ]
  printf '%s' '[1,2]' >"$RUN"
  run "$RF" contract "$TASK"
  [ "$status" -eq 2 ]
}

@test "a write over an unreadable file stops and leaves it" {
  printf '%s' 'not json {' >"$RUN"
  run directive '*' 'x'
  [ "$status" -eq 2 ]
  run decide 'm1: a'
  [ "$status" -eq 2 ]
  run "$RF" round "$TASK" --review "$R" --n 1 --findings m1
  [ "$status" -eq 2 ]
  run "$RF" init "$TASK" --request x --range '{}'
  [ "$status" -eq 2 ]
  [ "$(cat "$RUN")" = 'not json {' ]
}

@test "a write into a folder that is not there is exit 2" {
  run "$RF" init "$BATS_TEST_TMPDIR/nothing" --request x --range '{}'
  [ "$status" -eq 2 ]
  [ ! -e "$BATS_TEST_TMPDIR/nothing" ]
}

@test "show adds the settings and the start to the contract" {
  "$RF" init "$TASK" --request x --range '{}' --set drive_app=off
  directive Review 'look at the cache'
  run "$RF" show "$TASK"
  [ "$status" -eq 0 ]
  printf '%s' "$output" >"$BATS_TEST_TMPDIR/s.json"
  [ "$(jv "$BATS_TEST_TMPDIR/s.json" 'sorted(d)')" = '["decisions","directives","gates","run_settings","started"]' ]
  [ "$(jv "$BATS_TEST_TMPDIR/s.json" 'd["run_settings"]')" = '{"drive_app":"off"}' ]
  [ "$(jv "$BATS_TEST_TMPDIR/s.json" 'd["directives"]')" = '[{"stage":"Review","text":"look at the cache"}]' ]
  [ "$(jv "$BATS_TEST_TMPDIR/s.json" 'd["started"]')" = "$(jv "$RUN" 'd["started"]')" ]
}

@test "delete removes the file, and is fine without one" {
  directive '*' 'x'
  run "$RF" delete "$TASK"
  [ "$status" -eq 0 ]
  [ ! -e "$RUN" ]
  run "$RF" delete "$TASK"
  [ "$status" -eq 0 ]
}

@test "text is kept verbatim" {
  text=$'say "hi"\nthen \\ stop\t«as is»  '
  printf '%s' "$text" | "$RF" add-directive "$TASK" --stage '*'
  "$RF" contract "$TASK" >"$BATS_TEST_TMPDIR/c.json"
  python3 - "$BATS_TEST_TMPDIR/c.json" "$text" <<'PY'
import json, sys
got = json.load(open(sys.argv[1], encoding='utf-8'))['directives']
assert got == [{'stage': '*', 'text': sys.argv[2]}], got
PY
}

@test "a decision's own words are kept verbatim too" {
  reply=$'m6 m7: up by 14 pt,\n"as is" «ok»'
  decide "$reply"
  python3 - "$RUN" "$reply" <<'PY'
import json, sys
got = json.load(open(sys.argv[1], encoding='utf-8'))['decisions']
assert [{'ids': x['ids'], 'text': x['text']} for x in got] == [{'ids': ['m6', 'm7'], 'text': sys.argv[2].split(': ', 1)[1]}], got
PY
}

@test "a trailing newline of the typed text is not part of it" {
  printf 'no build\n' | "$RF" add-directive "$TASK" --stage Validation
  directive Validation 'no build'
  [ "$(jv "$RUN" 'd["directives"]')" = '[{"stage":"Validation","text":"no build"}]' ]
}

@test "a write leaves no temporary file beside Run.json" {
  directive '*' 'x'
  decide 'm1: a'
  [ "$(ls -A "$TASK")" = 'Run.json' ]
}

@test "usage mistakes are exit 2" {
  run "$RF"
  [ "$status" -eq 2 ]
  run "$RF" nothing "$TASK"
  [ "$status" -eq 2 ]
  run "$RF" contract
  [ "$status" -eq 2 ]
  run "$RF" add-directive "$TASK"
  [ "$status" -eq 2 ]
  run "$RF" add-decision "$TASK"
  [ "$status" -eq 2 ]
  run "$RF" add-gate
  [ "$status" -eq 2 ]
  run "$RF" drop-gate "$TASK"
  [ "$status" -eq 2 ]
  run "$RF" grant "$TASK" --gate
  [ "$status" -eq 2 ]
}

@test "the same gate is not added twice and keeps no trailing newline" {
  printf 'ask me before the phone\n' | "$RF" add-gate "$TASK"
  gate 'ask me before the phone'
  [ "$(jv "$RUN" 'd["gates"]')" = '[{"text":"ask me before the phone"}]' ]
}

@test "an empty gate adds nothing" {
  run gate ''
  [ "$status" -eq 0 ]
  [ ! -e "$RUN" ]
}

@test "contract prints every gate with whether the grant allows it" {
  gate a; gate b
  "$RF" grant "$TASK" --gate 1
  run "$RF" contract "$TASK"
  [ "$output" = '{"directives": [], "decisions": [], "gates": [{"text": "a", "allowed": false}, {"text": "b", "allowed": true}]}' ]
}

@test "grant rewrites the whole set, and no --gate empties it" {
  gate a; gate b
  "$RF" grant "$TASK" --gate 0 --gate 1
  "$RF" grant "$TASK" --gate 1
  [ "$(jv "$RUN" 'd["grant"]')" = '[1]' ]
  "$RF" grant "$TASK"
  [ "$(jv "$RUN" 'd.get("grant", [])')" = '[]' ]
}

@test "grant with nothing to grant writes no file" {
  run "$RF" grant "$TASK"
  [ "$status" -eq 0 ]
  [ ! -e "$RUN" ]
  directive '*' x
  before="$(cat "$RUN")"
  run "$RF" grant "$TASK"
  [ "$status" -eq 0 ]
  [ "$(cat "$RUN")" = "$before" ]
  run "$RF" grant "$TASK" --gate 0
  [ "$status" -eq 2 ]
}

@test "drop-gate shifts the grant and drops a granted gate from it" {
  gate a; gate b; gate c
  "$RF" grant "$TASK" --gate 0 --gate 2
  "$RF" drop-gate "$TASK" --gate 0
  [ "$(jv "$RUN" 'd["gates"]')" = '[{"text":"b"},{"text":"c"}]' ]
  [ "$(jv "$RUN" 'd["grant"]')" = '[1]' ]
}

@test "an index that names no gate is exit 2 and changes nothing" {
  gate a
  before="$(cat "$RUN")"
  run "$RF" grant "$TASK" --gate 1;      [ "$status" -eq 2 ]
  run "$RF" drop-gate "$TASK" --gate 3;  [ "$status" -eq 2 ]
  run "$RF" grant "$TASK" --gate x;      [ "$status" -eq 2 ]
  [ "$(cat "$RUN")" = "$before" ]
}

@test "a step takes the epic's gates and its own grant" {
  E="$BATS_TEST_TMPDIR/epic"; S="$E/1.a.step"; mkdir -p "$S"
  printf '%s' 'ask me before the phone' | "$RF" add-gate "$E"
  run "$RF" contract "$S" --directives-from "$E"
  [ "$output" = '{"directives": [], "decisions": [], "gates": [{"text": "ask me before the phone", "allowed": false}]}' ]
  "$RF" grant "$S" --gates-from "$E" --gate 0
  run "$RF" contract "$S" --directives-from "$E"
  [[ "$output" == *'"allowed": true'* ]] || { echo "$output"; return 1; }
}

@test "a gates field that is not a list of texts is unreadable" {
  printf '%s' '{"gates": ["a"]}' >"$RUN"
  run "$RF" contract "$TASK"; [ "$status" -eq 2 ]
  printf '%s' '{"gates": [{"text": "a"}], "grant": ["0"]}' >"$RUN"
  run "$RF" contract "$TASK"; [ "$status" -eq 2 ]
}

@test "a file of the old shape has no gates, and a directive write keeps the gates" {
  printf '%s' '{"directives": [{"stage": "*", "text": "x"}]}' >"$RUN"
  run "$RF" contract "$TASK"
  [[ "$output" == *'"gates": []'* ]] || { echo "$output"; return 1; }
  gate a
  directive '*' y
  [ "$(jv "$RUN" 'd["gates"]')" = '[{"text":"a"}]' ]
}

# retitle <id> <new title>: Review.md rewritten so the finding <id> has another title.
retitle() {
  python3 - "$R" "$1" "$2" <<'PY'
import re, sys
path, fid, title = sys.argv[1:]
text = open(path, encoding='utf-8').read()
text = re.sub(r'(\*\*%s — )[^*]*(\*\*)' % re.escape(fid), lambda m: m.group(1) + title + m.group(2), text)
open(path, 'w', encoding='utf-8').write(text)
PY
}

@test "a decision keeps each id's title from the review, and contract and show never print it" {
  decide 'm1 m2: a'
  [ "$(jv "$RUN" 'd["decisions"][0]["titles"]')" = '{"m1":"Label overlaps the price","m2":"Icon is a pixel off"}' ]
  "$RF" round "$TASK" --review "$R" --n 1 --findings m1 m2
  run "$RF" contract "$TASK"
  [ "$output" = '{"directives": [], "decisions": [{"ids": ["m1", "m2"], "text": "a"}], "gates": []}' ] || { echo "$output"; return 1; }
  run "$RF" show "$TASK"
  [[ "$output" != *titles* ]] || { echo "$output"; return 1; }
}

@test "a re-review that gives an id to another finding takes the old decision off it" {
  decide 'm1 m2: a'
  retitle m1 'Price is clipped'
  "$RF" round "$TASK" --review "$R" --n 2 --findings m1 m2
  [ "$(jv "$RUN" 'd["decisions"]')" = '[{"ids":["m2"],"titles":{"m2":"Icon is a pixel off"},"text":"a"}]' ]
  run "$RF" contract "$TASK"
  printf '%s' "$output" >"$BATS_TEST_TMPDIR/c.json"
  [ "$(jv "$BATS_TEST_TMPDIR/c.json" 'd["decisions"]')" = '[{"ids":["m2"],"text":"a"}]' ]
}

@test "a re-review whose new id names another finding brings no decision to the round" {
  decide 'm1: a'
  retitle m1 'Price is clipped'
  "$RF" round "$TASK" --review "$R" --n 2 --findings m1
  run "$RF" contract "$TASK"
  [ "$output" = '{"directives": [], "decisions": [], "gates": []}' ] || { echo "$output"; return 1; }
  [ "$(jv "$RUN" 'd["decisions"]')" = '[]' ]
}

@test "a re-review that keeps an id's title keeps its decision" {
  decide 'm1: a'
  printf '\nA line the re-review added.\n' >>"$R"
  "$RF" round "$TASK" --review "$R" --n 2 --findings m1
  run "$RF" contract "$TASK"
  printf '%s' "$output" >"$BATS_TEST_TMPDIR/c.json"
  [ "$(jv "$BATS_TEST_TMPDIR/c.json" 'd["decisions"]')" = '[{"ids":["m1"],"text":"a"}]' ]
}

@test "a re-review that no longer lists an id drops its decision" {
  decide 'm1 m6: a'
  python3 - "$R" <<'PY'
import sys
p = sys.argv[1]
t = open(p, encoding='utf-8').read().replace('- **m6 — Title is 12 pt**\n', '')
open(p, 'w', encoding='utf-8').write(t)
PY
  "$RF" round "$TASK" --review "$R" --n 2 --findings m1 m6
  [ "$(jv "$RUN" '[x["ids"] for x in d["decisions"]]')" = '[["m1"]]' ]
}

@test "a decision written before titles were kept stays as it is" {
  printf '%s' '{"decisions": [{"ids": ["m1"], "text": "m1: a"}]}' >"$RUN"
  retitle m1 'Price is clipped'
  "$RF" round "$TASK" --review "$R" --n 1 --findings m1
  [ "$(jv "$RUN" 'd["decisions"]')" = '[{"ids":["m1"],"text":"m1: a"}]' ]
}

# repeat_m1 <title>: Review.md gets a second finding m1 with that title, right after the first.
repeat_m1() {
  python3 - "$R" "$1" <<'PY'
import sys
path, title = sys.argv[1:]
text = open(path, encoding='utf-8').read()
first = '- **m1 — Label overlaps the price**\n'
assert first in text
text = text.replace(first, first + '- **m1 — %s**\n' % title, 1)
open(path, 'w', encoding='utf-8').write(text)
PY
}

@test "a decision on a repeated id keeps both titles and survives the round" {
  repeat_m1 'Price is clipped'
  decide 'm1: a'
  [ "$(jv "$RUN" 'd["decisions"][0]["titles"]')" = '{"m1":["Label overlaps the price","Price is clipped"]}' ]
  "$RF" round "$TASK" --review "$R" --n 1 --findings m1
  run "$RF" contract "$TASK"
  printf '%s' "$output" >"$BATS_TEST_TMPDIR/c.json"
  [ "$(jv "$BATS_TEST_TMPDIR/c.json" 'd["decisions"]')" = '[{"ids":["m1"],"text":"a"}]' ] || { echo "$output"; return 1; }
}

@test "a re-review that removes the repeat drops the decision on it" {
  repeat_m1 'Price is clipped'
  decide 'm1: a'
  python3 - "$R" <<'PY'
import sys
p = sys.argv[1]
t = open(p, encoding='utf-8').read().replace('- **m1 — Price is clipped**\n', '')
open(p, 'w', encoding='utf-8').write(t)
PY
  "$RF" round "$TASK" --review "$R" --n 2 --findings m1
  [ "$(jv "$RUN" 'd["decisions"]')" = '[]' ]
}

@test "titles that are a list of strings load" {
  printf '%s' '{"decisions": [{"ids": ["m1"], "text": "a", "titles": {"m1": ["x", "y"]}}]}' >"$RUN"
  run "$RF" contract "$TASK"
  [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }
}

@test "round needs a review that is there" {
  run "$RF" round "$TASK" --n 1 --findings m1
  [ "$status" -eq 2 ]
  run "$RF" round "$TASK" --review "$BATS_TEST_TMPDIR/none.md" --n 1 --findings m1
  [ "$status" -eq 2 ]
  [ ! -e "$RUN" ]
}

@test "--directives-from takes the directives from the epic's file and the decisions from the step's" {
  EPIC="$BATS_TEST_TMPDIR/epic"
  mkdir -p "$EPIC"
  printf '%s' 'leave Net' | "$RF" add-directive "$EPIC" --stage '*'
  printf '%s' 'from the step' | "$RF" add-directive "$TASK" --stage Review
  decide 'm1: a'
  "$RF" round "$TASK" --review "$R" --n 1 --findings m1
  run "$RF" contract "$TASK" --directives-from "$EPIC"
  [ "$status" -eq 0 ]
  [ "$output" = '{"directives": [{"stage": "*", "text": "leave Net"}], "decisions": [{"ids": ["m1"], "text": "a"}], "gates": []}' ] || { echo "$output"; return 1; }
  run "$RF" show "$TASK" --directives-from "$EPIC"
  printf '%s' "$output" >"$BATS_TEST_TMPDIR/s.json"
  [ "$(jv "$BATS_TEST_TMPDIR/s.json" 'd["directives"]')" = '[{"stage":"*","text":"leave Net"}]' ]
  [ "$(jv "$BATS_TEST_TMPDIR/s.json" 'd["decisions"]')" = '[{"ids":["m1"],"text":"a"}]' ]
}

@test "--directives-from with no file on either side gives that side empty" {
  EPIC="$BATS_TEST_TMPDIR/epic"
  mkdir -p "$EPIC"
  decide 'm1: a'
  "$RF" round "$TASK" --review "$R" --n 1 --findings m1
  run "$RF" contract "$TASK" --directives-from "$EPIC"
  [ "$output" = '{"directives": [], "decisions": [{"ids": ["m1"], "text": "a"}], "gates": []}' ] || { echo "$output"; return 1; }
  printf '%s' 'leave Net' | "$RF" add-directive "$EPIC" --stage '*'
  rm "$RUN"
  run "$RF" contract "$TASK" --directives-from "$EPIC"
  [ "$output" = '{"directives": [{"stage": "*", "text": "leave Net"}], "decisions": [], "gates": []}' ] || { echo "$output"; return 1; }
  printf '%s' 'not json {' >"$EPIC/Run.json"
  run "$RF" contract "$TASK" --directives-from "$EPIC"
  [ "$status" -eq 2 ]
  run "$RF" contract "$TASK" --directives-from
  [ "$status" -eq 2 ]
}

@test "ids, findings, round and titles of another shape are exit 2" {
  for bad in '{"decisions": [{"ids": "m1", "text": "a"}]}' \
             '{"decisions": [{"ids": [1], "text": "a"}]}' \
             '{"decisions": [{"ids": ["m1"], "text": "a", "titles": ["x"]}]}' \
             '{"decisions": [{"ids": ["m1"], "text": "a", "titles": {"m1": 2}}]}' \
             '{"decisions": [{"ids": ["m1"], "text": "a", "titles": {"m1": [2]}}]}' \
             '{"round": [1]}' \
             '{"round": {"n": 1, "findings": "m1"}}' \
             '{"round": {"n": 1, "findings": [1]}}'; do
    printf '%s' "$bad" >"$RUN"
    run --separate-stderr "$RF" contract "$TASK"
    [ "$status" -eq 2 ] || { echo "read: $bad"; return 1; }
    [[ "$stderr" == run-file:* ]] || { echo "stderr for $bad: $stderr"; return 1; }
  done
}

@test "a malformed directive in the epic's file is reported against that file" {
  EPIC="$BATS_TEST_TMPDIR/epic"
  mkdir -p "$EPIC"
  printf '%s' '{"directives": [{"text": "no stage"}]}' >"$EPIC/Run.json"
  run --separate-stderr "$RF" contract "$TASK" --directives-from "$EPIC"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  [[ "$stderr" == *"$EPIC/Run.json"* ]] || { echo "stderr: $stderr"; return 1; }
}

@test "over an unreadable file a reply parse refuses still gets parse's exit, and the file stays" {
  printf '%s' 'not json {' >"$RUN"
  run decide 'm9: x'
  [ "$status" -eq 3 ] || { echo "$status $output"; return 1; }
  run decide 'no id here'
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [ "$(cat "$RUN")" = 'not json {' ]
}

@test "a decision under --only still takes its id off another entry" {
  decide 'm1 m2: a'
  decide 'm1: b' --only m1 m6
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m2"],"text":"a"},{"ids":["m1"],"text":"b"}]' ] \
    || { jv "$RUN" 'dec(d)'; return 1; }
}

# The prompt the owner was shown, written to $BATS_TEST_TMPDIR/prompt; its lines are in $PROMPT_LINES.
shown_prompt() {
  PROMPT_LINES=(
    'm1 — the colour row is 16 pt tall right against the ruler. The layout waits for the designer (question Q1).'
    'If you want the agent to change it, add to the same line what exactly: for example, "m1: raise the gap between the row and the ruler to N pt".'
    'm6 and m7 — the agent fixes them as it sees fit, since you checked them.'
  )
  printf '%s\n' "${PROMPT_LINES[@]}" >"$BATS_TEST_TMPDIR/prompt"
}

@test "add-decision --prompt keeps only the owner's line of a pasted prompt" {
  shown_prompt
  own='D4: rewrite the check on cell count, family and start strength'
  run decide "$(printf '%s\n' "$own" "- ${PROMPT_LINES[0]}" "- ${PROMPT_LINES[1]}" "- ${PROMPT_LINES[2]}")" \
    --prompt "$BATS_TEST_TMPDIR/prompt"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["D4"],"text":"rewrite the check on cell count, family and start strength"}]' ]
  [ "$output" = "$(printf '%s\n' "dropped text=- ${PROMPT_LINES[0]}" "dropped text=- ${PROMPT_LINES[1]}" \
    "dropped text=- ${PROMPT_LINES[2]}" 'named id=D4 bare=0')" ] || { echo "$output"; return 1; }
}

@test "add-decision --prompt of echo alone writes no file" {
  shown_prompt
  run decide "$(cat "$BATS_TEST_TMPDIR/prompt")" --prompt "$BATS_TEST_TMPDIR/prompt"
  [ "$status" -eq 1 ]
  [ ! -e "$RUN" ]
}

@test "add-decision --prompt records a way copied under the owner's id, from either prompt" {
  way='raise ValueError with a message for the caller'
  finding='m2 — Icon is a pixel off'
  prompts=(
    "$(printf '%s\n' 'Pick the findings:' "$finding" "- $way" '- leave it')"
    "$(printf '%s\n' 'Pick the findings:' "$finding" 'Ways: raise ValueError with a message for the caller; leave it')"
  )
  for p in 0 1; do
    printf '%s\n' "${prompts[$p]}" >"$BATS_TEST_TMPDIR/prompt"
    rm -f "$RUN"
    run decide "$(printf '%s\n%s' 'm2:' "$way")" --prompt "$BATS_TEST_TMPDIR/prompt"
    [ "$status" -eq 0 ] || { echo "$p: $output"; return 1; }
    [ "$output" = 'named id=m2 bare=0' ] || { echo "$p: $output"; return 1; }
    [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["m2"],"text":"'"$way"'"}]' ] || { echo "$p: $(cat "$RUN")"; return 1; }
  done
}

@test "add-decision --prompt of a finding line and its way line pasted together writes no file" {
  finding='m2 — Icon is a pixel off'
  printf '%s\n' 'Pick the findings:' "$finding" '- leave the icon as it is' >"$BATS_TEST_TMPDIR/prompt"
  run decide "$(printf '%s\n' "$finding" '- leave the icon as it is')" --prompt "$BATS_TEST_TMPDIR/prompt"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ ! -e "$RUN" ]
}

@test "add-decision --prompt with a prompt file that is missing is usage and writes nothing" {
  run --separate-stderr decide 'm1: a' --prompt "$BATS_TEST_TMPDIR/no-such-prompt"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  [ ! -e "$RUN" ]
  decide 'm2: b'
  before="$(cat "$RUN")"
  run --separate-stderr decide 'm1: a' --prompt "$BATS_TEST_TMPDIR/no-such-prompt"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  [ "$(cat "$RUN")" = "$before" ]
}

@test "add-decision --prompt records a CRLF reply without the carriage returns or the echo line" {
  shown_prompt
  run decide "$(printf 'D4: rewrite the check\r\n- %s\r\nsecond line of mine\r\n' "${PROMPT_LINES[2]}")" \
    --prompt "$BATS_TEST_TMPDIR/prompt"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["D4"],"text":"rewrite the check\nsecond line of mine"}]' ] \
    || { cat "$RUN"; return 1; }
  [[ "$(cat "$RUN")" != *'\r'* ]] || { cat "$RUN"; return 1; }
}

@test "add-decision --prompt records the kept text without the blank lines the echo left" {
  shown_prompt
  reply="$(printf '%s\n' "- ${PROMPT_LINES[0]}" '' 'D4: first' '' 'second' '' "- ${PROMPT_LINES[2]}" '')"
  run decide "$reply" --prompt "$BATS_TEST_TMPDIR/prompt"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(jv "$RUN" 'dec(d)')" = '[{"ids":["D4"],"text":"first\n\nsecond"}]' ] || { cat "$RUN"; return 1; }
}

# accept-validation: a project with a config, a code repository and a tasks repository, the task
# inside it with its Run.json started.
accept_setup() {
  PROJ="$BATS_TEST_TMPDIR/proj"
  TASK="$PROJ/Tasks/ACTIVE/001-x"
  RUN="$TASK/Run.json"
  mkdir -p "$TASK"
  printf '## Paths\n\n- External packages: /Packages/*\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf 'Packages/\nTasks/\n' >"$PROJ/.gitignore"
  repo "$PROJ" .gitignore
  # Committed, so the code repository is clean at the consent.
  git -C "$PROJ" add CLAUDE-spine-toolkit.md
  git -C "$PROJ" -c user.name=t -c user.email=t@t commit -qm config
  repo "$PROJ/Tasks" tasks.txt
  "$RF" init "$TASK" --request run --range '[]'
  failed
}

# The Validation.md of a FAILED the owner can repeat, over the code as it stands now.
failed() {
  printf '[VALIDATION_STATUS] = FAILED\n\n%s\n' "$("$ROOT/scripts/task-ranges.sh" tips "$TASK" --kind failed)" \
    >"$TASK/Validation.md"
}

repo() { git -C "$1" init -q -b main; commit "$1" "$2"; }

commit() { # $1 repository, $2 file inside it: one commit that touches only that file
  echo "$2 $RANDOM" >>"$1/$2"
  git -C "$1" add -- "$2"
  git -C "$1" -c user.name=t -c user.email=t@t commit -qm "$2"
}

F='[{"repository": ".", "module": "Core", "test": "CoreTests/testClock", "entry": "KF-5", "message": "the commit removes it"}]'
W='{"repository": ".", "module": "Core", "how": "HostRunner", "why": "it has a window"}'
accepted() { "$RF" contract "$TASK" | python3 -c 'import json,sys; a=json.load(sys.stdin).get("validation_accepted"); print("none" if a is None else "%d %d" % (len(a["failures"]), len(a["rerun"])))'; }

@test "a consent reaches the contract, and a code commit drops the failure but not the way" {
  accept_setup
  [ "$(accepted)" = none ]
  "$RF" accept-validation "$TASK" --failures "$F" --rerun "$W"
  [ "$(accepted)" = '1 1' ]
  "$RF" accept-validation "$TASK" --failures "$F" --rerun "$W"
  [ "$(accepted)" = '1 1' ] || { echo "a repeat was added twice"; return 1; }
  commit "$PROJ/Tasks" doc.md
  [ "$(accepted)" = '1 1' ] || { echo "a documents commit dropped the consent"; return 1; }
  commit "$PROJ" code.txt
  [ "$(accepted)" = '0 1' ]
}

@test "a documents commit in a tasks folder of the code repository keeps the consent" {
  accept_setup
  rm -rf "$PROJ/Tasks/.git"
  printf 'Packages/\n' >"$PROJ/.gitignore"
  git -C "$PROJ" -c user.name=t -c user.email=t@t commit -qm track .gitignore
  failed
  "$RF" accept-validation "$TASK" --failures "$F"
  commit "$PROJ" Tasks/doc.md
  [ "$(accepted)" = '1 0' ]
}

@test "an uncommitted edit made after the consent, or a rewritten history, drops the failure" {
  accept_setup
  "$RF" accept-validation "$TASK" --failures "$F"
  echo x >>"$PROJ/.gitignore"; [ "$(accepted)" = none ]
  git -C "$PROJ" checkout -q -- .gitignore; [ "$(accepted)" = '1 0' ]
  git -C "$PROJ" -c user.name=t -c user.email=t@t commit -q --amend -m other; [ "$(accepted)" = none ]
  "$RF" accept-validation "$TASK" --rerun "$W"
  [ "$(accepted)" = '0 1' ] || { echo "the way went with the failure"; return 1; }
}

@test "a repository gone drops the failure and leaves exit 0" {
  accept_setup
  mkdir -p "$PROJ/Packages/Core"
  repo "$PROJ/Packages/Core" core.txt
  failed
  "$RF" accept-validation "$TASK" --failures "$F" --rerun "$W"
  [ "$(accepted)" = '1 1' ]
  rm -rf "$PROJ/Packages/Core"
  run "$RF" contract "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(accepted)" = '0 1' ]
}

@test "a consent given over uncommitted work holds until another repository gets some" {
  accept_setup
  mkdir -p "$PROJ/Packages/Core"
  repo "$PROJ/Packages/Core" core.txt
  failed
  echo x >>"$PROJ/.gitignore"
  "$RF" accept-validation "$TASK" --failures "$F"
  [ "$(accepted)" = '1 0' ] || { echo "the work under way at the consent dropped it"; return 1; }
  echo x >>"$PROJ/Packages/Core/core.txt"
  [ "$(accepted)" = none ]
}

# The scripts with task-ranges.sh behind a wrapper that writes each call's command to $CALLS, and
# answers batch with exit 2 while $BATCH_FAILS is there.
wrap_ranges() {
  CALLS="$BATS_TEST_TMPDIR/calls" BATCH_FAILS="$BATS_TEST_TMPDIR/batch-fails"
  cp -R "$ROOT/scripts" "$BATS_TEST_TMPDIR/scripts"
  mv "$BATS_TEST_TMPDIR/scripts/task-ranges.sh" "$BATS_TEST_TMPDIR/scripts/real-ranges.sh"
  printf '#!/usr/bin/env bash\necho "$1" >>"%s"\n[ "$1" != batch ] || [ ! -e "%s" ] || exit 2\nexec "%s" "$@"\n' \
    "$CALLS" "$BATCH_FAILS" "$BATS_TEST_TMPDIR/scripts/real-ranges.sh" >"$BATS_TEST_TMPDIR/scripts/task-ranges.sh"
  chmod +x "$BATS_TEST_TMPDIR/scripts/task-ranges.sh"
  RF="$BATS_TEST_TMPDIR/scripts/run-file.sh"
}

@test "the consents are checked by one task-ranges.sh call, whose failure drops them and not the contract" {
  accept_setup
  mkdir -p "$PROJ/Packages/Core"
  repo "$PROJ/Packages/Core" core.txt
  failed
  wrap_ranges
  "$RF" accept-validation "$TASK" --failures "$F" --rerun "$W"
  "$RF" accept-validation "$TASK" --failures "${F/testClock/testDate}"
  : >"$CALLS"
  [ "$(accepted)" = '2 1' ]
  [ "$(cat "$CALLS")" = batch ] || { echo "calls: $(tr '\n' ' ' <"$CALLS")"; return 1; }
  : >"$BATCH_FAILS"
  run "$RF" contract "$TASK"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(accepted)" = '0 1' ]
}

@test "contract and show print the consent after the gates, without where it was given" {
  accept_setup
  "$RF" accept-validation "$TASK" --failures "$F" --rerun "$W"
  want='{"directives": [], "decisions": [], "gates": [], "validation_accepted": {"failures": '"$F"', "rerun": ['"$W"']}'
  run "$RF" contract "$TASK"
  [ "$output" = "$want}" ] || { echo "$output"; return 1; }
  run "$RF" show "$TASK"
  [[ "$output" == "$want, \"run_settings\": "* ]] || { echo "$output"; return 1; }
  run "$RF" contract "$TASK" --directives-from "$BATS_TEST_TMPDIR/no-epic"
  [ "$output" = "$want}" ] || { echo "$output"; return 1; }
}

@test "a new consent replaces the one of the same test, and a new way the one of the same module" {
  accept_setup
  "$RF" accept-validation "$TASK" --failures "$F" --rerun "$W"
  "$RF" accept-validation "$TASK" --failures "${F/KF-5/KF-6}" --rerun "${W/HostRunner/Other}"
  [ "$(jv "$RUN" '[[x["entry"] for x in d["accepted"]["failures"]],[x["how"] for x in d["accepted"]["rerun"]]]')" \
    = '[["KF-6"],["Other"]]' ] || { cat "$RUN"; return 1; }
  "$RF" accept-validation "$TASK" --failures "${F/testClock/testDate}" --rerun "${W/Core/UI}"
  [ "$(accepted)" = '2 2' ]
}

@test "a consent survives init, set-range and add-gate over the live file" {
  accept_setup
  "$RF" accept-validation "$TASK" --failures "$F" --rerun "$W"
  "$RF" init "$TASK" --request again --range '[]'
  "$RF" set-range "$TASK" --range '["Validation"]'
  gate 'ask me before push'
  [ "$(accepted)" = '1 1' ]
}

@test "accept-validation refuses nothing to accept, another shape and a missing file" {
  accept_setup
  for a in '' '--failures {}' '--rerun []' '--failures nojson' '--failures []' '--failures [{}]' '--rerun {}'; do
    run "$RF" accept-validation "$TASK" $a
    [ "$status" -eq 2 ] || { echo "accepted: '$a'"; return 1; }
  done
  run "$RF" accept-validation "$TASK" --rerun "${W/HostRunner/}"
  [ "$status" -eq 2 ] || { echo "an empty string was accepted"; return 1; }
  "$RF" delete "$TASK"
  run "$RF" accept-validation "$TASK" --rerun "$W"
  [ "$status" -eq 2 ] && [ ! -e "$RUN" ]
}

@test "accept-validation is exit 2 and writes nothing when the repositories cannot be read" {
  accept_setup
  rm "$PROJ/CLAUDE-spine-toolkit.md"
  before="$(cat "$RUN")"
  run "$RF" accept-validation "$TASK" --failures "$F"
  [ "$status" -eq 2 ] && [ "$(cat "$RUN")" = "$before" ]
}

@test "a commit made after the failed Validation and before the consent leaves the consent void" {
  accept_setup
  commit "$PROJ/Tasks" doc.md
  commit "$PROJ" code.txt
  "$RF" accept-validation "$TASK" --failures "$F" --rerun "$W"
  [ "$(accepted)" = '0 1' ] || { echo "the consent covers code no Validation has seen: $(accepted)"; return 1; }
  failed
  "$RF" accept-validation "$TASK" --failures "$F"
  [ "$(accepted)" = '1 1' ]
}

@test "a consent to a failure needs readable [FAILED_COMMIT] lines, a consent to a way does not" {
  accept_setup
  before="$(cat "$RUN")"
  for v in '[VALIDATION_STATUS] = FAILED' '[VALIDATED_COMMIT] = .: 0123456789abcdef' '[FAILED_COMMIT] = .: nosha' none; do
    if [ "$v" = none ]; then rm "$TASK/Validation.md"; else printf '%s\n' "$v" >"$TASK/Validation.md"; fi
    run "$RF" accept-validation "$TASK" --failures "$F" --rerun "$W"
    [ "$status" -eq 2 ] && [ "$(cat "$RUN")" = "$before" ] || { echo "$v: $status: $output"; return 1; }
    [[ "$output" == *Validation.md* && "$output" != *Traceback* ]] || { echo "$v: $output"; return 1; }
  done
  "$RF" accept-validation "$TASK" --rerun "$W"
  [ "$(accepted)" = '0 1' ]
}

@test "an indented [FAILED_COMMIT] line is read, as task-ranges.sh reads it" {
  accept_setup
  sed 's/^\[FAILED_COMMIT\]/  &/' "$TASK/Validation.md" >"$TASK/v" && mv "$TASK/v" "$TASK/Validation.md"
  grep -q '^  \[FAILED_COMMIT\]' "$TASK/Validation.md"
  "$RF" accept-validation "$TASK" --failures "$F"
  [ "$(accepted)" = '1 0' ]
}

@test "drop-rerun withdraws the way of one module and leaves the rest of the consent" {
  accept_setup
  "$RF" accept-validation "$TASK" --failures "$F" --rerun "$W"
  "$RF" accept-validation "$TASK" --rerun "${W/Core/UI}"
  run "$RF" drop-rerun "$TASK" --repository . --module Core
  [ "$status" -eq 0 ] && [ "$output" = dropped ]
  [ "$(jv "$RUN" '[[x["module"] for x in d["accepted"]["rerun"]],len(d["accepted"]["failures"]),d["request"]]')" = '[["UI"],1,"run"]' ] \
    || { cat "$RUN"; return 1; }
  "$RF" drop-rerun "$TASK" --repository Packages/UI --module UI
  [ "$(accepted)" = '1 1' ] || { echo "a module of another repository went"; return 1; }
}

@test "drop-rerun with nothing to drop is exit 0 and writes nothing" {
  accept_setup
  before="$(cat "$RUN")"
  run "$RF" drop-rerun "$TASK" --repository . --module Core
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ "$(cat "$RUN")" = "$before" ]
  "$RF" accept-validation "$TASK" --rerun "$W"
  "$RF" drop-rerun "$TASK" --repository . --module Core
  [ "$(accepted)" = none ]
  "$RF" delete "$TASK"
  "$RF" drop-rerun "$TASK" --repository . --module Core
  [ ! -e "$RUN" ]
}

@test "drop-rerun is exit 2 without its flags or over an unreadable file" {
  accept_setup
  for a in '' '--repository .' '--module Core' '--repository . --module Core --how x'; do
    run "$RF" drop-rerun "$TASK" $a
    [ "$status" -eq 2 ] || { echo "accepted: '$a'"; return 1; }
  done
  echo nojson >"$RUN"
  run "$RF" drop-rerun "$TASK" --repository . --module Core
  [ "$status" -eq 2 ] && [ "$(cat "$RUN")" = nojson ]
}

@test "an accepted of another shape is unreadable" {
  for a in '[]' '{"failures": {}}' '{"rerun": [{"module": "Core"}]}' \
    '{"failures": '"$F"'}'; do
    printf '{"accepted": %s}' "$a" >"$RUN"
    run "$RF" contract "$TASK"
    [ "$status" -eq 2 ] && [[ "$output" == *unreadable* ]] || { echo "read: $a: $output"; return 1; }
  done
}
