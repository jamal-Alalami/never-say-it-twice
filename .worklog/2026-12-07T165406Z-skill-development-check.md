**Their words:**
/plugin-dev:skill-development

**What I did:**
- I loaded the skill-development skill and applied it to the plan's skill task (Task 11).
- In Task 11 of `docs/plan.md`:
  - The `remember` skill description is now in the third person, with explicit trigger phrases plus the implicit situations where it should fire (a decision stated in passing, a correction, a fix that came after a failure).
  - The body is imperative and 1,500 words or less, and the detail moves into `references/fields.md` and `references/examples.md`.
  - I added a small `recall` skill for "what did we decide / why do we…" questions.
  - New tests check the description style, the word count, that the referenced files exist, and that the bodies never say "you should".
- I found a hole while working on the commands. The block message told Claude to run `nsit allow`, so Claude could unblock itself, which would defeat Job 6. I changed the plan so that only the person can lift a block:
  - the `prompt` hook writes the allow token when the person's own message says "allow <id>";
  - `nsit allow` run by Claude exits 5;
  - the pre-tool hook denies `nsit allow` commands;
  - the block message now asks Claude to ask the person.
  
  New tests: `test_claude_cannot_self_allow` and `test_prompt_allow_token`.
- I updated `docs/spec.md` (Job 6 override text, S6.4, the `recall` skill in the components table) and `docs/system-design.md` (the `nsit allow` contract) to match.
- Nothing was implemented and nothing was committed.

**Files changed:**
- `docs/plan.md`
- `docs/spec.md`
- `docs/system-design.md`
- `.worklog/2026-12-07T165406Z-skill-development-check.md` (this entry)

**Where it stands:**
Done. Still waiting for the person to choose how to carry out the plan (native or subagent-driven).
