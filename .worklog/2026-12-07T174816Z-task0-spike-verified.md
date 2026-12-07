**Their words:**
check now?

**What I did:**
- After the person signed in, I re-ran `claude -p` in the scratchpad repo with the throwaway trial plugin. I kept the allowed Bash commands narrow: `false` and `echo`, then `printenv` and `true`.
- A1 is verified: `false` fired `PostToolUseFailure` with `"error": "Exit code 1"`.
  - A successful call's `PostToolUse.tool_response` has no exit code, so Task 10 can only read failures from `PostToolUseFailure`.
- A2 is verified: `echo $NSIT_PROBE` was refused by Claude Code's permission layer, which can't check a shell variable ahead of time. `printenv NSIT_PROBE` printed `ok`.
  - This means skills must not run `nsit` with `$VARS` in the command; Task 11 will pass input on stdin.
- I updated `docs/spike-notes.md`, confirmed `./check` reports no secrets, committed `fe31766`, and in the ledger marked Task 0 complete and recorded two rulings.

**Files changed:**
- `docs/spike-notes.md`
- `.worklog/2026-12-07T174816Z-task0-spike-verified.md` (this entry)

**Where it stands:**
Task 0 is done: A1, A2 and A4 are verified. Next is Task 10 (the post-tool, failure and stop hooks).
