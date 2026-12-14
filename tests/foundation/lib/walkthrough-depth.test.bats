#!/usr/bin/env bats
# The artifact is declared to be for someone who was not on the task, and was
# written for the author instead. What holds the difference is not a length
# ceiling but two things a grep can see: a named reader, and a value vocabulary
# with more than "yes" in it.

load "$(dirname "$BATS_TEST_FILENAME")/../helpers/config-doc"

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SKILL="$ROOT/skills/task-walkthrough/SKILL.md"
}

# The body of one `##`/`###` subsection of the skill, by its exact heading line. Headings inside a
# fenced example do not end it: the examples are full of them.
sub_of() {
  awk -v h="$1" '/^```/ { fence = !fence } !fence && $0 == h { f = 1; next } !fence && f && /^###? / { f = 0 } f' "$SKILL"
}

@test "the switch offers all three values" {
  sw="$(awk '/^## The switch$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  for v in '`brief`' '`deep`' '`off`'; do
    grep -qF "$v" <<<"$sw" || { echo "## The switch does not offer $v"; return 1; }
  done
}

@test "the switch names deep as the default and reads on as deep" {
  sw="$(awk '/^## The switch$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  grep -qF "the project config's \`[WALKTHROUGH]\` → \`deep\`" <<<"$sw" \
    || { echo "the chain does not end at deep"; return 1; }
  grep -qF '`on` is the pre-depth value and resolves to `deep`' <<<"$sw" \
    || { echo "the pre-depth value is not resolved, or is named in a second vocabulary"; return 1; }
  grep -qF 'a project that wanted the old shape says `brief`' <<<"$sw" \
    || { echo "the notice does not tell an owner how to get the old shape back"; return 1; }
  # The writing agent is handed a depth, never the raw value, so it cannot know a
  # substitution happened; the skill must not ask it to say one did.
  grep -qF 'announced by the orchestrator, which is the only component that sees the raw value' <<<"$sw" \
    || { echo "the skill does not say who announces the substitution"; return 1; }
}

@test "the skill names its reader before it names any budget" {
  grep -q '^## Reader$' "$SKILL" || { echo "no ## Reader section"; return 1; }
  reader="$(awk '/^## Reader$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  grep -q 'did not write this code and was not on this task' <<<"$reader" \
    || { echo "## Reader does not name the reader"; return 1; }
  reader_at="$(grep -n '^## Reader$' "$SKILL" | head -1 | cut -d: -f1)"
  budgets_at="$(grep -n '^## Structure$' "$SKILL" | head -1 | cut -d: -f1)"
  [ -n "$reader_at" ] || { echo "no ## Reader heading to locate"; return 1; }
  [ -n "$budgets_at" ] || { echo "no ## Structure heading to locate; it was renamed"; return 1; }
  [ "$reader_at" -lt "$budgets_at" ] \
    || { echo "the reader is named after the budgets that are supposed to derive from it"; return 1; }
}

@test "a budget bounds scope and is forbidden from bounding comprehension" {
  grep -q '^## Style$' "$SKILL" || { echo "no ## Style section"; return 1; }
  grep -qF 'bound **scope**, not comprehension' "$SKILL" \
    || { echo "the budget note does not say what it bounds"; return 1; }
  grep -qF '**Telegraphic compression.**' "$SKILL" \
    || { echo "the anti-pattern that produced the problem is not listed"; return 1; }
}

@test "the depth table still carries both columns and the sections brief drops" {
  # This table is the axis. Without it the two depths are the same document.
  grep -qF '| Section | Content | `brief` | `deep` |' "$SKILL" \
    || { echo "the ## Structure table lost its header row, or one of its depth columns"; return 1; }
  grep -qE '^\| header \|.*\| the four parts above \| the four parts above \|$' "$SKILL" \
    || { echo "the header row no longer names its contents at both depths"; return 1; }
  for s in '`## Glossary`' '`## Commit order`' '`## Out of scope`'; do
    # `|| true`: a bare failing grep inside $() aborts the test before the echo.
    row="$(grep -F "| $s |" "$SKILL" || true)"
    grep -qF '| absent |' <<<"$row" \
      || { echo "the table no longer marks $s absent at brief"; return 1; }
  done
}

