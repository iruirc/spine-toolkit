#!/usr/bin/env bats
# The orchestrator keeps what every run needs in SKILL.md and the branches only some runs take in
# skills/orchestrator/references/, read when a line of ## References fires. A router line that
# names no file, a file no line names, or a moved paragraph left behind in the core each breaks
# the split without a test of the text it moved noticing.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  S="$ROOT/skills/orchestrator/SKILL.md"
  REFS="$ROOT/skills/orchestrator/references"
  ROUTER="$(awk '$0=="## References"{f=1;next} f&&/^## /{exit} f' "$S" | grep -E '^- ' || true)"
}

@test "every router line names a file that exists" {
  [ -n "$ROUTER" ] || { echo "SKILL.md has no ## References lines"; return 1; }
  while IFS= read -r line; do
    f="$(grep -oE 'references/[a-z0-9-]+\.md' <<<"$line" | head -1)"
    [ -n "$f" ] || { echo "a router line names no file: $line"; return 1; }
    [ -f "$ROOT/skills/orchestrator/$f" ] || { echo "a router line names a missing file: $f"; return 1; }
  done <<<"$ROUTER"
}

@test "every reference file has a router line" {
  n=0
  for f in "$REFS"/*.md; do
    [ -f "$f" ] || continue
    n=$((n + 1))
    c="$(grep -cF -- "references/${f##*/}" <<<"$ROUTER" || true)"
    [ "$c" -eq 1 ] || { echo "references/${f##*/} is named by $c router line(s), expected 1"; return 1; }
  done
  [ "$n" -gt 0 ] || { echo "skills/orchestrator/references/ holds no file"; return 1; }
}

@test "no moved paragraph is left behind" {
  while IFS='|' read -r file heading; do
    grep -qF -- "$heading" "$REFS/$file" || { echo "references/$file does not carry: $heading"; return 1; }
    left="$(grep -nF -- "$heading" "$S" | grep -vF -- "→ references/$file, **$heading" || true)"
    [ -z "$left" ] || { echo "SKILL.md still carries $heading outside its pointer:"; echo "$left"; return 1; }
    grep -qF -- "→ references/$file, **$heading" "$S" || { echo "SKILL.md has no pointer to $heading"; return 1; }
  done <<'EOF'
epic.md|An epic's run
epic.md|EPIC after its steps
epic.md|The step question
epic.md|EPIC-only optional field — `epic_dispatch_mode`
epic.md|EPIC returns more
epic.md|Artifact budget: an epic's step documents
epic.md|Artifact budget: a step's `Task.md` sent back
epic.md|Artifact budget: an EPIC range in `auto`
epic.md|Artifact language: an epic's step folders
restart.md|Action and archival semantics
restart.md|Catch-up from `DONE/`
restart.md|All redo / restart operations in manual mode require a structured confirmation BEFORE archiving.
EOF
}

@test "the core no longer carries the epic step question" {
  grep -qF 'AUQ using key `confirm_step_dispatch`' "$REFS/epic.md" || { echo "epic.md does not ask the step question"; return 1; }
  ! grep -nE 'AUQ using key `confirm_step_dispatch`|confirm_step_dispatch_' "$S" || { echo "SKILL.md still asks the step question"; return 1; }
}

@test "every action the restart file archives for is named by the restart router line" {
  line="$(grep -F 'references/restart.md' <<<"$ROUTER")"
  [ -n "$line" ] || { echo "no router line names references/restart.md"; return 1; }
  rows="$(awk -F'|' '/^\| `[a-z-]+/ && $4 !~ /^ *nothing *$/ {print $2}' "$REFS/restart.md" | grep -oE '`[a-z-]+' | tr -d '`')"
  [ -n "$rows" ] || { echo "restart.md's archival table has no row that archives"; return 1; }
  for a in $rows; do
    grep -qF -- "\`$a\`" <<<"$line" || { echo "restart.md archives for $a, which its router line does not name"; return 1; }
  done
}
