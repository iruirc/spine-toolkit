#!/usr/bin/env bats
# changed: sweep workflows
# A stage agent searched the whole disk for conventions/i18n.md: the brief named it relative to a
# root the agent was never told. The contract carries the root; the prelude names it once.

load "$(dirname "$BATS_TEST_FILENAME")/../helpers/orchestrator-text"

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
}

@test "the prelude names the core root, the long-run budget and the search roots" {
  for f in "$ROOT"/workflows/profile-*.js; do
    for s in "const CORE = A.plugin_root" \
             'const core = (p) => `${CORE}/${p}`' \
             'const LONG_RUN = { stall: 5, max: 30, ...(A.long_run || {}) }' \
             'Core root: ${CORE} — every conventions/… or scripts/… path named in this brief or in your agent definition is relative to it.' \
             "Long-running commands: follow \${core('conventions/agent-tooling.md')} → Long-running commands, with wait --stall \${60 * LONG_RUN.stall} --max \${60 * LONG_RUN.max} (start takes neither); --log never inside the task folder or a project root — a log a document cites is kept with \${core('scripts/evidence.sh')} keep <log> <evidence dir> --name <name> --match <regex of a result line> --match <regex of an error line>: the raw log goes to raw/, which git never sees, and the document names the scrubbed excerpt beside it." \
             'A screenshot is saved into the folder evidence.sh raw <evidence dir> prints, which git never sees, and kept with evidence.sh keep-image <evidence dir>/raw/<image> <evidence dir> only after you looked at it and saw no credentials, tokens, keys or personal data.' \
             "const ROOTS = Array.isArray(A.roots) ? A.roots.filter((r) => typeof r === 'string' && r.startsWith('/')) : []" \
             "Search roots: \${ROOTS.length ? ROOTS.join(', ') : 'the project root'} and the core root — follow \${core('conventions/agent-tooling.md')} → Finding files: never search from / or ~, and a file in none of them is reported missing, not searched for further."; do
      grep -qF -- "$s" "$f" || { echo "$(basename "$f"): missing: $s"; return 1; }
    done
  done
}

@test "no prompt names a core file relative to a root it does not give" {
  for f in "$ROOT"/workflows/profile-*.js; do
    bare="$(grep -vE '^[[:space:]]*//|description:' "$f" | sed "s/core('conventions\/[a-z0-9-]*\.md')//g" \
            | grep -oE 'conventions/[a-z0-9-]+\.md' || true)"
    [ -z "$bare" ] || { echo "$(basename "$f"): bare reference: $bare"; return 1; }
    if grep -qF '<core root>' "$f"; then echo "$(basename "$f"): names <core root> instead of CORE"; return 1; fi
  done
}

# Runs the script body up to its first stage with a contract that lacks a usable plugin_root.
refusal() {
  node -e '
    const fs = require("fs")
    const body = fs.readFileSync(process.argv[1], "utf8").replace(/^export const meta/m, "const meta")
    const run = new (Object.getPrototypeOf(async function () {}).constructor)("args", "log", body)
    run(JSON.parse(process.argv[2]), () => {}).then((r) => console.log(r && r.reason))
  ' "$1" "$2"
}

@test "without an absolute, expanded plugin_root the script refuses" {
  base='"task_id": "001", "task_dir": "/p/Tasks/ACTIVE/001-x", "tasks_root": "/p/Tasks", "agents": {"developer": "d"}'
  for f in "$ROOT"/workflows/profile-*.js; do
    for root in '' ', "plugin_root": ""' ', "plugin_root": "spine-toolkit"' ', "plugin_root": "${CLAUDE_PLUGIN_ROOT}"'; do
      [ "$(refusal "$f" "{$base$root}")" = no-plugin-root ] || { echo "$(basename "$f"): accepted {$root}"; return 1; }
    done
  done
  for f in "$ROOT"/workflows/profile-*.js; do
    ! grep -qF -e "A.plugin_root || ''" -e "\${CORE ? " "$f" || { echo "$(basename "$f"): still falls back without CORE"; return 1; }
  done
  return 0
}