@test "the three moves at a ceiling are ranked, and ranked in that order" {
  grep -qF 'the three moves are ranked, and the order is what decides' "$SKILL" \
    || { echo "the moves are listed but nothing says the order decides"; return 1; }
  grep -qF '1. **Never compress.**' "$SKILL" \
    || { echo "the highest-ranked move is gone: compression is what this branch exists to stop"; return 1; }
  grep -qF '2. **Go over rather than drop.**' "$SKILL" \
    || { echo "nothing says the ceiling yields before a claim does"; return 1; }
  grep -qF '3. **Consistently far over means the scope is wrong.**' "$SKILL" \
    || { echo "nothing says a section far over should shed claims, not sentences"; return 1; }
}

@test "the deep form carries the two sections it exists for" {
  grep -q '^### `## Glossary` (`deep`)$' "$SKILL" || { echo "no glossary section"; return 1; }
  grep -q '^### `## Commit order` (`deep`)$' "$SKILL" || { echo "no commit-order section"; return 1; }
  grep -q '^### `## Commits` — `deep`$' "$SKILL" || { echo "no deep commit form"; return 1; }
  grep -q '^### `## Commits` — `brief`$' "$SKILL" || { echo "no brief commit form"; return 1; }
}

@test "the commit sub-headings are a menu and say so" {
  grep -qF 'menu, not a checklist' "$SKILL" \
    || { echo "nothing stops a rename commit from carrying five empty headings"; return 1; }
  grep -qF '**Deep by reflex.**' "$SKILL" \
    || { echo "the anti-pattern for a filled-out empty section is missing"; return 1; }
}

@test "the coverage anchor keeps the shape docs-route parses" {
  grep -qxF '[COVERS] = <first-sha>..<last-sha>' "$SKILL" \
    || { echo "the anchor's byte-for-byte form moved"; return 1; }
  grep -q 'docs-route.sh' "$SKILL" \
    || { echo "the skill does not say who parses the anchor"; return 1; }
}

@test "the resolution chain is pinned link by link, not just at its tail" {
  sw="$(awk '/^## The switch$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  grep -qF '`[WALKTHROUGH] = [brief|deep|off]` in `Task.md`' <<<"$sw" \
    || { echo "the first link of the chain is not pinned"; return 1; }
  grep -qF '`off` when the run'"'"'s `scale` is `lite`' <<<"$sw" \
    || { echo "the lite step of the chain is not pinned"; return 1; }
}

@test "every section name later tasks cite exists under its exact spelling" {
  grep -q '^### `## Out of scope` (`deep`)$' "$SKILL" \
    || { echo "no out-of-scope section"; return 1; }
  while IFS= read -r h; do
    grep -qF "$h" "$SKILL" || { echo "sub-heading missing or renamed: $h"; return 1; }
  done <<'NAMES'
#### In the code
#### What failure this is written against
#### How it is closed
#### Why <X> and not <Y>
#### What is deliberately absent
NAMES
}

@test "the section that holds those headings in English is still there" {
  # Deleted once on this branch with the whole suite green. Later tasks cite the
  # headings verbatim, and a translated one breaks the citation.
  grep -q '^## Localization$' "$SKILL" \
    || { echo "## Localization is gone; nothing keeps the structure untranslated"; return 1; }
  lang="$(awk '/^## Localization$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  grep -qF "Prose in the project's language, structure in English" <<<"$lang" \
    || { echo "## Localization no longer states the split it exists for"; return 1; }
}

@test "the config template ships the deep default beside all three values" {
  T="$ROOT/templates/spine-md/en.md"
  grep -qE '^\[WALKTHROUGH\] = \[deep\] +# brief \| deep \| off$' "$T" \
    || { echo "the template does not ship deep beside the three values"; return 1; }
}

@test "the depth guidance explains all three values and what becomes of on" {
  # The guidance left the template when the settings became one-line fields; the reference page is
  # where it lands, and these assertions go live with it.
  doc="$ROOT/docs/configuration.md"
  # anchored: the migration sentence names every value too, and would satisfy a bare token
  for v in '^`deep` — ' '^`brief` — ' '^`off` — '; do
    grep -q "$v" "$doc" || { echo "the guidance does not enumerate $v"; return 1; }
  done
  grep -qF '`on` is the pre-depth value and is read as `deep`' "$doc" \
    || { echo "the guidance does not say what happens to on"; return 1; }
  grep -qF '`[WALKTHROUGH] = [brief|deep|off]`' "$doc" \
    || { echo "the override spelling drifted from task-md and task-new"; return 1; }
  # The slice runs from the `deep` line to the next line opening with a backtick, so each value's
  # description must start its own line at column 0 — a bullet or a re-wrap breaks it.
  para="$(awk '
    index($0, "`deep` — ") == 1 { f = 1 }
    f && substr($0, 1, 1) == "`" && index($0, "`deep` — ") != 1 { exit }
    f { print }' "$doc")"
  grep -qF 'it is the default' <<<"$para" \
    || { echo "the shipped value deep is not the one the guidance calls the default"; return 1; }
}

