#!/usr/bin/env bats
# A task that waits for another names it in [DEPENDS]. Run before that one is DONE, it runs as if
# nothing waited, and the owner learns of it from the result. These hold the orchestrator to reading
# the field at the task's first run, directions on or off: `manual` asks in confirm_dispatch, `auto`
# stops before anything is recorded, and the dependency itself is never dispatched or offered.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  S="$ROOT/skills/orchestrator/SKILL.md"
  L="$ROOT/skills/orchestrator/locales"
}

# A Russian string as \uXXXX escapes: no Cyrillic outside *.ru.md.
unescape() { python3 -c 'import sys; print(sys.argv[1].encode("ascii").decode("unicode_escape"))' "$1"; }
section() { awk -v h="## $2" '$0==h{f=1;next} f&&/^## /{exit} f' "$1"; }
key() { awk -v h="## $2" '$0==h{f=1;next} f&&/^## /{exit} f' "$L/$1.md"; }
resolution() { section "$S" 'Resolution Algorithm'; }
step16() { resolution | awk '/^1\.6\. /{f=1} f&&/^2\. /{exit} f'; }
step3() { resolution | awk '/^3\. /{f=1} f&&/^4\. /{exit} f'; }
step6() { resolution | awk '/^6\. /{f=1} f&&/^7\. /{exit} f'; }
# One line, every run of whitespace one space: a phrase the tests look for survives a rewrap.
flat() { tr '\n' ' ' | tr -s ' '; }
has() { grep -qF -- "$2" <<<"$1" || { echo "$3 lost: $2"; return 1; }; }

@test "step 1.6 checks [DEPENDS] at the first run" {
  w="$(step16 | flat)"
  [ -n "$w" ] || { echo "no step 1.6 in Resolution Algorithm"; return 1; }
  for f in 'scripts/task-depends.sh' '<task_dir>' 'holds no stage artifact' 'step 6' 'Method A and Method B' \
           'exit 2' 'unmet_deps' '`depends_line_open`' '`depends_line_closed`' '`depends_line_missing`' \
           'in the language the owner writes in' 'directions on or off' 'not its steps' \
           'never dispatches a dependency' 'never offers one as an AUQ option' 'step 1.5'; do
    has "$w" "$f" 'step 1.6' || return 1
  done
}

@test "step 1.6 comes after step 1.5 and before step 2" {
  r="$(resolution)"
  a="$(grep -n '^1\.5\. ' <<<"$r" | cut -d: -f1)"; b="$(grep -n '^1\.6\. ' <<<"$r" | cut -d: -f1)"
  c="$(grep -n '^2\. Resolve TASK_TYPE' <<<"$r" | cut -d: -f1)"
  [ -n "$a" ] && [ -n "$b" ] && [ -n "$c" ] && [ "$a" -lt "$b" ] && [ "$b" -lt "$c" ]
}

@test "auto stops after step 3, manual carries the list to step 6" {
  w="$(step3 | flat)"
  for f in 'unmet_deps' '`auto`' '`dispatch_depends_unmet_stop`' '{command}' 'step-by-step' \
           'dispatch nothing' 'write no Run.json' 'end the turn' 'before step 5.6' '`manual`'; do
    has "$w" "$f" 'step 3' || return 1
  done
  w="$(step6 | flat)"
  for f in '`dispatch_depends_unmet`' 'unmet_deps' 'before the text of key `scale_lite_suggest`'; do
    has "$w" "$f" 'step 6' || return 1
  done
}

@test "the five keys are in both locales with their placeholders" {
  for l in en ru; do
    for spec in 'dispatch_depends_unmet:{task_id} {deps}' 'dispatch_depends_unmet_stop:{task_id} {deps} {command}' \
                'depends_line_open:{ref} {status} {command}' 'depends_line_closed:{ref} {status}' \
                'depends_line_missing:{ref}'; do
      k="$(key "$l" "${spec%%:*}")"
      [ -n "$k" ] || { echo "$l: no key ${spec%%:*}"; return 1; }
      for p in ${spec#*:}; do
        grep -qF -- "$p" <<<"$k" || { echo "$l ${spec%%:*}: lost $p"; return 1; }
      done
    done
  done
  ru="$(for k in dispatch_depends_unmet dispatch_depends_unmet_stop depends_line_open depends_line_closed depends_line_missing; do key ru "$k"; done)"
  for w in '\u043d\u0430\u0431\u0438\u0440\u0430\u043b' '\u043d\u0430\u0431\u0438\u0440\u0430\u043b\u0430'; do
    ! grep -qF "$(unescape "$w")" <<<"$ru" || { echo "ru: gendered text"; return 1; }
  done
}

@test "directions.md says [DEPENDS] holds without directions" {
  w="$(flat <"$ROOT/conventions/directions.md")"
  has "$w" 'task-depends.sh' 'directions.md' || return 1
  has "$w" 'directions on or off; at a task' 'directions.md' || return 1
  grep -q '^| `orchestrator` |' "$ROOT/conventions/directions.md" || { echo "no orchestrator row"; return 1; }
}

@test "step 1.6 checks only the task the owner named, never a step the epic walk dispatches" {
  w="$(step16 | flat)"
  for f in 'an entry of an epic'"'"'s `pending_steps`' 'a push dispatch' 'the epic'"'"'s order'; do
    has "$w" "$f" 'step 1.6' || return 1
  done
}

@test "a command naming profile and mode does not skip the confirmation that carries the dependencies" {
  w="$(step6 | flat)"
  has "$w" 'except when unmet_deps is not empty' 'step 6' || return 1
}

@test "Run.json is not written when the dependency branch of step 3 stops" {
  w="$(section "$S" "The run's own words" | flat)"
  has "$w" 'not when the dependency branch at the end of step 3 stops the run' 'Run.json' || return 1
}
