#!/usr/bin/env bash
set -euo pipefail

# What a restart does to a task folder before its stages run again.
#
# Usage:
#   scripts/restart-task.sh archive <task dir> --profile <P> --from <stage>
#   scripts/restart-task.sh landed <task dir>
#   scripts/restart-task.sh reopen|close|reopened <task dir>
#   scripts/restart-task.sh reset <Plan.md> [--phase <id> | --keep-rounds] [--dry-run]
#
# archive  takes the documents of the stages from <stage> to the end of profile <P> out of the task
#          folder: each moves to _archive/<name>-<YYYY-MM-DDTHHMMSS>.md, one time for the call, from
#          the last stage to the first. A code stage (Execute, Fix, Refactor, Write) has no document
#          of its own: from such a stage Plan.md is copied there and stays. A missing document is
#          skipped, an existing file in _archive/ is never overwritten (the new one gets -2, -3).
#          Prints the absolute path of each archived file, one per line. Every other file of the
#          folder stays as it is.
# landed   prints `true` when a progress table of Plan.md or of any _archive/Plan-*.md has a ✅
#          phase, else `false`.
# reopen   writes `[REOPENED] = <YYYY-MM-DD>` as the last line of Done.md: the task has been through
#          Done and is back in work. A mark already there stays. close takes the mark off, unless
#          the progress table still has a phase neither done nor skipped, an R<n> row aside: it
#          then prints the id of each, one per line, and the mark stays. reopened prints `true` when
#          the mark is there, else `false`. With no Done.md the first two do nothing.
# reset    puts the phases of the progress table back to waiting: a row's status cell becomes the
#          bare waiting icon (`- [ ] ` before it when the cell opened with a checkbox), the ticked
#          items of its section are unticked and their `ran:` lines dropped. A skipped phase stays
#          as it is, and each R<n> row leaves the plan with its sections. Ticks and `ran:` lines
#          outside every phase section are reset too; code blocks are never touched.
#          --phase <id>   that phase alone, a skipped one included; in an R<n> phase an item with a
#                         decision mark indented under it stays as it is, nested items too
#          --keep-rounds  the R<n> rows and sections stay as they are
#          --dry-run      writes nothing
#          Prints `phases=<n> rounds=<n> skipped=<n>`: rows set to waiting, R<n> rows removed,
#          skipped rows left.
#          An id is the cell that names the phase, less a leading `Phase` (or its Russian form)
#          and less a title after `:`, `.`, `)` or a spaced dash. Its section is a heading after
#          the table: `Phase <id>` first, else `<id>`, else one other word and <id>; a heading
#          inside another phase's section gives way to one outside. A phase inside another one
#          keeps its own lines when its id extends the outer id, or its heading is as strong.
#          A round's row is one whose id is `R<n>` or `Review fixes <n>`. Its section is a heading
#          that is `Review fixes <n>`, at most after `R<n>` or `Phase R<n>` and a separator, and
#          before nothing or a colon or a dash and a title; with no such heading, one that is
#          `Phase R<n>` (never a bare `R<n>`), alone or before a separator and a title. A full
#          reset also removes a `Review fixes <n>` section with no row, when its heading has no
#          title; lines in a removed section that are a phase's stay. Under --keep-rounds nothing
#          in a round's section is edited. Notes on stderr: a skipped row or a removed round with
#          no section, a removed or kept section with no row, and the lines of a round's section
#          left to a phase.
#
# Profiles are the upper-case names, stages those of the profile's workflow.
#
# Exit: 0 done, 2 wrong usage, an unknown profile, a stage the profile does not have, no such folder,
# for reset a plan with no progress table, not exactly one row <id> or one section for it, or an
# error of the system. On 2 nothing changes, with one exception: after an error of the system
# during archive some files may have moved, and their paths are the lines already printed.

exec python3 -I "$(dirname "$0")/lib/restart_task.py" "$@"
