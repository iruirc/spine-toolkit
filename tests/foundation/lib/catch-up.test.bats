#!/usr/bin/env bats
# changed: sweep skills conventions
# The orchestrator is the only side with a filesystem: it records the base, computes the
# ranges and notices commits after Done. If it stops doing any of it, Review goes blind again.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  S="$ROOT/skills/orchestrator/SKILL.md"
}

section() { awk -v h="## $2" '$0==h{f=1;next} f&&/^## /{exit} f' "$1"; }

@test "the contract carries catch-up and review_since" {
  grep -qF '`action` | enum: `run` / `continue` / `redo` / `restart` / `restart-full` / `catch-up`' "$S" || { echo "input contract"; return 1; }
  c="$(section "$S" 'Outbound Contract')"
  grep -qF 'action=run|continue|redo|restart|restart-full|catch-up' <<<"$c" || { echo "example action"; return 1; }
  grep -qE '^review_since=(base|reviewed|done)$' <<<"$c" || { echo "example review_since"; return 1; }
  grep -qF '`review_since` — ' <<<"$c" || { echo "no review_since paragraph"; return 1; }
  ! grep -qE '^review_ranges=' <<<"$c" || { echo "the example still carries review_ranges"; return 1; }
}

@test "the contract carries validation_ranges" {
  c="$(section "$S" 'Outbound Contract')"
  grep -qE '^validation_ranges=\{"task": ' <<<"$c" || { echo "example validation_ranges"; return 1; }
  grep -qF '`validation_ranges` — ' <<<"$c" || { echo "no validation_ranges paragraph"; return 1; }
  r="$(section "$S" 'Resolution Algorithm')"
  for f in '--since validated' 'rerun' 'validation_ranges := {task, rerun}' 'validation_ranges := {}'; do
    grep -qF -- "$f" <<<"$r" || { echo "step 5.6 lost: $f"; return 1; }
  done
  rr="$(grep -F '`review_since` — ' <<<"$c")"
  ! grep -qF 'what a `catch-up` validates' <<<"$rr" || { echo "review_since says what a catch-up validates"; return 1; }
  grep -qF 'validation_ranges' "$ROOT/conventions/stage-dispatch.md" || { echo "Method B prompt does not name them"; return 1; }
}

@test "a redo of Validation runs the whole set, so its rerun is null" {
  r="$(section "$S" 'Resolution Algorithm')"
  grep -qF 'action=redo with' <<<"$r" || { echo "step 5.6 does not null rerun for a redo"; return 1; }
  grep -qF 'stage_target=Validation (a redo runs every module no carried run covers)' <<<"$r" || { echo "step 5.6 does not name the Validation stage"; return 1; }
  c="$(section "$S" 'Outbound Contract')"
  grep -qF 'a `redo` of the Validation stage' <<<"$c" || { echo "the contract paragraph does not name the redo"; return 1; }
}

@test "step 5.6 asks the script for since" {
  r="$(section "$S" 'Resolution Algorithm')"
  grep -qF '5.6. Record the base, pick the review base and compute the validation ranges' <<<"$r" || { echo "no step 5.6"; return 1; }
  for f in 'task-ranges.sh" record <task dir>' 'task-ranges.sh" since <task dir> --action <action>' 'review_since := ""' \
           'ranges <task dir> --since done' 'info_catch_up_nothing' 'never from the previous contract' \
           'action=catch-up                → start at Validation' 'no phase of its progress table is marked'; do
    grep -qF -- "$f" <<<"$r" || { echo "step 5/5.6 lost: $f"; return 1; }
  done
  for f in 'reviewed if action=fix-review' 'rerun with --since base' '--since <since>'; do
    if grep -qF -- "$f" <<<"$r"; then echo "step 5.6 still picks since itself: $f"; return 1; fi
  done
}

@test "the base fallback is Review's and still announced" {
  r="$(section "$S" 'Resolution Algorithm')"
  if grep -qF 'warn_review_ranges_full' <<<"$r"; then echo "5.6 still announces the fallback"; return 1; fi
  grep -qE 'ranges_fallback.*warn_review_ranges_full|warn_review_ranges_full.*ranges_fallback' "$S" || { echo "the fallback is silent"; return 1; }
}

@test "State Detection offers catch-up first when Done is behind" {
  d="$(section "$S" 'State Detection')"
  for f in 'ranges <task dir> --since done' 'auq_catch_up_question' '`catch-up` first' 'warn_catch_up_whole_task'; do
    grep -qF "$f" <<<"$d" || { echo "State Detection lost: $f"; return 1; }
  done
  m="$(section "$S" 'Stage Management')"
  grep -qF '| "catch up 026" | `catch-up` |' <<<"$m" || { echo "no trigger row"; return 1; }
  ru_trigger="$(python3 -c 'print("\"%s N\"" % "".join(map(chr, (0x434, 0x43e, 0x433, 0x43e, 0x43d, 0x438))))')"   # the Russian "catch up N"
  sed -n '/^description:/,/^---$/p' "$S" | grep -qF "$ru_trigger" || { echo "no Russian trigger in the description"; return 1; }
  grep -qF '| `catch-up` |' <<<"$m" || { echo "no archival row"; return 1; }
}

