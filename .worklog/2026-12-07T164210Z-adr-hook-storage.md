**Their words:**
/engineering:architecture docs/spec.md — record the hook/storage design as an ADR in docs/adr/

**What I did:**
- I wrote `docs/adr/0001-hook-and-storage-design.md`. It records the accepted design:
  - command hooks per moment (`SessionStart`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `PostToolUseFailure`, `Stop`), with judgment left to the Claude already in the session through a `remember` skill;
  - path-scoped rules rendered as native `.claude/rules/nsit/` files;
  - one markdown file per entry, committed under `.claude/nsit/`;
  - session state in `${CLAUDE_PLUGIN_DATA}`;
  - `bin/nsit` (bash + jq) as the only writer;
  - no model calls or network calls of our own.
- It compares four options (this design, `CLAUDE.md` only, an MCP server with SQLite, and hooks that make their own model calls) and the storage sub-options. It also covers the trade-offs, the consequences and the action items.
- I linked the ADR from the header of `docs/spec.md`.
- Nothing was implemented and nothing was committed.

**Files changed:**
- `docs/adr/0001-hook-and-storage-design.md` (new)
- `docs/spec.md` (one link line)
- `.worklog/2026-12-07T164210Z-adr-hook-storage.md` (this entry)

**Where it stands:**
Done. The next step is the implementation plan, starting with the OQ7 spike.
