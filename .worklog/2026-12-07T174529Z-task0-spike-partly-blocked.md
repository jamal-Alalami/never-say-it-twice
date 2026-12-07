**Their words:**
Yes, run Task 0

**What I did:**
- I built a throwaway trial plugin and a temp git repo in the session scratchpad, outside the repo. The plugin logged raw hook inputs and wrote `export NSIT_PROBE=ok` to the session env file.
- I ran `claude -p` with that plugin, allowing only the `false` and `echo` Bash commands. The CLI stopped with "OAuth session expired and could not be refreshed", so no model turn and no tool call happened. I can't sign in for the person.
- `SessionStart` and `UserPromptSubmit` still fired before the sign-in check, and from them I recorded:
  - **A4 verified:** the prompt hook sees the typed `/spike:allow R-001`, not the expanded command body;
  - **A2 half verified:** the env file was written with the export, but I couldn't see whether a later Bash call reads it;
  - **A1 not verified:** it needs a real Bash call.
- I wrote `docs/spike-notes.md`. `./check` reports no secrets. I committed it as `af3434d`, and recorded the block and a ruling in the ledger: Task 10 will handle both possible failure events, so it doesn't depend on A1.

**Files changed:**
- `docs/spike-notes.md`
- `.worklog/2026-12-07T174529Z-task0-spike-partly-blocked.md` (this entry)

**Where it stands:**
Blocked on part of Task 0: the person needs to sign the `claude` CLI in again before A1 and A2 can be re-run. Task 10 can go ahead without them, because of the fallback ruling.
