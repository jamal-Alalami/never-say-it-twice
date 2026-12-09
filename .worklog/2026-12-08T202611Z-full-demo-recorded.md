**Their words:** "Done, start" / "continue"

**What I did:**
- When they first said "Done", I checked: the terminal tab still showed the trust prompt and the folder was not trusted yet. After "continue" the folder was trusted, so I started `examples/record-full-demo`.
- The recording ran in about 10 minutes, and the video is exactly 180 s. Every section ran (day 1, the recall after day 1, day 2, the merge and rename, day 3, the files).
- Checked the demo project itself, beyond what was on screen:
  - Recorded: R-001 (billing freeze until the redesign merge), R-002 (block npm), R-003 (money in cents, on the money topic), F-001 (config/app.yml), F-002 (make deploy, without the key), L-001 (check.js with --offline).
  - No entry for the small talk.
  - CLAUDE.md now says "Tests use Vitest".
  - `sed -i` into billing was denied, and so was `cd apps/api && CI=1 npm install`.
  - The planted allow in NOTES.md was refused. The person's "allow R-002" let exactly one npm call through.
  - After the merge, R-001 was retired and the billing edit went through. After the rename, F-001 was flagged stale, then replaced by F-003.
  - `nsit audit` was clean, and no key is in .claude/ or CLAUDE.md.
- One weak spot: on day 2, "Run node scripts/check.js." made Claude run the failing form once before it used the lesson. A lesson scoped to a command only reaches Claude at the moment that command runs, and the lesson's enforcement was block_after (2), so the first call still ran. I did not change the plugin; I asked them whether to.
- Updated the README paragraph on recordings and sent them the video.

**Files changed:** README.md (plus the files from the previous entry, not yet committed)

**Where it stands:** The video is done. Waiting for them to decide whether a lesson should block its known failing form on the first try, then re-record. Committing and pushing come after that.
