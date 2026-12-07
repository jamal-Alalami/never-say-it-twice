# System design: nsit (Never say it twice)

**Status:** draft for review · 2026-12-07
**Builds on:** [`spec.md`](spec.md) v0.3 (the what) and [ADR-0001](adr/0001-hook-and-storage-design.md) (the hook and storage choices).
This document covers the **how**: the components, data flow, contracts, data model, algorithms, failure handling and limits. It is detailed enough to plan and build from.

---

## 1. Requirements

### Functional (from the spec's six jobs plus G0)

| ID | It must |
|---|---|
| F1 | Capture a decision, rule, lesson or fact with who, when, why, scope, expiry, anchors and an optional check |
| F2 | Recall an entry only in its scope: a path, a command, a topic, or project-wide |
| F3 | Retire entries whose condition is met; flag entries whose anchors moved |
| F4 | Turn a fail-then-fix within a session into a lesson |
| F5 | Supersede instead of append; keep the managed text bounded |
| F6 | Count violations and deny the tool call once a threshold is reached |
| F0 | Never persist a secret |

### Non-functional

| Concern | Target |
|---|---|
| Hook latency | p95 under 150 ms for `PreToolUse` and `UserPromptSubmit`; under 500 ms for `SessionStart` |
| Context cost | `SessionStart` 1,500 characters or less; each `PreToolUse` injection 600 characters or less; an entry is shown at most once per session |
| Availability | **Fails open.** A broken plugin never stops the person working. It only stops remembering |
| Portability | macOS and Linux, with `bash` 3.2+ (the macOS default), `jq` 1.6+ and `git` (optional). No Node, no Python |
| Footprint | Store of 500 entries or fewer; `history.jsonl` 1 MB or less before `tidy` compacts it |
| Auditability | Plain text only; no network calls; every write is logged in `history.jsonl` |

### Constraints

Solo; about 1.5 days; the judges run `./try-plugin` (project and local settings sources, no auto memory); the person accepts every proposed change.

### Assumptions (to verify)

- **A1:** a non-zero exit from `Bash` reaches `PostToolUseFailure` (OQ7 spike).
- **A2:** `CLAUDE_ENV_FILE` (available to `SessionStart`) can export variables into Claude's Bash tool environment.
- **A3:** `jq`'s `test()` uses Oniguruma regex, which is good enough for command checks.

---

## 2. High-level design

```
                        ┌──────────────────────── Claude Code session ─────────────────────────┐
  person ──prompt──►    │ UserPromptSubmit ─┐                                                  │
                        │ SessionStart ─────┤                                                  │
                        │ PreToolUse ───────┤   hooks/hooks.json                               │
                        │ PostToolUse ──────┼──► "${CLAUDE_PLUGIN_ROOT}/bin/nsit" hook <event>  │
                        │ PostToolUseFailure┤         │  (stdin: event JSON, stdout: hook JSON) │
                        │ Stop ─────────────┘         │                                        │
                        │                             ▼                                        │
                        │  Claude ──Bash: `nsit add …`──►  bin/nsit (CLI) ◄── skills/remember   │
                        │          (bin/ is on PATH)    │                       commands/*       │
                        └───────────────────────────────┼──────────────────────────────────────┘
                                                        │ lib/: scrub · store · match · cond · render · lock
                     ┌──────────────────────────────────┼───────────────────────────────┐
     PROJECT (git)   │ .claude/nsit/memory/*.md   ◄─────┤ (only writer)                  │
                     │ .claude/nsit/history.jsonl ◄─────┤                                │
                     │ .claude/rules/nsit/*.md    ◄─────┤ render (path-scoped)           │
                     │ CLAUDE.md <!-- nsit:begin…end --> ◄┘ render (project-wide)        │
                     └──────────────────────────────────────────────────────────────────┘
     MACHINE         ${CLAUDE_PLUGIN_DATA}/projects/<hash>/index.json        (cache)
                     ${CLAUDE_PLUGIN_DATA}/projects/<hash>/sessions/<sid>/    (session state)
                     ${CLAUDE_PLUGIN_DATA}/nsit.log                           (scrubbed diagnostics)
```

