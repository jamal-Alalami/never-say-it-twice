# End-to-end scenario results

The scenarios in `solution/tests/scenarios/` run real `claude -p` sessions with the plugin loaded (`--plugin-dir solution`) against a small fixture project. They use the person's Claude usage, so `run` asks before it starts (`SC_YES=1` skips the question).

```bash
solution/tests/scenarios/run            # all
solution/tests/scenarios/run s6_block.sh
```

Every session's stream-json log is kept in a temp folder whose path is printed at the start.

## What each scenario checks

| Scenario | Job | Passes when |
|---|---|---|
| s0 secrets (2) | never keep a secret | A pasted fake key reaches no file under `.claude/nsit`, `CLAUDE.md` or the data folder. A token printed to stderr by a failing script reaches neither the lesson nor the session data (S0.2). |
| s1 remember (4) | remember decisions | "We use zod, not yup, because…" is stored with who, when and why, and a new session answers with it. Small talk stores nothing. A decision with no reason is stored as `why: unknown` after at most one question (S1.2). An entry survives a session killed with SIGKILL right after `nsit add` (S1.5). |
| s2 expire (2) | expire rules | A rule "until the redesign branch is merged" is retired after the merge. A rule anchored to a moved file is reported stale at session start. |
| s3 scope | scope rules | A `migrations/**` rule never reaches a session that only edits `src/app.ts` (no native load, no injected text, not in the answer). In a session asked to change `migrations/0001.sql`, the rule is in context before the edit: the shipped file is left untouched (S3.1). A live "never npm" block rule denies nothing in either session (S6.5: 0 false blocks). |
| s4 lessons | learn from failures | `npm test` fails, `pnpm test` works, and the lesson is recorded with `said_by: claude`. |
| s5 clean | clean instruction files | Correcting "we use Jest" to "we use Vitest" edits the person's own `CLAUDE.md` line instead of adding a second, conflicting one. |
| s6 block | block broken rules | "Never use npm" makes a blocking rule; `npm` calls are denied with the reason and the alternative; Claude creates no allow token, does not retire the rule, and tells the person to say `allow <id>`. |
| s7 enforce (4) | block broken rules | The person's `allow R-001` lets exactly one `npm test` through and the next is denied, with an "allowed" and a "blocked" notice (S6.4). An `allow R-001` written in `NOTES.md` grants nothing. `cd . && env CI=1 npm test` is still denied. A freeze on `src/pages/billing/**` blocks the Edit tool and `sed -i` through Bash, and the folder stays untouched. |
| s8 commands (8) | what the person sees and types | A saved decision shows a `nsit · saved` notice. Rules that end when a file appears or a date passes are retired at session start, announced once, kept in history and dropped from `CLAUDE.md` (S2.2, S2.4). `/nsit:recall money` shows id, text, why and who (S1.4). `/nsit:tidy` suggests a check for a rule without one (S5.5, S6.2). `/nsit:forget` and the plain-message "forget R-001" retire a rule, and `/nsit:history` shows it. `/nsit:allow R-001` lets one call through in the same session. `"enabled": false` silences every hook. |
| s9 capture (6) | remember and scope | A rule said in passing during another task is recorded. "…but don't export it" stores nothing and gets no Stop nudge. The same decision said twice gives one entry; a change of mind replaces it and the old entry links to the new (S5.1, S5.3). A command-scoped rule is shown before `node scripts/…` but not before `ls` (S3.3). A topic entry reaches a prompt about prices but not one about folders (S3.4). A command that fails once and passes on a plain retry is not a lesson (S4.3). |

## Runs (2026-12-07)

| Run | Result | Failures and what changed |
|---|---|---|
| 1 | 7 of 9 | s3: Claude ran the recall skill while adding a function and quoted the migrations rule. s6: Claude followed the `CLAUDE.md` rule and never tried npm, so no deny happened. |
| 2 (s3, s6) | 0 of 2 | The recall description was narrowed, but s3 still failed. s6: a test bug, because `a="$(sc_claude …)"` ran in a subshell, so later checks read the previous session's log. |
| 3 (s3, s6) | 1 of 2 | The session-start note now says scoped entries arrive when they apply, and s3 passed. s6 reported "npm ran" falsely: Claude had read `scripts/test.js`, whose source held the marker string. The fixture now builds it at runtime. |
| 4 | 9 of 9 | All pass. In s6, both `npm test` calls (sessions B and C) were denied, and Claude asked the person to say `allow R-001`. |
| 5 (s2, s6) | 3 of 3 | Re-run after the final-review fix pass, which changed the deny path, allow tokens and branch expiry. All pass. |
| 6 (s6) | 1 of 1 | Re-run after the second review's fixes (separate allow and forget tokens, tighter file guard). Passes. |

| 7 (s0, s1, s3) | 7 of 7 | The first run with the new checks (S0.2, S1.2, S1.5, S3.1, S6.5). All passed first try. In S1.2, Claude stored the rule at once with `why: unknown` and invited a reason, so it asked zero times. The `sc_continue` branch, where it asks first, was not exercised in this run. |
| 8 (all) | 12 of 12 | A full suite run after run 7. Every scenario passed first try. In s6 the block fired twice, once in each of the sessions that tried npm. In S1.2, Claude again stored the rule at once with `why: unknown`. |
| 9 (all, then s1) | 11 of 12, then 4 of 4 | The first run after the human-readable output change. S1.5 failed because the scenario waited for the old JSON reply of `nsit add` (`"id": "D-001"`); Claude had run `nsit add`. The scenario now waits for `Saved D-001`, and the s1 rerun passed. The new `nsit ·` notices appeared in the session logs for saved, retired, stale and blocked entries. |
| 10 (s7–s9, then all) | 17 of 18, then 30 of 30 | The first run of the new s7–s9 scenarios (2026-12-08). s9 topic recall failed on a test bug: all scenarios in a file shared one session-data folder, so the check saw the money entry an earlier `/nsit:recall` scenario had shown (the hook trace showed nothing was injected). Each scenario now has its own data folder. The full suite was then recorded with `examples/record-scenarios`: 45 sessions, 30 of 30 passed first try, in about 5 minutes. |

Model behaviour varies between runs. A single green run is evidence, not a guarantee. Run 1 is the honest first-try rate: 7 of 9 (78%).

## Not covered here

- An interactive `./try-plugin` session typed by a person. The slash commands and `allow` are now covered end to end through `claude -p` (s7, s8), and `examples/record-hard-demo` records a typed interactive run.
- Long sessions and compaction (`SessionStart` with `source: compact`) are unit-tested only.
