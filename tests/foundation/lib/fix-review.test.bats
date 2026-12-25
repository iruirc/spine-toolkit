#!/usr/bin/env bats
# changed: sweep skills conventions workflows
# One round of the fix loop, driven through the scripts with stubbed agents: the findings become
# one phase, and nothing downstream runs on a phase that did not commit.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  AGENTS='{"architect":"a","developer":"d","tester":"t","reviewer":"r","refactorer":"f","validator":"v","security":"—","diagnostics":"g","init":"—"}'
  FINDINGS='["a race in the cache", "the retry never stops"]'
}

# profile:stage pairs — the stage that changes code in each ranged profile.
PAIRS="bug:Fix feature:Execute refactor:Refactor test:Write"

contract() { # $1 start stage, $2 extra JSON members (leading comma)
  printf '{"task_id": "001", "task_dir": "/p/Tasks/ACTIVE/001-x", "tasks_root": "/p/Tasks", "plugin_root": "/core", "lang": "en", "agents": %s, "start_stage": "%s", "stage_scope": "forward", "review_since": "reviewed"%s}' "$AGENTS" "$1" "$2"
}

replies() { # $1 lower-case stage, $2 committed true|false
  printf '{"%s:R2": {"ok": true, "phase_id": "R2", "committed": %s, "summary": "s"}, "%s:1": {"ok": true, "phase_id": "1", "committed": true, "summary": "s"}, "%s:read-plan": {"ok": true, "artifact_path": "p", "summary": "s", "phases": [{"id": "1", "title": "t", "kind": "code"}]}, "validation": {"validation_status": "PASSED", "reproduction_status": "fixed", "artifact_path": "v", "summary": "s", "driver_status": "ok"}, "review": {"review_status": "APPROVED", "artifact_path": "r", "summary": "s"}, "done": {"ok": true, "artifact_path": "d", "summary": "s", "closed_findings": []}}' "$1" "$2" "$1" "$1"
}

run_profile() { node "$ROOT/tests/foundation/helpers/run-profile.js" "$ROOT/workflows/profile-$1.js" "$2" "$3"; }

# jq-free reading of the JSON: python evaluates an expression over the parsed output `o`. A string
# prints as it is, anything else as compact JSON (so a boolean prints true or false).
pick() { PYTHONIOENCODING=utf-8 python3 -c 'import json,sys; o=json.load(sys.stdin); v=eval(sys.argv[1]); print(v if isinstance(v,str) else json.dumps(v,separators=(",",":"),ensure_ascii=False))' "$1"; }

# Edits the replies on stdin: python statements over the parsed replies o, the arguments after them in a.
edit() { PYTHONIOENCODING=utf-8 python3 -c 'import json,sys; o=json.load(sys.stdin); a=sys.argv[2:]; exec(sys.argv[1]); print(json.dumps(o))' "$@"; }

prompt_of() { pick "next((c for c in o['calls'] if c.get('label') == '$1'), {}).get('prompt') or ''"; }

@test "fix-review runs one phase built from the findings, never reading the plan" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    out="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false")" "$(replies "$l" true)")"
    [ "$(pick "len([c for c in o['calls'] if (c.get('label') or '').endswith(':read-plan')])" <<<"$out")" = 0 ] || { echo "profile-$p read the plan"; return 1; }
    ph="$(prompt_of "$l:R2" <<<"$out")"
    for f in 'Review fixes 2' 'not in Plan.md yet' 'a race in the cache' 'the retry never stops' 'phase-verification'; do
      grep -qF "$f" <<<"$ph" || { echo "profile-$p: the fix phase lost: $f"; return 1; }
    done
    for l2 in validation review done; do
      [ -n "$(prompt_of "$l2" <<<"$out")" ] || { echo "profile-$p: $l2 did not run after the fix"; return 1; }
    done
    [ "$(pick "o['result']['next_recommended_action']" <<<"$out")" = stop ] || { echo "profile-$p: $(pick "o['result']" <<<"$out")"; return 1; }
  done
}

@test "only fixes after a catch-up carry the catch-up duty to Done" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    d="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": true")" "$(replies "$l" true)" | prompt_of done)"
    for f in 'Catch-up: commits after Done' '/core/scripts/task-ranges.sh" ranges /p/Tasks/ACTIVE/001-x --since done'; do
      grep -qF "$f" <<<"$d" || { echo "profile-$p: after_done Done lost: $f"; return 1; }
    done
    d="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false")" "$(replies "$l" true)" | prompt_of done)"
    if grep -qF 'Catch-up: commits after Done' <<<"$d"; then echo "profile-$p: Done got the catch-up duty without after_done"; return 1; fi
  done
}

@test "a fix phase that does not commit stops the run" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    out="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false")" "$(replies "$l" false)")"
    [ -z "$(prompt_of validation <<<"$out")" ] || { echo "profile-$p: Validation ran on an uncommitted fix"; return 1; }
    [ "$(pick "o['result']['next_recommended_action']" <<<"$out")" = ask_user ] || { echo "profile-$p: $(pick "o['result']" <<<"$out")"; return 1; }
  done
}

@test "an empty fix_findings reads the plan as before" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    out="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": [], \"fix_round\": 2, \"after_done\": false")" "$(replies "$l" true)")"
    [ -n "$(prompt_of "$l:read-plan" <<<"$out")" ] || { echo "profile-$p: no read-plan with empty findings"; return 1; }
    [ -z "$(prompt_of "$l:R2" <<<"$out")" ] || { echo "profile-$p: an empty fix phase ran"; return 1; }
  done
}

