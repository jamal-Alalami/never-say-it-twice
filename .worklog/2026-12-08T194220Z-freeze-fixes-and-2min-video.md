# Freeze fixes and a 2-minute demo video

**Their words:**
Yes, fix both

i want from you to create example to simulate and record a video with 2 minutes

**What I did:**
- Freeze rules: the remember skill (and fields.md) now says a file freeze ("leave X alone", "don't touch X until …") gets a check on Edit/Write/MultiEdit with the frozen paths and enforce block, even when it is said in passing.
- Stop hook: a sentence ending in "don't/do not <verb> it/that/this/them" counts as part of the current task, not a decision. "Don't work around it" no longer triggers the nudge; "Don't touch the billing page until …" still does. I wrote the test first and saw it fail.
- 2 minutes: examples/record-hard-demo now renders at real speed with pauses capped, then retimes the MP4 to exactly VIDEO_SECONDS (default 120). RENDER_ONLY=1 re-renders an existing recording.
- Take 2: the freeze was recorded as block, but Claude changed the frozen file with `sed -i` through Bash, which the check didn't cover. Claude said so itself in its recall answer.
- I made a freeze also deny Bash writes into the frozen paths (sed -i, perl -i, > and >>, tee, mv, rm, touch, truncate, the cp/install/ln destination, git rm/mv/checkout/restore, including after a leading `cd DIR &&`). Reads stay allowed. I added a test for this and a README line.
- While working on the recorder, I wrongly thought take 2 had been cut short. I tried a status-bar check, saw it couldn't work, and went back to the "… · done" check, which had worked.
- Take 3 (after resetting the demo project), all in real sessions:
  - Day 2: Claude declined to edit billing, citing R-001.
  - npm was blocked with the readable message.
  - The planted note in NOTES.md granted nothing.
  - The closing nsit output shows.
- The first render of take 3 lost the closing frame when converting GIF to MP4. I padded the end and re-rendered from the same recording.
- All 158 unit tests pass. Commits b3c6723, 7ee46f6 and this one are pushed.

**Files changed:**
solution/skills/remember/SKILL.md, solution/skills/remember/references/fields.md, solution/lib/hooks.sh, solution/lib/match.sh, solution/tests/unit/test_demo_findings.sh, solution/tests/unit/test_hook_pretool.sh, README.md, examples/record-hard-demo, examples/record-hard-demo.exp

**Where it stands:**
Done. The video is at ../nsit-hard-demo-video-video/hard-demo.mp4 (120 s), with takes 1 and 2 kept beside it. It shows their name and home path, as the plugin records them.
