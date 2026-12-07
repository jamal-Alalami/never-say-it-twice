**Their words:**
Yes, run Task 12

**What I did:**
- I ran plan Task 12 myself: end-to-end scenarios S0–S6, each a real `claude -p` session with the plugin loaded, using the person's usage, which they approved.
- The first full run passed 7 of 9. Claude Code's permission check refused the heredoc JSON that the remember skill used. So I added flags to `nsit add` (TDD: 3 new tests) and moved the skill and its examples to flags. A test now runs every example.
- s3 failed because Claude looked up an unrelated rule during an edit. I narrowed the recall skill's description and reworded the session-start note to say scoped rules arrive when they apply (test first).
- In s6, Claude obeyed the rule instead of trying npm, so I relaxed session B. I also found and fixed two test bugs: a subshell that hid the latest log, and a marker string Claude could read in the fixture's source.
- I moved the fail→fix hint to the flags form (test first).
- The unit suite passes 104 of 104. The final scenario run passed 9 of 9. Every run is recorded in `docs/scenario-results.md`, and the rulings are in the ledger.
- `./check` still fails only on README.md, which Task 13 replaces.
- I committed the work and ran `task-done` 12.

**Files changed:**
- `solution/lib/store.sh`, `solution/lib/hooks.sh`, `solution/bin/nsit`
- `solution/skills/remember/SKILL.md`, `solution/skills/remember/references/{fields,examples}.md`, `solution/skills/recall/SKILL.md`
- `solution/tests/unit/{test_store,test_plugin_files,test_hook_session,test_hook_post_stop}.sh`
- `solution/tests/scenarios/` (new)
- `docs/scenario-results.md` (new)
- `.worklog/2026-12-07T182313Z-task12-scenarios-pass.md` (this entry)

**Where it stands:**
Task 12 is done. The usage limit was reached during this reply. Not done yet:
- the manual `./try-plugin` pass, which needs the person;
- Task 13 (README, `./check`);
- the final whole-branch review, then finishing the branch.