@test "without fix-review the phase brief is as before" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    ph="$(run_profile "$p" "$(contract "$s" '')" "$(replies "$l" true)" | prompt_of "$l:1")"
    [ -n "$ph" ] || { echo "profile-$p: the planned phase did not run"; return 1; }
    if grep -qF 'not in Plan.md yet' <<<"$ph"; then echo "profile-$p: a plain run got the fix guidance"; return 1; fi
    if grep -qF 'untouched' <<<"$ph"; then echo "profile-$p: a plain run got the untouched duty"; return 1; fi
  done
}

@test "a Review after this run's own fix reads the range, not the counts taken before it" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    r="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false")" "$(replies "$l" true)" | prompt_of review)"
    grep -qF -- '--since reviewed --fallback base' <<<"$r" || { echo "profile-$p: Review is not counted since its record"; return 1; }
    for f in '--since base ' '(0 commits)' 'commits: 0'; do
      if grep -qF -- "$f" <<<"$r"; then echo "profile-$p: Review got the stale: $f"; return 1; fi
    done
  done
}

@test "a re-review carries a still-open prior finding into its own findings" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    r="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false")" "$(replies "$l" true)" | prompt_of review)"
    grep -qF 'A prior Critical or Major that is Still open or Regressed is a finding of this review too: list it under ### Findings at its severity and in blocking_findings.' <<<"$r" || { echo "profile-$p: still-open findings are not carried"; return 1; }
  done
}

@test "CHANGES_REQUESTED returns the reviewer's findings" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    rep="$(replies "$l" true | edit 'o["review"] = {"review_status": "CHANGES_REQUESTED", "artifact_path": "r", "summary": "s", "blocking_findings": ["a race"], "done_findings": ["a typo in Plan.md"]}')"
    out="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false")" "$rep")"
    [ "$(pick "o['result']['blocking_findings']" <<<"$out")" = '["a race"]' ] || { echo "profile-$p: $(pick "o['result']" <<<"$out")"; return 1; }
    [ "$(pick "o['result']['done_findings']" <<<"$out")" = '["a typo in Plan.md"]' ] || { echo "profile-$p: done_findings lost"; return 1; }
  done
}

@test "the fix phase takes on no work its findings do not ask for" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    ph="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false")" "$(replies "$l" true)" | prompt_of "$l:R2")"
    grep -qF 'Nothing in the stage guidance above adds work to this phase — a regression test included — unless a finding asks for it.' <<<"$ph" || { echo "profile-$p: stage guidance still adds work"; return 1; }
  done
}

@test "the catch-up phase is a progress-table row, and after_done counts its ranges before Done.md changes" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    d="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": true")" "$(replies "$l" true)" | prompt_of done)"
    for f in '"Catch-up: commits after Done" — a row in the top-level progress table and a detail section' 'before you rewrite Done.md, run'; do
      grep -qF "$f" <<<"$d" || { echo "profile-$p: after_done Done lost: $f"; return 1; }
    done
    d="$(run_profile "$p" "$(contract Validation ", \"action\": \"catch-up\"")" "$(replies "$l" true)" | prompt_of done)"
    grep -qF '"Catch-up: commits after Done" — a row in the top-level progress table and a detail section' <<<"$d" || { echo "profile-$p: catch-up Done appends no table row"; return 1; }
  done
}

# The R2 reply carries $2 as its unfixed list (a JSON array).
replies_unfixed() { replies "$1" true | edit 'o[a[0] + ":R2"]["unfixed"] = json.loads(a[1])' "$1" "$2"; }

@test "the fix phase brief fixes the row id and the English title" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    ph="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false")" "$(replies "$l" true)" | prompt_of "$l:R2")"
    for f in 'id R2' 'titled exactly "Review fixes 2"' 'in English whatever the prose language' \
             'leave its checkbox unticked' 'mark the row ⏸️' 'unfixed' \
             'write a line under its checkbox: why, and which decision of the owner would let a round fix it'; do
      grep -qF "$f" <<<"$ph" || { echo "profile-$p: fix brief lost: $f"; return 1; }
    done
  done
}

@test "the fix phase asks a Left mark under every finding it leaves" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    ph="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false")" "$(replies "$l" true)" | prompt_of "$l:R2")"
    for f in '"**Left:** validation"' '"**Left:** done"' '"**Left:** owner"' 'lowercase and bare' '"**Decisions:**"' \
             'one ends in "(recommended)"' 'an optional line' '"a separate task" and "go on" are never decisions' \
             'stay in English whatever the prose language' 'a detail section whose heading holds "Review fixes 2"' \
             'each finding one checkbox line "- [ ] <id>. <title>", its id and title only, without the #### of its heading in Review.md' \
             "the marks below go under a finding's checkbox in that section, where they are read — and a **Verification:** line chosen by the spine-toolkit:phase-verification skill"; do
      grep -qF -- "$f" <<<"$ph" || { echo "profile-$p: fix brief lost: $f"; return 1; }
    done
  done
}

