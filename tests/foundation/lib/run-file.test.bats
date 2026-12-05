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

# jv <file> <python expression over d>: the expression's value as compact JSON.
jv() {
  python3 -c 'import json,sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
print(json.dumps(eval(sys.argv[2]), ensure_ascii=False, separators=(",", ":")))' "$1" "$2"
}

# decide <reply> [<--only ids>...]: the typed reply to add-decision.
decide() {
  local reply="$1"; shift
  printf '%s' "$reply" | "$RF" add-decision "$TASK" --review "$R" "$@"
}

directive() { printf '%s' "$2" | "$RF" add-directive "$TASK" --stage "$1"; }

@test "a new decision on an id takes it off the older one" {
  decide 'm1 m2: a'
  decide 'm1: b'
  [ "$(jv "$RUN" 'd["decisions"]')" = '[{"ids":["m2"],"text":"m1 m2: a"},{"ids":["m1"],"text":"m1: b"}]' ]
}

@test "a decision left with no id is dropped" {
  decide 'm1: a'
  decide 'm1 m2: b'
  [ "$(jv "$RUN" 'd["decisions"]')" = '[{"ids":["m1","m2"],"text":"m1 m2: b"}]' ]
}

@test "contract keeps only the decisions of the round, each with its live ids" {
  decide 'm1: a'
  decide 'm6 m7: c'
  "$RF" round "$TASK" --n 3 --findings m6
  run "$RF" contract "$TASK"
  [ "$status" -eq 0 ]
  printf '%s' "$output" >"$BATS_TEST_TMPDIR/c.json"
  [ "$(jv "$BATS_TEST_TMPDIR/c.json" 'd["decisions"]')" = '[{"ids":["m6"],"text":"m6 m7: c"}]' ]
  [ "$(jv "$BATS_TEST_TMPDIR/c.json" 'd["directives"]')" = '[]' ]
}

@test "without a round contract carries no decision" {
  decide 'm1: a'
  run "$RF" contract "$TASK"
  [ "$status" -eq 0 ]
  [ "$output" = '{"directives": [], "decisions": []}' ]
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
  [ "$(jv "$RUN" 'd["decisions"]')" = '[{"ids":["m1"],"text":"m1: a"}]' ]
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
  [ "$output" = '{"directives": [], "decisions": []}' ]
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
  "$RF" round "$TASK" --n 2 --findings m6 m7
  "$RF" init "$TASK" --request second --range '{"a":2}' --set drive_app=off
  [ "$(jv "$RUN" 'd["request"]')" = '"second"' ]
  [ "$(jv "$RUN" 'd["range"]')" = '{"a":2}' ]
  [ "$(jv "$RUN" 'd["run_settings"]')" = '{"drive_app":"off"}' ]
  [ "$(jv "$RUN" 'd["directives"]')" = '[{"stage":"Validation","text":"no build"}]' ]
  [ "$(jv "$RUN" 'd["decisions"]')" = '[{"ids":["m6","m7"],"text":"m6 m7: c"}]' ]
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
  "$RF" round "$TASK" --n 3 --findings m6 D4
  [ "$(jv "$RUN" 'd["round"]')" = '{"n":3,"findings":["m6","D4"]}' ]
  run "$RF" round "$TASK" --n three --findings m6
  [ "$status" -eq 2 ]
  run "$RF" round "$TASK" --findings m6
  [ "$status" -eq 2 ]
}

@test "a later round replaces the earlier one and the decisions of both stay in the file" {
  decide 'm1: a'
  decide 'm6: b'
  "$RF" round "$TASK" --n 1 --findings m1
  "$RF" round "$TASK" --n 2 --findings m6
  run "$RF" contract "$TASK"
  printf '%s' "$output" >"$BATS_TEST_TMPDIR/c.json"
  [ "$(jv "$BATS_TEST_TMPDIR/c.json" 'd["decisions"]')" = '[{"ids":["m6"],"text":"m6: b"}]' ]
  [ "$(jv "$RUN" 'len(d["decisions"])')" = '2' ]
}

@test "no file is empty lists; an unreadable one is exit 2" {
  run "$RF" contract "$TASK"
  [ "$status" -eq 0 ]
  [ "$output" = '{"directives": [], "decisions": []}' ]
  run "$RF" show "$TASK"
  [ "$status" -eq 0 ]
  [ "$output" = '{"directives": [], "decisions": [], "run_settings": {}, "started": ""}' ]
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
  run "$RF" round "$TASK" --n 1 --findings m1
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
  [ "$(jv "$BATS_TEST_TMPDIR/s.json" 'sorted(d)')" = '["decisions","directives","run_settings","started"]' ]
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

@test "a decision's text is kept verbatim too" {
  reply=$'m6 m7: up by 14 pt,\n"as is" «ok»'
  decide "$reply"
  python3 - "$RUN" "$reply" <<'PY'
import json, sys
got = json.load(open(sys.argv[1], encoding='utf-8'))['decisions']
assert got == [{'ids': ['m6', 'm7'], 'text': sys.argv[2]}], got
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
}
