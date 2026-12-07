**Their words:**
fix it

**What I did:**
- I wrote two failing tests in `solution/tests/unit/test_security.sh`:
  - A planted entry with `../` in its id. I watched nsit write `escaped.md` outside the project when the session started.
  - An entry whose id differs from its file name.
- I fixed `store_index` in `solution/lib/store.sh`: it now leaves out any entry whose id is not `D/R/L/F-NNN`, or is not the id its file name starts with.
- I added a second check in `render_rules` (`solution/lib/render.sh`), so a bad id is never used as a file name.
- Both tests now pass, and the full unit suite passes (132/132). I did not rerun the end-to-end scenarios.
- I committed the fix as `76ff04b`.

**Files changed:**
- `solution/lib/store.sh`
- `solution/lib/render.sh`
- `solution/tests/unit/test_security.sh` (new)
- `.worklog/2026-12-07T232109Z-fix-id-path-traversal.md` (this entry)

**Where it stands:**
Done. Pushing `main` to their own repo is still their call.