@test "Validation runs the findings a round left to it" {
  for pair in $PAIRS quick:Edit; do
    p="${pair%%:*}"
    l="$(tr '[:upper:]' '[:lower:]' <<<"${pair#*:}")"
    v="$(run_profile "$p" "$(contract Validation '')" "$(replies "$l" true)" | prompt_of validation)"
    for f in 'Findings a fix round left to this stage' '"**Left:** validation"' '"→ Validation"' 'read every "Review fixes <n>" section' 'in any of them with a line of its own' \
             'tick the item, write under it what closed it' 'and name it in Validation.md' \
             'leaves the item unticked, and the summary names it like any red check'; do
      grep -qF -- "$f" <<<"$v" || { echo "profile-$p: the Validation prompt lost: $f"; return 1; }
    done
    if grep -qF 'last "Review fixes' <<<"$v"; then echo "profile-$p: Validation reads only the last round"; return 1; fi
  done
}

@test "Done closes the findings a round left to it, and one it left open stops the run" {
  for pair in $PAIRS quick:Edit; do
    p="${pair%%:*}"; l="$(tr '[:upper:]' '[:lower:]' <<<"${pair#*:}")"
    d="$(run_profile "$p" "$(contract Done ', "done_review_status": "APPROVED"')" "$(replies "$l" true)" | prompt_of done)"
    for f in 'Findings a fix round left to Done' '"**Left:** done"' '## Review findings closed' 'read every "Review fixes <n>" section' 'in any of them with a line of its own' \
             'left_open' 'keep them out of closed_findings, which counts ## For Done items only'; do
      grep -qF -- "$f" <<<"$d" || { echo "profile-$p: the Done prompt lost: $f"; return 1; }
    done
    if grep -qF 'last "Review fixes' <<<"$d"; then echo "profile-$p: Done reads only the last round"; return 1; fi
    rep="$(replies "$l" true | edit 'o["done"]["left_open"] = ["m3 — the retry check"]')"
    out="$(run_profile "$p" "$(contract Done ', "done_review_status": "APPROVED"')" "$rep")"
    [ "$(pick "o['result']['next_recommended_action']" <<<"$out")" = ask_user ] || { echo "profile-$p: Done with a finding left open did not stop: $(pick "o['result']" <<<"$out")"; return 1; }
    grep -qF 'left to Done by a fix round' <<<"$out" || { echo "profile-$p: the gate note names only Review's findings"; return 1; }
    grep -qF 'the retry check' <<<"$out" || { echo "profile-$p: the open finding is not named"; return 1; }
  done
}

@test "the reviewer puts a lesson for future tasks under For Done" {
  for pair in $PAIRS quick:Edit; do
    p="${pair%%:*}"; l="$(tr '[:upper:]' '[:lower:]' <<<"${pair#*:}")"
    r="$(run_profile "$p" "$(contract Review '')" "$(replies "$l" true)" | prompt_of review)"
    for f in 'concerns only future tasks and changes nothing in this one' 'its lesson a separate ## For Done item'; do
      grep -qF -- "$f" <<<"$r" || { echo "profile-$p: the Review prompt lost: $f"; return 1; }
    done
  done
}

@test "a fix phase that leaves findings unfixed ends the range before Validation" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    out="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false")" "$(replies_unfixed "$l" '["the retry never stops — no decision from the owner"]')")"
    [ -z "$(prompt_of validation <<<"$out")" ] || { echo "profile-$p: Validation ran with findings left"; return 1; }
    [ "$(pick "o['result']['next_recommended_action']" <<<"$out")" = ask_user ] || { echo "profile-$p: $(pick "o['result']" <<<"$out")"; return 1; }
    [ "$(pick "o['result']['status']" <<<"$out")" = ok ] || { echo "profile-$p: status $(pick "o['result']['status']" <<<"$out")"; return 1; }
    [ "$(pick "o['result']['unfixed_findings'][0]" <<<"$out")" = 'the retry never stops — no decision from the owner' ] || { echo "profile-$p: $(pick "o['result']" <<<"$out")"; return 1; }
  done
}

@test "an empty unfixed list changes nothing" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    out="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false")" "$(replies_unfixed "$l" '[]')")"
    [ -n "$(prompt_of done <<<"$out")" ] || { echo "profile-$p: Done did not run"; return 1; }
    [ "$(pick "'unfixed_findings' not in o['result']" <<<"$out")" = true ] || { echo "profile-$p: unfixed_findings returned"; return 1; }
  done
}

@test "a committed fix phase that says it is not ok still returns the findings it left" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    rep="$(replies_unfixed "$l" '["a race in the cache — needs a decision"]' | edit 'o[a[0] + ":R2"]["ok"] = False' "$l")"
    out="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false")" "$rep")"
    [ "$(pick "o['result']['unfixed_findings'][0]" <<<"$out")" = 'a race in the cache — needs a decision' ] || { echo "profile-$p: $(pick "o['result']" <<<"$out")"; return 1; }
    [ -z "$(prompt_of validation <<<"$out")" ] || { echo "profile-$p: Validation ran"; return 1; }
  done
}

@test "the fix brief says how a partial and an empty fix return" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    ph="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false")" "$(replies "$l" true)" | prompt_of "$l:R2")"
    for f in 'return ok true and committed true' 'Fixed none of them: commit nothing and return committed false'; do
      grep -qF "$f" <<<"$ph" || { echo "profile-$p: fix brief lost: $f"; return 1; }
    done
  done
}

