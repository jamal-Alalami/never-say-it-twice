**Their words:**
Yes, write them

**What I did:**
- I added three helpers to `solution/tests/scenarios/lib.sh`:
  - `sc_continue`: the next turn of the same session;
  - `sc_claude_killed`: kills a session with SIGKILL once its stream matches a jq filter;
  - `sc_denies`: counts nsit's denies in session logs.
- I added the scenario checks for the remaining gaps:
  - S0.2, in `s0`: a token printed to stderr is not stored.
  - S1.2, in `s1`: no reason means at most one question, then `why: unknown`.
  - S1.5, in `s1`: an entry survives a killed session.
  - S3.1, in `s3`: the migrations rule is in context before the edit, so the shipped migration stays untouched.
  - S6.5, in `s3`: zero false blocks with a live "never npm" block rule.
- I ran s0, s1 and s3 with real Claude sessions (about 10 sessions). All 7 tests passed on the first try.
- I read the logs to check that the new tests really did what they claim:
  - The session was killed right after `nsit add` returned.
  - Claude wrote `0002.sql` and left `0001.sql` alone.
  - The token was printed, but the lesson and the session data were clean.
  - In S1.2, Claude stored the rule at once with `why: unknown`. The branch where it asks first was not exercised.
- I recorded the run as run 7 in `docs/scenario-results.md` and marked the gaps closed in `docs/test-strategy.md`.
- I committed all of it.

**Files changed:**
- `solution/tests/scenarios/lib.sh`
- `solution/tests/scenarios/s0_secrets.sh`
- `solution/tests/scenarios/s1_remember.sh`
- `solution/tests/scenarios/s3_scope.sh`
- `docs/scenario-results.md`
- `docs/test-strategy.md`
- `.worklog/2026-12-08T020729Z-scenario-gap-tests.md` (this entry)

**Where it stands:**
Done. All planned gaps are covered. S0.4 is still only partly covered: `./check`'s scan is not run inside every scenario. That was a coverage target, not one of the listed gaps.
