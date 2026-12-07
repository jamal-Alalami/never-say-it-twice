**Their words:**
continue with task 8

**What I did:**
- I carried out plan Task 8 myself in this session with TDD. No helper agents were used.
- I wrote 13 tests first and watched them fail, then built:
  - `cmd_segments`, which splits compound commands such as `cd api && npm test`, drops `VAR=val` prefixes and keeps quoted `&&` together;
  - a single jq pass that matches checks and command-scoped recall against the index;
  - the pre-tool hook, which counts violations under a lock, blocks after the threshold with a reason, shows a command-scoped memory only once per session, and notes when Claude edits nsit's own files by hand;
  - the allow-once flow. Only the person can lift a block: when their prompt says `allow R-001`, one call goes through. `nsit allow` refuses with exit 5, and the hook denies it when Claude tries it as a command.
- I sped up the hot path: the index count needs no jq, and the data directory is looked up once per hook. The median pre-tool time with 300 entries is under 150 ms.
- Three Edit tests failed because of my test helper, not the code: nested quoting inside `$(…)` broke under bash 3.2. My first guess (the `hook_in` helper) was wrong: its new test passed straight away. So I reverted that change and rewrote the helpers to use `jq --arg`.
- Six mutation checks all failed the tests as they should: no segmenting, the threshold off by one, self-allow not denied, no lock, recall not recorded as shown, retired entries still matching.
- I committed `3245ac6` and recorded 7 `Ruling:` lines in the ledger.

**Files changed:**
- `solution/lib/match.sh`, `solution/lib/hooks.sh`, `solution/lib/store.sh`, `solution/lib/common.sh`
- `solution/bin/nsit`
- `solution/tests/unit/test_hook_pretool.sh`
- `.worklog/2026-12-07T174003Z-task8-pretool-enforcement.md` (this entry)

**Where it stands:**
Task 8 is done: 82 tests pass. Next are Task 9 (topic recall and the decision hint in the prompt hook), then the Task 0 trial run, Tasks 10 to 13 and the final review.
