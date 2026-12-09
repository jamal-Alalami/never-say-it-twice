# ADR-0001: Hook-driven memory with a plain-text store in the repo

**Status:** Accepted
**Date:** 2026-12-07
**Deciders:** the entrant (product owner and sole developer)
**Related:** [`docs/spec.md`](../spec.md) v0.3: §0 (guides), §5 (jobs), §6 (storage), §7 (secrets), §12 (OQ1–OQ4 decided)

## Context

We are building a Claude Code plugin that gives Claude a project memory. It is scored on six jobs: remember decisions, expire them, scope them, learn from failures, keep the instructions clean, and block rules that keep getting broken. Several constraints shape the design:

- **How the judges run it:** `./try-plugin` runs it on a project we haven't seen, with `--setting-sources project,local`, auto memory off, and none of our own setup loaded. Only the plugin and the project's own `CLAUDE.md`, `.claude/` settings and rules are present.
- **The secret rule:** any secret in anything we keep between sessions scores **0** for that try.
- **Readable code:** "Plain code … explain any network call." The judges read every entry before running it.
- **Plugin edits:** the plugin may edit `CLAUDE.md`, and the person accepts every change it proposes.
- **Runtime:** it must work on macOS or Linux with only Claude Code installed. `claude` is a native binary, so Node is not guaranteed. `jq` ships with macOS.
- **Time:** the deadline is Wed 9 Dec, 09:00 CET. We have about 1.5 working days.
- **What the platform offers** (Claude Code docs):
  - `PreToolUse` can add `additionalContext` or return a deny.
  - `PostToolUse` fires on success only; failures go to `PostToolUseFailure`.
  - `.claude/rules/*.md` files with `paths:` frontmatter load natively when a matching file is touched.
  - `bin/` is on Claude's Bash PATH.
  - `${CLAUDE_PLUGIN_DATA}` persists for each machine.
  - `SessionEnd` has a 1.5 s budget.
  - `additionalContext` should be written as plain statements.
- **Guidance** (hackathon guides):
  - Each instruction lives in exactly one layer.
  - Keep `CLAUDE.md` under about 200 lines.
  - Hooks enforce; `CLAUDE.md` only suggests.
  - Prefer `Stop` over `UserPromptSubmit` for learning.
  - A hook is only a tripwire for secrets.

We need to decide two things: **how knowledge reaches and leaves Claude** (the hook architecture), and **where and how it is stored**.

## Decision

**1. Hook architecture: command hooks for deterministic work, and the Claude already in the session for judgment.**

| Moment | Mechanism | What it does |
|---|---|---|
| Session start (every `source`) | `SessionStart` command hook → `nsit check` and `nsit index` | Evaluates expiry conditions and anchors; retires or flags stale entries; re-renders native rules; re-renders the `CLAUDE.md` block of project-wide entries; injects only what changed (1,500 characters or less). *Refined in `docs/system-design.md` §3.1.* |
| Each prompt | `UserPromptSubmit`: a regex-only script, under 50 ms | Topic-scoped recall; a factual note when a decision-like phrase appears |
| Before a tool runs | `PreToolUse` on `Bash\|Edit\|Write\|MultiEdit` → `nsit match` | Command-scoped recall (`additionalContext`); **deny** when an enforced check matches; counts violations. Fails **open** |
| File touched | Native `.claude/rules/nsit/<id>.md` with `paths:` | Path-scoped recall through Claude Code's own loader |
| Tool failed | `PostToolUseFailure` on `Bash\|Edit\|Write` | Records the failure (scrubbed) in session state |
| Tool succeeded | `PostToolUse` on `Bash` | Notices a fail-then-fix and notes it; re-checks conditions after git commands |
| End of turn | `Stop` (guarded by `stop_hook_active`) | Blocks once if a decision or a fail-then-fix pair is still unrecorded, so Claude records it |
| Judgment | the `remember` skill and Claude calling `nsit add` | Is it a decision? Extract who, when, why, scope, expiry, anchors and check; supersede or merge |

**There are no model calls of our own in v1, and no network calls.** Each entry reaches Claude through exactly one recall channel. Blocking is a separate layer (a hook enforces, a rule reminds), not a duplicate.

**2. Storage: one markdown file per entry, committed in the project, with a single writer.**

```
<project>/.claude/nsit/memory/<id>-<slug>.md   # YAML frontmatter + body; source of truth (committed)
<project>/.claude/nsit/history.jsonl           # append-only events (committed)
<project>/.claude/nsit/config.json             # thresholds (optional, committed)
<project>/.claude/rules/nsit/<id>.md           # generated from path-scoped entries (committed)
<project>/CLAUDE.md                            # only a <!-- nsit:begin/end --> block (30 lines or less) + accepted line edits
${CLAUDE_PLUGIN_DATA}/sessions/<session_id>/   # per-machine session state; never in the project; pruned after 7 days
```

- **`bin/nsit` (bash + jq) is the only writer.** It does the secret scrubbing, de-duplication and supersede-on-add, rendering, and auditing. Claude never edits the store by hand, and a `PreToolUse` guard warns if it tries.

## Options considered

### Option A: Hooks + in-session judgment + plain-text store in the repo (chosen)

| Dimension | Assessment |
|---|---|
| Complexity | Medium: about 6 hook scripts and one CLI |
| Cost | No extra model or network cost; judgment uses tokens the session spends anyway |
| Scalability | Fine for tens to hundreds of entries. Linear scans in bash stay under 150 ms |
| Familiarity | High: bash, jq and markdown are all readable by judges |

**Pros:**
- Every job maps to an event that is documented to exist.
- Blocking is deterministic.
- The store is diffable and reviewable in git, which shows "what it kept and where it went".
- No network calls to explain.
- It works under `try-plugin`.