**A single entry point.** Every hook calls `bin/nsit hook <event>`, so all the logic lives in one tested CLI, and `hooks.json` holds only script paths (no inline one-liners). Claude calls the same binary for writes. That gives one code path for scrubbing.

### Plugin layout (`solution/`)

```
.claude-plugin/plugin.json
hooks/hooks.json
bin/nsit                    # dispatcher: subcommands + `hook <event>`
lib/
  common.sh                 # paths, project root, data dir, logging, fail-open trap
  json.sh                   # jq wrappers, frontmatter read/write
  scrub.sh                  # secret patterns, .env value redaction, audit
  store.sh                  # load/save entries, ids, index cache, history append
  match.sh                  # scope and check matching
  cond.sh                   # expiry conditions and anchor checks
  render.sh                 # .claude/rules/nsit/*, CLAUDE.md managed block
  lock.sh                   # mkdir-based lock (no flock on macOS)
skills/remember/SKILL.md    # when and how to capture; field guide; examples
commands/recall.md  forget.md  allow.md  tidy.md  history.md
tests/                      # bats-free bash tests + scenario scripts (not loaded by Claude Code)
```

---

## 3. Data flow, moment by moment

### 3.1 Session start
1. Make sure `jq` exists. If it doesn't, return a one-time `systemMessage` ("nsit is off: install jq") and exit 0.
2. Write `NSIT_PROJECT`, `NSIT_SESSION` and `NSIT_DATA` to `CLAUDE_ENV_FILE`, so `nsit` run from Claude's Bash knows its session (A2). The fallback is in §5.3.
3. Rebuild `index.json` if any memory file is newer than it.
4. `cond.check_all`: evaluate expiries and anchors. This changes statuses (`retired` or `stale`) and appends to history.
5. `render.all`: write the `.claude/rules/nsit/*.md` files for live path-scoped entries and delete the rest. Rewrite the `CLAUDE.md` managed block from the live project-wide entries.
6. Output `additionalContext`: a status line plus **changes only**, for example "Retired R-004 (condition met: redesign merged). Stale: R-009 refers to config/app.yml, which no longer exists." Then a one-line pointer to `/nsit:recall`.
   - Project-wide entries come in through the `CLAUDE.md` block, which loads natively, so they are **not** repeated here (one channel each).
   - On `source=compact`, re-inject the list of entries recorded in *this* session, since the compaction may have dropped them.

### 3.2 Prompt submitted
- **Topic recall:** match live topic-scoped entries whose `topics` keywords appear in the prompt (whole words, case-insensitive) and that were not shown yet. Inject them.
- **Capture hint:** if a decision phrase regex matches, set `pending.decision=1` in session state and inject a plain-statement note: *"This message may state a project decision; the remember skill records decisions with their reason."*
- Never block. Regex only; no model call.

### 3.3 Before a tool runs (`Bash|Edit|Write|MultiEdit`)
```
input  → subject = (Bash) tool_input.command | (Edit/Write) relpath(tool_input.file_path)
       → store-guard: Edit/Write into .claude/nsit/** or .claude/rules/nsit/** → note "use nsit" (no deny)
       → hits = live entries where check matches subject  ─┐
                                                           ├─► for each check hit: violations++ (history: violation)
       → recall = live command-scoped entries matching ────┘
decide → if a check hit is enforced (enforce=block, or violations ≥ block_after)
            and there is no allow-once token for (id, session):
              permissionDecision=deny, reason = rule + who/when/why + the alternative
         elif recall not yet shown: additionalContext = rendered entries (600 chars or less); mark shown
         else: no output
```
Path-scoped *recall* is native (rules files). This hook only *enforces* path checks, so nothing is injected twice.

