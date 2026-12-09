**Their words:** "please hide the path and my name and proxify from the demo or repo if exist"

**What I did:**
- Searched the tracked files and replaced every hit outside the worklog:
  - the marketplace owner name is now "nsit maintainers";
  - the LICENSE copyright is now "The nsit authors";
  - in docs/spec.md and docs/adr/0001, "Proxify guides" / "Proxify Agentic Engineering" became the hackathon's guides.
  - `git grep` now finds no name, home path or Proxify outside .worklog.
- The video: rewrote the asciinema recording outside the repo. Each string was replaced by one of the same length, so the layout stays the same: the name by a made-up "Alex Jo Brown", the home folder by `/Users/demo`, and "Proxify" by "Project"/"project".
  - The terminal UI often draws the name in pieces (cursor moves in place of spaces, partial redraws), so I matched those forms too.
  - To check, I replayed the cast through a small terminal emulator I wrote. In the original, the name was on 417 screens and Proxify on 336. In the rewritten cast, no screen shows the name, the home folder or Proxify.
  - Rendered the video again (180 s) from that cast, looked at three frames, and replaced docs/media/full-demo.mp4 and the still.
- The anonymizing script stays outside the repo, since it holds the real strings it replaces.
- Unit tests: 158 passed. ./check: all good.
- Committed and pushed.
- Not changed:
  - earlier worklog entries: the hand-in rules say never change an earlier entry, and some of them name the person, the GitHub user and Proxify;
  - git history: the first video and earlier file versions are still in past commits, and every commit's author is their git name and email;
  - the README install lines and the git remote use their GitHub user name;
  - the scenario-suite and hard-demo videos outside the repo were not re-rendered.

**Files changed:** .claude-plugin/marketplace.json, LICENSE, docs/spec.md, docs/adr/0001-hook-and-storage-design.md, docs/media/full-demo.mp4, docs/media/full-demo.png

**Where it stands:** Done for the current files and the video. Waiting on them for anything that needs a history rewrite, a force-push or a repo rename.
