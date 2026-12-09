**Their words:** "i want to test as real scenario for the example but covering all the video should not exceed 3 minutes"

**What I did:**
- Wrote `examples/record-full-demo` and `record-full-demo.exp`: a typed, interactive run of every nsit job in three sessions on the hard demo project, recorded and rendered as a video of at most 180 s.
  - Day 1 states the decisions, a secret, small talk and a fail-then-fix.
  - Day 2 checks enforcement and recall.
  - Between days 2 and 3 the redesign branch is merged and the config file is renamed.
  - Day 3 shows the retirement and staleness notices, an update, /nsit:tidy and /nsit:history.
  - It ends by showing the files nsit wrote and running `nsit audit`.
- Moved the shared expect helpers into `examples/demo-lib.exp`, and added `shell` (runs commands on camera) and `nsit_id`.
- Made `record-hard-demo` accept DEMO_EXP, DEMO_NAME and VIDEO_MAX, so a recording shorter than the limit keeps its real speed.
- Added `scripts/check.js` (passes only with --offline) to `make-hard-demo`, for the lesson.
- Created the demo project in a folder next to the repo and tested the helpers on it.
- My first syntax check used `expect -n`, which actually started the script. It stopped at once with an empty folder argument. I confirmed nothing was left running and the demo project was untouched.
- Opened `./try-plugin` on the new folder in a terminal tab, so the person can accept Claude Code's trust prompt themselves.

**Files changed:** examples/record-full-demo, examples/record-full-demo.exp, examples/demo-lib.exp, examples/record-hard-demo, examples/record-hard-demo.exp, examples/make-hard-demo

**Where it stands:** Waiting for them to accept the folder trust prompt and /exit. Then I record (about 20–30 minutes), check the video, update the docs, commit and push.