@test "the doc lets a task override WALKTHROUGH, with the three values" {
  config_doc_offers WALKTHROUGH || { echo "no overridable [WALKTHROUGH] in the doc"; return 1; }
  config_doc_section WALKTHROUGH | grep -qF '`[WALKTHROUGH] = [brief|deep|off]`' \
    || { echo "the override spelling is missing from the [WALKTHROUGH] section"; return 1; }
}

@test "task-new tells the author when brief is the right choice" {
  N="$ROOT/skills/task-new/SKILL.md"
  grep -qF '`[WALKTHROUGH] = [<brief|deep|off>]`' "$N" \
    || { echo "task-new still documents a two-value axis"; return 1; }
  grep -qF 'readers already know the area' "$N" \
    || { echo "task-new does not say when to pick brief"; return 1; }
}

@test "the walkthrough chain spells the lite step in the canonical position" {
  # Used to be five copies, one per workflow-*/SKILL.md (epic named no `scale` step at all, the
  # four siblings named it last). The settings-resolver task consolidated the governance sentence
  # to a contract pointer in every one of them, so the chain — and its precedence, lite gate
  # before project config — is pinned once, here, instead.
  C="$ROOT/conventions/task-settings.md"
  grep -qF 'Task.md [WALKTHROUGH]  →  off when scale resolved to lite  →  the project config [WALKTHROUGH]  →  deep' "$C" \
    || { echo "the chain omits the lite step or orders it wrong"; return 1; }
}

@test "the walkthrough chain ends at the new default" {
  C="$ROOT/conventions/task-settings.md"
  grep -qF 'the project config [WALKTHROUGH]  →  deep' "$C" \
    || { echo "task-settings.md still defaults to the pre-depth value"; return 1; }
}

@test "the scale convention's worked example uses a value that still exists" {
  C="$ROOT/conventions/task-scale.md"
  grep -qF '`[WALKTHROUGH] = [deep]` in `Task.md` writes `Walkthrough.md` on a `lite` run' "$C" \
    || { echo "the worked example still sets a value the axis no longer has"; return 1; }
  ! grep -qF '[WALKTHROUGH] = [on]' "$C" \
    || { echo "the pre-depth value survives in the convention"; return 1; }
}

@test "the per-unit budget note describes both depths" {
  C="$ROOT/conventions/task-scale.md"
  grep -qF 'a section per commit at `deep` and a bullet at `brief`' "$C" \
    || { echo "the budget note still describes one shape"; return 1; }
}

@test "the file opens with what changed, at both depths, before the glossary" {
  row="$(grep -F '| `## What changed` |' "$SKILL" || true)"
  [ -n "$row" ] || { echo "the ## Structure table has no What changed row"; return 1; }
  ! grep -qF '| absent |' <<<"$row" || { echo "What changed is absent at one depth"; return 1; }
  wc_at="$(grep -nF '| `## What changed` |' "$SKILL" | head -1 | cut -d: -f1)"
  gl_at="$(grep -nF '| `## Glossary` |' "$SKILL" | head -1 | cut -d: -f1)"
  [ "$wc_at" -lt "$gl_at" ] || { echo "What changed is listed after the glossary it must not need"; return 1; }
  grep -q '^### `## What changed`$' "$SKILL" || { echo "no subsection for What changed"; return 1; }
  for label in '**Before:**' '**After:**' '**Commits:**' '**Behaviour:** unchanged' '**Steps:**'; do
    grep -qF "$label" "$SKILL" || { echo "What changed does not show $label"; return 1; }
  done
  grep -qF 'one and the same concrete case' "$SKILL" || { echo "nothing ties before and after to one case"; return 1; }
}

@test "the header is named by its contents, and bookkeeping is kept out of it" {
  grep -qF '| Repository | Range | Commits | ± lines |' "$SKILL" || { echo "no perimeter table"; return 1; }
  grep -qF '**Bookkeeping in the header.**' "$SKILL" || { echo "no anti-pattern for a header full of bookkeeping"; return 1; }
  ! grep -qF '≤ 10 lines' "$SKILL" || { echo "the header still carries a line count"; return 1; }
}

@test "a commit names the change it serves, and bookkeeping commits collapse into one list" {
  grep -qF '**Changes:**' "$SKILL" || { echo "a commit does not say which change it serves"; return 1; }
  grep -q '^### Bookkeeping commits$' "$SKILL" || { echo "no rule for bookkeeping commits"; return 1; }
  grep -qxF '### Bookkeeping' "$SKILL" || { echo "the closing list of bookkeeping commits is not shown"; return 1; }
}

