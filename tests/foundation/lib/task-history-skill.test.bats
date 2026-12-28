#!/usr/bin/env bats
# changed: sweep skills workflows
# task-history-clean rewrites the history of the owner's task repository. Only the owner starts it, it applies nothing
# before the measured result is confirmed, and it has a text for all that task-history.sh may refuse or stop at.

bats_require_minimum_version 1.5.0
load "$(dirname "$BATS_TEST_FILENAME")/../helpers/task-history"

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SKILL="$ROOT/skills/task-history-clean"
}

value() { awk -v key="## $2" '/^## / { on = ($0 == key); next } on' "$SKILL/locales/$1.md"; }   # <lang> <key>
listed() {   # <module> <name>: the strings of a list or a tuple of scripts/lib, one per line
  python3 -B -c 'import importlib, sys
sys.path.insert(0, sys.argv[1])
print(*getattr(importlib.import_module(sys.argv[2]), sys.argv[3]), sep="\n")' "$ROOT/scripts/lib" "$1" "$2"
}
has_keys() {   # <prefix>, names on stdin: both locales have a text for each, a `-` of the name being a `_` of the key
  local name lang n=0
  while IFS= read -r name; do
    n=$((n + 1))
    for lang in en ru; do
      [ -n "$(value "$lang" "$1${name//-/_}")" ] || { echo "$lang: no $1${name//-/_}"; return 1; }
    done
  done
  [ "$n" -gt 0 ] || { echo "nothing to look for"; return 1; }
}

@test "nothing else in the plugin starts a cleanup" {
  [ -f "$SKILL/SKILL.md" ]
  run grep -rl 'task-history' "$ROOT/skills" "$ROOT/workflows" "$ROOT/workflow-src" "$ROOT/hooks"
  [ "$(grep -v "^$SKILL/" <<<"$output")" = "" ] || { echo "$output"; return 1; }
}

@test "the description names the command and has no phrase that would start it" {
  description="$(sed -n '2,/^---$/p' "$SKILL/SKILL.md")"
  grep -qF '/spine-toolkit:task-history-clean' <<<"$description"
  if grep -qi 'use when' <<<"$description"; then return 1; fi
}

@test "every refusal, reason to keep a file and step of apply has a text in both languages" {
  listed history_prepare CODES | has_keys refuse_
  listed history_apply STEPS | has_keys step_
  # The reasons stand in the header of the script alone.
  sed -n '/^#          kept /,/^#          Chosen are/p' "$ROOT/scripts/task-history.sh" | grep -oE '`[a-z-]+`[;,]' \
    | tr -d '`;,' | has_keys kept_
}

@test "a refusal text shows what the script found, and the shown texts keep the same placeholders" {
  while IFS= read -r code; do
    for lang in en ru; do
      case "$code" in no-git|nothing) continue ;; esac
      value "$lang" "refuse_${code//-/_}" | grep -qF '{text}' || { echo "$lang: $code"; return 1; }
    done
  done < <(listed history_prepare CODES)
  while IFS= read -r key; do
    [ "$(value en "$key" | grep -oE '\{[a-z_]+\}' | sort -u)" = "$(value ru "$key" | grep -oE '\{[a-z_]+\}' | sort -u)" ] \
      || { echo "placeholders differ: $key"; return 1; }
  done < <(sed -n 's/^## //p' "$SKILL/locales/en.md")
}

@test "each key is named in the skill, and each question has as many options in both languages" {
  [ -f "$SKILL/locales/en.md" ]
  while IFS= read -r key; do
    case "$key" in refuse_*|kept_*|step_*) continue ;; esac
    grep -qF "\`$key\`" "$SKILL/SKILL.md" || { echo "no reference: $key"; return 1; }
    case "$key" in *_options)
      [ "$(value en "$key" | grep -o ' | ' | wc -l)" -eq "$(value ru "$key" | grep -o ' | ' | wc -l)" ] || { echo "$key"; return 1; } ;;
    esac
  done < <(sed -n 's/^## //p' "$SKILL/locales/en.md")
}

@test "the skill confirms before it applies, and neither pushes nor stashes" {
  [ -f "$SKILL/SKILL.md" ]
  if grep -nE 'git (push|stash)' "$SKILL/SKILL.md"; then return 1; fi
  asked="$(grep -nF 'auq_confirm' "$SKILL/SKILL.md" | head -1 | cut -d: -f1)"
  applied="$(grep -nF 'task-history.sh apply' "$SKILL/SKILL.md" | head -1 | cut -d: -f1)"
  [ -n "$asked" ] && [ -n "$applied" ] && [ "$asked" -lt "$applied" ] || { echo "asked $asked, applied $applied"; return 1; }
}