section() { awk -v h="## $2" '$0==h{f=1;next} f&&/^## /{exit} f' "$1"; }

@test "the orchestrator passes plugin_root to every profile under Method A" {
  S="$ROOT/skills/orchestrator/SKILL.md"
  grep -qF '**`plugin_root` — every profile, Method A.**' "$S" || { echo "plugin_root is still EPIC-only"; return 1; }
  orchestrator_text | grep -qF '**EPIC-only optional field — `epic_dispatch_mode`.**' || { echo "epic_dispatch_mode lost its paragraph"; return 1; }
  if grep -qF 'EPIC-specific, Method A only' "$ROOT/skills/workflow-epic/SKILL.md"; then
    echo "workflow-epic still calls plugin_root EPIC-specific"; return 1
  fi
}

@test "the contract carries long_run for every profile" {
  S="$ROOT/skills/orchestrator/SKILL.md"
  grep -qxF 'long_run={stall: 5, max: 30}' "$S" || { echo "no long_run in the example contract"; return 1; }
  p="$(grep -F '`long_run` — ' "$S")"
  for t in 'resolve-settings.sh json' 'Always filled' 'scripts/long-run.sh' 'in seconds'; do
    grep -qF -- "$t" <<<"$p" || { echo "the long_run paragraph lost: $t"; return 1; }
  done
}

@test "Method B names the core root in a subagent's prompt" {
  s="$(section "$ROOT/conventions/stage-dispatch.md" 'Standing authorization')"
  for t in 'absolute path' '`Core root:`' '`Search roots:`'; do
    grep -qF -- "$t" <<<"$s" || { echo "stage-dispatch lost: $t"; return 1; }
  done
}

# Method B copies this line from the convention, so it must be the one Method A sends.
@test "Method B's long-run line is the one every Method A prompt carries" {
  want="$(section "$ROOT/conventions/stage-dispatch.md" 'Standing authorization' | awk '/^```/{i++;next} i==1' \
          | sed -e 's|{core}|/core|g' -e 's|{stall}|120|' -e 's|{max}|420|')"
  [[ "$want" == 'Long-running commands: '* ]] || { echo "stage-dispatch gives no long-run line: $want"; return 1; }
  agents='{"architect":"a","developer":"d","tester":"t","reviewer":"r","refactorer":"f","validator":"v","security":"—","diagnostics":"g","init":"—"}'
  c="{\"task_id\": \"001\", \"task_dir\": \"/p/Tasks/ACTIVE/001-x\", \"tasks_root\": \"/p/Tasks\", \"plugin_root\": \"/core\", \"lang\": \"en\", \"agents\": $agents, \"stage_scope\": \"single\", \"long_run\": {\"stall\": 2, \"max\": 7}}"
  for p in bug feature refactor test quick research review epic; do
    out="$(node "$ROOT/tests/foundation/helpers/run-profile.js" "$ROOT/workflows/profile-$p.js" "$c" '{}')"
    n="$(node -e 'const o = JSON.parse(require("fs").readFileSync(0, "utf8")); const ps = o.calls.filter((c) => c.prompt).map((c) => c.prompt); console.log(ps.length + " " + ps.filter((x) => !x.includes(process.argv[1])).length)' "$want" <<<"$out")"
    [ "${n% *}" -gt 0 ] || { echo "profile-$p dispatched nothing"; return 1; }
    [ "${n#* }" -eq 0 ] || { echo "profile-$p: ${n#* } prompts lack: $want"; return 1; }
  done
}

