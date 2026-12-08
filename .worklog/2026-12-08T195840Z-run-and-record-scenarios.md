**Their words:** "ok run it and record the video"

**What I did:**
- The run of the new scenarios (s7–s9) finished at 17 of 18.
  - test_s9_topic_recall failed because of a bug in the test, not the plugin. The session-data folder was shared between scenarios, so `sc_shown` saw the money entry that the earlier /nsit:recall scenario had shown. The hook trace confirms the entry was never shown in the failing session.
  - Fixed: sc_project now gives every scenario its own session-data folder.
- Wrote `examples/record-scenarios`. It records the full S0–S9 suite with asciinema in a clean environment and renders a GIF, plus an MP4 retimed to 2 minutes.
- Started it on the whole suite (30 scenarios, about 50 real sessions). The first 3 had passed when I wrote this.
- Updated docs/test-strategy.md (new scenario coverage for S1.4, S2.2, S2.4, S3.3, S3.4, S4.3, S5.1, S5.3, S5.5, S6.2, S6.4 and S6.5), the scenario table in docs/scenario-results.md, and the README examples paragraph.

**Files changed:** examples/record-scenarios, solution/tests/scenarios/lib.sh, docs/test-strategy.md, docs/scenario-results.md, README.md

**Where it stands:** Not finished. The recorded full run is still going (about an hour). Next: read its results, add run 10 to docs/scenario-results.md, send the video, then commit and push.
