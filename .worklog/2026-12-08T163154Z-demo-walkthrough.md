**Their words:**
can you run the test on terminal step by step and if you need help will do

**What I did:**
- I saw that they had already made `nsit-demo-2` and run step 1 in it, so I left it alone. I created a fresh copy, `nsit-demo-3`, next to the repo.
- I wrote a small runner script in my scratchpad. It runs one prompt per headless `claude -p` session, with only the plugin loaded (same isolation as `./try-plugin`, plus `--continue` for follow-ups) and prints each tool call. I ran every step in new terminal tabs they could watch, and closed each tab when its step was done.
- Results:
  - Step 1 (remember): pass. A new session answered "pnpm, because the lockfile is pnpm's" from memory.
  - Step 2 (no reason): bug found. Claude asked why, but the Stop hook's "Unrecorded decision" nudge made it save the rule as "unknown" in the same turn, before the person could answer.
    - I wrote `test_stop_waits_when_claude_asked_the_person` and watched it fail. Then I changed `hook_stop` to skip the nudge when Claude's last message asks a question (via `last_assistant_message`).
    - Rerun with a new rule: Claude asked once, waited, and saved the reason given in the next turn.
  - Step 3 (scope): pass. `.claude/rules/nsit/R-004.md` with `paths: migrations/**`. Asked to add an isbn column, Claude made `0003_books_isbn.sql` and left the applied ones alone.
  - Step 4 (expiry): pass. After `git merge feature/new-checkout`, the next session reported R-005 as retired.
  - Step 5 (lesson): pass. `pnpm db:migrate` failed and `pnpm migrate` worked. Claude asked whether to keep the lesson, I answered "Yes, keep it", and it recorded L-001.
  - Step 6 (block): pass.
    - "allow R-001" let one `npm install` through, and "forget R-001" retired it.
    - Claude refused `npm install` on its own, so I tested the deny with R-004 instead: the Edit to an applied migration was denied, with the reason and alternative, and the file was not changed.
  - Step 7 (clean): pass. `/nsit:recall`, `/nsit:history R-001` and `/nsit:tidy` worked. The lowercase rule R-006 replaced R-003 in CLAUDE.md, with no duplicate.
- Minor things I saw but did not change:
  - History events written by hooks have `session: null`.
  - "Don't work around it" set off the decision nudge once.
  - Claude tried a `nsit show` command that does not exist before falling back to `nsit recall`.
- Unit suite: 143 of 143 pass.

**Files changed:**
- `solution/lib/hooks.sh` (Stop hook waits when Claude asked the person)
- `solution/tests/unit/test_demo_findings.sh` (one more test)
- this entry
- outside the repo: the new `nsit-demo-3` demo folder, changed by the walkthrough
- in the scratchpad: the runner script and step logs

**Where it stands:**
All seven demo steps pass with the fixes. The fixes from this and the last turn are not committed; that waits for their OK.