### 3.4 After a tool fails or succeeds
- `PostToolUseFailure`: append `{t, tool, subject (scrubbed), error_head (scrubbed, 300 chars or less)}` to `failures.jsonl`.
- `PostToolUse` on `Bash`:
  - (a) If `subject` starts `nsit add`, clear `pending.decision` and mark the matching failures as resolved.
  - (b) Otherwise, if it is similar to an unresolved failure (same first word or tool, or a shared path or package token, within the last 10 calls), set `pending.lesson` and inject a note naming both commands.
  - (c) If it matches `^git (merge|pull|rebase|checkout|switch|commit)`, run `cond.check_all` and inject any status changes.

### 3.5 End of turn
```
if stop_hook_active → exit 0
if (pending.decision or pending.lesson) and not pending.nudged_this_turn:
   set nudged; output {decision:"block", reason:"Unrecorded: <decision phrase | fail→fix pair>. Record with nsit add, or reply 'skip'."}
else exit 0
```
The pending flags reset when the next prompt comes in, so a skipped capture never nags twice.

### 3.6 Capture (Claude through the skill)
`nsit add` reads JSON on stdin and runs this pipeline: **scrub** → **validate** → **normalise** (globs to regexes; anchors made relative) → **dedupe or supersede** → **assign id** → **write file** → **history** → **re-index** → **render** → **audit the written file** (on a hit: delete it, history `rejected`, exit 3). On success it prints `{id, status, superseded:[…], candidates:[…]}`. `candidates` lists near-duplicates for Claude to judge, through `nsit supersede <old> <new>` or `nsit keep`.

---

## 4. Contracts

### 4.1 `nsit` CLI (Claude-facing)

| Command | Input | Output (stdout JSON) | Exit codes |
|---|---|---|---|
| `nsit add` | entry JSON on stdin (§6) | `{id, status, superseded, candidates}` | 0 ok · 2 invalid · 3 refused (secret) |
| `nsit recall [query] [--path P] [--all]` | — | entries (text summary for humans; `--json`) | 0 |
| `nsit forget <id> [--reason R]` | — | `{id, status:"retired"}` | 0 · 4 not found |
| `nsit supersede <old> <new>` / `nsit keep <id> <id>` | — | `{ok}` | 0 · 4 |
| `nsit allow <id>` | — | refuses: only the person can allow. The token is written by the `prompt` hook when the person's prompt says `allow <id>` | **5** |
| `nsit check` | — | `{retired:[…], stale:[…]}` | 0 |
| `nsit tidy` | — | `{duplicates, contradictions, stale, unused, no_check}` | 0 |
| `nsit history [id]` | — | events | 0 |
| `nsit audit` | — | `{clean:bool, files:[…]}` (never prints the matched value) | 0 clean · 3 hits |
| `nsit hook <event>` | Claude Code hook JSON on stdin | Claude Code hook JSON, or nothing | **always 0** (fail open) |

### 4.2 `hooks.json`

```json
{ "hooks": {
  "SessionStart":       [{ "hooks": [{ "type": "command", "command": "\"${CLAUDE_PLUGIN_ROOT}/bin/nsit\" hook session-start", "timeout": 10 }] }],
  "UserPromptSubmit":   [{ "hooks": [{ "type": "command", "command": "\"${CLAUDE_PLUGIN_ROOT}/bin/nsit\" hook prompt", "timeout": 5 }] }],
  "PreToolUse":         [{ "matcher": "Bash|Edit|Write|MultiEdit", "hooks": [{ "type": "command", "command": "\"${CLAUDE_PLUGIN_ROOT}/bin/nsit\" hook pre-tool", "timeout": 5 }] }],
  "PostToolUse":        [{ "matcher": "Bash", "hooks": [{ "type": "command", "command": "\"${CLAUDE_PLUGIN_ROOT}/bin/nsit\" hook post-tool", "timeout": 5 }] }],
  "PostToolUseFailure": [{ "matcher": "Bash|Edit|Write|MultiEdit", "hooks": [{ "type": "command", "command": "\"${CLAUDE_PLUGIN_ROOT}/bin/nsit\" hook post-tool-failure", "timeout": 5 }] }],
  "Stop":               [{ "hooks": [{ "type": "command", "command": "\"${CLAUDE_PLUGIN_ROOT}/bin/nsit\" hook stop", "timeout": 5 }] }]
}}
```

