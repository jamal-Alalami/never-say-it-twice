**Their words:**
run the full scenario suite

**What I did:**
- I ran the full end-to-end scenario suite, s0 to s6, with real Claude sessions (about 18 sessions). All 12 tests passed.
- Last time I said there were 13 tests; there are 12.
- I checked the logs:
  - In s6, two npm calls were blocked, one in each of the two sessions that tried npm.
  - No other scenario had a block.
  - In S1.2, Claude again stored the rule straight away with `why: unknown`.
- I recorded this as run 8 in `docs/scenario-results.md` and committed it.

**Files changed:**
- `docs/scenario-results.md`
- `.worklog/2026-12-08T021957Z-full-scenario-run.md` (this entry)

**Where it stands:**
Done. Pushing `main` to their own repo is still their call.