@test "no copy of the Left rules reads only the last Review fixes round" {
  for f in "$ROOT"/workflow-src/prelude.js "$ROOT"/workflows/profile-*.js "$ROOT"/skills/workflow-*/SKILL.md "$ROOT"/skills/task-documents/SKILL.md; do
    if grep -qE 'last .?Review fixes' "$f"; then echo "$f still says last Review fixes"; return 1; fi
  done
  grep -qF 'the unticked findings of any Review fixes section marked' "$ROOT/workflow-src/prelude.js" || { echo "left_open description lost"; return 1; }
}

@test "the skills place the Left mark in the section whose heading holds Review fixes <n>" {
  for s in feature bug refactor test quick; do
    grep -qF 'in its detail section, whose heading holds "Review fixes <n>" and is where the marks below are read' "$ROOT/skills/workflow-$s/SKILL.md" \
      || { echo "workflow-$s does not name the section heading"; return 1; }
  done
  grep -qF "in the round's detail section, whose heading holds \`Review fixes <n>\`. Under the item come" "$ROOT/skills/task-documents/SKILL.md" \
    || { echo "task-documents does not name the section heading"; return 1; }
}

# The R2 reply carries round_code ($2) and manual_checks_changed ($3, true|false); the ManualChecks
# reader finds one smell and the revision answers.
replies_round() {
  replies "$1" true | edit 'r = o[a[0] + ":R2"]; r["round_code"] = a[1]; r["manual_checks_changed"] = a[2] == "true"; o["manual-checks:check"] = {"walk": ["open the screen"], "smells": [{"case": "MC-1", "step": 2, "kind": "needs the code", "quote": "see the flag", "missing": "where the flag is"}]}; o["manual-checks:revise"] = {"ok": True, "artifact_path": "m", "summary": "s", "changed": True, "lines_before": 10, "lines_after": 10}' "$1" "$2" "$3"
}

@test "the fix brief runs untouched after the commit and writes the After review fixes line" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    ph="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false")" "$(replies "$l" true)" | prompt_of "$l:R2")"
    for f in '/core/scripts/task-ranges.sh" untouched /p/Tasks/ACTIVE/001-x' 'round_code' '## After review fixes' 'R2: no code since the last green Validation — task-ranges.sh untouched printed none.' 'manual_checks_changed'; do
      grep -qF -- "$f" <<<"$ph" || { echo "profile-$p: fix brief lost: $f"; return 1; }
    done
  done
}

@test "the result carries round_code from the fix phase" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    out="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false")" "$(replies_round "$l" 'code .: 1 commits since validated' false)")"
    [ "$(pick "o['result']['round_code']" <<<"$out")" = 'code .: 1 commits since validated' ] || { echo "profile-$p: $(pick "o['result']" <<<"$out")"; return 1; }
  done
}

@test "a fix phase that changed ManualChecks.md gets the fresh reader" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    out="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false")" "$(replies_round "$l" 'code .: 1 commits since validated' true)")"
    [ "$(pick "len([c for c in o['calls'] if c.get('label') == 'manual-checks:check'])" <<<"$out")" = 1 ] || { echo "profile-$p: no reader after a changed ManualChecks.md"; return 1; }
    [ "$(pick "(lambda L: (L.index('manual-checks:check') if 'manual-checks:check' in L else -1) < (L.index('validation') if 'validation' in L else -1))([c.get('label') for c in o['calls']])" <<<"$out")" = true ] || { echo "profile-$p: the reader did not run before Validation"; return 1; }
    out="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false, \"manual_checks_check\": \"off\"")" "$(replies_round "$l" 'code .: 1 commits since validated' true)")"
    [ -z "$(prompt_of manual-checks:check <<<"$out")" ] || { echo "profile-$p: the reader ran with manual_checks_check off"; return 1; }
    out="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false")" "$(replies_round "$l" 'code .: 1 commits since validated' false)")"
    [ -z "$(prompt_of manual-checks:check <<<"$out")" ] || { echo "profile-$p: the reader ran with ManualChecks.md unchanged"; return 1; }
  done
}

# A fix-review round in profile $1 at its code stage $2, the fix phase returning round_code $3 and the
# orchestrator sending prior_review_status $4 (empty sends none); $5 adds contract members.
# QUICK's code stage is Edit and it has no read-plan call.
ROUND_PAIRS="$PAIRS quick:Edit"

round_out() {
  local p="$1" s="$2" l prior=""
  l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
  [ -z "$4" ] || prior=", \"prior_review_status\": \"$4\""
  run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false$prior$5")" "$(replies_round "$l" "$3" false)"
}

skipped_of() { pick "' '.join(s['stage'] for s in o['result']['stages'] if s.get('skipped') == 'round_no_code')"; }

@test "a round with no code after APPROVED goes to Done without Validation and Review" {
  for pair in $ROUND_PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"
    out="$(round_out "$p" "$s" none APPROVED)"
    [ -z "$(prompt_of validation <<<"$out")" ] || { echo "profile-$p: Validation ran"; return 1; }
    [ -z "$(prompt_of review <<<"$out")" ] || { echo "profile-$p: Review ran"; return 1; }
    [ -n "$(prompt_of done <<<"$out")" ] || { echo "profile-$p: Done did not run"; return 1; }
    [ "$(skipped_of <<<"$out")" = 'Validation Review' ] || { echo "profile-$p: $(pick "o['result']['stages']" <<<"$out")"; return 1; }
    [ "$(pick "next((s for s in o['result']['stages'] if s['stage'] == 'Review'), None)['summary']" <<<"$out")" = 'skipped: round R2 touched no code' ] || { echo "profile-$p: skip summary"; return 1; }
    [ "$(pick "repr(next((s for s in o['result']['stages'] if s['stage'] == 'Review'), None).get('decision_conflicts'))" <<<"$out")" = "''" ] || { echo "profile-$p: skipped Review lacks an empty decision_conflicts"; return 1; }
    [ "$(pick "o['result']['next_recommended_action']" <<<"$out")" = stop ] || { echo "profile-$p: $(pick "o['result']" <<<"$out")"; return 1; }
    grep -qF 'Review skipped: round R2 touched no code (task-ranges.sh untouched printed none).' <<<"$(pick "o['result']['notes']" <<<"$out")" || { echo "profile-$p: no note"; return 1; }
  done
}

