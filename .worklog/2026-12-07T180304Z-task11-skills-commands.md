**Their words:**
continue with task 11

**What I did:**
- I carried out plan Task 11 myself in this session. First I wrote 3 tests and watched the 2 about the skills' content fail:
  - every `references/` link resolves;
  - `claude plugin validate` passes;
  - every JSON example in the skill is accepted by `nsit add`, and `nsit audit` stays clean.
- I wrote:
  - the `remember` skill: when to keep something, asking for the reason, the field guide, checking `CLAUDE.md` first, `nsit add` with a quoted heredoc and no `$VARS`, never storing secrets, and a one-line confirmation;
  - `references/fields.md` and `references/examples.md` (six worked examples);
  - the `recall` skill;
  - five commands: `/nsit:recall`, `/nsit:forget`, `/nsit:allow`, `/nsit:tidy` and `/nsit:history`. Only the person can trigger `forget` and `allow`, and `allow` runs nothing.
- My first attempt to write the skill failed because its own example contains an `EOF` line, which ended my shell heredoc early. Nothing was written. I wrote the files with the Write tool instead.
- A helper agent (plugin-dev skill-reviewer) reviewed both skills and reported 9 findings. I checked them and applied all 9. The four that change behaviour:
  - example 3 now uses `block`, to match the rule that "never" means block;
  - the migrations recipe no longer blocks writing a new migration;
  - placeholders are written `<STRIPE_KEY>`, not `$STRIPE_KEY`;
  - Claude asks before recording a fail→fix lesson.
- The secret example paraphrases the key and never contains a key-shaped string, so `./check` still reports no secrets.
- Two mutation checks were caught: a bad example kind, and a dead reference link.
- `claude plugin validate` passes, with two warnings (no author, no icon), which are left for Task 13.
- I committed `55b06be` and recorded 3 `Ruling:` lines in the ledger.

**Files changed:**
- `solution/skills/remember/SKILL.md`
- `solution/skills/remember/references/{fields,examples}.md`
- `solution/skills/recall/SKILL.md`
- `solution/commands/{recall,forget,allow,tidy,history}.md`
- `solution/tests/unit/test_plugin_files.sh`
- `.worklog/2026-12-07T180304Z-task11-skills-commands.md` (this entry)

**Where it stands:**
Task 11 is done: 101 tests pass. Whether the skills trigger in real sessions is checked in Task 12, which runs scenarios S0 to S6 with `claude -p` and uses the person's usage.
