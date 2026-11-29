#!/usr/bin/env bats
# changed: sweep skills conventions templates workflows commands
# Core composes the briefs a platform's agents execute. A tool or framework name
# in one of them is not a slip of prose: it is core telling somebody else's
# validator that two Apple-only MCP tools are mandatory, on an Android project, in
# the word "mandatory". That validator either fails a working feature or ignores
# the word, and the gate means nothing either way.
#
# Both dispatch forms carry the same text, so the stage-parity lint is satisfied
# by the two being wrong together. Vocabulary is the only thing that separates
# them, which is what this file reads.

setup() {
  # BATS_TEST_FILENAME, not BASH_SOURCE[0]: bats sources a preprocessed copy of
  # the test file from a tmp dir, so BASH_SOURCE[0] there resolves to the copy.
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  # One ecosystem's languages, frameworks and tooling.
  VOCAB='\b(swift|swiftui|uikit|appkit|objective-?c|xcode[a-z]*|xcframework|xct[a-z]*|swiftdata|grdb|swinject|rxswift|mainactor|build_sim|test_sim|nimble|viewinspector|snapshottesting|iphone|ipad|cocoapods|carthage|testflight|bgtask)\b|core data'
  # Tooling of *some* ecosystems, not all. Core states the Validation policy; the
  # platform's validator names the tool that carries it out.
  TOOL_VOCAB='mobile[ _-]?mcp'
}

offenders_in() {
  local hits offenders="" f
  for f in "$@"; do
    hits="$(grep -ioE "$VOCAB" "$f" | sort -u | tr '\n' ' ')"
    [ -z "$hits" ] || offenders="$offenders${f#"$ROOT/"}: $hits"$'\n'
  done
  printf '%s' "$offenders"
}