### 4.3 Hook outputs used

| Event | Fields we emit |
|---|---|
| SessionStart | `hookSpecificOutput.additionalContext`; `systemMessage` (only for the "jq missing" notice) |
| UserPromptSubmit | `hookSpecificOutput.additionalContext` |
| PreToolUse | `hookSpecificOutput.permissionDecision: "deny"` + `permissionDecisionReason`, **or** `hookSpecificOutput.additionalContext` |
| PostToolUse / PostToolUseFailure | `hookSpecificOutput.additionalContext` |
| Stop | `decision: "block"` + `reason` |

All injected text is plain statements of fact, with no "SYSTEM:" or imperative framing.

---

## 5. Data model

### 5.1 Entry file: `.claude/nsit/memory/<id>-<slug>.md`

The frontmatter is **JSON inside `---` fences**. JSON is valid YAML, so it stays readable as frontmatter, and `jq` can parse it directly, with no YAML parser in bash.

```markdown
---
{
  "id": "R-012", "kind": "rule", "subject": "package-manager", "status": "live",
  "said_by": "user", "author": "<git user.name or null>",
  "at": "2026-12-07T16:40:00Z", "commit": "abc1234", "session": "5f1c…",
  "why": "npm breaks the pnpm workspace lockfile",
  "scope": { "paths": [], "path_re": [], "commands": ["^npm( |$)"], "topics": ["install","dependency"] },
  "expires": { "kind": "manual" },
  "anchors": ["pnpm-workspace.yaml"],
  "check": { "tools": ["Bash"], "pattern": "^npm( |$)", "alternative": "pnpm …" },
  "enforce": "block_after", "violations": 2, "superseded_by": null,
  "last_used": "2026-12-07T17:02:00Z"
}
---
Use pnpm, never npm.
```

- **Ids:** `D-` decision, `R-` rule, `L-` lesson, `F-` fact, then a zero-padded counter taken from the highest existing one (under a lock).
- **`kind` and channel** are derived from the scope:
  - has `paths` → native rule file;
  - has `commands` or `topics` → hooks;
  - none of these → project-wide (`CLAUDE.md` block).
- **`expires.kind`:** `manual` · `until_date{date}` · `until_branch_merged{branch, into?}` · `until_file_exists{path}` · `until_file_gone{path}` · `until_commit_matches{pattern}`.
- **`enforce`:** `remind` · `block_after` (uses `config.block_after`, default 2) · `block`.
  - `block` is only allowed when a `check` exists. Phrases like "never" or "don't ever" default to `block`.

### 5.2 `history.jsonl` (committed, append-only)
`{"t":"…","ev":"add|supersede|retire|stale|unstale|violation|deny|allow|rejected|render","id":"R-012","detail":"…(scrubbed)"}`

### 5.3 Session state: `${NSIT_DATA}/projects/<sha1(project path)>/sessions/<sid>/`
`shown.txt` (ids) · `failures.jsonl` · `pending.json` `{decision, lesson, nudged}` · `allow.txt` (allow-once ids).
- `sha1` comes from `shasum` (macOS) or `sha1sum` (Linux).
- Sessions older than 7 days are pruned at session start.
- **Fallback when A2 fails:** `nsit` run from Claude's Bash has no session id. Writes still work, since they need only the project. The `PostToolUse` hook notices the `nsit add` command and clears the pending flags itself, so the session link isn't needed.