@test "deep's explanatory sections are bounded by scope, not by a line count" {
  summary="$(grep -F '| `## Summary` |' "$SKILL" || true)"
  ! grep -qF '≤ 12' <<<"$summary" || { echo "Summary at deep still carries a line count"; return 1; }
  ! grep -qF '≤ 12 lines each' "$SKILL" || { echo "commit sub-headings still carry a line count"; return 1; }
  grep -qF 'is bounded by its scope alone' "$SKILL" || { echo "nothing says what bounds a section with no number"; return 1; }
}

@test "an identifier is a reference, never the subject" {
  st="$(awk '/^## Style$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  grep -qF '**An identifier is a reference, never the subject.**' <<<"$st" || { echo "## Style has no rule for identifiers"; return 1; }
  grep -qF '**An identifier as the subject.**' "$SKILL" || { echo "no anti-pattern for an identifier as the subject"; return 1; }
}

@test "the check has a section of its own, and the writer never runs it" {
  grep -q '^## Check$' "$SKILL" || { echo "no ## Check section"; return 1; }
  ck="$(awk '/^## Check$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  for token in '`walkthrough_check`' '`[WALKTHROUGH_CHECK]`' 'The writer never checks its own file' \
               'reads `Walkthrough.md` and nothing else' '`retelling`' '`unclear`' '**Revision.**' \
               '**At `on`, at most two rounds.**' '**At `once`, one read and one revision.**' 'append-only rule does not apply'; do
    grep -qF "$token" <<<"$ck" || { echo "## Check does not say $token"; return 1; }
  done
}

@test "the check names what counts as unclear, and a second round only above three places" {
  ck="$(awk '/^## Check$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  for token in 'a sentence it had to read twice' 'a term used without a definition' \
               'an identifier as the subject of a sentence' 'a commit without its reason or its verification' \
               'outside `#### In the code`' 'name the file and the entry point' 'no schema in its `#### In the code`' \
               'the first read listed three places or fewer' 'is not checked again' \
               'the first read listed more than three places' 'never a third'; do
    grep -qF "$token" <<<"$ck" || { echo "## Check does not say $token"; return 1; }
  done
  ! grep -qF '**One round.**' "$SKILL" || { echo "the single-round rule is still stated"; return 1; }
}

@test "the writer reads the whole task and its research, and lists the concepts first" {
  inp="$(awk '/^## Inputs$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  for token in '`Task.md` as a whole' '`Research.md`' '3 to 8 concepts' '`## Glossary`'; do
    grep -qF -- "$token" <<<"$inp" || { echo "## Inputs does not name $token"; return 1; }
  done
}

@test "the skeleton opens with a how-to-read block and a three-row table per change" {
  grep -qF '> **How to read.**' "$SKILL" || { echo "no how-to-read block"; return 1; }
  wc="$(sub_of '### `## What changed`')"
  for row in '| **Before:** |' '| **After:** |' '| **Commits:** |'; do
    grep -qF -- "$row" <<<"$wc" || { echo "## What changed does not show the row $row"; return 1; }
  done
}

@test "the glossary covers the basics the reader needs and may open with a sketch" {
  gl="$(sub_of '### `## Glossary` (`deep`)')"
  grep -qF 'even if it is not new to the code' <<<"$gl" || { echo "the glossary still admits only new terms"; return 1; }
  grep -qF 'ASCII' <<<"$gl" || { echo "the glossary does not allow an ASCII sketch"; return 1; }
}

@test "the deep summary has three bold leads, not headings" {
  sm="$(sub_of '### `## Summary`')"
  [ -n "$sm" ] || { echo "no subsection for ## Summary"; return 1; }
  for lead in '**Why.**' '**What was done.**' '**Main decisions.**'; do
    grep -qF -- "$lead" <<<"$sm" || { echo "## Summary does not show the lead $lead"; return 1; }
  done
  ! grep -qE '^#{3,} (Why|What was done|Main decisions)\.?$' "$SKILL" || { echo "a summary lead became a heading"; return 1; }
}