@test "no workflow skill names one ecosystem's tooling" {
  files=("$ROOT"/skills/workflow-*/SKILL.md "$ROOT"/skills/workflow-*/locales/*.md)
  # Seven SKILL.md plus fourteen locale files. Floored at the real count, not at
  # seven: at seven, renaming `locales/` leaves every locale file unscanned and
  # this test still green.
  [ "${#files[@]}" -ge 21 ] || { echo "scanned ${#files[@]} file(s); the glob went vacuous"; return 1; }
  offenders="$(offenders_in "${files[@]}")"
  [ -z "$offenders" ] || { echo "single-ecosystem vocabulary in a workflow skill:"; echo "$offenders"; return 1; }
}

@test "no task skill names one ecosystem's tooling either" {
  # The globs above stop at workflow-*, so nothing read these while a file name
  # carrying one ecosystem's extension sat in task-walkthrough, green, for two
  # commits.
  files=("$ROOT"/skills/task-*/SKILL.md "$ROOT"/skills/task-*/locales/*.md)
  [ "${#files[@]}" -ge 10 ] || { echo "scanned ${#files[@]} file(s); a glob went vacuous"; return 1; }
  offenders="$(offenders_in "${files[@]}")"
  [ -z "$offenders" ] || { echo "single-ecosystem vocabulary in a task skill:"; echo "$offenders"; return 1; }
}

@test "no profile script names one ecosystem's tooling" {
  files=("$ROOT"/workflows/profile-*.js)
  [ "${#files[@]}" -eq 8 ] || { echo "scanned ${#files[@]} script(s), expected 8"; return 1; }
  offenders="$(offenders_in "${files[@]}")"
  [ -z "$offenders" ] || { echo "single-ecosystem vocabulary in a profile script:"; echo "$offenders"; return 1; }
}

@test "the orchestrator names one ecosystem's tooling nowhere either" {
  # It composes the micro-edit branch's instruction, which never reaches a
  # workflow script or a workflow skill and so is outside both checks above.
  offenders="$(offenders_in "$ROOT/skills/orchestrator/SKILL.md" "$ROOT"/skills/orchestrator/references/*.md "$ROOT"/skills/orchestrator/locales/*.md)"
  [ -z "$offenders" ] || { echo "single-ecosystem vocabulary in the orchestrator:"; echo "$offenders"; return 1; }
}

@test "core names no external driving tool anywhere in a brief or a config it writes" {
  # "Anywhere" is the claim, so the list is every surface core writes or ships:
  # the agent manifests, commands, the stub template, the dispatch contract the
  # hook injects, and the conventions a brief points an agent at.
  files=("$ROOT"/workflows/profile-*.js "$ROOT"/skills/*/SKILL.md "$ROOT"/skills/*/references/*.md "$ROOT"/skills/*/locales/*.md \
         "$ROOT"/skills/*/agents/*.yaml "$ROOT"/commands/*.md "$ROOT"/conventions/*.md \
         "$ROOT"/templates/spine-md/*.md "$ROOT"/templates/task-md/*.md \
         "$ROOT"/templates/claude-md-stub/*.md "$ROOT"/hooks/dispatch-contract.md)
  # Floored at the real count: a loose floor lets a whole class go unscanned.
  [ "${#files[@]}" -ge 94 ] || { echo "scanned ${#files[@]} file(s); a glob went vacuous"; return 1; }
  offenders=""
  for f in "${files[@]}"; do
    # setup/SKILL.md names the retired key once, to migrate configs off it.
    if [ "$f" = "$ROOT/skills/setup/SKILL.md" ]; then
      # The migration paragraph names the retired key on exactly two lines; a
      # third means the exception has drifted and must be re-read, not widened.
      n="$(grep -ciF 'mobile_mcp' "$f")"
      [ "$n" -eq 2 ] || { echo "setup/SKILL.md names the retired key on $n line(s), expected 2"; return 1; }
      hits="$(grep -viF 'mobile_mcp' "$f" | grep -ioE "$TOOL_VOCAB" | sort -u | tr '\n' ' ')"
    else
      hits="$(grep -ioE "$TOOL_VOCAB" "$f" | sort -u | tr '\n' ' ')"
    fi
    [ -z "$hits" ] || offenders="$offenders${f#"$ROOT/"}: $hits"$'\n'
  done
  [ -z "$offenders" ] || { echo "core names an ecosystem-specific tool:"; echo "$offenders"; return 1; }
}

@test "no skill's agent manifest names one ecosystem" {
  # These ship a skill's display name and prompt. No guard read them until an
  # ecosystem name survived a rename here, in a plugin that must know none.
  files=("$ROOT"/skills/*/agents/*.yaml)
  [ "${#files[@]}" -ge 15 ] || { echo "scanned ${#files[@]} file(s); the glob went vacuous"; return 1; }
  offenders="$(offenders_in "${files[@]}")"
  [ -z "$offenders" ] || { echo "single-ecosystem vocabulary in an agent manifest:"; echo "$offenders"; return 1; }
}

@test "the phase-verification skill names one ecosystem's tooling nowhere" {
  # Its rungs reach every platform's planner verbatim; a build tool named here is
  # one ecosystem's command handed to all of them.
  f="$ROOT/skills/phase-verification/SKILL.md"
  [ -f "$f" ] || { echo "no $f — the scan would run over nothing"; return 1; }
  offenders="$(offenders_in "$f")"
  [ -z "$offenders" ] || { echo "single-ecosystem vocabulary in phase-verification:"; echo "$offenders"; return 1; }
}

@test "the task-documents skill names one ecosystem's tooling nowhere" {
  # Its worked example is the model every platform's writer copies from.
  f="$ROOT/skills/task-documents/SKILL.md"
  [ -f "$f" ] || { echo "no $f — the scan would run over nothing"; return 1; }
  offenders="$(offenders_in "$f")"
  [ -z "$offenders" ] || { echo "single-ecosystem vocabulary in task-documents:"; echo "$offenders"; return 1; }
}

@test "the artifact-reader skill names one ecosystem's tooling nowhere" {
  # Its examples are the model every platform's writer copies from.
  f="$ROOT/skills/artifact-reader/SKILL.md"
  [ -f "$f" ] || { echo "no $f — the scan would run over nothing"; return 1; }
  offenders="$(offenders_in "$f")"
  [ -z "$offenders" ] || { echo "single-ecosystem vocabulary in artifact-reader:"; echo "$offenders"; return 1; }
}

@test "the security-lens skill names one ecosystem's tooling nowhere" {
  # Its perimeter and its questions reach every platform's security agent verbatim.
  f="$ROOT/skills/security-lens/SKILL.md"
  [ -f "$f" ] || { echo "no $f — the scan would run over nothing"; return 1; }
  offenders="$(offenders_in "$f")"
  [ -z "$offenders" ] || { echo "single-ecosystem vocabulary in security-lens:"; echo "$offenders"; return 1; }
}
