#!/usr/bin/env bats
# changed: sweep skills
# The owner's files go to Attachments/: task-new copies them in, the orchestrator does the same at a stop
# of a run, and a secret found in one is reported with its own message.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  NEW="$ROOT/skills/task-new/SKILL.md"
  ORCH="$ROOT/skills/orchestrator/SKILL.md"
}

@test "task-new says how an owner's file is kept" {
  for t in '**Attachments.**' '`Attachments/<name>`' 'copied, never moved' '`-2`' \
    'a source file of the project is not an attachment' '`report_attachment_not_saved`' '`cp -n`'; do
    grep -qF -- "$t" "$NEW" || { echo "missing: $t"; return 1; }
  done
}

@test "task-new looks for the taken name first, checks the copy and tells the owner when it failed" {
  for t in 'Look for the taken name before the copy' 'skips an existing file without a word' \
    'check that the file `Attachments/<name>` exists' '`report_attachment_copy_failed`'; do
    grep -qF -- "$t" "$NEW" || { echo "missing: $t"; return 1; }
  done
  grep -qF '`report_attachment_copy_failed`' "$ORCH" || { echo "the orchestrator does not name the key"; return 1; }
  for l in en ru; do
    for sk in task-new orchestrator; do
      grep -qxF '## report_attachment_copy_failed' "$ROOT/skills/$sk/locales/$l.md" || { echo "$sk $l"; return 1; }
    done
  done
}

@test "task-new names Attachments/ in both processes" {
  [ "$(grep -cF 'Attachments/' "$NEW")" -ge 2 ]
  root="$(sed -n '/^## Process — root task/,/^## Process — step task/p' "$NEW")"
  step="$(sed -n '/^## Process — step task/,/^## Rules/p' "$NEW")"
  grep -qF 'Attachments/' <<<"$root"
  grep -qF 'Attachments/' <<<"$step"
}

@test "the orchestrator copies a file the owner gives and names a secret in one" {
  for t in '**A file the owner gives.**' '`task_docs_attachment_secret`' '`report_attachment_not_saved`'; do
    grep -qF -- "$t" "$ORCH" || { echo "missing: $t"; return 1; }
  done
}

@test "each key is in both locales of its skill" {
  for l in en ru; do
    grep -qxF '## report_attachment_not_saved' "$ROOT/skills/task-new/locales/$l.md" || { echo "task-new $l"; return 1; }
    grep -qxF '## report_attachment_not_saved' "$ROOT/skills/orchestrator/locales/$l.md" || { echo "orchestrator $l"; return 1; }
    grep -qxF '## task_docs_attachment_secret' "$ROOT/skills/orchestrator/locales/$l.md" || { echo "orchestrator $l"; return 1; }
  done
}