@test "summary stands above the glossary in the structure table" {
  sm_at="$(grep -nF '| `## Summary` |' "$SKILL" | head -1 | cut -d: -f1)"
  gl_at="$(grep -nF '| `## Glossary` |' "$SKILL" | head -1 | cut -d: -f1)"
  [ -n "$sm_at" ] && [ -n "$gl_at" ] && [ "$sm_at" -lt "$gl_at" ] \
    || { echo "the Summary row ($sm_at) is not above the Glossary row ($gl_at)"; return 1; }
  gl="$(sub_of '### `## Glossary` (`deep`)')"
  grep -qF 'after `## Summary`' <<<"$gl" || { echo "the glossary subsection does not say it follows ## Summary"; return 1; }
}

@test "the top layer is readable without the glossary" {
  wc="$(sub_of '### `## What changed`')"
  grep -qF 'no word that has a `## Glossary` entry' <<<"$wc" \
    || { echo "## What changed does not keep glossary words out"; return 1; }
  sm="$(sub_of '### `## Summary`')"
  grep -qF 'explained where it first appears' <<<"$sm" || { echo "## Summary does not explain concepts in place"; return 1; }
  grep -qF 'never by the glossary' <<<"$sm" || { echo "## Summary may still lean on the glossary"; return 1; }
}

@test "the glossary holds only what the reader does not know knowing the product" {
  gl="$(sub_of '### `## Glossary` (`deep`)')"
  grep -qF 'Product words' <<<"$gl" || { echo "the glossary does not name product words"; return 1; }
  grep -qF 'get no entry' <<<"$gl" || { echo "the glossary does not keep product words out"; return 1; }
}

@test "refreshing repairs the three new lines" {
  refresh="$(awk '/^## Refreshing$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  for token in 'glossary term in ## What changed' '## Glossary above ## Summary' 'calque'; do
    grep -qF -- "$token" <<<"$refresh" || { echo "## Refreshing does not repair $token"; return 1; }
  done
}

@test "the commit order is a table, with a graph above four commits" {
  co="$(sub_of '### `## Commit order` (`deep`)')"
  grep -qF '| Commit | Needs | Why here |' <<<"$co" || { echo "## Commit order shows no table"; return 1; }
  grep -qF 'more than four commits' <<<"$co" || { echo "## Commit order does not say when the graph is drawn"; return 1; }
}

@test "a deep commit always says what it did and how it was verified" {
  dc="$(sub_of '### `## Commits` — `deep`')"
  for token in '**In short:**' '**How verified:**' 'Always present' 'a commit with no logic gets only `**In short:**`'; do
    grep -qF -- "$token" <<<"$dc" || { echo "the deep commit frame does not say $token"; return 1; }
  done
}

