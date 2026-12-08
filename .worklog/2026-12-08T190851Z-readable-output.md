# Readable output: all seven changes

**Their words:**
Build all seven

Try again

**What I did:**
- I added `solution/lib/show.sh`, which holds all the human-readable formatting.
- Notices: the hook guard now adds a `systemMessage` (`nsit · saved/replaced/retired/blocked …`) for new history events, once per session, at most five at a time. If that step fails, the hook's own output still goes out unchanged.
- `nsit add` and `nsit tidy` now print sentences and sections instead of JSON. `--json` keeps the raw form for `add`, `recall`, `tidy` and `history`.
- I split the block message into lines (rule, why with who and date, use instead, how to allow), and the block event in history now records the command.
- `nsit recall` groups entries by kind and shows scope, expiry and enforcement. `nsit history` shows dated lines with plain verbs, plus a header for one entry.
- The Stop hook says in plain words what wasn't recorded (no "Unrecorded fail→fix"), and the retire reason now reads like "until redesign is merged".
- Colour (bold ids, dim details) shows only when stdout is a terminal, and `NO_COLOR` turns it off.
- I found and fixed three bugs in my own changes while testing: a jq syntax error in the Stop hook, colour never turning on (the terminal check ran inside `$(...)`), and the first entry in a brand-new project not being announced.
- One of my test edits put backticks inside double quotes, which made bash run `npm test` and `pnpm test` once in the test's temp folder. I switched to single quotes.
- I updated the existing tests to the new formats, added 11 tests in `test_show.sh`, and updated the skills, the tidy command doc and the README.
- All 155 unit tests pass (1 min 28 s), and `./check` passes. I did not run the end-to-end scenarios, which use real Claude sessions.
- The user wrote "Try again" while a slow test run was going. That run came from a colour check that hung in `script`; the clean rerun passed.

**Files changed:**
README.md, solution/bin/nsit, solution/lib/show.sh (new), solution/lib/common.sh, solution/lib/hooks.sh, solution/lib/store.sh, solution/lib/cond.sh, solution/commands/tidy.md, solution/skills/recall/SKILL.md, solution/skills/remember/SKILL.md, solution/skills/remember/references/fields.md, solution/tests/unit/test_show.sh (new), 7 existing test files

**Where it stands:**
Done and pushed. Not yet checked in a live Claude Code session (the scenarios, or ./try-plugin).
