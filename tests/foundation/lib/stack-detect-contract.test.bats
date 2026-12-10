#!/usr/bin/env bats
# changed: sweep skills conventions templates workflows commands
# stack-detect keeps the resolution algorithm; every axis name, every value and
# every repo signal comes from the platform manifest. A platform word here means
# the catalog crept back in and core silently detects one ecosystem again.
#
# The fourth and fifth guard the other half of that move: core's prose may only point at
# conventions core actually owns — the file this task deletes was referenced from
# core by a bare relative path the cross-plugin greps cannot see — and a profile's
# envelope may only say `all` or `[]`, since naming axes there re-hardcodes one
# platform's catalog and resolves nothing on every other one.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SD="$ROOT/skills/stack-detect/SKILL.md"
}

@test "stack-detect carries no platform vocabulary" {
  # word-anchored: bare `ios` also matches "scenarios", reddening the suite for
  # a word that has nothing to do with the catalog.
  run grep -icE '\b(swift|swiftui|uikit|appkit|combine|rxswift|swinject|xct[a-z]*|ios|macos|xcdatamodeld)\b' "$SD"
  [ "$output" = "0" ]
}

@test "stack-detect declares ecosystem as the one mandatory axis" {
  # The bare word also appears in the algorithm's exclusion step, so grepping for
  # it passes on a file that says the opposite. Read the two statements instead.
  grep -q 'the one axis core requires every manifest to declare' "$SD"
  # Literal minus, not `.`: a dot there matched a union sign too, i.e. the
  # negation of the line this asserts, and needed a UTF-8 locale to match at all.
  grep -qE '^ *axes +:= keys of catalog − ecosystem$' "$SD"
}

@test "the per-axis chain reaches no file content" {
  # The scan used to run eagerly in step 2 and feed link d, so every task file was
  # read for axes the config had already answered. Content is a step of its own
  # now; a pinning row back inside the chain restores the eager read.
  chain="$(sed -n '/^4\. for axis in needed/,/^$/p' "$SD")"
  [ -n "$chain" ] || { echo "step 4 not found; the grep went vacuous"; return 1; }
  # `import:`/`token:`/`file:` names a row; a fourth link is how the scan gets
  # back in under any spelling, so pin the link count too.
  run grep -cE 'import:|token:|file:|^ *d\.' <<<"$chain"
  [ "$output" = "0" ]
  grep -q 'No file is read for an axis links a–c already answered' "$SD"
}

@test "core references no conventions file it does not own" {
  missing=""
  refs="$(grep -rhoE 'conventions/[A-Za-z0-9._-]+\.md' \
            "$ROOT/skills" "$ROOT/conventions" "$ROOT/hooks" \
            "$ROOT/workflows" "$ROOT/commands" "$ROOT/templates" | sort -u)"
  # Core points at its conventions from dozens of places; an empty list means the
  # grep stopped finding them, not that the references became clean.
  n="$(printf '%s\n' "$refs" | grep -c . || true)"
  [ "$n" -ge 5 ] || { echo "found $n convention reference(s); the scan went vacuous"; return 1; }
  for ref in $refs; do
    [ -f "$ROOT/$ref" ] || missing="$missing $ref"
  done
  [ -z "$missing" ] || { echo "dangling convention reference(s):$missing"; return 1; }
}

@test "no workflow envelope enumerates axes core does not own" {
  envelopes="$(grep -h '^  stack_axes_envelope:' "$ROOT/skills"/*/SKILL.md || true)"
  # One per profile skill: with none found there is nothing to be wrong about,
  # which is how a renamed key would read as a pass.
  n="$(printf '%s\n' "$envelopes" | grep -c . || true)"
  [ "$n" -ge 7 ] || { echo "found $n envelope(s), expected at least 7"; return 1; }
  offenders="$(grep -vE '^  stack_axes_envelope: \{ may: (all|\[\]), never: (all|\[\]) \}$' <<<"$envelopes" || true)"
  [ -z "$offenders" ] || { echo "envelope names an axis: $offenders"; return 1; }
}

@test "the orchestrator reaches step 5 without stack-detect only at 4.0 and 4.2" {
  # An orchestrator once took ## Stack raw for a REFACTOR dispatch and skipped the
  # call, reading "a configured project costs no read here" as "no call needed".
  # The raw read loses Task.md's ## 4. [Stack], the ## Modules override, the path
  # heuristics and `unresolved`; only the never-all envelope (4.2) may take it.
  OR="$ROOT/skills/orchestrator/SKILL.md"
  step4="$(sed -n '/^4\. Resolve stack/,/^5\. Resolve start_stage/p' "$OR")"
  [ -n "$step4" ] || { echo "step 4 not found; the checks went vacuous"; return 1; }
  # Label every line with the sub-step it sits in, then see which sub-steps skip.
  labelled="$(awk 'match($0, /^ +4\.[0-9]+[a-z]? /) { s = substr($0, RSTART, RLENGTH); gsub(/ /, "", s) } { print s "\t" $0 }' <<<"$step4")"
  run sh -c 'grep -F "skip to step 5" | cut -f1 | sort -u | tr "\n" " "' <<<"$labelled"
  [ "$output" = "4.0 4.2 " ]
  run sh -c 'grep -F "raw read" | cut -f1 | sort -u | tr "\n" " "' <<<"$labelled"
  [ "$output" = "4.2 " ]
  grep -q 'Called on every dispatch that reaches 4.4, configured project or not' <<<"$step4"
  grep -q 'Reading ## Stack yourself is no substitute' <<<"$step4"
  # The paragraph is wrapped; join it so a rewrap does not break the check.
  flat="$(tr '\n' ' ' < "$OR")"
  grep -q 'Only 4.0 and 4.2 reach step 5 without that call' <<<"$flat"
  grep -q 'never takes the raw `## Stack` in its place' <<<"$flat"
}
