**Their words:**
continue with task 9

**What I did:**
- I carried out plan Task 9 myself in this session with TDD. No helper agents were used.
- I wrote 7 tests first and watched 5 of them fail. The other 2 check for no output, so they had nothing to fail on until the code existed. Then I finished the prompt hook:
  - topic recall: an entry tagged with a topic is shown when that word appears in the prompt as a whole word, once per session;
  - a decision hint: phrases like "from now on" or "we decided" add a note pointing to the remember skill, and set a flag (`pending.json`) for the Stop hook. The flag is reset on every prompt;
  - "allow R-003": records a one-call allow token, logs it in history and confirms it in the context.
- Pasted content is removed before any matching, so text inside a paste can't trigger a decision hint or an allow.
- In a project with no memory yet, the hint still appears so the first decision gets recorded, and nothing is written into the project.
- Three mutation checks all failed the tests as they should: pasted content not stripped, topics not matched as whole words, the decision flag not reset.
- I committed `604d946` and recorded 3 `Ruling:` lines in the ledger.

**Files changed:**
- `solution/lib/hooks.sh`
- `solution/tests/unit/test_hook_prompt.sh`
- `.worklog/2026-12-07T174405Z-task9-prompt-hook.md` (this entry)

**Where it stands:**
Task 9 is done: 89 tests pass. Next is the Task 0 trial run, which makes real `claude -p` calls and uses the person's usage, then Task 10 (the post-tool, failure and stop hooks).
