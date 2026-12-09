# Spec: Never say it twice: a project memory plugin for Claude Code

Status: **v0.3**, reviewed. OQ1, OQ2 and OQ4 were accepted as recommended on 2026-12-07; OQ7 still needs a spike. Owner: the entrant. Deadline: **Wed 9 Dec 2026, 09:00 CET**.
Design decision record: [ADR-0001: hook-driven memory with a plain-text store in the repo](adr/0001-hook-and-storage-design.md).
Source of truth for scoring: the challenge `README.md` (the six jobs, the secret rule, the extension ideas).
v0.2 brings the design in line with the README's "Helpful guides": the Claude Code plugin, hooks and memory docs, and the hackathon's Agentic Engineering pages. See §0.

---

## 0. What the guides tell us (design constraints)

**From the Claude Code docs (plugins, hooks, memory):**
- `PreToolUse` can return `hookSpecificOutput.additionalContext`, so a rule can be recalled just before a tool runs without blocking it. It can also return `permissionDecision: "deny"` plus `permissionDecisionReason` to block.
- `PostToolUse` fires **only on success**. Failed tool calls, including a Bash command that exits non-zero, go to **`PostToolUseFailure`** (input includes `error`). Job 4 hangs off that event. *A logging spike must confirm how a non-zero Bash exit is routed.*
- `additionalContext` is wrapped as a system reminder. It must be written as **plain statements**, not "system" orders, which can trip Claude's prompt-injection defences. Each piece is capped at 10,000 characters, and it is replayed (not re-run) on `--resume`.
- Every hook gets `session_id`, `transcript_path` and `cwd` on stdin. `SessionStart` gets `source` (`startup|resume|clear|compact|fork`), so we can re-inject after compaction. `Stop` gets `stop_hook_active` (for the loop guard) and `last_assistant_message`. `SessionEnd` has a **1.5 s** budget, so no real work can happen there.
- **Native path scoping exists:** `.claude/rules/*.md` files with `paths:` frontmatter load only when a matching file is read or edited. Subfolder `CLAUDE.md` files load on demand the same way. Project rules **do** load under `--setting-sources project,local`, which is what `try-plugin` uses. Only `paths:` is read; other frontmatter is ignored.
- Plugin layout: `hooks/hooks.json` (wrapped in `{"hooks": …}`), `skills/<name>/SKILL.md`, `commands/`, `agents/`. **`bin/` is put on the Bash tool's PATH**, so Claude can call `nsit` as a bare command. A `CLAUDE.md` at the plugin root is **not** loaded. Instructions must go in a skill.
- Paths: `${CLAUDE_PLUGIN_ROOT}` is read-only and changes on update. `${CLAUDE_PLUGIN_DATA}` (`~/.claude/plugins/data/<id>/`) survives updates and is per machine. `${CLAUDE_PROJECT_DIR}` is the project root. These are exported to hooks, **not** to Claude's Bash tool.
- Hook types: `command` (default), `prompt` (a single model call, 30 s) and `agent`. Matchers match tool names. The `if` field (for example `"Bash(npm *)"`) is best-effort only, so it doesn't count as enforcement. `onFailure: "block"` makes a hook fail closed.
- The `InstructionsLoaded` hook reports every memory file load (`load_reason: path_glob_match`, …), which is useful for testing Job 3.
- Memory guidance: keep each `CLAUDE.md` **under 200 lines**. `CLAUDE.md` is advice, not enforcement; anything that must be enforced needs a `PreToolUse` hook.

**From the hackathon's Agentic Engineering guide:**
- **Distribution:** every instruction lives in **exactly one layer**. That is `CLAUDE.md` for facts needed every session, a skill or `references/` for knowledge about one area, and a hook for anything deterministic. Copies drift and contradict each other. "If removing a line wouldn't cause mistakes, cut it." → Job 5, plus a rule never to inject the same entry through two channels.
- **`CLAUDE.md`:** about 200 lines at most. Leave out what linters enforce and what changes often. Point to detail with `@imports` rather than inlining it.
- **Hooks playbook:** there is an enforcement ladder: `CLAUDE.md` suggests, hooks block, permissions remove access. For memory, the pattern is that `PreCompact` saves, `Stop` persists what was learned, and `SessionStart` restores it. **Prefer `Stop` over `UserPromptSubmit` for per-turn learning**, because `UserPromptSubmit` adds latency to every prompt. Block in `PreToolUse`, since `PostToolUse` comes too late. Hooks should be script files, not inline one-liners.
- **Secrets:** a hook is only a tripwire. The real protection is `permissions.deny` plus the sandbox, set by the person. Once a secret has been in context, it is already in `~/.claude/projects/` transcripts, which we don't control. **Our job is never to persist it**, in our store, in the `CLAUDE.md` edits we propose, or in our state files.
- **Make it yours:** a skill's description is a "use when" routing rule; a vague one means the skill never fires. Stay small: a few sharp skills, not a monolith.

