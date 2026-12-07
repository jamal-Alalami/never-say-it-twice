**Their words:**
/superpowers:writing-plans from docs/spec.md, save to docs/plan.md

**What I did:**
- I used the writing-plans skill.
- I checked the macOS tools: `/usr/bin/jq` is 1.7.1, and its `test` and `gsub` regex work, which confirms assumption A3. bash is 3.2, so the plan rules out bash 4 features.
- I wrote `docs/plan.md`. It has:
  - the plan header;
  - Global Constraints, with values copied from the spec and system design;
  - a Review Focus of 5 input cases: compound Bash commands, a fresh project, awkward text, parallel hooks, and paths outside the project or with spaces;
  - a file map;
  - 14 tasks (0 to 13): a spike, the scaffold and harness, scrub, store, dedupe, render, conditions, the session-start, pre-tool and prompt hooks, the post-tool and stop hooks, the skill and commands, end-to-end scenarios S0–S6, and the README with `./check`;
  - a spec coverage table.
- I self-reviewed the plan against the spec and fixed what I found:
  - `glob_to_re` was in the wrong file;
  - the `nsit history` subcommand was missing;
  - the `nsit_hook_guard` wrapper wasn't in any task's file list;
  - the `tidy` `no_check` definition contradicted the add validation.
- Nothing was implemented and nothing was committed. The plan's own commit steps are for when it is carried out.

**Files changed:**
- `docs/plan.md` (new)
- `.worklog/2026-12-07T164900Z-implementation-plan.md` (this entry)

**Where it stands:**
The plan is done. Waiting for the person to review it and choose how to carry it out (subagent-driven or native).