@test "the frame puts In the code between How it is closed and How verified, and What appeared is gone" {
  dc="$(sub_of '### `## Commits` — `deep`')"
  rows="$(grep -E '^\| (`#### How it is closed`|`#### In the code`|`\*\*How verified:\*\*`) \|' <<<"$dc" | cut -d'|' -f2 | tr -d ' ')"
  [ "$rows" = '`####Howitisclosed`
`####Inthecode`
`**Howverified:**`' ] || { echo "frame rows out of order: $rows"; return 1; }
  ! grep -qF 'What appeared' <<<"$dc" || { echo "the deep frame still names What appeared"; return 1; }
  # Only ## Refreshing names it: the repair that folds an old file's sub-heading into In the code.
  outside="$(awk '/^```/ { fence = !fence } !fence && /^## / { r = ($0 == "## Refreshing") } !r && /What appeared/' "$SKILL")"
  [ -z "$outside" ] || { echo "the skill names What appeared outside ## Refreshing: $outside"; return 1; }
  refresh="$(awk '/^## Refreshing$/ { f = 1; next } /^## / { f = 0 } f' "$SKILL")"
  grep -qF 'a retired `#### What appeared`' <<<"$refresh" \
    || { echo "## Refreshing does not say how a retired What appeared is repaired"; return 1; }
}

@test "the skill says what In the code holds, that it has no line limit, and when it needs a schema" {
  dc="$(sub_of '### `## Commits` — `deep`')"
  for token in 'the entry point' 'call chains' 'each with its role' 'each with its reason' 'the algorithm' \
               'no line limit' 'at least one schema' 'Before / after' 'A state machine' 'The order of steps' \
               'Data flowing' 'A worked example' 'An illustration'; do
    grep -qF -- "$token" <<<"$dc" || { echo "In the code does not say $token"; return 1; }
  done
}

@test "the skill's own model of a deep section shows In the code, and no text counts three menu items" {
  dc="$(sub_of '### `## Commits` — `deep`')"
  model="$(awk '/^```markdown$/ { f = 1; next } /^```$/ { f = 0 } f' <<<"$dc")"
  grep -qx '#### In the code' <<<"$model" || { echo "the in-skill model of a section has no In the code"; return 1; }
  ! grep -qF 'three menu' "$SKILL" || { echo "the skill still counts three menu sub-headings"; return 1; }
  row="$(grep -F '| `deep` |' "$SKILL" | head -1)"
  grep -qF 'how the code does it' <<<"$row" || { echo "the depth table does not name In the code"; return 1; }
  ck="$(awk '/^## Check$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  grep -qF 'a `#### In the code` that does not name the file and the entry point' <<<"$ck" \
    || { echo "## Check does not plainly ask for the file and the entry point"; return 1; }
}

@test "every In the code of the examples names a file" {
  for lang in en ru; do
    ex="$ROOT/skills/task-walkthrough/examples/deep.$lang.md"
    n="$(awk '/^#### In the code$/ { f = 1; c++; next } /^#{2,4} |^\*\*How verified:\*\*/ { f = 0 } f && /`[^`]*\/[^`]*`/ { s[c] = 1 } END { k = 0; for (i in s) k++; print c - k }' "$ex")"
    [ "$n" -eq 0 ] || { echo "deep.$lang.md: $n In the code without a file path"; return 1; }
  done
}

@test "In the code has its own style rule and its own repair" {
  st="$(awk '/^## Style$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  grep -qF 'Inside `#### In the code`' <<<"$st" || { echo "## Style has no rule for In the code"; return 1; }
  grep -qF 'missing #### In the code' <<<"$st" || { echo "## Style does not name the lint line"; return 1; }
  grep -qF '`**How verified:**` after it is not part of it' <<<"$st" || { echo "## Style does not end In the code at How verified"; return 1; }
  refresh="$(awk '/^## Refreshing$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  grep -qF 'gains `#### In the code`' <<<"$refresh" || { echo "## Refreshing does not repair a missing In the code"; return 1; }
}

@test "tables and sketches are outside the diagram limit, and a sequence diagram is encouraged" {
  hw="$(sub_of '### `## How it works`')"
  grep -qF 'Tables and ASCII sketches do not count against the two diagrams' <<<"$hw" \
    || { echo "## How it works counts tables as diagrams"; return 1; }
  grep -qF 'is encouraged' <<<"$hw" || { echo "## How it works does not encourage a sequence diagram"; return 1; }
}

@test "a refresh repairs the style class" {
  refresh="$(awk '/^## Refreshing$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  grep -qF '`style` — ' <<<"$refresh" || { echo "## Refreshing does not repair class style"; return 1; }
}

@test "the English structure list carries the new labels" {
  lang="$(awk '/^## Localization$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  for token in '`**In short:**`' '`**How verified:**`' '`> **How to read.**`' '`**Why.**`' \
               '`**What was done.**`' '`**Main decisions.**`'; do
    grep -qF -- "$token" <<<"$lang" || { echo "## Localization does not keep $token in English"; return 1; }
  done
}

@test "the English structure list names the new sections and labels" {
  lang="$(awk '/^## Localization$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  for token in '`## What changed`' '`### Bookkeeping`' '`**Changes:**`'; do
    grep -qF "$token" <<<"$lang" || { echo "## Localization does not keep $token in English"; return 1; }
  done
}

@test "the check's field is offered and documented wherever a setting is" {
  T="$ROOT/templates/spine-md/en.md"
  grep -qE '^\[WALKTHROUGH_CHECK\] = \[auto\] +# auto \| on \| once \| gist \| off$' "$T" \
    || { echo "the config template does not ship auto beside the four values"; return 1; }
  config_doc_offers WALKTHROUGH_CHECK || { echo "the doc does not let a task override the field"; return 1; }
  D="$ROOT/docs/configuration.md"
  grep -qxF '### [WALKTHROUGH_CHECK]' "$D" || { echo "docs/configuration.md has no section for the field"; return 1; }
  grep -qF '`[WALKTHROUGH_CHECK] = [auto|on|once|gist|off]`' "$D" || { echo "the override spelling is missing"; return 1; }
  grep -qF '`[WALKTHROUGH_CHECK] = [<auto|on|once|gist|off>]`' "$ROOT/skills/task-new/SKILL.md" \
    || { echo "task-new does not offer the field"; return 1; }
  grep -qF '| `walkthrough_check` | `[WALKTHROUGH_CHECK]` | `[WALKTHROUGH_CHECK]` | `auto` `on` `once` `gist` `off` |' \
    "$ROOT/conventions/task-settings.md" || { echo "task-settings.md has no row for the field"; return 1; }
}

@test "the depth guidance says what changed opens both depths" {
  doc="$ROOT/docs/configuration.md"
  grep -q '^`deep` — what changed' "$doc" || { echo "deep does not open with what changed"; return 1; }
  grep -q '^`brief` — what changed' "$doc" || { echo "brief does not open with what changed"; return 1; }
}

@test "a refresh drops the commits history no longer holds, and says so as history" {
  refresh="$(awk '/^## Refreshing$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  for token in 'scripts/lint-walkthrough.sh' 'is removed' '`history`' 'starts or ends on it' 'exits 2' 'returned, not forced'; do
    grep -qF -- "$token" <<<"$refresh" || { echo "## Refreshing does not name $token"; return 1; }
  done
  grep -qF '`history` (commits the task made are no longer in its history)' "$SKILL" \
    || { echo "the trigger vocabulary does not carry history"; return 1; }
  grep -qF 'and when a commit is gone from history' "$SKILL" \
    || { echo "the rewrite anti-pattern does not name its second exception"; return 1; }
}

@test "a refresh repairs every class the lint names, and deep is one commit per section" {
  refresh="$(awk '/^## Refreshing$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  for token in 'A line of class `unreachable`' '`section`' '`missing`' '`heading`' '`count`' '`repository`' 'a missing commit is appended'; do
    grep -qF -- "$token" <<<"$refresh" || { echo "## Refreshing does not name $token"; return 1; }
  done
  grep -qF 'never one per phase: a heading names exactly one commit, with its repository' "$SKILL" \
    || { echo "deep does not forbid a section per phase"; return 1; }
  desc="$(grep -m1 '^description:' "$SKILL")"
  grep -qF "Use after Done's own commits — and at the end of an implementing stage (Execute / Fix / Refactor / Write) only under \`[WALKTHROUGH_WHEN]\` = \`stage\`" <<<"$desc" \
    || { echo "the description does not lead with Done, or places the refresh before Done's commits"; return 1; }
  grep -qF "Governed by \`[WALKTHROUGH]\`, \`[WALKTHROUGH_WHEN]\` and \`[WALKTHROUGH_CHECK]\`" <<<"$desc" \
    || { echo "the description does not name [WALKTHROUGH_WHEN]"; return 1; }
  when="$(awk '/^## When to use$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  grep -qF 'Done itself never edits this file' <<<"$when" || { echo "## When to use does not keep Done out of the file"; return 1; }
}

@test "the header's perimeter is defined the way the lint measures it, and a refresh repairs it" {
  grep -qF 'both included, as in `[COVERS]`' "$SKILL" || { echo "## Structure does not say a Range includes its first commit"; return 1; }
  grep -qF 'counted along the first parent' "$SKILL" || { echo "## Structure does not say how Commits is counted"; return 1; }
  refresh="$(awk '/^## Refreshing$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  grep -qF 'a perimeter row whose range starts or ends on it' <<<"$refresh" || { echo "## Refreshing does not repair a header row"; return 1; }
  grep -qF 'The glossary and `## How it works` are not required' "$SKILL" || { echo "the skill does not say which sections a file may leave out"; return 1; }
}

@test "a refresh repairs a range and files a phase-closing commit as bookkeeping" {
  refresh="$(awk '/^## Refreshing$/{f=1;next} /^## /{f=0} f' "$SKILL")"
  grep -qF '`range` — the range is rewritten to the commits that exist' <<<"$refresh" || { echo "## Refreshing does not repair a range"; return 1; }
  grep -qF 'or a `### Bookkeeping` line for a commit that carries no engineering decision' <<<"$refresh" \
    || { echo "the missing repair does not name bookkeeping"; return 1; }
}

# The body of one example file under its exact `## ` heading, fences included.
section_of() {
  awk -v h="$2" '/^```/ { fence = !fence } !fence && $0 == h { f = 1; next } !fence && f && /^## / { f = 0 } f' "$1"
}

@test "the skill sends the writer to the example for its language" {
  grep -qF "Before writing, read the example for the project's language" "$SKILL" \
    || { echo "the skill does not point the writer at its worked example"; return 1; }
  grep -qF 'Match its density, not its content' "$SKILL" \
    || { echo "the skill does not say what to take from the example"; return 1; }
}

@test "the worked examples are whole files that pass the style lint and show every device" {
  for lang in en ru; do
    ex="$ROOT/skills/task-walkthrough/examples/deep.$lang.md"
    [ -f "$ex" ] || { echo "no example $ex"; return 1; }
    run "$ROOT/scripts/lint-walkthrough.sh" --style "$ex"
    [ "$status" -eq 0 ] || { echo "deep.$lang.md fails the style lint:"; echo "$output"; return 1; }
    [ "$(sed -n 2p "$ex" | cut -c1-11)" = '[COVERS] = ' ] || { echo "deep.$lang.md: [COVERS] is not line 2"; return 1; }
    s_line="$(grep -n '^## Summary$' "$ex" | cut -d: -f1)"
    g_line="$(grep -n '^## Glossary$' "$ex" | cut -d: -f1)"
    [ -n "$s_line" ] && [ -n "$g_line" ] && [ "$s_line" -lt "$g_line" ] \
      || { echo "deep.$lang.md: ## Summary ($s_line) is not above ## Glossary ($g_line)"; return 1; }
    for token in '> **How to read.**' '| Commit | Needs | Why here |' '| What could break | What it would look like |' \
                 '#### What failure this is written against' '#### How it is closed' '#### In the code' '### Bookkeeping'; do
      grep -qF -- "$token" "$ex" || { echo "deep.$lang.md does not show $token"; return 1; }
    done
    wc="$(section_of "$ex" '## What changed')"
    for row in '| **Before:** |' '| **After:** |' '| **Commits:** |'; do
      grep -qF -- "$row" <<<"$wc" || { echo "deep.$lang.md: ## What changed has no row $row"; return 1; }
    done
    gl="$(section_of "$ex" '## Glossary')"
    [ "$(grep -c '^```' <<<"$gl")" -ge 2 ] || { echo "deep.$lang.md: ## Glossary has no fenced sketch"; return 1; }
    sm="$(section_of "$ex" '## Summary')"
    for lead in '**Why.**' '**What was done.**' '**Main decisions.**'; do
      grep -qF -- "$lead" <<<"$sm" || { echo "deep.$lang.md: ## Summary has no lead $lead"; return 1; }
    done
    [ "$(grep -c '^\*\*In short:\*\*' "$ex")" -ge 3 ] || { echo "deep.$lang.md: fewer than three In short"; return 1; }
    [ "$(grep -c '^\*\*How verified:\*\*' "$ex")" -ge 2 ] || { echo "deep.$lang.md: fewer than two How verified"; return 1; }
    [ "$(grep -c '^#### In the code$' "$ex")" -ge 3 ] || { echo "deep.$lang.md: fewer than three In the code"; return 1; }
    fences="$(awk '/^#### In the code$/ { f = 1; next } /^#{2,4} / { f = 0 } f && /^```/ { c++ } END { print c + 0 }' "$ex")"
    [ "$fences" -ge 2 ] || { echo "deep.$lang.md: no schema in In the code"; return 1; }
    ! grep -q '^#### What appeared$' "$ex" || { echo "deep.$lang.md still shows What appeared"; return 1; }
    [ "$(grep -c '^sequenceDiagram$' "$ex")" -eq 1 ] || { echo "deep.$lang.md: not exactly one sequenceDiagram"; return 1; }
    chain="$(awk '/^#### What failure this is written against$/ { f = 1; next } /^#{2,4} / { f = 0 } f && /^[0-9]+\. / { c++ } END { print c + 0 }' "$ex")"
    [ "$chain" -ge 3 ] || { echo "deep.$lang.md: no numbered failure chain of three steps"; return 1; }
    ! grep -qiE '\b(swift|kotlin|java|android|ios|xcode|gradle)\b' "$ex" \
      || { echo "deep.$lang.md names an ecosystem"; return 1; }
  done
  # The English file holds no Cyrillic; the Russian one is written in it, not only labelled.
  run python3 - "$ROOT/skills/task-walkthrough/examples" <<'PY'
import re, sys
cyr = re.compile('[\u0400-\u04ff]')
en = open(sys.argv[1] + '/deep.en.md', encoding='utf-8').read()
ru = open(sys.argv[1] + '/deep.ru.md', encoding='utf-8').read()
assert not cyr.search(en), 'deep.en.md holds Cyrillic'
assert len(cyr.findall(ru)) > 2000, 'deep.ru.md is not written in Russian'
PY
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "the skill names a commit with its repository, and forbids a commit-to-repository table" {
  S="$ROOT/skills/task-walkthrough/SKILL.md"
  grep -qF '`MyApp@d770f52`' "$S" && grep -qF 'MyApp@1a2b3c4..9f8e7d6' "$S" && grep -qF 'without repository' "$S" \
    && ! grep -qF '| `app` |' "$S" || return 1
  grep -qF 'repo@sha' "$ROOT/skills/task-documents/SKILL.md" || return 1
}