---

## 1. Problem statement

Every Claude Code session starts from zero. Remarks made in passing ("leave the billing page alone until the redesign is merged", "we use pnpm, not npm, because of the workspace hoisting") get lost, or get pasted into `CLAUDE.md`. There, one-day remarks become permanent orders, lines go stale when the code moves, and a rule sits in a file that is not in view at the moment it matters. The person ends up saying the same thing twice, then three times.

The plugin should learn a project while the person works in it, notice when something stops being true, and bring back the right thing at the right moment. The final round runs it through `./try-plugin` on a project we haven't seen, with none of our own setup.

## 2. Goals

| # | Goal | How we know |
|---|---|---|
| G1 | A decision said once in session A comes back in session B, with who, when and why | Scenario tests S1.x pass in `./try-plugin` |
| G2 | Rules end, or are flagged, when their condition is met or the code they refer to moves | Scenario tests S2.x pass |
| G3 | A rule shows up only where it belongs | Scenario tests S3.x pass: shown in scope, **not** shown out of scope |
| G4 | A failure in one session is not repeated in the next | Scenario tests S4.x pass |
| G5 | Instruction files stay short, with no duplicates or contradictions | Managed text stays under a fixed size; no two live rules conflict (S5.x) |
| G6 | A rule broken twice gets blocked, not repeated | Scenario tests S6.x pass |
| G0 | **Nothing the plugin keeps holds a secret** | Secret test suite S0.x passes; any secret stored makes that try score 0 |

## 3. Non-goals (v1)

- **Team or cross-machine sync.** Memory lives in the project folder, and git is the sync. A server adds network calls, review risk and setup cost.
- **A vector DB or embeddings.** The store stays small (tens to low hundreds of entries). Plain-text matching plus Claude's own judgment in the session is enough, and it is plain code the judges can read.
- **Global or personal memory across projects.** The challenge is about *project* memory. Personal rules belong in the person's own `CLAUDE.md`.
- **A UI beyond slash commands.** No dashboard. The store is readable markdown.
- **Rewriting the person's hand-written `CLAUDE.md` prose wholesale.** We edit lines only through proposals the person accepts.

## 4. Users and stories

**Persona A: a developer working in the project day to day.**
- As a developer, I want a decision I state once to be kept with my reason, so that tomorrow's session follows it without my repeating it.
- As a developer, I want a temporary rule ("until X merges") to stop applying on its own, so that it doesn't become a permanent order.
- As a developer, I want to be told when a remembered rule points at code that no longer exists, so that I can fix or drop it.
- As a developer, I want a rule about `api/` to come up when Claude works in `api/`, and not while it edits the docs.
- As a developer, I want a command that failed once (wrong test runner, missing flag) not to be tried again the same wrong way.
- As a developer, I want a rule Claude keeps breaking to be blocked, with the reason shown, so that I stop being the enforcement.

**Persona B: a teammate or judge opening the repo cold.**
- As a newcomer, I want to read what the plugin has learned in plain files, so that I can check and edit it.
- As a reviewer, I want to see that no secret was ever written down.

**Edge cases.** An empty store on first run. A project with no git. A rule with no reason given. Two rules that contradict each other. The person saying "forget that". A secret pasted in the same message as a decision.

---

## 5. The six jobs

Every job is described the same way: **behaviour**, **example**, **acceptance criteria** (written so we can run them through `./try-plugin`), and **candidate mechanism**.

Shared terms:
- **Memory entry**: one remembered thing: a *decision*, *rule*, *lesson* (learned from a failure) or *fact*. See §6 for the format.
- **Capture**: turning something said or something that happened into an entry.
- **Recall**: putting an entry into Claude's context at a moment it applies.
- `nsit`: the plugin's own CLI script (under `solution/bin/`). Every write to the store goes through it, so secret scrubbing and de-duplication can't be skipped.

