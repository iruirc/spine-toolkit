#!/usr/bin/env bats
# [QUESTIONS_DIALOG] = buttons | discuss says how the orchestrator asks the owner to decide item by
# item. A window keeps a question and its options short and takes one answer; an owner who wants each
# item explained, its options weighed and a recommendation argued, and the next item only once this
# one is settled, asked for that in chat at every stop. These hold the orchestrator to the discussion
# at the three stops that list items: the open questions, the fix choice, the estimation gate.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  S="$ROOT/skills/orchestrator/SKILL.md"
  L="$ROOT/skills/orchestrator/locales"
}

# A Russian string as \uXXXX escapes: no Cyrillic outside *.ru.md.
unescape() { python3 -c 'import sys; print(sys.argv[1].encode("ascii").decode("unicode_escape"))' "$1"; }
key() { awk -v h="## $2" '$0==h{f=1;next} f&&/^## /{exit} f' "$L/$1.md"; }
# The paragraph that opens with the bold title $1, up to the next blank line.
para() { awk -v t="$1" 'index($0, t)==1{f=1} f&&/^$/{exit} f' "$S"; }
has() { local text="$1"; shift; for t in "$@"; do grep -qF -- "$t" <<<"$text" || { echo "missing: $t"; return 1; }; done; }

@test "the discussion is one paragraph of Gating with its rules" {
  p="$(para '**The discussion (`questions_dialog = discuss`).**')"
  [ -n "$p" ] || { echo "no discussion paragraph"; return 1; }
  has "$p" 'resolve-settings.sh json' 'one item at a time' 'source order' 'in plain words' 'pros and cons' \
    'why' 'any number of turns' 'asked back' 'outcome of the discussion' 'its own' 'no window' \
    'trimmed and compared case-insensitively'
  has "$p" '`discuss_answer_hint`' '`discuss_defer_word`' '`stage_done_dialog_skip_word`' '`stage_done_dialog_cancel_word`'
  gating="$(awk '/^## Gating$/{f=1;next} f&&/^## /{exit} f' "$S")"
  grep -qF '**The discussion (`questions_dialog = discuss`).**' <<<"$gating" || { echo "not in Gating"; return 1; }
}

@test "one stop, one way to answer: under discuss an item is answered by a typed reply" {
  line="$(grep -F '**One stop, one decision, one way to answer.**' "$S")"
  has "$line" '`questions_dialog = discuss`' 'typed reply'
}

@test "the discussion keys are in both locales with their placeholders" {
  for lang in en ru; do
    k="$(key "$lang" discuss_answer_hint)"
    has "$k" '{defer_word}' '{skip_word}' '{cancel_word}' '{extra}'
  done
  [ "$(key en discuss_defer_word | sed '/^$/d')" = defer ]
  [ "$(key ru discuss_defer_word | sed '/^$/d')" = "$(unescape '\u043e\u0442\u043b\u043e\u0436\u0438\u0442\u044c')" ]
}

@test "codex: the messages of the discussion are plain text by design" {
  row="$(grep -F '| `AskUserQuestion` / AUQ' "$ROOT/runtimes/codex-cli.md")"
  sentence="$(grep -oE 'Under `questions_dialog = discuss`[^|]*' <<<"$row")"
  has "$sentence" '**The discussion**' 'plain text by design' 'request_user_input' 'typed reply'
}
