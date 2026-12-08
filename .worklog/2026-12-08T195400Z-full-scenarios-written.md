**Their words:** "i want the full end-to-end scenarios to cover everything"

**What I did:**
- Compared every acceptance check in docs/spec.md (S0–S6) and every feature added recently against the scenarios s0–s6, and listed what had no end-to-end test.
- Added an opt-in `NSIT_TRACE` file in `nsit_hook_guard`. The reason: `claude -p` streams only the SessionStart hook's output, so scenarios had no way to see the notices the person gets mid-session.
- Added scenario helpers: sc_trace, sc_notices, sc_shown and sc_seed.
- Wrote three new scenario files:
  - s7_enforce: allow lets exactly one call through; a planted allow grants nothing; a wrapped `cd && env CI=1 npm` is still blocked; a freeze blocks both Edit and `sed -i`.
  - s8_commands: saved notice; expiry by file and by date, announced once; /nsit:recall, tidy, forget, history and allow; the "forget" token; the kill switch.
  - s9_capture: a rule said in passing; a task-only "don't"; duplicates and replacement; command scope and topic scope; a flaky retry is not a lesson.
- Dry-checked the seeds and the trace in a scratch project. All 158 unit tests still pass.
- Started the 17 new scenarios in the background with real Claude sessions.

**Files changed:** solution/lib/common.sh, solution/tests/scenarios/lib.sh, solution/tests/scenarios/run, solution/tests/scenarios/s7_enforce.sh, solution/tests/scenarios/s8_commands.sh, solution/tests/scenarios/s9_capture.sh

**Where it stands:** Not finished. The new scenarios are still running. Next: fix whatever fails, run the full suite, then update docs/scenario-results.md and test-strategy, commit and push.