@test "a round with no code after CHANGES_REQUESTED skips only Validation" {
  for pair in $ROUND_PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"
    out="$(round_out "$p" "$s" none CHANGES_REQUESTED)"
    [ -z "$(prompt_of validation <<<"$out")" ] || { echo "profile-$p: Validation ran"; return 1; }
    grep -qF "changed only the task's own files" <<<"$(prompt_of review <<<"$out")" || { echo "profile-$p: Review lost the no-code note"; return 1; }
    [ "$(skipped_of <<<"$out")" = Validation ] || { echo "profile-$p: $(pick "o['result']['stages']" <<<"$out")"; return 1; }
  done
}

@test "a round with code runs Validation and Review" {
  for pair in $ROUND_PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"
    for rc in 'code .: 1 commits since validated' ''; do
      out="$(round_out "$p" "$s" "$rc" APPROVED)"
      [ -n "$(prompt_of validation <<<"$out")" ] && [ -n "$(prompt_of review <<<"$out")" ] || { echo "profile-$p: a round with code [$rc] skipped a stage"; return 1; }
      if grep -qF "changed only the task's own files" <<<"$(prompt_of review <<<"$out")"; then echo "profile-$p: Review got the no-code note"; return 1; fi
      [ -z "$(skipped_of <<<"$out")" ] || { echo "profile-$p: a skipped entry on a round with code"; return 1; }
    done
  done
}

@test "round_code reads its first line, trimmed, and only the word none" {
  for pair in $ROUND_PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"
    for rc in $'none\n' ' none '; do
      [ "$(round_out "$p" "$s" "$rc" APPROVED | skipped_of)" = 'Validation Review' ] || { echo "profile-$p: [$rc] did not skip"; return 1; }
    done
    for rc in None 'none of the repos' $'code .: 1 commits since validated\nnone'; do
      [ -z "$(round_out "$p" "$s" "$rc" APPROVED | skipped_of)" ] || { echo "profile-$p: [$rc] skipped"; return 1; }
    done
  done
}

@test "a single-stage round skips nothing and still returns round_code" {
  for pair in $ROUND_PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"
    out="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false, \"stage_scope\": \"single\", \"prior_review_status\": \"APPROVED\"")" "$(replies_round "$(tr '[:upper:]' '[:lower:]' <<<"$s")" none false)")"
    [ -z "$(skipped_of <<<"$out")" ] || { echo "profile-$p: a skipped entry at stage_scope single"; return 1; }
    [ "$(pick "o['result']['round_code']" <<<"$out")" = none ] || { echo "profile-$p: $(pick "o['result']" <<<"$out")"; return 1; }
  done
}

@test "need_review false leaves no Review entry, and Validation is still skipped" {
  for pair in $ROUND_PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"
    out="$(round_out "$p" "$s" none APPROVED ', "need_review": false')"
    [ "$(skipped_of <<<"$out")" = Validation ] || { echo "profile-$p: $(pick "o['result']['stages']" <<<"$out")"; return 1; }
    [ "$(pick "len([s for s in o['result']['stages'] if s['stage'] == 'Review'])" <<<"$out")" = 0 ] || { echo "profile-$p: a Review entry with need_review false"; return 1; }
  done
}

@test "a no-code round whose fix phase did not commit still stops" {
  for pair in $ROUND_PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    out="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false, \"prior_review_status\": \"APPROVED\"")" "$(replies_round "$l" none false | edit 'o[a[0] + ":R2"]["committed"] = False' "$l")")"
    [ "$(pick "o['result']['next_recommended_action']" <<<"$out")" = ask_user ] || { echo "profile-$p: $(pick "o['result']" <<<"$out")"; return 1; }
    [ -z "$(skipped_of <<<"$out")" ] || { echo "profile-$p: a skip on an uncommitted fix"; return 1; }
  done
}

@test "a prior_review_status in another case does not count as APPROVED" {
  for pair in $ROUND_PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"
    out="$(round_out "$p" "$s" none approved)"
    [ -n "$(prompt_of review <<<"$out")" ] || { echo "profile-$p: Review skipped on 'approved'"; return 1; }
    [ "$(skipped_of <<<"$out")" = Validation ] || { echo "profile-$p: $(pick "o['result']['stages']" <<<"$out")"; return 1; }
  done
}

