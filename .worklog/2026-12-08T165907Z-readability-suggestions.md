# Suggestions to make nsit output readable

**Their words:**
can we make the output more readable for human? suggest something that we can do

**What I did:**
- I made a throwaway git project in my scratchpad, added three entries with `nsit add`, and captured the output of `add`, `recall`, `history`, `tidy`, the `CLAUDE.md` block, the path rule file, and the hooks (blocked `npm install`, session start, a failed then fixed command, and stop).
- I suggested changes, ranked: show the person what nsit did through `systemMessage`; print a sentence from `nsit add` and `nsit tidy` instead of raw JSON (keep `--json`); split the deny message into lines; group `recall` by kind with scope and enforcement shown; make `history` readable; drop jargon like "fail→fix"; add colour only on a terminal.
- I changed no code.

**Files changed:**
none (besides this log entry)

**Where it stands:**
Waiting for them to choose which suggestions to build.
