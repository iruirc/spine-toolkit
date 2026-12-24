#!/usr/bin/env bash
set -euo pipefail

# What a restart does to a task folder before its stages run again.
#
# Usage:
#   scripts/restart-task.sh archive <task dir> --profile <P> --from <stage>
#   scripts/restart-task.sh landed <task dir>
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
#
# Profiles are the upper-case names, stages those of the profile's workflow.
#
# Exit: 0 done, 2 wrong usage, an unknown profile, a stage the profile does not have, no such folder,
# or an error of the system. On 2 nothing changes, with one exception: after an error of the system
# during archive some files may have moved, and their paths are the lines already printed.

exec python3 -I "$(dirname "$0")/lib/restart_task.py" "$@"