@test "the ManualChecks reader after a fix phase is the validator, and the revision the round's author" {
  for pair in $ROUND_PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    for rc in 'code .: 1 commits since validated' none; do
      out="$(run_profile "$p" "$(contract "$s" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false, \"prior_review_status\": \"CHANGES_REQUESTED\"")" "$(replies_round "$l" "$rc" true)")"
      [ "$(pick "len([c for c in o['calls'] if c.get('label') == 'manual-checks:check'])" <<<"$out")" = 1 ] || { echo "profile-$p [$rc]: no reader after a changed ManualChecks.md"; return 1; }
      [ "$(pick "next((c for c in o['calls'] if c.get('label') == 'manual-checks:check'), None)['agentType']" <<<"$out")" = v ] || { echo "profile-$p [$rc]: the reader is not the validator"; return 1; }
      [ "$(pick "next((c for c in o['calls'] if c.get('label') == 'manual-checks:revise'), None)['agentType'] == next((c for c in o['calls'] if c.get('label') == '$l:R2'), None)['agentType']" <<<"$out")" = true ] || { echo "profile-$p [$rc]: the revision left the round's author"; return 1; }
    done
  done
}

# A dispatch in a later run, after the orchestrator's no-code decision: start stage $3, round_code $4,
# $5 more contract members; no fix-review.
later_out() {
  run_profile "$1" "$(contract "$3" ", \"round_code\": \"$4\"$5")" "$(replies "$(tr '[:upper:]' '[:lower:]' <<<"$2")" true)"
}

@test "a Review dispatched alone after a round with no code gets the no-code sentence" {
  for pair in $ROUND_PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"
    r="$(later_out "$p" "$s" Review none ', "stage_scope": "single"' | prompt_of review)"
    [ -n "$r" ] || { echo "profile-$p: Review did not run"; return 1; }
    grep -qF "changed only the task's own files, so the ranges hold no commit" <<<"$r" || { echo "profile-$p: Review lost the no-code sentence"; return 1; }
    if grep -qF 'restate the open items of the previous verdict' <<<"$r"; then echo "profile-$p: Review got both sentences"; return 1; fi
    r="$(later_out "$p" "$s" Review '' ', "stage_scope": "single"' | prompt_of review)"
    if grep -qF "changed only the task's own files" <<<"$r"; then echo "profile-$p: Review got the no-code sentence without round_code"; return 1; fi
    grep -qF 'restate the open items of the previous verdict' <<<"$r" || { echo "profile-$p: Review lost the zero-commit sentence"; return 1; }
  done
}

@test "a range from Validation runs it with round_code empty and skips it with round_code none" {
  for pair in $ROUND_PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"
    out="$(later_out "$p" "$s" Validation '' '')"
    [ -n "$(prompt_of validation <<<"$out")" ] || { echo "profile-$p: Validation did not run with round_code empty"; return 1; }
    [ -z "$(skipped_of <<<"$out")" ] || { echo "profile-$p: a skip with round_code empty"; return 1; }
    out="$(later_out "$p" "$s" Validation none '')"
    [ -z "$(prompt_of validation <<<"$out")" ] || { echo "profile-$p: Validation ran with round_code none"; return 1; }
    [ "$(skipped_of <<<"$out")" = Validation ] || { echo "profile-$p: $(pick "o['result']['stages']" <<<"$out")"; return 1; }
    [ "$(pick "next((s for s in o['result']['stages'] if s['stage'] == 'Validation'), None)['summary']" <<<"$out")" = 'skipped: the last fix round touched no code' ] || { echo "profile-$p: skip summary"; return 1; }
    grep -qF "changed only the task's own files" <<<"$(prompt_of review <<<"$out")" || { echo "profile-$p: Review lost the no-code sentence"; return 1; }
    [ "$(pick "'round_code' in o['result']" <<<"$out")" = false ] || { echo "profile-$p: a round_code in the result outside fix-review"; return 1; }
  done
}

@test "a check left to Validation keeps Validation and Review running after a round with no code" {
  for pair in $ROUND_PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"
    out="$(round_out "$p" "$s" none APPROVED ', "validation_pending": true')"
    [ -n "$(prompt_of validation <<<"$out")" ] && [ -n "$(prompt_of review <<<"$out")" ] || { echo "profile-$p: a stage was skipped with validation_pending"; return 1; }
    [ -z "$(skipped_of <<<"$out")" ] || { echo "profile-$p: $(pick "o['result']['stages']" <<<"$out")"; return 1; }
    out="$(later_out "$p" "$s" Validation none ', "validation_pending": true')"
    [ -n "$(prompt_of validation <<<"$out")" ] || { echo "profile-$p: a later Validation was skipped with validation_pending"; return 1; }
    out="$(round_out "$p" "$s" none APPROVED ', "validation_pending": "true"')"
    [ "$(skipped_of <<<"$out")" = 'Validation Review' ] || { echo "profile-$p: a non-boolean validation_pending counted"; return 1; }
  done
}

# A manual fix round: the orchestrator dispatches it once, from the code stage up to Review. $5 of
# round_out's $5 adds these members; manual_out's $5 rewrites the replies with python statements over o and l.
MANUAL=', "mode": "manual", "end_stage": "Review"'
manual_out() { # $1 profile, $2 code stage, $3 round_code, $4 prior verdict, $5 python edit of the replies
  local l; l="$(tr '[:upper:]' '[:lower:]' <<<"$2")"
  run_profile "$1" "$(contract "$2" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false, \"prior_review_status\": \"$4\"$MANUAL")" \
    "$(replies_round "$l" "$3" false | edit 'l = a[0]; exec(a[1])' "$l" "${5:-}")"
}

