**Their words:**
please check the following output after run the first test
[pasted: Claude's reply in the demo session to "Which package manager do we use, and why?", followed by a Stop hook "Unrecorded decision" error, about 30 lines]

**What I did:**
- I read the demo project's nsit files and found two plugin bugs.
- **Bug 1: R-001 went stale at once.** When R-001 was recorded, Claude anchored it to `pnpm-lock.yaml`, a file the demo never had. At the next session start nsit marked the rule stale, so it dropped out of CLAUDE.md and stopped being shown or enforced.
  - Fix: `nsit add` now refuses an anchor that does not exist at add time (exit 2, naming the anchor).
  - The remember skill and `fields.md` now say this.
  - Four older tests used missing anchors as setup; they now create the file first.
- **Bug 2: a question set off the Stop hook.** The prompt hook took "do we use" inside a question as a stated decision, so the Stop hook blocked Claude with "Unrecorded decision". Fix: sentences ending in "?" no longer count as decisions.
- I wrote `test_demo_findings.sh`. Both tests failed before the fixes and pass after.
- The full unit suite passes, 142 of 142.
- I added a `pnpm-lock.yaml` to `examples/make-demo`, as a real pnpm project has one. `pnpm install --frozen-lockfile` accepts it.
- I re-ran their two prompts end to end on a fresh demo copy in the scratchpad. R-001 stayed live, the answer came from memory, and the Stop hook did not fire.
- `./check`: no FAIL, 1 WARN. Two earlier work-log entries (terminal-cd and demo-started) contain a personal path. The work-log rule says never to change an earlier entry, so I left them for the person to decide.
- I did not touch their own demo folder. Its R-001 is still stale there.

**Files changed:**
- `solution/lib/store.sh`
- `solution/lib/hooks.sh`
- `solution/skills/remember/SKILL.md`
- `solution/skills/remember/references/fields.md`
- `solution/tests/unit/test_demo_findings.sh` (new)
- `solution/tests/unit/test_acceptance_gaps.sh`
- `solution/tests/unit/test_hook_session.sh`
- `solution/tests/unit/test_plugin_files.sh`
- `solution/tests/unit/test_store.sh`
- `examples/make-demo`
- this entry

**Where it stands:**
Fixed and verified; not committed yet, waiting for their OK. Their demo needs a fresh copy to retest.
