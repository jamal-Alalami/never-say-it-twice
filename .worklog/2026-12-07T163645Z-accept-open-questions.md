**Their words:**
Yes, accept all

**What I did:**
- I recorded the person's decisions in `docs/spec.md` and bumped it to v0.3, reviewed:
  - OQ1: the store lives in the repo at `.claude/nsit/` and is committed.
  - OQ2: the plugin's own store is the source of truth; it writes only a small managed block to `CLAUDE.md`, plus line edits the person accepts.
  - OQ4: the scripts use bash + jq.
- Nothing was implemented and nothing was committed.

**Files changed:**
- `docs/spec.md`
- `.worklog/2026-12-07T163645Z-accept-open-questions.md` (this entry)

**Where it stands:**
The spec task is done. Next comes the implementation plan, starting with the OQ7 spike: whether a failing Bash command reaches `PostToolUseFailure`.