@test "a manual round runs code, Validation and Review in one call and stops before Done" {
  for pair in $ROUND_PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"
    out="$(manual_out "$p" "$s" 'code .: 1 commits since validated' CHANGES_REQUESTED)"
    [ -n "$(prompt_of validation <<<"$out")" ] || { echo "profile-$p: Validation did not run"; return 1; }
    [ -n "$(prompt_of review <<<"$out")" ] || { echo "profile-$p: Review did not run"; return 1; }
    [ -z "$(prompt_of done <<<"$out")" ] || { echo "profile-$p: Done ran past end_stage"; return 1; }
    [ "$(pick "o['result']['last_completed_stage']" <<<"$out")" = Review ] || { echo "profile-$p: $(pick "o['result']" <<<"$out")"; return 1; }
  done
}

@test "a manual round with no code after APPROVED ends at its code stage" {
  for pair in $ROUND_PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"
    out="$(manual_out "$p" "$s" none APPROVED)"
    for st in validation review done; do
      [ -z "$(prompt_of "$st" <<<"$out")" ] || { echo "profile-$p: $st ran"; return 1; }
    done
    [ "$(skipped_of <<<"$out")" = 'Validation Review' ] || { echo "profile-$p: $(pick "o['result']['stages']" <<<"$out")"; return 1; }
  done
}

@test "a manual round whose Validation failed does not reach Review" {
  for pair in $ROUND_PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"
    out="$(manual_out "$p" "$s" 'code .: 1 commits since validated' CHANGES_REQUESTED 'o["validation"]["validation_status"] = "FAILED"')"
    [ -n "$(prompt_of validation <<<"$out")" ] || { echo "profile-$p: Validation did not run"; return 1; }
    [ -z "$(prompt_of review <<<"$out")" ] || { echo "profile-$p: Review ran after a failed Validation"; return 1; }
    [ "$(pick "o['result']['validation_status']" <<<"$out")" = FAILED ] || { echo "profile-$p: $(pick "o['result']" <<<"$out")"; return 1; }
  done
}

@test "a manual round that left findings ends before Validation" {
  for pair in $ROUND_PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"
    out="$(manual_out "$p" "$s" 'code .: 1 commits since validated' CHANGES_REQUESTED 'o[l + ":R2"]["unfixed"] = ["the retry never stops — needs a decision"]')"
    [ -z "$(prompt_of validation <<<"$out")" ] || { echo "profile-$p: Validation ran after a partial round"; return 1; }
    [ "$(pick "len(o['result']['unfixed_findings'])" <<<"$out")" = 1 ] || { echo "profile-$p: $(pick "o['result']" <<<"$out")"; return 1; }
  done
}

# A round redone after its own commit failed Validation: the orchestrator adds redo_after_validation,
# the path of the archived red Validation.md. $1 start stage, $2 the redo member's JSON value.
REDO_PATH="/p/Tasks/ACTIVE/001-x/_archive/Validation-2026-12-17T100000.md"
REDO_UNTICK="A fix you cannot keep with its tests passing: take that fix's code back, untick its finding, write why under its checkbox, mark it \"**Left:** owner\", and return it in unfixed."
redo_contract() { contract "$1" ", \"action\": \"fix-review\", \"fix_findings\": $FINDINGS, \"fix_round\": 2, \"after_done\": false$2"; }

@test "a redo after a failed Validation reworks the round's existing phase" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    ph="$(run_profile "$p" "$(redo_contract "$s" ", \"redo_after_validation\": \"$REDO_PATH\"")" "$(replies "$l" true)" | prompt_of "$l:R2")"
    for f in "$REDO_PATH" 'Redo after Validation:' 'already in Plan.md' '## Regression set' 'the set where it failed' 'a race in the cache'; do
      grep -qF -- "$f" <<<"$ph" || { echo "profile-$p: the redo brief lost: $f"; return 1; }
    done
    if grep -qF 'not in Plan.md yet' <<<"$ph"; then echo "profile-$p: the redo brief still adds the phase"; return 1; fi
  done
}

@test "a redo that cannot keep a fix takes it back and leaves its finding" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    ph="$(run_profile "$p" "$(redo_contract "$s" ", \"redo_after_validation\": \"$REDO_PATH\"")" "$(replies "$l" true)" | prompt_of "$l:R2")"
    for f in "$REDO_UNTICK" 'keep the fixes of these findings, make the named failures pass, and change nothing else' \
             'set its row to 🔵' 'unless a finding or a named failure asks for it'; do
      grep -qF -- "$f" <<<"$ph" || { echo "profile-$p: the redo brief lost: $f"; return 1; }
    done
    for f in 'fix exactly these findings, nothing else' 'Fixed none of them' 'without undoing the fixes'; do
      if grep -qF -- "$f" <<<"$ph"; then echo "profile-$p: the redo brief still says: $f"; return 1; fi
    done
    ph="$(run_profile "$p" "$(redo_contract "$s" '')" "$(replies "$l" true)" | prompt_of "$l:R2")"
    grep -qF 'fix exactly these findings, nothing else' <<<"$ph" || { echo "profile-$p: the plain round lost its scope"; return 1; }
    if grep -qF -- "$REDO_UNTICK" <<<"$ph"; then echo "profile-$p: a plain round got the untick sentence"; return 1; fi
  done
}