@test "the confirmation names what is rewritten, what was pushed, the sizes and the backup" {
  for lang in en ru; do
    for name in changed pushed before after backup_only backup; do
      value "$lang" auq_confirm | grep -qF "{$name}" || { echo "$lang: no {$name}"; return 1; }
    done
  done
}

@test "the commands that take a cleanup back give the old repository again" {
  need_filter_repo
  commands() { value "$1" report_restore | sed -n '/^```/,/^```/p' | grep -v '^```'; }
  [ -n "$(commands en)" ] && [ "$(commands en)" = "$(commands ru)" ]
  prepare_repos linked; fresh_linked
  before="$(git -C "$MADE/backup.git" for-each-ref; cat "$MADE/backup.git/HEAD")"
  applies; [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  changed="$(g -c core.quotepath=off show --name-only --format= HEAD | sort)"; grep -q '/\.gitignore$' <<<"$changed"
  text="$(commands en)"; text="${text//'{top}'/$(printf %q "$WORK")}"; text="${text//'{work}'/$(printf %q "$MADE")}"
  if grep -F '{' <<<"$text"; then return 1; fi
  run bash -e -c "$text"; [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$before" = "$(g for-each-ref; cat "$WORK/.git/HEAD")" ]; g fsck; [ -d "$MADE/after-cleanup.git" ]
  # What the text says of the changes left: the documents and each .gitignore the cleanup committed, and nothing else.
  [ "$(g -c core.quotepath=off diff --name-only | sort)" = "$changed" ]; [ -z "$(g ls-files --others --exclude-standard)" ]
  for lang in en ru; do value "$lang" report_restore | grep -qF '`.gitignore`' || { echo "$lang: .gitignore"; return 1; }; done
}

@test "after a cleanup that has not ended or was not pushed, no text leads back to the old history" {
  for lang in en ru; do
    value "$lang" refuse_unfinished | grep -qF '{command}' || { echo "$lang: no command"; return 1; }
    for key in refuse_unfinished apply_unfinished refuse_remote_ahead; do
      value "$lang" "$key" | grep -qF 'git pull' || { echo "$lang $key: no word on git pull"; return 1; }
    done
    # Before it says when to pull, it says when not to.
    value "$lang" refuse_remote_ahead | head -1 | grep -qF '{script} apply' || { echo "$lang: no way to push"; return 1; }
    if value "$lang" report_done | grep -F '{mentions}'; then return 1; fi
    value "$lang" report_left | grep -qF 'git gc --prune=now' || { echo "$lang: no way to free the space"; return 1; }
  done
}

@test "a cleanup taken back ends there, wherever the skill would run apply again" {
  # After the owner says it has ended, after a killed run, and after the owner says that a stop is settled.
  for lead in '- After `unfinished`' '- Exit 1 or 2 from a run after' '- Exit 3, any other end'; do
    grep -F -- "$lead" "$SKILL/SKILL.md" | grep -qF '**Taken back.**' || { echo "$lead"; return 1; }
  done
  grep -F -- '- **Taken back.**' "$SKILL/SKILL.md" | grep -F '`report_taken_back`' | grep -qF 'Run no `apply` and no `discard`'
}

@test "an earlier work folder is deleted only after the owner's answer" {
  asked="$(grep -nF '`auq_leftover`' "$SKILL/SKILL.md" | head -1)"
  grep -qF 'Only the first option (delete) → `task-history.sh discard <folder>`' <<<"$asked"
  # The back way that apply_unfinished speaks of is shown with it.
  grep -F 'key `apply_unfinished`' "$SKILL/SKILL.md" | grep -qF 'after it key `report_restore`'
  grep -F 'key `report_rerun_failed`' "$SKILL/SKILL.md" | head -2 | grep -qF 'key `report_push_warnings`'
}

@test "the settings say that the size limit does not shrink a history, and what does" {
  section="$(awk '/^### / { on = ($0 == "### [TASK_SIZE]") } on' "$ROOT/docs/configuration.md")"
  grep -qF '/spine-toolkit:task-history-clean' <<<"$section"
  grep -qF 'git-filter-repo' <<<"$section"
}
