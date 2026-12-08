**Their words:**
Yes, write them

**What I did:**
- I wrote `solution/tests/unit/test_acceptance_gaps.sh`, with eight unit tests for the gaps in `docs/test-strategy.md`:
  - S2.1 a retired rule is reported once;
  - S6.2 a rule with no check is never blocked;
  - S2.4 retired path and topic entries stay out of context;
  - S5.5 tidy's duplicates, stale and unused lists;
  - S3.3 a command-scoped entry shows only on matching commands;
  - S1.4 recall shows who and when;
  - S4.3 a flaky retry is not a lesson;
  - the unit half of S6.5: no false blocks.
- Last time I told them eight gaps could be closed with unit tests. The plan actually listed seven, so the false-block test is the eighth.
- Seven tests passed at once. The S4.3 test failed and showed a real bug: when a command failed and then the same command succeeded on a retry, nsit offered it as a "fix" to record as a lesson. I fixed `hook_post_tool` in `solution/lib/hooks.sh`: a retry of the same command now just clears the failure, with no hint.
- All 140 unit tests pass.
- I marked the closed gaps in `docs/test-strategy.md`.
- I committed all of this.

**Files changed:**
- `solution/tests/unit/test_acceptance_gaps.sh` (new)
- `solution/lib/hooks.sh`
- `docs/test-strategy.md` (new in this commit)
- `.worklog/2026-12-08T015326Z-testing-strategy.md` and `.worklog/2026-12-08T020323Z-acceptance-gap-tests.md` (this entry)

**Where it stands:**
The unit gaps are done. Still open are the gaps that need real Claude sessions: the scenario half of gap 1, and gaps 6, 9, 10 and 11. They use Claude quota and need their go-ahead.
