**Their words:**
did you checked Helpful guides links before writing this spec?

**What I did:**
- I answered honestly: no, the first draft was based only on `README.md` and the repo files.
- Two helper agents then read the guides. One read the five Claude Code docs pages (plugins overview, manifest reference, hooks guide, hooks reference, memory). The other read the five Proxify Agentic Engineering pages (make-it-yours, claude-md, distribution, hooks-playbook, secrets-safety). They told me they fetched all ten pages. They also said some hooks and memory sections came back only as summaries, not word for word.
- I updated `docs/spec.md` to v0.2:
  - I added §0 with what the guides say.
  - Path-scoped rules now go to native `.claude/rules/nsit/<id>.md` files, one channel per rule.
  - Failures now come from `PostToolUseFailure`, because `PostToolUse` fires only on success.
  - `Stop` is now the main way unrecorded decisions get saved.
  - Injected context is written as factual statements, not orders.
  - Session state moved to `${CLAUDE_PLUGIN_DATA}`.
  - Blocking now fails open.
  - The secrets section now includes rendered outputs and states the limits of what the plugin can promise.
  - OQ3 is resolved and OQ7 is narrowed.

**Files changed:**
- `docs/spec.md`
- `.worklog/2026-12-07T163501Z-spec-from-guides.md` (this entry)

**Where it stands:**
Spec v0.2 done. I'm waiting for the person to decide the blocking open questions OQ1, OQ2 and OQ4. A short spike on Bash failure routing (OQ7) is still needed before building Job 4.
