**Their words:**
continue

**What I did:**
- I did plan Task 13 myself. I replaced the challenge brief in `README.md` with the plugin's own README, covering:
  - what it does;
  - install;
  - what it writes and where;
  - commands;
  - blocking;
  - secrets;
  - "no network calls";
  - tests.
- I set the marketplace owner name to the git user name, and left the plugin author empty. `./check` and `claude plugin validate` pass.
- A helper agent (a fresh reviewer on Opus) reviewed the whole branch and reported 1 Critical, 7 Important and 8 Minor findings. The critical one: Claude could lift a block itself by replacing or forgetting the rule, or by writing nsit's files.
- I fixed the Critical and all 7 Important findings in one pass. For each one I first wrote a test and watched it fail:
  - Retiring or replacing an enforced rule now needs the person to say "forget <ID>" or "allow <ID>". The pre-tool hook denies writes to nsit's files, and Bash commands that reach into them.
  - Command matching sees through wrappers such as `sudo`, `env`, `bash -c`, `$(…)` and full paths.
  - "allow <ID>" counts only at the start of a line, and one token lets exactly one call through, even when calls run in parallel.
  - A lock left behind by a killed process is now broken.
  - `CLAUDE.md` markers only count as whole lines. If they don't pair up, the file is left alone.
  - "Until the branch is merged" no longer fires on old, similarly named merges, and now fires when the rule was recorded on the branch itself.
  - Plain words like `production` from `.env`, and code identifiers, are no longer redacted.
- I updated 3 older tests that encoded the old behaviour. All 119 unit tests pass. A re-run of scenarios s2 and s6 with real Claude sessions passed 3 of 3.
- I recorded the rulings and the 8 deferred minors in the ledger.
- I made 2 commits.

**Files changed:**
- `README.md`, `.claude-plugin/marketplace.json`
- `solution/lib/{lock,render,scrub,cond,match,store,hooks}.sh`, `solution/lib/scrub.jq`
- `solution/skills/remember/SKILL.md`
- `solution/tests/unit/test_review_fixes.sh` (new), plus `test_hook_pretool.sh` and `test_store.sh`
- `docs/scenario-results.md`
- `.worklog/2026-12-07T211905Z-task13-review-fixes.md` (this entry)

**Where it stands:**
Tasks 13, the final review and the fix pass are done and committed on `main`. Still open:
- finishing the branch (push, and whether to open a PR), which waits for the person;
- the manual `./try-plugin` pass, which needs the person.
