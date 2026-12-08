**Their words:**
create example project so we can run it and test it out

**What I did:**
- I wrote `examples/make-demo`, a script that creates a small example project called "bookshelf" outside this repo. It holds:
  - a pnpm + TypeScript app whose test fails under npm;
  - two applied migrations;
  - a legacy payments module, plus a `feature/new-checkout` branch to test "until merged" rules;
  - a CLAUDE.md with two lines written by a person;
  - a `DEMO.md` with prompts for each nsit job.
- I ran it to create `../nsit-demo` (outside the repo). I checked that `npm test` fails there and `pnpm test` passes.
- I smoke-tested nsit on a separate throwaway copy in the scratchpad: one headless `claude -p` run with only the plugin loaded. It recorded R-001 ("use pnpm, never npm") and wrote the CLAUDE.md block. The real demo folder was left untouched.

**Files changed:**
- `examples/make-demo` (new, not committed)
- this work-log entry
- outside the repo: the new `nsit-demo` folder, next to this repo

**Where it stands:**
Done. The demo is ready for a manual `./try-plugin` run. The script is not committed yet; that waits for their OK.