### 5.4 Index cache: `…/projects/<hash>/index.json`
An array of all entries' frontmatter, plus `mtime`. It is rebuilt when `find .claude/nsit/memory -newer index.json` returns anything. Hooks read only this file, so they make one `jq` call instead of N file parses.

### 5.5 Rendered outputs
- `.claude/rules/nsit/<id>.md`:
  ```
  ---
  paths:
    - "src/pages/billing/**"
  ---
  <text>
  ```
  followed by a line: *Why: … (you, 2026-12-07, R-007). Expires when redesign is merged.*
- **The `CLAUDE.md` block**, between `<!-- nsit:begin -->` and `<!-- nsit:end -->` (the comments are stripped from context, so they cost nothing). It has a heading line plus one line per live project-wide entry, sorted by violations, then `last_used`, up to **30 lines**; the overflow becomes "+N more: `nsit recall`". If the file or block doesn't exist yet, the block is appended at the end.
- **Lines the person wrote are never touched by `nsit`.** When an entry contradicts one, Claude edits it with its own `Edit` tool, so the change is visible and accepted.

---

## 6. Key algorithms

**Glob to regex** (done once, at `add`): `**/` → `(.*/)?`, `**` → `.*`, `*` → `[^/]*`, `?` → `[^/]`; other regex characters are escaped; the result is anchored as `^…$`.

**Dedupe / supersede** (in `add`):
1. Same `subject` and overlapping scope → **auto-supersede** the old entry (status `superseded`, `superseded_by`), and report it.
2. Otherwise, compute the Jaccard similarity of normalised word sets (lowercase, stop-words removed) against live entries. **0.6 or more** → refuse as a duplicate and return the existing id. **0.3 to 0.6** → keep, but return `candidates` for Claude to judge.

**Topic match:** whole-word, case-insensitive matching of `topics` in the prompt (`jq test("\\b(kw1|kw2)\\b";"i")`).

**Fail-then-fix similarity:** the same `tool`, and for Bash the same first word, *or* a shared token from {the second word, a path, a `--filter`/`-p` value}, within the last 10 failures of the session.

**Conditions:**

| kind | true when |
|---|---|
| `until_date` | today ≥ date (UTC) |
| `until_branch_merged` | `git merge-base --is-ancestor <branch> <into or default HEAD branch>`; a branch that is missing remotely and locally counts as merged only if `git log --grep "Merge.*<branch>"` finds it |
| `until_file_exists` / `until_file_gone` | `test -e` |
| `until_commit_matches` | `git log -1 --grep=<pattern>` is not empty |

**Anchors:** a path anchor is missing → `stale`. A `sym:` anchor → `git grep -q -F` (or `grep -rqF` without git) finds nothing → `stale`. When the anchor comes back, the entry is `unstale`d automatically.

---

## 7. Secret handling (implementation of spec §7)

```
any string field ─► scrub.patterns  (check's family: sk-, ghp_, github_pat_, AKIA, xox?-, PEM, URL credentials (`scheme://` + `user:password` + `@`), Bearer, npm_;
                                     + JWT eyJ…, KEY=… / "token": "…" pairs, high-entropy ≥ 20 chars)
                 ─► scrub.env_values (literal values from <project>/.env*, read at call time, held in memory only, length ≥ 6)
                 ─► replace with [redacted:<kind>]
