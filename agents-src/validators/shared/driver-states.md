That puts the run in exactly one of four states:

| State | When | What you do |
|---|---|---|
| `ok` | a prefix has tools, and this run's surface is in `## Targets` | drive, within the declared capabilities |
| `none` | the chain produced `—` | drive nothing; defer |
| `unavailable` | resolved, but you cannot reach it for this run's surface | drive nothing; defer, naming what was tried |
| `incompatible` | no target of the driver is a surface this platform produces | drive nothing; defer, naming both sets |