@test "the contract carries roots, and agent-tooling bounds every search by them" {
  S="$ROOT/skills/orchestrator/SKILL.md"
  grep -qF 'roots=[/Users/<user>/App' "$S" || { echo "no roots in the example contract"; return 1; }
  p="$(grep -F '`roots` — ' "$S")"
  for t in 'resolve-settings.sh json' '## Paths' 'Absent'; do
    grep -qF -- "$t" <<<"$p" || { echo "the roots paragraph lost: $t"; return 1; }
  done
  s="$(section "$ROOT/conventions/agent-tooling.md" 'Finding files')"
  for t in 'External packages' 'Roots' 'core root' 'base directory' '`/`' '`~`' 'stop'; do
    grep -qF -- "$t" <<<"$s" || { echo "Finding files lost: $t"; return 1; }
  done
}

@test "long-run budgets go to wait, never to start" {
  grep -qF 'with wait --stall {stall} --max {max} (start takes neither);' "$ROOT/conventions/stage-dispatch.md"
  grep -qF 'Pass `--stall` and `--max` to `wait`' "$ROOT/conventions/agent-tooling.md"
}

@test "the convention forbids a log in the task folder and keeps the log a document cites as an excerpt" {
  sec="$(awk '/^## Long-running commands/{f=1; next} f&&/^## /{exit} f' "$ROOT/conventions/agent-tooling.md")"
  for token in 'never inside the task folder' 'a project root' 'mktemp -d' 'sidecars' '`add -A`' \
               'phase-evidence/' 'validation-evidence/' 'exits 2' 'scripts/evidence.sh' '`raw/`' \
               'scrubbed excerpt' '`evidence.sh keep-image <evidence dir>/raw/<image> <evidence dir>` only after you looked at it' \
               'never names the raw copy of a log' 'named by its `raw/` path'; do
    grep -qF -- "$token" <<<"$sec" || { echo "Long-running commands does not say $token"; return 1; }
  done
}

# A screenshot saved into raw/ before raw/.gitignore existed was committed: every text that tells an
# agent where a screenshot goes names the folder evidence.sh raw makes and prints.
names_evidence_raw() {   # <file>
  grep -qF 'evidence.sh raw <evidence dir>' "$1" || { echo "$1 does not name evidence.sh raw"; return 1; }
  ! grep -qF 'A screenshot is saved into raw/ first' "$1" || { echo "$1 keeps the old wording"; return 1; }
  ! grep -qF 'A screenshot is saved into `raw/` first' "$1" || { echo "$1 keeps the old wording"; return 1; }
}

@test "the core texts save a screenshot into the folder evidence.sh raw prints" {
  names_evidence_raw "$ROOT/conventions/agent-tooling.md"
  names_evidence_raw "$ROOT/conventions/stage-dispatch.md"
  names_evidence_raw "$ROOT/workflow-src/prelude.js"
  names_evidence_raw "$ROOT/skills/task-documents/SKILL.md"
}

@test "every brief carries the --log rule" {
  for f in "$ROOT/workflow-src/prelude.js" "$ROOT"/workflows/profile-*.js; do
    grep -qF -- '--log never inside the task folder or a project root' "$f" || { echo "$f lacks the --log rule"; return 1; }
  done
}

@test "the document skills cite the excerpt evidence.sh keeps, taken from TMPDIR without sidecars" {
  grep -qF 'without its sidecars' "$ROOT/skills/task-documents/SKILL.md" \
    || { echo "task-documents does not say the copy has no sidecars"; return 1; }
  grep -qF 'without its sidecars' "$ROOT/skills/phase-verification/SKILL.md" \
    || { echo "phase-verification does not say the copy has no sidecars"; return 1; }
  grep -qF 'A log is cited by the excerpt `<core root>/scripts/evidence.sh keep` writes' "$ROOT/skills/task-documents/SKILL.md" \
    || { echo "task-documents does not cite the excerpt"; return 1; }
  grep -qF 'A document quotes only the excerpt and never names the raw copy of a log' "$ROOT/skills/task-documents/SKILL.md" \
    || { echo "task-documents lets a document quote raw/"; return 1; }
  grep -qF 'A screenshot that was not kept stays in `raw/` and is named by its `raw/` path' "$ROOT/skills/task-documents/SKILL.md" \
    || { echo "task-documents does not say how an unkept screenshot is named"; return 1; }
}
