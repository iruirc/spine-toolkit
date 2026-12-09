#!/usr/bin/env bats
# The text of /setup that checks the declared links and offers to declare the ones the documentation
# registry reads through: "Links." opens step 6b, ahead of the registry question.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SETUP="$ROOT/skills/setup/SKILL.md"
}

# One numbered step of setup's Algorithm block, up to the next numbered step.
algorithm_step() {
  awk -v n="$1" '$0 ~ ("^" n "[.] ") {f=1; print; next} f && /^[0-9]+[a-z]?[.] / {exit} f' "$SETUP"
}

# The body of a locale key, heading excluded.
key_body() { awk -v k="$1" '$0=="## "k{f=1;next} f&&/^## /{exit} f' "$2"; }

@test "every link key is in both locales and named in setup" {
  for key in auq_create_link auq_create_link_options auq_declare_link auq_declare_link_options \
      report_link_broken report_link_declared; do
    for l in en ru; do
      grep -qxF "## $key" "$ROOT/skills/setup/locales/$l.md" || { echo "$l.md has no $key"; return 1; }
    done
    grep -qF "\`$key\`" "$SETUP" || { echo "setup does not name $key"; return 1; }
  done
}

@test "the link questions carry their placeholders and offer two and three answers" {
  for l in en ru; do
    f="$ROOT/skills/setup/locales/$l.md"
    for key in auq_create_link auq_declare_link; do
      for ph in '{path}' '{target}'; do
        key_body "$key" "$f" | grep -qF "$ph" || { echo "$l: $key takes no $ph"; return 1; }
      done
    done
    key_body report_link_broken "$f" | grep -qF '{path}' || { echo "$l: report_link_broken takes no {path}"; return 1; }
    key_body report_link_declared "$f" | grep -qF '{path}' || { echo "$l: report_link_declared takes no {path}"; return 1; }
    [ "$(key_body auq_create_link_options "$f" | grep -v '^$' | awk -F' \\| ' '{print NF}')" = 2 ] \
      || { echo "$l: auq_create_link_options is not two answers"; return 1; }
    [ "$(key_body auq_declare_link_options "$f" | grep -v '^$' | awk -F' \\| ' '{print NF}')" = 3 ] \
      || { echo "$l: auq_declare_link_options is not three answers"; return 1; }
  done
}

@test "the Input of setup answers the declare question for every link" {
  input="$(awk '/^## Input$/{f=1;next} f&&/^## /{exit} f' "$SETUP")"
  grep -qE '^links[[:space:]]+= ignore \| commit \| skip[[:space:]]' <<<"$input" || { echo "no links field"; return 1; }
  grep -qF "skips step 6b's declare questions, one answer for every link" <<<"$input" || { echo "the links field is not described"; return 1; }
}

@test "step 6b opens with Links, through the four commands, ahead of the registry question" {
  step="$(algorithm_step 6b)"
  [ -n "$step" ] || { echo "no step 6b"; return 1; }
  for want in 'Links.' 'links.sh check' 'links.sh link' 'links.sh scan' 'links.sh declare' '`missing-link`' \
      '`auq_create_link`' '`auq_declare_link`' '`report_link_broken`' '`report_link_declared`' '`links = '; do
    grep -qF -- "$want" <<<"$step" || { echo "step 6b lacks $want"; return 1; }
  done
  links_at="$(grep -n 'links.sh check' <<<"$step" | head -1 | cut -d: -f1)"
  scan_at="$(grep -n 'links.sh scan' <<<"$step" | head -1 | cut -d: -f1)"
  registry_at="$(grep -n 'auq_create_docs_map`' <<<"$step" | head -1 | cut -d: -f1)"
  [ "$links_at" -lt "$scan_at" ] || { echo "scan comes before check"; return 1; }
  [ "$scan_at" -lt "$registry_at" ] || { echo "the registry question comes before the links"; return 1; }
}

