**Their words:**
/engineering:documentation rewrite README.md: what it does, install, what it writes where

**What I did:**
- I rewrote `README.md`. It now has:
  - a short before/after example at the top;
  - the six jobs, each with what you say and what nsit does;
  - Install, with what it needs, three ways to load it, and how to turn it off;
  - a five-minute try using `examples/make-demo` and `./try-plugin`, plus the hard demo;
  - "What it writes, and where": a file tree, a table with whether to commit each file, a sample entry and the settings table.
  - The commands, blocking, secrets, network, tests and design-doc sections are kept and tightened.
- I added what changed this session: an anchor must exist when added, a flaky retry is not a lesson, a planted "allow" in a file grants nothing, and the license.
- I checked the claims against the code: the config defaults, the once-a-day jq notice, the 7-day prune, the event names from `history_append` and `store_set` (I corrected the README's list), and the deny message wording (corrected to "user"). I timed the unit suite: 1:18, so it now says "under two minutes".
- `./check`: no FAIL. One WARN: work-log entries are not committed yet. The earlier personal-path warning no longer shows.

**Files changed:**
- `README.md`
- this entry

**Where it stands:**
Done. It is not committed, together with the rest of the uncommitted work, waiting for their OK.
