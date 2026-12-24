"""The steps of one epic that still have to run, for scripts/epic-open-steps.sh, which documents the
output and the exit codes. Only the epic's direct steps: a nested epic answers for its own."""
import os
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from tasks import read_steps  # noqa: E402

USAGE = 'usage: epic-open-steps.sh <epic dir>'
# What an epic's Execute passes over: SKIP_STATUS of workflows/profile-epic.js.
PASSED_OVER = ('DONE', 'SKIPPED', 'DEFERRED', 'BLOCKED')
OLD_SPELLING = {'TODO': 'PENDING', 'ACTIVE': 'IN_PROGRESS'}


def main(argv):
    if len(argv) != 2:
        print(USAGE, file=sys.stderr)
        return 2
    epic = argv[1]
    if not os.path.isfile(os.path.join(epic, 'Task.md')):
        print('not a task folder (no Task.md): %s' % epic, file=sys.stderr)
        return 2
    still_open = [s for s in read_steps(epic) if s.status not in PASSED_OVER]
    for step in still_open:
        status = step.status or 'unset'
        print('%s.step\t%s' % (step.name, OLD_SPELLING.get(status, status)))
    return 1 if still_open else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