@test "a redo is not told to make a known or accepted failure pass" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    ph="$(run_profile "$p" "$(redo_contract "$s" ", \"redo_after_validation\": \"$REDO_PATH\"")" "$(replies "$l" true)" | prompt_of "$l:R2")"
    for f in 'The known and accepted rows of its ## Known inside the task are not among the failures this brief names' \
             'Run each of those failed tests in the set where it failed'; do
      grep -qF -- "$f" <<<"$ph" || { echo "profile-$p: the redo brief lost: $f"; return 1; }
    done
    if grep -qF 'Run every failed test' <<<"$ph"; then echo "profile-$p: the redo still runs every failed test"; return 1; fi
  done
  t='`known` and `accepted` rows of its `## Known inside the task` are not among them'
  for f in "$ROOT"/skills/workflow-{feature,bug,refactor,test,quick}/SKILL.md "$ROOT/conventions/stage-dispatch.md"; do
    grep -qF -- "$t" "$f" || { echo "$f: the redo takes every failure"; return 1; }
  done
  grep -E '^`redo_after_validation` — ' "$ROOT/skills/orchestrator/SKILL.md" | grep -qF -- "$t" \
    || { echo "the contract field takes every failure"; return 1; }
}

@test "Method B copies of the redo keep the untick rule" {
  for f in "$ROOT"/skills/workflow-{feature,bug,refactor,test,quick}/SKILL.md "$ROOT/conventions/stage-dispatch.md"; do
    grep -qF 'a fix that cannot be kept with its tests passing is taken back' "$f" || { echo "$f: no untick rule"; return 1; }
  done
}

@test "without redo_after_validation the round brief is as before" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    for extra in ', "redo_after_validation": ""' ', "redo_after_validation": "  "' ''; do
      ph="$(run_profile "$p" "$(redo_contract "$s" "$extra")" "$(replies "$l" true)" | prompt_of "$l:R2")"
      grep -qF 'not in Plan.md yet' <<<"$ph" || { echo "profile-$p [$extra]: the round brief lost its phase-adding sentence"; return 1; }
      if grep -qF 'Redo after Validation:' <<<"$ph"; then echo "profile-$p [$extra]: a plain round got the redo brief"; return 1; fi
    done
  done
}

# A round resumed after an owner gate stopped its code stage: the orchestrator adds resume_after_gate,
# the gate's text, and the round continues its R<n> row instead of adding a second one.
@test "a round resumed after an owner gate continues its existing phase" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    ph="$(run_profile "$p" "$(redo_contract "$s" ', "resume_after_gate": "ask me before the phone"')" "$(replies "$l" true)" | prompt_of "$l:R2")"
    for f in '«ask me before the phone»' 'Its phase R2 is already in Plan.md: do not add a row or a section' \
             'a finding already ticked stays ticked' 'Only when Plan.md has no row with id R2' 'fix exactly these findings, nothing else'; do
      grep -qF -- "$f" <<<"$ph" || { echo "profile-$p: the resumed brief lost: $f"; return 1; }
    done
    if grep -qF 'not in Plan.md yet' <<<"$ph"; then echo "profile-$p: the resumed brief still adds the phase"; return 1; fi
    grep -qF 'If this dispatch fixed nothing more, commit nothing new and return committed true when the round already has a commit from before the gate' <<<"$ph" \
      || { echo "profile-$p: the resumed brief lost its own fixed-nothing rule"; return 1; }
    if grep -qF 'commit nothing and return committed false' <<<"$ph"; then echo "profile-$p: the resumed brief still says commit nothing and return false"; return 1; fi
    ph="$(run_profile "$p" "$(redo_contract "$s" ", \"resume_after_gate\": \"g\", \"redo_after_validation\": \"$REDO_PATH\"")" "$(replies "$l" true)" | prompt_of "$l:R2")"
    grep -qF 'Redo after Validation:' <<<"$ph" || { echo "profile-$p: a redo lost its brief to the resume"; return 1; }
    for extra in ', "resume_after_gate": ""' ', "resume_after_gate": "  "'; do
      ph="$(run_profile "$p" "$(redo_contract "$s" "$extra")" "$(replies "$l" true)" | prompt_of "$l:R2")"
      grep -qF 'not in Plan.md yet' <<<"$ph" || { echo "profile-$p [$extra]: the round brief lost its phase-adding sentence"; return 1; }
    done
  done
}

@test "the round brief keeps the phase's verification under phase-verification" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    for extra in '' ", \"redo_after_validation\": \"$REDO_PATH\""; do
      ph="$(run_profile "$p" "$(redo_contract "$s" "$extra")" "$(replies "$l" true)" | prompt_of "$l:R2")"
      for f in 'That sentence limits the scope of the fixes, not their check:' 'finding 3'; do
        grep -qF -- "$f" <<<"$ph" || { echo "profile-$p [$extra]: the round brief lost: $f"; return 1; }
      done
    done
  done
}

@test "the redo brief keeps its marks in English at ru" {
  for pair in $PAIRS; do
    p="${pair%%:*}"; s="${pair#*:}"; l="$(tr '[:upper:]' '[:lower:]' <<<"$s")"
    ph="$(run_profile "$p" "$(redo_contract "$s" ", \"redo_after_validation\": \"$REDO_PATH\"" | sed 's/"lang": "en"/"lang": "ru"/')" "$(replies "$l" true)" | prompt_of "$l:R2")"
    for f in 'Redo after Validation:' '**Left:**' "$REDO_PATH"; do
      grep -qF -- "$f" <<<"$ph" || { echo "profile-$p: the ru redo brief lost: $f"; return 1; }
    done
  done
}
