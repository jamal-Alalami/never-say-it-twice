# End-to-end scenarios after the output change

**Their words:**
Yes, run them

**What I did:**
- I ran the end-to-end scenarios with `SC_YES=1` (they said yes in chat): about 20 real `claude -p` sessions with only the plugin loaded. Result: 11 of 12 passed in about 3.5 minutes.
- The failure, S1.5 (entry survives an abrupt end), was caused by my output change: the scenario waited for the old JSON reply of `nsit add`. Claude had run `nsit add`. I changed the scenario to wait for `Saved D-001` and reran the s1 file: 4 of 4 passed.
- I searched the session logs: the new `nsit ·` notices showed up in real sessions for saved, retired, stale and blocked entries.
- I added run 9 to docs/scenario-results.md, then committed and pushed.

**Files changed:**
solution/tests/scenarios/s1_remember.sh, docs/scenario-results.md

**Where it stands:**
Done. Every scenario has now passed after the change (s0 and s2–s6 in the full run, s1 in the rerun). I did not do a manual ./try-plugin session.
