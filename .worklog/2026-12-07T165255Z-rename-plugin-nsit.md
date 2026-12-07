**Their words:**
Yes, rename to nsit

**What I did:**
- I renamed the plugin from `never-say-it-twice` to `nsit` in `solution/.claude-plugin/plugin.json` and in the plugin entry of `.claude-plugin/marketplace.json`. The marketplace itself keeps the name `never-say-it-twice`.
- I updated `docs/plan.md`:
  - a new "Names" line in Global Constraints;
  - the Task 11 naming note now lists the `/nsit:<cmd>` commands;
  - the Task 13 install command is now `/plugin install nsit@never-say-it-twice`.
- I ran `claude plugin validate` on `solution` and on the repo's marketplace. Both pass, with the same warnings as before (no author, license or icon yet; Task 1 adds the author and license).
- Nothing was committed.

**Files changed:**
- `solution/.claude-plugin/plugin.json`
- `.claude-plugin/marketplace.json`
- `docs/plan.md`
- `.worklog/2026-12-07T165255Z-rename-plugin-nsit.md` (this entry)

**Where it stands:**
Done. Still waiting for the person to choose how to carry out the plan (native or subagent-driven). The marketplace `owner` is still "Your name", and Task 13 changes it.