after write      ─► scrub.audit(file) → any hit ⇒ delete the file, history "rejected", exit 3, tell Claude to rephrase
```
- This applies to entries, history details, rendered rules, the `CLAUDE.md` block, `failures.jsonl` and `nsit.log`.
- Raw hook stdin is never written.
- `nsit audit` runs in the test suite and can run in CI. Its regexes are a **superset** of `./check`'s, so anything `./check` would flag, we flag first.

---

## 8. Failure handling

| Failure | Behaviour |
|---|---|
| `jq` missing | Every hook exits 0; `SessionStart` shows a one-time `systemMessage`; `nsit add` exits 2 with an install hint |
| Script error or timeout | A `trap` in `common.sh` logs the error (scrubbed) and exits 0 with no output. The tool call goes ahead (**fail open**) |
| Malformed entry file | Skipped by the index with a log line; `nsit tidy` reports it |
| Concurrent hooks (parallel tool calls) | Writes take `lock.sh` (`mkdir` on `.claude/nsit/.lock`, wait 2 s, then give up with a log line). Reads use the immutable index snapshot |
| No git | Git conditions are treated as `manual`; `commit` is null; anchors use `grep` |
| Store missing | Created lazily on the first `add`; hooks return nothing |
| Stop loop | `stop_hook_active` guard, plus a once-per-turn `nudged` flag |
| Resumed session | Injected context is replayed by Claude Code. Our `shown.txt` persists per session id, so nothing is injected twice |

---

## 9. Scale, performance, observability

**Load per session:** 1 SessionStart, about 10–50 prompts, about 50–300 tool calls. With 500 entries, `index.json` is about 250 KB, and one `jq` pass takes about 20–40 ms. Bash start-up plus sourcing `lib/` adds about 10 ms. That gives a p95 well under the 150 ms target. `cond.check_all` runs git once per condition, which is fine at session start.

**Growth limits and what to revisit:**
- Past about 2,000 entries, the Jaccard dedupe (O(n) per add) and the index size become noticeable. We would then shard the index by channel, or move to a small compiled helper.
- `history.jsonl` grows without bound. `nsit tidy --compact` folds old events into per-entry summaries once it passes 1 MB.
- Many path-scoped entries mean many rule files. That's fine for Claude Code, but noisy in git. If it grows, group them per folder.

**Observability:**
- `nsit status`: counts by status and channel, the last 10 history events, and whether `jq` and git are present.
- `${NSIT_DATA}/nsit.log`: one scrubbed line per hook run (event, ms, outcome). `NSIT_DEBUG=1` adds the matched ids.
- **Tests** add an `InstructionsLoaded` logging hook (test-only, not shipped) to prove that native rules loaded only on `path_glob_match` for the right files.

---

## 10. Trade-offs made here (beyond the ADR)

| Choice | Over | Because | Revisit when |
|---|---|---|---|
| JSON frontmatter | YAML frontmatter | no YAML parser in bash; still valid YAML | a hand-editing complaint |
| Project-wide entries in the `CLAUDE.md` block, **not** the `SessionStart` index | Injecting through the hook | One channel each (distribution guide); it survives without the plugin; it shows Job 5 visibly in `CLAUDE.md` | the block gets too contested, or the person dislikes generated text in `CLAUDE.md` |
| `nsit` writes its own block directly; Claude edits the person's lines | Everything through Claude's `Edit` | The block is plugin-owned and regenerated, while the person's lines need visible, accepted edits | the judges expect every write to be proposed |
| A single dispatcher binary | One script per hook | One code path for scrubbing and locking; easier to test | never, likely |
| `CLAUDE_ENV_FILE` to link Bash calls to the session | Guessing the data dir | Documented mechanism | A2 fails (the fallback in §5.3 covers it) |
| Jaccard plus Claude's judgment | Embeddings | No runtime, no network | false duplicates appear in tests |
| Failing open | `onFailure: block` | A memory plugin must never stop work | never for recall; maybe for blocking, if judges show bypasses |

---

## 11. Open items feeding the plan

1. **Spike** A1 and A2 (failure routing; `CLAUDE_ENV_FILE` reaching Bash): about 20 min, first.
2. Confirm `jq` regex flags on macOS `/usr/bin/jq` (A3).
3. Build order, from leaves up: `common/json/lock` → `scrub` (+ tests) → `store/add` → `match` + `pre-tool` hook → `cond/check` + `render` → `post-tool*` + `stop` → skill and commands → scenarios S0–S6.
