**Their words:**
Yes, fix them

**What I did:**
- I fixed all 10 review findings myself, test first. I wrote 11 tests in `solution/tests/unit/test_review2.sh`, watched each fail, then made them pass. The fixes:
  - "allow <ID>" and "forget <ID>" are now separate tokens: an allow lets exactly one call through and never retires the rule; a forget retires it and lets no call through.
  - An add that would replace an enforced rule is refused (exit 5) before anything is written.
  - The file guard denies redirects into nsit's files after any command, and catches relative paths and `..` paths. It no longer denies commands that only mention `NSIT_` or `unset`.
  - `.env` values under secret-looking key names are always redacted.
  - The stale-lock check works with GNU `stat`. I tested this with a stand-in script on macOS, not on real Linux.
  - `with_lock` restores the caller's traps.
  - `2>&1` no longer splits a command, and `command -v npm` no longer counts as running npm.
  - `--into` must come after `--until-merged`.
  - Resuming an old session no longer deletes its own state.
- I updated one earlier test, the remember skill and the README to match the new rules.
- All 130 unit tests pass. The blocking scenario (s6) passed 1 of 1 with real Claude sessions. `./check` reports no failures.
- I committed the work and recorded the rulings in the ledger.

**Files changed:**
- `solution/lib/{hooks,store,scrub,lock,match}.sh`
- `solution/tests/unit/test_review2.sh` (new), `solution/tests/unit/test_review_fixes.sh`
- `solution/skills/remember/SKILL.md`, `README.md`, `docs/scenario-results.md`
- `.worklog/` (this entry and two earlier, uncommitted entries)

**Where it stands:**
Done and committed. Still waiting for them on two things: pushing to their own public repo, and the manual `./try-plugin` pass.