@test "the catch-up keys exist in both locales" {
  for l in en ru; do
    for k in auq_catch_up_question auq_catch_up_option warn_catch_up_whole_task warn_review_ranges_full error_catch_up_not_done info_catch_up_nothing; do
      grep -qx "## $k" "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l: no $k"; return 1; }
    done
  done
}

@test "every Method B Review counts its ranges from review_since and every Done closes ## For Done" {
  for p in bug feature quick refactor test; do
    f="$ROOT/skills/workflow-$p/SKILL.md"
    for s in 'task-ranges.sh' '`review_since`' '`## For Done`' '`## Review findings closed`' '`[DONE_COMMIT]`' 'Catch-up: commits after Done'; do
      grep -qF "$s" "$f" || { echo "workflow-$p lost: $s"; return 1; }
    done
  done
  grep -qF 'review_since' "$ROOT/conventions/stage-dispatch.md" || { echo "stage-dispatch.md does not name review_since"; return 1; }
  grep -qF 'every repository the command marked with `fallback`' "$ROOT/conventions/stage-dispatch.md" || { echo "a Method B Review does not report its base fallback"; return 1; }
  grep -qF 'Under Method B the orchestrator reads those repositories from' "$S" || { echo "Method B never announces the base fallback"; return 1; }
  ! grep -rnw 'review_ranges' "$ROOT/skills" "$ROOT/conventions" || { echo "review_ranges is still named"; return 1; }
}

@test "the five workflow skills name the record lines and the convention that places them" {
  for p in bug feature quick refactor test; do
    f="$ROOT/skills/workflow-$p/SKILL.md"
    rev="$(grep -E '^- \*\*Review\*\* — `\[reviewer\]`' "$f")"
    done_="$(grep -E '^- \*\*Done\*\* — final report' "$f")"
    [ -n "$rev" ] && [ -n "$done_" ] || { echo "workflow-$p: no Review or Done bullet"; return 1; }
    grep -qF 'conventions/task-ranges.md' <<<"$rev" || { echo "workflow-$p: Review bullet does not name the convention"; return 1; }
    grep -qF '`[REVIEWED_COMMIT]`' <<<"$rev" || { echo "workflow-$p: Review bullet does not name [REVIEWED_COMMIT]"; return 1; }
    grep -qF '`[DONE_COMMIT]`' <<<"$done_" || { echo "workflow-$p: Done bullet does not name [DONE_COMMIT]"; return 1; }
  done
}

@test "the orchestrator reads the markers wherever they stand" {
  grep -qF 'a marker is read wherever it stands in `Done.md`, the first match per repository' "$S" || { echo "State Detection"; return 1; }
  grep -qF 'the `[REVIEW_FIXES]` line of `Done.md`, read wherever it stands in the file' "$S" || { echo "Gating"; return 1; }
}

@test "the task-ranges convention places every record in the closing block, and the walkthrough keeps COVERS on line 2" {
  t="$ROOT/conventions/task-ranges.md"
  for k in REVIEWED_COMMIT DONE_COMMIT REVIEW_FIXES; do
    row="$(grep -E "^\| \`\[$k\]\`" "$t")"
    grep -qF 'closing block' <<<"$row" || { echo "$k: the Records row names no closing block"; return 1; }
  done
  ! grep -qE 'directly under `\[REVIEW_STATUS\]`|its first lines' "$t" || { echo "an old position is left"; return 1; }
  grep -qF '`[COVERS]` stays line 2' "$ROOT/skills/task-walkthrough/SKILL.md" || { echo "walkthrough sentence"; return 1; }
}

@test "State Detection item 1 reports a walkthrough older than the finished task's records" {
  d="$(section "$S" 'State Detection')"
  item="$(awk '/^1\. Task folder is in/{f=1} f&&/^2\. /{exit} f' <<<"$d")"
  [ -n "$item" ] || { echo "no item 1"; return 1; }
  for f in 'lint-walkthrough.sh" --stale <task dir>' 'warn_walkthrough_stale' '{path}' '{files}' 'exit 2'; do
    grep -qF -- "$f" <<<"$item" || { echo "item 1 lacks: $f"; return 1; }
  done
  for l in en ru; do
    k="$(awk '$0 == "## warn_walkthrough_stale" {f=1; next} f && /^## /{exit} f' "$ROOT/skills/orchestrator/locales/$l.md")"
    grep -qF '{path}' <<<"$k" && grep -qF '{files}' <<<"$k" && grep -qF 'After Done' <<<"$k" || { echo "$l: warn_walkthrough_stale: $k"; return 1; }
  done
}
