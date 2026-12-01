#!/usr/bin/env bats
# changed: sweep conventions templates
# The direction file format has four copies: the script that parses it, the convention that states
# it, the template a project starts from, and the config docs that name the folder. A template that
# does not pass the script is the copy a project actually gets, so it is checked by running the
# script over it rather than by reading.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  DS="$ROOT/scripts/directions.sh"
  CONV="$ROOT/conventions/directions.md"
  TPL="$ROOT/templates/directions/direction.md"
}

@test "the template passes check once generated" {
  proj="$BATS_TEST_TMPDIR/proj"
  mkdir -p "$proj/Tasks" "$proj/directions"
  printf '## Paths\n\n- Directions: /directions\n' >"$proj/SPINE.md"
  cp "$TPL" "$proj/directions/audio.md"
  run "$DS" generate "$proj"
  [ "$status" -eq 0 ] || { echo "generate: $output"; return 1; }
  run "$DS" check "$proj"
  [ "$status" -eq 0 ] || { echo "check: $output"; return 1; }
  [ -z "$output" ] || { echo "check printed: $output"; return 1; }
}

@test "the template carries the four required sections and the markers" {
  for h in '## Goal' '## Stages' '## Tasks' '## Journal'; do
    grep -qxF "$h" "$TPL" || { echo "the template has no $h"; return 1; }
  done
  grep -qxF '<!-- spine:direction:begin -->' "$TPL" || { echo "no begin marker"; return 1; }
  grep -qxF '<!-- spine:direction:end -->' "$TPL" || { echo "no end marker"; return 1; }
  grep -qE '^> Status: ' "$TPL" || { echo "no status header"; return 1; }
  grep -qE '^> Last reviewed with Tasks: ' "$TPL" || { echo "no review header"; return 1; }
}

@test "the template offers the optional sections as comments, not as headings" {
  for h in 'Not filed' 'Readiness' 'Notes'; do
    ! grep -qxF "## $h" "$TPL" || { echo "the template carries ## $h as a heading"; return 1; }
    grep -qF "## $h" "$TPL" || { echo "the template does not mention ## $h"; return 1; }
  done
}

@test "the convention names every value the script enforces" {
  for kind in markers section status-mark unknown-task missing-direction no-direction \
              unknown-dependency cycle stage-twice stage-foreign; do
    grep -qF "\`$kind\`" "$CONV" || { echo "the convention does not name $kind"; return 1; }
  done
  for v in UNABLE_FIX SKIPPED spine:direction README.md '[DIRECTION]' '[DEPENDS]' \
           'check --task' 'directions.sh generate'; do
    grep -qF -- "$v" "$CONV" || { echo "the convention does not name $v"; return 1; }
  done
}

@test "the convention's table of kinds is the script's ten, no more" {
  kinds="$(awk '/^\| Kind \| When \|$/{f=1;next} f&&/^\|---/{next} f&&/^\|/{print; next} f{exit}' "$CONV" \
    | sed -n 's/^| `\([a-z-]*\)`.*/\1/p')"
  [ "$(wc -l <<<"$kinds" | tr -d ' ')" -eq 10 ] || { echo "the table has: $kinds"; return 1; }
  for kind in $kinds; do
    grep -qF "'$kind'" "$ROOT/scripts/lib/directions.py" || { echo "the script has no kind $kind"; return 1; }
  done
}

@test "the convention names the folder index and the shape of a stage line" {
  grep -qF 'README.md' "$CONV"
  grep -qF '`Tasks:`' "$CONV"
  grep -qF '`Exit:`' "$CONV"
  grep -qF '`Why:`' "$CONV"
  grep -qF 'Last reviewed with Tasks' "$CONV"
}

@test "Directions is documented wherever Paths is" {
  grep -qF 'Directions' "$ROOT/docs/configuration.md" || { echo "docs/configuration.md"; return 1; }
  for f in "$ROOT"/templates/spine-md/*.md; do
    grep -qF 'Directions' "$f" || { echo "$f does not mention Directions"; return 1; }
  done
  grep -qF 'conventions/directions.md' "$ROOT/docs/configuration.md"
  grep -qF 'conventions/directions.md' "$ROOT/AGENTS.md"
}

@test "task templates show the fields commented out" {
  grep -qE '^# \[DIRECTION\]' "$ROOT/templates/task-md/task-root.md" || { echo "task-root.md: no [DIRECTION]"; return 1; }
  ! grep -qE '\[DIRECTION\]' "$ROOT/templates/task-md/task-step.md" || { echo "task-step.md mentions [DIRECTION]"; return 1; }
  for t in task-root task-step; do
    grep -qE '^# \[DEPENDS\]' "$ROOT/templates/task-md/$t.md" || { echo "$t.md: no [DEPENDS]"; return 1; }
    ! grep -qE '^\[(DIRECTION|DEPENDS)\]' "$ROOT/templates/task-md/$t.md" || { echo "$t.md writes a field uncommented"; return 1; }
  done
}

@test "the files the convention adds carry no Cyrillic" {
  ! grep -qP '[\x{0400}-\x{04FF}]' "$CONV" "$TPL" 2>/dev/null || { echo "Cyrillic in the convention or template"; return 1; }
}
