#!/usr/bin/env bats
# changed: sweep templates
# The config's `## Task defaults` and the configuration doc are two halves of one vocabulary: a field
# in one and not the other is a field a user can set in a project and not in a task, or the reverse,
# and nothing but this test would say so. The task templates no longer list the fields; they point
# at the doc, and this test holds the pointer to what it points at.
load "$(dirname "$BATS_TEST_FILENAME")/../helpers/config-doc"

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  TPL="$ROOT/templates/spine-md/en.md"
}

fields_of_block() {
  awk '/^## Task defaults$/{f=1;next} f&&/^## /{exit} f' "$TPL" \
    | sed -n 's/^\[\([A-Z_]*\)\].*/\1/p' | sort
}

@test "the config's task defaults are exactly the fields the doc lets a task override" {
  diff <(fields_of_block) <(config_doc_overridable) \
    || { echo "## Task defaults of the template and the doc's Task override entries disagree"; return 1; }
}

@test "every field the doc lets a task override sits under its Task defaults, and none else does" {
  diff <(config_doc_fields | awk -F'\t' '$2 == "Task defaults" { print $1 }' | sort) \
       <(config_doc_overridable) \
    || { echo "the doc's ## Task defaults and its Task override entries disagree"; return 1; }
}

@test "the plan and done checks are task defaults, with auto beside their three values, and the doc lets a task override them" {
  for F in PLAN_CHECK DONE_CHECK; do
    grep -qE "^\[$F\] = \[auto\] +# auto \| on \| off$" "$TPL" \
      || { echo "the template does not ship [$F] with auto beside the three values"; return 1; }
    fields_of_block | grep -qx "$F" || { echo "[$F] is not under ## Task defaults"; return 1; }
    config_doc_offers "$F" || { echo "the doc does not let a task override [$F]"; return 1; }
    ! grep -rE "^# *\[$F\]" "$ROOT/templates/task-md" || { echo "a task template lists [$F]"; return 1; }
  done
  ! grep -qF '[ARTIFACT_CHECK]' "$TPL" || { echo "the template still writes the pre-split [ARTIFACT_CHECK]"; return 1; }
  para="$(awk '/^### \[ARTIFACT_CHECK\]$/{f=1;next} f&&/^#/{exit} f' "$(config_doc)")"
  grep -qF 'pre-split spelling' <<<"$para" || { echo "the doc does not mark [ARTIFACT_CHECK] as the pre-split spelling"; return 1; }
}

@test "walkthrough_when is a task default, done beside its two values, and the doc lets a task override it" {
  grep -qE '^\[WALKTHROUGH_WHEN\] = \[done\] +# stage \| done$' "$TPL" \
    || { echo "the template does not ship done beside the two values"; return 1; }
  [ "$(grep -n '^\[WALKTHROUGH_WHEN\]' "$TPL" | cut -d: -f1)" -eq $(($(grep -n '^\[WALKTHROUGH\] = ' "$TPL" | cut -d: -f1) + 1)) ] \
    || { echo "the field does not sit under [WALKTHROUGH]"; return 1; }
  fields_of_block | grep -qx WALKTHROUGH_WHEN || { echo "[WALKTHROUGH_WHEN] is not under ## Task defaults"; return 1; }
  config_doc_offers WALKTHROUGH_WHEN || { echo "the doc does not let a task override the field"; return 1; }
}

@test "every section of the doc states its Task override" {
  ! config_doc_fields | awk -F'\t' '$3 == "missing"' | grep . \
    || { echo "a section above has no **Task override:** entry"; return 1; }
}

@test "the doc names DOCS_NEW inside the DOCS section" {
  config_doc_section DOCS | grep -qF '[DOCS_NEW]' || { echo "[DOCS_NEW] is not documented in [DOCS]"; return 1; }
}

@test "every field of both config blocks is documented" {
  doc="$ROOT/docs/configuration.md"
  for f in $(sed -n 's/^\[\([A-Z_]*\)\].*/\1/p' "$TPL" | sort -u); do
    grep -qF "[$f]" "$doc" || { echo "docs/configuration.md does not document [$f]"; return 1; }
  done
}

@test "both task templates point at the configuration doc and list no field" {
  for t in task-root task-step; do
    f="$ROOT/templates/task-md/$t.md"
    grep -qxF '# Optional overrides: any field under "Task defaults" in the toolkit'"'"'s docs/configuration.md,' "$f" \
      || { echo "$t.md: the first pointer line is missing"; return 1; }
    grep -qxF '# written here as [FIELD] = [value] on a line of its own, replaces the project'"'"'s value for this task.' "$f" \
      || { echo "$t.md: the second pointer line is missing"; return 1; }
    # the pointer sits directly under the fixed lines, one block, two lines; the direction fields
    # (conventions/directions.md) are the only commented fields, shown beside the fixed ones
    [ "$(grep -v '^# \[\(DIRECTION\|DEPENDS\)\] = ' "$f" | grep -c '^# [^{]')" -eq 2 ] \
      || { echo "$t.md: more comment lines than the pointer"; return 1; }
    ! grep -E '^# *\[[A-Z_]+\] *=' "$f" | grep -vE '^# \[(DIRECTION|DEPENDS)\] = ' \
      || { echo "$t.md still lists a field above"; return 1; }
    [ "$(grep -cE '^\[[A-Z_]+\] *=' "$f")" -ge 3 ] || { echo "$t.md lost its non-comment fields"; return 1; }
    grep -q '^\[TASK_TYPE\] = ' "$f" || { echo "$t.md lost [TASK_TYPE]"; return 1; }
  done
  grep -q '^\[STATUS\] = ' "$ROOT/templates/task-md/task-step.md" || { echo "task-step.md lost [STATUS]"; return 1; }
}