@test "the declare answers run declare in the order: ignore, commit, none" {
  step="$(algorithm_step 6b)"
  grep -qF 'links.sh declare <project root> <path> ignore' <<<"$step" || { echo "no declare ... ignore"; return 1; }
  grep -qF 'links.sh declare <project root> <path> commit' <<<"$step" || { echo "no declare ... commit"; return 1; }
  ign="$(grep -n 'declare <project root> <path> ignore' <<<"$step" | head -1 | cut -d: -f1)"
  com="$(grep -n 'declare <project root> <path> commit' <<<"$step" | head -1 | cut -d: -f1)"
  [ "$ign" -lt "$com" ] || { echo "commit comes before ignore"; return 1; }
}

@test "the registry question is never asked under a declared link" {
  step="$(algorithm_step 6b)"
  grep -qF 'lies under a declared link' <<<"$step" || { echo "no rule for a registry under a link"; return 1; }
  grep -qF 'never asked' <<<"$step" || { echo "the question is not forbidden"; return 1; }
}

@test "the edge cases say a declared link is mended only after a yes" {
  edge="$(awk '/^## Edge cases$/{f=1;next} f&&/^## /{exit} f' "$SETUP")"
  grep -qF 'The declared links' <<<"$edge" || { echo "no bullet for the declared links"; return 1; }
  grep -qF '`auq_create_link`' <<<"$edge" || { echo "the bullet does not name auq_create_link"; return 1; }
}

@test "a registry under a declared link still gets a status" {
  step="$(algorithm_step 6b)"
  reg="$(awk '/^   Registry[.]/{f=1} f' <<<"$step")"
  under="$(awk '/lies under a declared link/{f=1} f&&/Otherwise:/{exit} f' <<<"$reg")"
  grep -qF '`docs_map_status_already_existed`' <<<"$under" || { echo "no status for an existing registry under a link"; return 1; }
  grep -qF '`docs_map_status_skipped`' <<<"$under" || { echo "no status for a missing registry under a link"; return 1; }
}

@test "not-a-link and wrong-target run links.sh link for the refusal, missing-target does not" {
  step="$(algorithm_step 6b)"
  grep -qE '`not-a-link` or `wrong-target` .*`report_link_broken`' <<<"$step" || { echo "no not-a-link / wrong-target branch"; return 1; }
  branch="$(awk '/`not-a-link` or `wrong-target`/{f=1} f&&/`ok` -> no question/{exit} f' <<<"$step")"
  grep -qF 'links.sh link <project root> <path>' <<<"$branch" || { echo "the refusal is not asked of links.sh link"; return 1; }
  grep -qF 'refused: <reason>' <<<"$branch" || { echo "the refusal text is not put in notes"; return 1; }
  only="$(awk '/^      ↓ `missing-target` → /{f=1;print;next} f&&/^      ↓/{exit} f' <<<"$step")"
  [ -n "$only" ] || { echo "no missing-target branch"; return 1; }
  ! grep -qF 'links.sh link' <<<"$only" || { echo "missing-target runs links.sh link"; return 1; }
}

@test "a refused declare adds no report_link_declared" {
  step="$(algorithm_step 6b)"
  grep -qF '`report_link_declared` is not added' <<<"$step" || { echo "a refusal still reports the declaration"; return 1; }
}

@test "a refused Link line (links.sh check exit 2) skips the registry question and sets the skipped status" {
  step="$(algorithm_step 6b)"
  head="$(awk '/links[.]sh check <project root>/{f=1} f&&/^      ↓ `missing-link`/{exit} f' <<<"$step")"
  grep -qF 'Exit 2' <<<"$head" || { echo "no exit 2 rule"; return 1; }
  grep -qF 'skip the Registry rule' <<<"$head" || { echo "exit 2 does not skip the registry rule"; return 1; }
  grep -qF '`docs_map_status_skipped`' <<<"$head" || { echo "exit 2 sets no skipped status"; return 1; }
  ! grep -qF 'registry question is asked as usual' <<<"$head" || { echo "exit 2 still asks the registry question"; return 1; }
  grep -qF '`auq_create_docs_map`' <<<"$step" || { echo "the registry question is gone"; return 1; }
}