**Cons:**
- Capture depends on Claude acting on a factual note or a `Stop` block, which can miss things.
- Bash + jq is clumsy for complex logic.
- Committed memory is visible to teammates; that is intended, but it must never hold secrets.

### Option B: `CLAUDE.md` only (append and edit nested `CLAUDE.md` files)

| Dimension | Assessment |
|---|---|
| Complexity | Low |
| Cost | None |
| Scalability | Poor: files grow past 200 lines, and adherence drops |
| Familiarity | High |

**Pros:** It is the simplest option, and native loading handles folder scope.
**Cons:**
- No who, when or why metadata.
- No expiry or staleness checks.
- No command or task scoping.
- No blocking.
- This is exactly the failure the README describes ("one-day remarks become permanent orders").
- It fails jobs 2, 4 and 6.

### Option C: An MCP server with SQLite and memory tools

| Dimension | Assessment |
|---|---|
| Complexity | High: a server process, a schema, and tool definitions |
| Cost | No network if local, but it needs a runtime (Node or Python) we can't rely on |
| Scalability | Best |
| Familiarity | Medium |

**Pros:** Rich queries, and structured tools for Claude.
**Cons:**
- It still needs hooks for the moments that matter (before a tool, on failure, at session start), so it adds a second system.
- The binary DB is not reviewable in git, which hurts the demo.
- It brings a runtime dependency.
- Memory tools also put more descriptions into context on every turn.

### Option D: Hooks + our own model calls (`prompt` hooks or `claude -p`) for extraction

| Dimension | Assessment |
|---|---|
| Complexity | Medium |
| Cost | Extra model calls on every prompt or turn, billed to the judges' account; adds latency (30 s timeout class) |
| Scalability | Fine |
| Familiarity | Medium |

**Pros:** Capture is more reliable, because it doesn't depend on the main Claude noticing the note.
**Cons:**
- Network calls must be explained.
- It adds latency to every turn.
- It costs the judges' quota.
- It is harder to test deterministically.
- **We keep it for Extension 4 (replay) only.**

### Storage sub-options

| Option | Verdict |
|---|---|
| **One `.md` per entry, committed in the project** | **Chosen**: human-readable, each entry shows as its own diff, and it can be edited in review |
| A single `memory.jsonl` | Rejected: merge conflicts, unreadable diffs |
| SQLite | Rejected: binary, needs a runtime, not reviewable |
| `${CLAUDE_PLUGIN_DATA}` only (outside the repo) | Rejected as the source of truth: per machine, lost on uninstall, invisible in the demo. **Used for session state only.** |
| Inject everything through hooks (no native rules) | Rejected for path scope: native `paths:` loading is documented, works under `try-plugin`, and makes "where it went" visible |

## Trade-off analysis

- **Reliability against cost (A against D).** Our own model calls would make capture more dependable, but they add latency, cost and network calls the judges must review. We accept the risk of missed captures and reduce it in two ways: the `Stop` check, and making the cheap regex net wide. Because the `Stop` check only fires when something is unrecorded, a false hit costs one short extra turn, not a model call on every prompt.
- **Determinism where it matters.** Blocking (job 6), expiry (job 2) and secret scrubbing must never depend on a model's judgment, so they are plain scripts. Only "is this a decision?" and "is this a duplicate?" go to Claude.
- **Visibility against privacy.** Committing the store makes it reviewable and shareable, which is good for the judges and for teams. But anything stored becomes as public as the repo. That raises the bar on secrets, which is why there is a single writer that scrubs everything and an `nsit audit`.
- **Native rules against hook injection for paths.** Native rules load at most once per session and only on file access. Bash `cat` counts, but `grep -r` may not. We accept that, because hook injection for every `Read` would duplicate the channel and spend context.
- **Bash + jq against a real language.** It is less pleasant to write, but it has no runtime dependency and is readable. We keep `nsit` small, with functions per subcommand, and fail open with a clear message if `jq` is missing.

## Consequences

**Easier:**
- Testing each job in isolation, since every job maps to a named hook or subcommand.
- Showing "what it kept and where it went", with `git diff` on `.claude/nsit/` and `.claude/rules/nsit/`.
- Reviewing the code: no network, no daemons, no binaries.

**Harder:**
- Capture quality depends on wording the factual notes and the `remember` skill well. This needs iteration through `try-plugin`.
- Similarity checks for de-duplication in bash are crude. Claude does the final judgment on near matches.
- Generated files in the project (`.claude/rules/nsit/`) must be kept in sync. `nsit check` re-renders them at every session start.

**To revisit:**
- OQ7: confirm by experiment that a non-zero Bash exit reaches `PostToolUseFailure`. If it doesn't, read the exit code from `PostToolUse`'s `tool_response`.
- Whether the regex capture net is too noisy or too quiet once we run real sessions.
- Whether to add `prompt` hooks (Option D) for Extension 4 later.

## Action items

1. [ ] Spike OQ7: a logging plugin with `PreToolUse`, `PostToolUse`, `PostToolUseFailure` and `InstructionsLoaded`; run a failing and a passing Bash command; record the payloads.
2. [ ] Scaffold `solution/`: `hooks/hooks.json`, `bin/nsit`, `skills/remember/SKILL.md`, commands; run `claude plugin validate solution`.
3. [ ] `nsit` core: `add` (with scrub, supersede and render), `match`, `check`, `index`, `audit`.
4. [ ] Wire the hooks as in the Decision table, all as script files, failing open.
5. [ ] Scenario suite S0–S6 through `./try-plugin` on two sample projects.
6. [ ] README: what the plugin writes where (this ADR's storage table), no network calls, and advice to use `permissions.deny` and the sandbox for keeping secrets out of context.
