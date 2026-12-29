### REFACTOR

- **{{test_step}}** — mandatory. Every pre-existing test of the regression set must pass, bar what the two subsections above allow, and **without modification**. If any test was edited as part of the refactor, that is itself a finding (refactor should preserve behavior; touching tests means behavior changed).
- **{{build_step}}** — optional (covered by {{test_name}} running successfully, since tests can't run without a build). Run only if {{test_name}} fails for a non-test reason (e.g. compile error in a {{build_unit}} not covered by tests).