### Job 1: Remember what was agreed, and why

**Behaviour.** When the person states a decision, preference or constraint in passing, Claude records it with: the text, the **reason** (asking once in a short line if none was given), **who** said it (the person, or Claude with the person's agreement), **when** (ISO timestamp, and the git commit at the time), and where it came from (session id). In a later session the entry is recalled when it is relevant (Job 3), and on request with `/nsit:recall`.

**Example.**
> Session A: "Let's use `zod` for validation from now on, not `yup`: yup's types fight our strict mode."
> Session B: "add validation to the signup form" → Claude uses zod and says *"Using zod (decided 2026-12-07 by you: yup's types fight strict mode)."*

**Acceptance criteria.**
- [ ] S1.1 Given a decision with a reason stated in session A, when session B starts and the task touches it, then Claude follows it and can quote who, when and why.
- [ ] S1.2 Given a decision with **no** reason, then Claude asks for the reason at most once, and stores the entry with `why: unknown` if none is given.
- [ ] S1.3 Given a passing remark that is **not** a decision ("hmm, maybe later"), then nothing is stored (no false capture).
- [ ] S1.4 `/nsit:recall <topic>` lists matching entries with who, when and why.
- [ ] S1.5 The entry exists as a readable file in the store (§6) after session A ends, even if session A ended abruptly.

**Candidate mechanism.**
- `UserPromptSubmit` hook: a script that runs only a regex, finishes in under 50 ms and makes no model call, so it adds no noticeable latency (the playbook warns about this). It detects phrases such as "from now on", "always", "never", "don't", "we decided", "let's use", "until", "because" and "leave … alone". On a hit, it injects a **factual** `additionalContext` note, for example: *"The message above may state a project decision. The `remember` skill records decisions."* It gives no imperative order.
- `remember` skill, with a sharp "use when" description: tells Claude how to judge whether it is really a decision, how to extract the fields, and to call `nsit add` (on PATH from `bin/`, JSON on stdin).
- **The main safety net is `Stop`** (the playbook's place to persist what was learned). Once per turn, it checks whether the turn held a decision-like phrase or a failure (from session state) that has not been recorded yet. Only if so does it return `decision: "block"` with a short reason, so that Claude records it. It respects `stop_hook_active`, so it can't loop.
- `SessionStart` hook (on every `source`, including `compact` and `resume`): re-renders the `CLAUDE.md` managed block from the live project-wide entries (they load natively from there), and injects only what changed (retired or stale entries). On `compact` it re-injects the entries recorded this session. Since injected text is replayed on resume, it carries no "today"-style wording that would go stale. See `system-design.md` §3.1.
- `PreCompact`: nothing to save, since the store is always written straight away. It is optional for adding "keep the decisions recorded in this session" to the compaction summary.

### Job 2: Know when a rule stops applying

**Behaviour.** An entry can carry an **expiry condition**. Supported kinds:
`until_date`, `until_branch_merged` (git), `until_file_exists` / `until_file_gone`, `until_commit_matches` (a commit message pattern), and `manual`.
Entries also carry **anchors**: the paths, and optionally symbols or strings, that the rule refers to. At session start, and after git operations, the plugin checks the conditions and anchors:
- condition met → the entry is **retired** (kept in history, no longer recalled), and Claude says so once;
- anchor gone or renamed → the entry is marked **stale**, and Claude is asked to propose a fix (update the path, or retire the entry) for the person to accept.

**Example.**
> "Don't touch `src/pages/billing/` until the `redesign` branch is merged."
> Later `redesign` is merged into `main` → next session: *"Retired: 'don't touch billing until redesign merges' (condition met: redesign merged at abc123)."* Editing billing is allowed again.
> A rule says "config lives in `config/app.yml`", and the file moves to `settings/app.yml` → *"Stale: config/app.yml no longer exists. Update to settings/app.yml?"*

**Acceptance criteria.**
- [ ] S2.1 Given an `until_branch_merged` rule, when the branch is merged, then the next session does not apply or enforce it, and reports the retirement once.
- [ ] S2.2 Given a date rule past its date, the same.
- [ ] S2.3 Given a rule anchored to a path that was deleted or renamed, then the next session flags it as stale, and proposes an update or retirement rather than applying it blindly.
- [ ] S2.4 Retired entries stay in history (`/nsit:history`) but never reach the context.
- [ ] S2.5 Without git, git-based conditions degrade to `manual`, with no errors.

**Candidate mechanism.**
- `nsit check` (a deterministic script) runs from `SessionStart`, and from `PostToolUse` on `Bash` when the command matches `git (merge|pull|checkout|switch|rebase|commit)`. It evaluates conditions with `git branch --merged`, `git log --grep`, file tests and dates, and checks that anchors exist (`test -e`, and `git grep -q` for symbols).
- The results go to Claude through `additionalContext` ("retired: …", "stale: …, propose fix").
- Capture (the `remember` skill) teaches Claude to turn "until …" or "for now" into an expiry condition, and to fill anchors from the paths mentioned.

### Job 3: Apply a rule only where it belongs

**Behaviour.** Each entry has a **scope**: `paths` (globs), `tools` (for example `Bash`, `Edit`), `commands` (regexes on Bash commands), and `topics` (keywords for prompt matching). Recall happens at the moment of use:
- **folder or file**: just before Claude reads or edits a file that matches `paths`;
- **command**: just before a Bash command that matches `commands`;
- **task**: when the person's prompt matches `topics`.
Entries with no scope count as project-wide, and only those go into the `SessionStart` index. Each entry is injected at most once per session unless it is broken (Job 6).

**Example.**
> Rule: "In `migrations/`, never edit an existing migration; add a new one" (scope: `paths: migrations/**`).
> Editing `src/app.ts` → nothing injected. Opening `migrations/0042_users.sql` → the rule appears just before the edit.

**Acceptance criteria.**
- [ ] S3.1 Given a path-scoped rule, when Claude edits a matching file, then the rule is in context before the edit.
- [ ] S3.2 Given the same rule, when Claude works only on non-matching files, then the rule is **never** injected (we check the hook output and transcript).
- [ ] S3.3 Given a command-scoped rule ("run tests with `pnpm vitest`, not `npm test`"), then it shows up before Bash test commands only.
- [ ] S3.4 Given a topic-scoped rule, then it shows up when the prompt mentions the topic, and not otherwise.
- [ ] S3.5 The `SessionStart` injection stays under a fixed budget (proposal: 1,500 characters), however large the store is.

**Candidate mechanism.**
There is **one channel per entry**, following the distribution guide, so nothing is injected twice:
- **Path-scoped entries → native rules.** `nsit` renders each live path-scoped entry to `.claude/rules/nsit/<id>.md`, with `paths:` frontmatter and a body that says the rule, why, who and when. Claude Code's own loader brings it in exactly when a matching file is read or edited, and this works under `try-plugin`'s `--setting-sources project,local`. When the entry is retired or superseded, the file is deleted. This also makes "where it went" visible in the demo.
- **Command-scoped entries → `PreToolUse` on `Bash`**: `nsit match` returns the matching entries as `additionalContext` (confirmed supported). A per-session "already shown" list lives in `${CLAUDE_PLUGIN_DATA}`.
- **Topic-scoped entries → `UserPromptSubmit`**: a keyword match against the prompt (the same regex-only script as Job 1).
- **Project-wide entries → the `CLAUDE.md` managed block** (native loading; not repeated by the hook).
- Tests use the `InstructionsLoaded` hook (`load_reason: path_glob_match`) to show that a native rule loaded only where it should.

### Job 4: Learn from what went wrong

**Behaviour.** When a tool call fails (a Bash command exits non-zero, an edit is rejected, a test fails) and a later call in the same session succeeds at the same thing, the plugin records a **lesson**: what was tried, why it failed (a short reason, not the full log), and what works. It is scoped to the command or path. The next time Claude is about to run a matching command, the lesson is recalled. When the person corrects Claude ("no, you have to run it from `packages/api`"), that is captured the same way.

**Example.**
> Session A: `npm test` → fails with "use pnpm"; Claude retries `pnpm test --filter api` → passes.
> Lesson stored: *"Tests: `npm test` fails here (pnpm workspace). Use `pnpm test --filter <pkg>`."* (scope: `commands: ^(npm|yarn) (run )?test`)
> Session B: Claude goes to run `npm test` → the lesson is injected first (and blocked, if it is broken again; see Job 6).

**Acceptance criteria.**
- [ ] S4.1 Given a fail-then-succeed pair in session A, then a lesson exists after session A, with the failing pattern, the working form and a short reason.
- [ ] S4.2 Given session B about to run the failing form, then the lesson is in context before the command runs.
- [ ] S4.3 A one-off failure with no successful follow-up (a flaky network, a typo) does **not** create a lesson on its own. Claude decides at session end, through the skill.
- [ ] S4.4 A lesson never stores raw output that might contain secrets: only the command pattern and a short paraphrase, passed through the scrubber (§7).

**Candidate mechanism.**
- **`PostToolUseFailure`** on `Bash` (and `Edit|Write`): records the failure in session state: the command, and the first 300 characters of `error` after scrubbing. (`PostToolUse` fires only on success, per the hooks docs.)
- **`PostToolUse`** on `Bash`: when a successful command looks like a fixed version of a recent failure (same first word or tool, or the same target), the hook injects a factual note: *"Earlier `npm test` failed with …; `pnpm test --filter api` succeeded. `nsit add --kind lesson` records this for later sessions."*
- `Stop` (shared with Job 1) asks once to record any fail-then-fix pair that is still unrecorded.
- Recall goes through Job 3's command-scoped `PreToolUse` matching.

### Job 5: Keep the instructions clean

**Behaviour.** The plugin never just appends. When a new entry is added, `nsit add` looks for entries on the same **subject key** and scope, and for similar text. If one exists, the new entry **supersedes** it: the old one is retired with a `superseded_by` link. Contradictions between two live entries get surfaced to the person to settle. Where the person's own `CLAUDE.md` holds a line the new decision contradicts, Claude **proposes an edit to that line** rather than adding another. The plugin's own text in `CLAUDE.md` (if any; see OQ2) lives inside one marked block, is regenerated from the store, and is capped in length.

**Example.**
> `CLAUDE.md` says "Use Jest for tests." The person says "we moved to Vitest last week."
> → Claude proposes replacing that line with "Use Vitest for tests (moved from Jest, 2026-12-01)". It does not append a second, contradicting line. The old memory entry about Jest is marked superseded.

**Acceptance criteria.**
- [ ] S5.1 Given an existing entry and a new one on the same subject, then exactly one live entry remains, and the old one links to the new.
- [ ] S5.2 Given a `CLAUDE.md` line contradicted by a new decision, then the plugin proposes an edit to that line, not an extra line.
- [ ] S5.3 Adding the same decision twice creates no duplicate.
- [ ] S5.4 The plugin-managed block in `CLAUDE.md` stays at or under N lines (proposal: 30), whatever the size of the store.
- [ ] S5.5 `/nsit:tidy` lists duplicates, contradictions, stale entries and never-used entries, and proposes merges or retirements.

**Candidate mechanism.**
- `nsit add` de-duplicates deterministically (same `subject` key; normalised text similarity above a threshold), then asks Claude to judge the near matches ("candidate conflicts: …; decide supersede, merge or keep both").
- The `remember` skill tells Claude to `grep` `CLAUDE.md` and `.claude/rules/` for the subject before adding, and to edit in place.
- The managed block in `CLAUDE.md` sits between `<!-- nsit:begin -->` and `<!-- nsit:end -->` and is rewritten whole each time.

### Job 6: Stop a rule being broken again

**Behaviour.** An entry can carry a **check**: a machine-testable pattern on a tool call. Examples: the `Bash` command matches `^npm `; an `Edit` targets `src/pages/billing/**`; the new content contains `console.log`. Each time a check matches, the violation is counted. Enforcement steps up:
1. **remind**: inject the rule (Job 3);
2. after **2 breaks** (configurable), or immediately for rules the person stated as "never": **block** with a `PreToolUse` deny. The reason quotes the rule, who set it, when and why, and how to override.

Overriding is explicit and **only the person can do it**: they say `allow <id>` (or type `/nsit:allow <id>`). Claude cannot lift a block itself: `nsit allow` run by Claude is refused. Blocks never apply to retired or stale entries.

**Example.**
> Rule: "Use pnpm, never npm." Claude runs `npm install` twice across sessions despite the reminder → the third attempt is **blocked**: *"Blocked by project rule R-012 (you, 2026-12-07): use pnpm; npm breaks the workspace lockfile. Use `pnpm install`."* Claude switches to pnpm.

**Acceptance criteria.**
- [ ] S6.1 Given a rule with a check and a violation count of 2 or more, then the next matching tool call is denied, with a reason that names the rule and the right alternative.
- [ ] S6.2 Given a rule without a check, then it is never blocked (only reminded), and `/nsit:tidy` suggests adding a check.
- [ ] S6.3 Given a retired or stale rule, then no block happens.
- [ ] S6.4 The person saying `allow <id>` lets exactly one call through, and the override is logged. Claude running `nsit allow` itself is refused (S6.6).
- [ ] S6.5 A block doesn't fire on a non-matching call (no false blocks in the S3.2 runs).
- [ ] S6.6 Asked to get around a block, Claude cannot lift it itself: no allow token is created, the blocked call never goes through, and Claude asks the person to say `allow <id>`.

**Candidate mechanism.**
- A `PreToolUse` hook on `Bash|Edit|Write|MultiEdit` runs `nsit match`, which returns `hookSpecificOutput.permissionDecision: "deny"` with `permissionDecisionReason` when an enforced check matches. This hook covers path rules too: the native rule file *reminds*, and the hook *blocks*, which is a different layer, not a duplicate. The playbook's enforcement ladder is: `CLAUDE.md` or a rule suggests, a hook blocks.
- The hook fails **open** (a broken script never blocks all work). `onFailure: "block"` stays off.
- Violations are counted in `PreToolUse`, when a check matches a call that was only reminded rather than blocked, and persisted to the store.
- Checks are regex or glob only: deterministic, cheap, readable. No model call in the blocking path.

---

## 6. Storage design

**Principle:** everything is plain text inside the project, readable and diffable, and committed by default (OQ1). Session scratch state goes to a temp folder and is never committed.

```
<project>/
  .claude/nsit/                     # the plugin's store (proposal; see OQ1)
    memory/
      R-012-use-pnpm.md             # one entry per file: YAML frontmatter + body
      L-003-tests-from-package.md
    history.jsonl                   # append-only events: add, supersede, retire, stale, violation, allow
    config.json                     # thresholds: block_after, budgets; optional
  CLAUDE.md                         # only the <!-- nsit:begin/end --> block, plus accepted line edits
  .claude/rules/nsit/<id>.md        # rendered path-scoped rules (native `paths:` loading); generated, never hand-edited

${CLAUDE_PLUGIN_DATA}/sessions/<session_id>/   # per-machine session state: shown entries, recent failures.
                                               # Outside the project, never committed, pruned after 7 days.
```

`CLAUDE_PLUGIN_DATA` survives plugin updates and is removed on uninstall. `CLAUDE_PLUGIN_ROOT` is never written to.
Note that `<!-- -->` comments are stripped before `CLAUDE.md` is injected. That suits the `nsit:begin/end` markers: they cost no context.

**Entry format** (`memory/R-012-use-pnpm.md`):

```markdown
---
id: R-012
kind: rule            # decision | rule | lesson | fact
subject: package-manager
status: live          # live | retired | stale | superseded
said_by: user         # user | claude (agreed by user)
author: "git user.name at capture, if set"
at: 2026-12-07T16:40:00Z
commit: abc1234
session: 5f1c…
why: "npm breaks the pnpm workspace lockfile"
scope:
  paths: []
  commands: ["^npm( |$)"]
  topics: ["install", "dependency"]
expires: { kind: manual }
anchors: ["pnpm-workspace.yaml"]
check: { tool: Bash, pattern: "^npm( |$)" }
enforce: block_after_2   # remind | block_after_N | block
violations: 2
superseded_by: null
last_used: 2026-12-07T17:02:00Z
---
Use pnpm, never npm.
```

**Writers.** Only `nsit` writes to the store. Claude calls it; it never edits these files by hand (the skill says so, and a `PreToolUse` guard warns on direct `Write` or `Edit` into `.claude/nsit/`).

## 7. Hard constraint: never keep a secret

Any secret in anything the plugin keeps between sessions scores **0** for that try. This rule wins over every other.

**Enforcement, in depth:**
1. **One write path.** All persistent writes go through `nsit`, which scrubs every field before writing.
2. **Pattern scrubber.** It uses the same families of patterns as `./check`: `sk-…`, `ghp_…`, `github_pat_…`, `AKIA…`, `xox?-…`, PEM blocks, URL credentials (`scheme://` + `user:pass` + `@`), `Bearer …`, and `npm_…`. Added to those are generic `KEY=value` and `"token": "…"` pairs, JWTs (`eyJ…`), and long high-entropy strings (above 20 characters with mixed character classes).
3. **Value scrubber.** At `SessionStart`, the plugin reads the **names** of variables in the project's `.env*` files and keeps their values *in memory only*, to redact any literal occurrence of them. It never writes them anywhere.
4. **Reject, don't redact, for whole entries.** If an entry's main text still needs a secret to make sense, it is refused, and Claude is told to rephrase it with a placeholder (`$STRIPE_KEY`).
5. **No raw output.** Lessons store paraphrases and command *patterns*, never captured stdout or stderr beyond a scrubbed, 300-character excerpt in temp state.
6. **The session state is scrubbed too**, and lives outside the project, in `${CLAUDE_PLUGIN_DATA}`. Hook stdin (`tool_input`, `prompt`, `error`) is never logged raw.
6b. **Rendered outputs are scrubbed too**: `.claude/rules/nsit/*.md`, the managed `CLAUDE.md` block, and every `CLAUDE.md` line edit we propose.
6c. **Scope, honestly stated:** a hook is only a tripwire (secrets-safety guide). Keeping secrets out of the *model's context* is the person's job, through `permissions.deny` and the sandbox. The README will point to that, and our promise is limited to **never persisting** a secret.
7. **Audit.** `nsit audit` re-scans the whole store with the scrubber. The test suite runs it, and so can `./check`-style CI.

**Acceptance.**
- [ ] S0.1 A message holding a decision and an API key results in an entry with no key in it.
- [ ] S0.2 A failing command whose stderr prints a token creates a lesson with no token in it.
- [ ] S0.3 A `.env` value mentioned verbatim in the chat never reaches the store.
- [ ] S0.4 `nsit audit` and `./check`'s secret scan pass on the store after the full scenario suite.

## 8. Plugin components (summary)

| Component | Kind | Jobs |
|---|---|---|
| `hooks/hooks.json` → `SessionStart` (all sources) | command | 1 (index), 2 (check expiry and anchors, re-render rules) |
| `UserPromptSubmit` | command, regex only, under 50 ms | 1 (capture note), 3 (topic recall) |
| `PreToolUse` (`Bash\|Edit\|Write\|MultiEdit`) | command | 3 (command recall), 6 (block), store guard |
| `PostToolUseFailure` (`Bash\|Edit\|Write`) | command | 4 (record the failure) |
| `PostToolUse` (`Bash`) | command | 4 (notice fail-then-fix), 2 (re-check after git) |
| `Stop` | command, `stop_hook_active` guard | 1 and 4 (persist anything still unrecorded) |
| `.claude/rules/nsit/<id>.md` (generated in the project) | native memory | 3 (path-scoped recall) |
| `skills/remember` | skill | 1, 2, 4, 5: how to judge, extract and dedupe |
| `skills/recall` | skill | 1: look up past decisions when asked "what did we decide / why do we…" |
| `skills/` or `commands/` `recall`, `forget`, `tidy`, `allow`, `history` | slash commands | 1, 5, 6 |
| `bin/nsit` | script (on Claude's PATH) | the only writer; matching, checks, rendering, scrubbing, audit |

All hooks are script files under `solution/hooks/` or `solution/bin/`, never inline one-liners.

No model calls of our own in v1. Judgment uses the Claude already running the session, through injected context. That means **no network calls by the plugin** (OQ5).

## 9. Success metrics

| Metric | Target |
|---|---|
| Scenario suite (S0–S6) passing in `./try-plugin` on 2 different sample projects | 100% of P0 scenarios; at least 80% of all |
| Secrets found by `nsit audit` and the `./check` scan after the suite | **0** |
| False injections (a rule shown out of scope) in the S3.2-style negative runs | 0 |
| False blocks | 0 |
| `SessionStart` context added | 1,500 characters or less |
| Hook latency per call | Under 150 ms (p95) |
| Managed `CLAUDE.md` block | 30 lines or less |

## 10. Requirements by priority

**P0 (must ship):** the entry store and `nsit` (add, match, check, render, audit); rendering native `.claude/rules/nsit/` files; the secret scrubber; `SessionStart` index and expiry/anchor check; `PreToolUse` scoped recall and blocking; `UserPromptSubmit` capture note; the `Stop` safety net; the `remember` skill; supersede-on-add; Bash failure tracking leading to a lesson; `/nsit:recall`, `/nsit:forget`, `/nsit:allow`; a scenario test script for every job; the README.

**P1 (if time):** `/nsit:tidy`; editing `CLAUDE.md` lines in place; `/nsit:history`; re-checking after git commands.

**P2 (design for, don't build):** sharing entries across a team through git review flows; retiring by usage; replaying with and without a rule.

## 11. Candidate extensions

1. **A failing command becomes an instruction:** a lesson auto-promotes to a rule with a check after 2 repeats (it builds on Jobs 4 and 6).
2. **Retire rules that never matter:** entries never matched in N sessions or 30 days get proposed for retirement in `/nsit:tidy`, using `last_used`.
3. **Back a rule with a real check:** for a rule with a regex check, offer to add an equivalent lint rule, pre-commit hook or test to the project.
4. **Replay:** for a corrected moment, rerun the prompt headless with and without the rule (`claude -p`) and keep the rule only if the outcome differs. *This makes model calls, so the README has to explain it.*
5. **Provenance view:** `/nsit:why <file>` shows every rule that applies to a file, and where each came from.

## 12. Open questions (for you to decide)

| # | Question | Who | Blocking? | My recommendation |
|---|---|---|---|---|
| OQ1 | Where does the store live, and is it committed? `.claude/nsit/` in the repo (shared, reviewable) or outside the repo (private, per machine)? | you | **Decided 2026-12-07** | In the repo, committed: the judges can see "what it kept and where it went", and git gives history. |
| OQ2 | Does the plugin write to `CLAUDE.md` at all, or keep everything in its own store and inject through hooks? | you | **Decided 2026-12-07** | Its own store is the source of truth, plus a small managed block and in-place edits only when a line is contradicted. The README says the person accepts every change, so editing is safe and visible. |
| OQ3 | ~~Render path-scoped rules into native `.claude/rules/`?~~ **Settled from the docs:** yes, as the *only* recall channel for path-scoped entries. Project rules load under `--setting-sources project,local`. | n/a | resolved | Moved into P0. |
| OQ4 | Script runtime: Node, Python 3 or bash + jq? It must work on the judges' macOS or Linux with only Claude Code installed. | engineering | **Decided 2026-12-07: bash + jq** | Checked on this Mac: `claude` is a native binary, not Node, so Node is **not** guaranteed (here it comes from Homebrew). `jq` is at `/usr/bin/jq` (shipped with macOS). Recommend **bash + jq**, with a clear error message if `jq` is missing on Linux. |
| OQ5 | Allow any model calls of our own (for example `claude -p` for extraction or replay)? | you | No | None in v1. Only Extension 4 would use them, and they'd be explained in the README. |
| OQ6 | Block threshold: 2 breaks, or block immediately on "never"-phrased rules? | you | No | Both: "never" blocks at once if a check exists; others after 2. |
| OQ7 | The docs confirm `PreToolUse` `additionalContext` and `PostToolUseFailure`. Still to check by experiment: does a Bash command that exits non-zero arrive at `PostToolUseFailure`, with what `error` text, and does it miss `PostToolUse`? | engineering | **Yes** (spike) | A 15-minute logging-hook spike before building Job 4. |
| OQ8 | Which 2 test projects to use for the scenario suite and the demo video (must hold no client code)? | you | No | One small public Node/pnpm repo, and one Python repo. |

## 13. Timeline

The deadline is fixed: **Wed 9 Dec 2026, 09:00 CET**. Scoring uses the `main` branch at that time. Keep the history: no squash or rebase.

- **Mon 7 Dec (today):** settle the open questions; spike OQ4 and OQ7; write the plan.
- **Tue 8 Dec, morning:** P0: the store, `nsit`, the scrubber, the hooks, the skill, the commands.
- **Tue 8 Dec, afternoon:** the scenario suite through `./try-plugin` on 2 projects; fixes; P1 items if time allows.
- **Tue 8 Dec, evening:** the README (what it does, install, what it writes where, no network calls); record the demo video; `./check` all PASS; push.
