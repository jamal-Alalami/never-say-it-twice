**Their words:**
/engineering:testing-strategy docs/spec.md acceptance checks S1–S6

**What I did:**
- I read the S1–S6 acceptance checks (and the S0 checks) in `docs/spec.md`.
- I listed every unit and scenario test, plus `docs/scenario-results.md`, and matched each check to the tests that prove it.
- I wrote `docs/test-strategy.md`. It covers:
  - the three layers (unit, scenario, manual) and the rule for which layer each check belongs in;
  - a table per job marking each check covered, partly covered or not covered;
  - 12 gaps in priority order, each with an example test;
  - coverage targets.
- The main gaps:
  - No run counts false blocks, although the spec sets 0 false blocks as a metric.
  - "Retired rule reported once" is not checked across two session starts.
  - A rule with no check is never tested at a high violation count.
  - Nothing checks that retired path or topic entries stay out of context.
  - `tidy`'s duplicates, stale and unused lists are not checked.
  - There is no positive path scenario.
- I wrote no tests and changed no code. I did not commit.

**Files changed:**
- `docs/test-strategy.md` (new)
- `.worklog/2026-12-08T015326Z-testing-strategy.md` (this entry)

**Where it stands:**
The plan is written. Waiting for them to say whether to write the gap tests and whether to commit.
