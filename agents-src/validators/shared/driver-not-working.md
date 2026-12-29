A driver named in the chain whose plugin is not installed at all — `<driver>:manifest` does not resolve —
is `unavailable` as well, and the message says the plugin was not found rather than naming prefixes that
were tried. Core has already warned about this before the stage started; reporting the state is yours,
failing the run over it is not.

`incompatible` does **not** stop the stage. Driving with a mismatched driver is invented evidence,
which is worse than a deferred check — but the build and the tests still produce theirs, and stopping
would take those away over a line in a config.

All three non-working states take the branch `[DRIVE_APP] = [off]` already takes: `## Does this check need a person?`: one the diff
changes that needs a person is a case in `ManualChecks.md`, any other
is a `## Not covered` line, and the **verdict is not lowered**. Report which one
in `driver_status`. `off` is not among them — it is the project's own setting, not a driver condition,
and needs no driver report.
