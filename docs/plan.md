# nsit (Never say it twice) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task by task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Claude Code plugin in `solution/` that captures project decisions, rules and lessons with who, when and why. It recalls each one only in its scope, retires or flags it when it stops being true, keeps the instruction text clean, blocks rules that keep getting broken, and never persists a secret.

**Architecture:** Every hook calls one bash dispatcher, `solution/bin/nsit hook <event>`. Claude calls the same binary (on its PATH through `bin/`) to write memories. The store is one JSON-frontmatter markdown file per entry, under `<project>/.claude/nsit/`, committed. Path-scoped entries are rendered to native `.claude/rules/nsit/*.md`, project-wide entries to a managed `CLAUDE.md` block, and command and topic entries are injected by hooks. Session state lives in `${CLAUDE_PLUGIN_DATA}`.

**Tech Stack:** bash 3.2+ (the macOS default), `jq` 1.6+ (macOS ships 1.7.1 at `/usr/bin/jq`; regex `test`/`gsub` checked), `git` (optional), and Claude Code plugin hooks, skills and commands. Tests are plain bash: no bats, no Node, no Python.

**Spec:** [`docs/spec.md`](spec.md) v0.3 (the what) · [`docs/system-design.md`](system-design.md) (contracts, data model, algorithms) · [ADR-0001](adr/0001-hook-and-storage-design.md). Executors read all three. Section refs below (§x.y) point to `system-design.md` unless they say otherwise.

## Global Constraints

- **Bash 3.2:** no associative arrays, no `mapfile`, no `${var,,}`. Every script starts with `set -u`, but **not** `set -e` in hook paths (they fail open).
- **Only `jq` and POSIX tools.** Hash with `shasum` (macOS) or `sha1sum` (Linux), whichever exists.
- **No network calls. No model calls of our own.**
- `nsit hook <event>` **always exits 0** (fails open). Errors go to `${NSIT_DATA}/nsit.log`, scrubbed.
- Hook latency: p95 under 150 ms (`pre-tool`, `prompt`); under 500 ms (`session-start`).
- Context budgets: `SessionStart` 1,500 characters or less; each `PreToolUse` injection 600 characters or less; an entry is shown at most once per session; the `CLAUDE.md` block is 30 lines or less.
- Injected text is plain statements, never imperative "system" phrasing.
- Store: `<project>/.claude/nsit/{memory/*.md,history.jsonl,config.json}`. Rendered: `<project>/.claude/rules/nsit/<id>.md` and the `CLAUDE.md` block between `<!-- nsit:begin -->` and `<!-- nsit:end -->`.
- **Never persist a secret.** Every persisted string passes through `scrub`, and every written file passes `audit`. The scrub patterns are a superset of `./check`'s.
- `config.json` defaults: `{"enabled": true, "block_after": 2, "session_budget": 1500, "inject_budget": 600, "block_lines": 30}`.
- Ids: `D-`, `R-`, `L-`, `F-` plus a 3-digit counter (for example `R-012`).
- `nsit` never edits lines in `CLAUDE.md` that the person wrote.
- Every commit leaves `tests/run` green and `claude plugin validate solution` passing.
- **Hooks are `command` hooks only** (ADR-0001: no model calls, deterministic, fast). The hook-development skill recommends `prompt` hooks, but we don't use them.
- **Hook field names follow the Claude Code hooks reference, not the hook-development skill** (the skill is out of date). The input fields are:
  - `prompt` (not `user_prompt`);
  - `tool_name`, `tool_input` and `tool_response` (not `tool_result`);
  - `error` (in `PostToolUseFailure`);
  - `stop_hook_active`, `source` and `session_id`.

  Output uses `hookSpecificOutput.{hookEventName, additionalContext, permissionDecision, permissionDecisionReason}`. `Stop` uses top-level `decision: "block"` plus `reason`. `systemMessage` is shown to **the person**, not Claude, so we use it only for the "install jq" notice. Hooks exit 0 and print JSON; we never signal with exit 2.
- **TDD (superpowers:test-driven-development):** inside every task, work **one test at a time**:
  1. write the test, naming in a comment the production break it catches;
  2. run it and watch it fail with an assertion `FAIL` (not an `ERROR`);
  3. write the minimal code;
  4. run the **full** suite (`solution/tests/run`) green;
  5. refactor.

  A task's "Step 1" list is the test order, not a batch. Expected values are hand-written literals, never computed with the code under test. Real git repos, real `jq` and real files are used; the only stub allowed is the "jq missing" `PATH`. Before each commit, run the mutation check (wrong constant, wrong branch, missing side effect, empty return, missing validation). Any mutation no test catches gets a test. Task 0 (the spike) is a throwaway prototype and the only exception. Skill and command prose is tested by behaviour in Task 12, not by grepping its text.
- **Names:** the plugin is `nsit` (in `solution/.claude-plugin/plugin.json` and the plugin entry of `.claude-plugin/marketplace.json`). The marketplace stays `never-say-it-twice`. Slash commands are `/nsit:<cmd>`.
- **Kill switch:** `NSIT_DISABLE=1` in the environment, or `"enabled": false` in `.claude/nsit/config.json`, makes every hook a silent no-op. The `nsit` CLI still works.

## Review Focus

1. **Compound or prefixed Bash commands** (`cd api && npm test`, `FOO=1 npm i`, `npm test | tee`): a `^npm` check must still match each segment → tested in Task 8 (`test_check_matches_compound_segments`).
2. **A fresh project** (no `.claude/`, not a git repo): hooks must output nothing and create no project files until the first `add` → Task 7 (`test_session_start_fresh_project_noop`).
3. **Quotes, newlines, unicode and `---` in the entry text or `why`**: these must round-trip through the frontmatter and stay valid JSON and markdown → Task 3 (`test_add_roundtrips_awkward_text`).
4. **Parallel tool calls firing `pre-tool` at once**: violation counts must not lose updates or corrupt a file → Task 8 (`test_parallel_violations_no_lost_update`).
5. **Edit targets outside the project, or with spaces in the path**: no match, no crash; spaces handled → Task 8 (`test_paths_outside_project_and_spaces`).

---

## File map (`solution/`)

| File | Responsibility |
|---|---|
| `.claude-plugin/plugin.json` | manifest (exists; update the description) |
| `hooks/hooks.json` | six events → `bin/nsit hook <event>` (§4.2) |
| `bin/nsit` | dispatcher: sources `lib/*.sh`, routes subcommands |
| `lib/common.sh` | paths, time, logging, fail-open trap |
| `lib/json.sh` | frontmatter read and write |
| `lib/lock.sh` | `mkdir` lock |
| `lib/scrub.jq`, `lib/scrub.sh` | secret patterns (jq, one implementation), env values, audit |
| `lib/store.sh` | add, get, status, ids, history, index cache |
| `lib/match.sh` | glob to regex, command segments, scope and check matching |
| `lib/cond.sh` | expiry conditions, anchors, `check_all` |
| `lib/render.sh` | rule files and the `CLAUDE.md` block |
| `lib/hooks.sh` | `hook_session_start`, `hook_prompt`, `hook_pre_tool`, `hook_post_tool`, `hook_post_tool_failure`, `hook_stop` |
| `skills/remember/SKILL.md` | when and how to capture |
| `commands/{recall,forget,allow,tidy,history}.md` | slash commands that wrap `nsit` |
| `tests/run`, `tests/lib.sh`, `tests/unit/*.sh` | test runner, fixtures, unit tests |
| `tests/scenarios/*.sh` | end-to-end S0–S6 through headless `claude -p` |

`tests/` lives inside `solution/` so it ships with the plugin. Claude Code doesn't load it.

---

### Task 0: Spike: verify assumptions A1 and A2 (throwaway)

**Files:**
- Create: `docs/spike-notes.md` (results only; the spike plugin lives in the scratchpad, not the repo)

- [ ] **Step 1:** In a scratch dir, make a plugin whose `hooks.json` logs raw stdin for `PreToolUse`, `PostToolUse` and `PostToolUseFailure` (matcher `Bash`), and whose `SessionStart` writes `export NSIT_PROBE=ok` to `$CLAUDE_ENV_FILE`.
- [ ] **Step 2:** Run `CLAUDE_CODE_DISABLE_AUTO_MEMORY=1 claude -p --setting-sources project,local --plugin-dir <scratch> "run: false; then run: echo \$NSIT_PROBE"` in a temp git repo.
- [ ] **Step 3:** Record in `docs/spike-notes.md`:
  - **A1:** which event fired for `false`, and the exact `error` / `tool_response` field names and text.
  - **A2:** whether `echo $NSIT_PROBE` printed `ok`.
  
  Expected: A1 = `PostToolUseFailure` with `error` containing `Exit code 1`; A2 = `ok`.
- [ ] **Step 3b:** Also record **A4**: when the person types `/nsit:allow R-001` in an interactive `claude --plugin-dir <scratch>` session, does the `UserPromptSubmit` `prompt` field contain the typed `/nsit:allow R-001` text, or the expanded command body? Expected: the typed text. If it gets the expanded body, Task 9 also matches the `allow` command body's `$1` substitution (the body starts with `Allow id: $1`).
- [ ] **Step 4:** If A1 fails, change Task 10 to read the exit code from `PostToolUse.tool_response`. If A2 fails, Task 10 relies on the §5.3 fallback only. Commit `docs/spike-notes.md`.

### Task 1: Scaffold, test harness, common, json and lock

**Files:**
- Create: `solution/bin/nsit`, `solution/lib/{common,json,lock}.sh`, `solution/hooks/hooks.json`, `solution/tests/{run,lib.sh}`, `solution/tests/fixtures/hooks/{SessionStart,UserPromptSubmit,PreToolUse,PostToolUse,PostToolUseFailure,Stop}.json`, `solution/tests/unit/test_common.sh`
- Modify: `solution/.claude-plugin/plugin.json`: add `description`, `author` (`{"name": …}`), `license: "MIT"` (`claude plugin validate` flags a missing license for the plugin directory) and `keywords`. Commands and skills stay in the default dirs, so there are no component path keys.

**Interfaces:**
- Produces, in `tests/lib.sh`:
  - `t_project` creates a temp git repo with one commit. It exports `NSIT_PROJECT`, `CLAUDE_PROJECT_DIR`, `NSIT_DATA`, `CLAUDE_PLUGIN_DATA` and `NSIT_SESSION=test-sid`, cds into the repo, and echoes its path.
  - `t_plain_dir` does the same without git.
  - `assert_eq ACT EXP MSG`, `assert_contains HAY NEEDLE MSG`, `assert_not_contains`, `assert_exit CODE CMD…`, `assert_file PATH`, `assert_no_file PATH`.
  - `nsit` is a function that runs `$SOLUTION/bin/nsit`.
  - `hook_in EVENT [JQ_FILTER]` prints a realistic hook stdin JSON for `EVENT`, built from `tests/fixtures/hooks/<event>.json` (with `session_id`, `transcript_path`, `cwd`, `hook_event_name` and the event fields named in Global Constraints), and applies the optional `jq` filter. Example: `hook_in PreToolUse '.tool_input.command="npm i"'`.
  - `assert_hook_json OUT EVENT` checks that `OUT` is empty, or a single JSON object whose `hookSpecificOutput.hookEventName` equals `EVENT` (except for the top-level `decision` of `Stop`).
- Produces, in `tests/run`: it runs every `test_*` function in `tests/unit/*.sh` (or the files given as arguments), each in a subshell. It prints `PASS name`; `FAIL name: <assert message>` when an `assert_*` failed (the asserts exit 99 after printing `expected <x>, got <y>`); or `ERROR name: exit <n>, <last stderr line>` for any other non-zero exit, such as `command not found`. That distinction is what makes "Verify RED" meaningful. It exits non-zero if any test fails or errors.
- Produces, in `common.sh`:
  - `nsit_root`: `$NSIT_PROJECT`, else `$CLAUDE_PROJECT_DIR`, else `git rev-parse --show-toplevel`, else `pwd`.
  - `nsit_store` → `<root>/.claude/nsit`.
  - `nsit_data` → `${NSIT_DATA:-${CLAUDE_PLUGIN_DATA:-$HOME/.claude/plugins/data/nsit}}/projects/<sha1(root)>`.
  - `nsit_session_dir SID`.
  - `nsit_now` (UTC, `%Y-%m-%dT%H:%M:%SZ`).
  - `nsit_log MSG...`.
  - `nsit_config KEY`, which reads `config.json` with the Global Constraints defaults.
  - `nsit_require_jq` (returns 1 if jq is missing).
- Produces, in `json.sh`:
  - `fm_read FILE` prints the frontmatter JSON.
  - `fm_body FILE` prints the body.
  - `fm_write FILE JSON BODY` writes atomically (temp file, then `mv`) with pretty JSON between `---` lines.
- Produces, in `lock.sh`: `with_lock CMD…` runs the command holding `<store>/.lock` (via `mkdir`), waits up to 2 s, and returns 75 on timeout.
- Produces, in `bin/nsit`: subcommands `version` (prints `nsit 0.1.0`) and `status`, plus unknown → exit 2. It contains `hook <event>`, which until later tasks exits 0 with no output.

- [ ] **Step 1: Write the failing tests** in `test_common.sh`:
  - `test_runner_reports_error_vs_fail` → a temp test file holding one failing `assert_eq` and one call to an undefined function gives runner output with `FAIL` for the first and `ERROR` for the second. (Break caught: the runner hides wrong-reason failures.)
  - `test_unknown_subcommand_exits_2` → `nsit nope` exits 2 and prints usage to stderr.
  - `test_root_prefers_env` → with `NSIT_PROJECT=/x`, `nsit_root` prints `/x`.
  - `test_fm_roundtrip` → `fm_write f '{"a":"b"}' 'Body'`, then `fm_read f | jq -r .a` = `b` and `fm_body f` = `Body`.
  - `test_lock_serialises` → two `with_lock` calls in the background, each appending its start and end to a file. The lines are never interleaved.
  - `test_hook_unknown_event_exits_zero` → `nsit hook nope </dev/null` exits 0 with empty stdout.
  - `test_config_overrides_default` → with `{"block_after":5}` in `config.json`, `nsit_config block_after` = `5`; with no file, `nsit_config block_after` = `2`. (Break caught: the config file is ignored.)
  - `test_executable_mode_committed` → `git ls-files -s solution/bin/nsit` shows mode `100755` once the file is tracked. (Break caught: the `+x` bit is lost in git, so every hook fails after install.)
  - `test_every_hooks_json_command_runs` → for each event under `.hooks` in `hooks/hooks.json`, take each `command`, set `CLAUDE_PLUGIN_ROOT=$SOLUTION`, run it through `sh -c` with `hook_in <event>` on stdin, and check that it exits 0 and its output passes `assert_hook_json`. The six events must all be present. (Break caught: a missing `"hooks"` wrapper, a wrong path or event name, an unquoted path, or a missing `+x`. This is behaviour, not text.)
- [ ] **Step 2:** Run `solution/tests/run`. Expected: FAIL (`bin/nsit` missing).
  Every later hook test passes its stdout through `assert_hook_json`.
- [ ] **Step 3:** Implement the files above. `hooks.json` is exactly as in §4.2: the path is quoted, because the install path can contain spaces. Never hardcode an absolute path. Run `chmod +x solution/bin/nsit solution/tests/run` before `git add`.
- [ ] **Step 4:** Run `solution/tests/run` (expected: all PASS) and `claude plugin validate solution` (expected: valid). This is a dev-only extra, not a shipped test: if the plugin-dev hook-development skill is installed, also run its `scripts/validate-hook-schema.sh solution/hooks/hooks.json` and `scripts/hook-linter.sh solution/bin/nsit`, and fix what they flag, unless it contradicts the hooks reference.
- [ ] **Step 5:** Commit: `feat(nsit): scaffold dispatcher, hooks.json, test harness`.

### Task 2: Secret scrubbing and `nsit audit`

**Files:**
- Create: `solution/lib/scrub.jq`, `solution/lib/scrub.sh`, `solution/tests/unit/test_scrub.sh`

**Interfaces:**
- Produces, in `scrub.jq`: `def scrub($envvals): …` replaces matches with `[redacted:<kind>]`, and `def has_secret($envvals): …` returns a boolean.
- Produces, in `scrub.sh`:
  - `scrub_env_values` prints, as a JSON array, the values from `<root>/.env*` that are 6 characters or longer. It skips `*.example`, `*.sample` and `*.template`. It is in memory only and never written.
  - `scrub_text` (stdin → stdout).
  - `scrub_json` (stdin JSON → JSON with every string scrubbed, through `walk`).
  - `scrub_audit FILE…` exits 3 if any file has a hit. It prints the file names only, never the values.
- `bin/nsit audit` runs `scrub_audit` over `.claude/nsit/**`, `.claude/rules/nsit/**` and the `CLAUDE.md` block. It prints `{"clean":bool,"files":[…]}`.

- [ ] **Step 1: Write the failing tests:**
  - `test_scrub_patterns`: a table of inputs, each of which must not survive `scrub_text`:
    - `sk-ant-` followed by 24 characters
    - `ghp_` followed by 36 characters
    - `github_pat_` followed by 30 characters
    - `AKIA` followed by 16 characters
    - an `xoxb-` Slack token (`xoxb-` + `1234567890-abc`)
    - a PEM private-key header (`-----BEGIN RSA` + ` PRIVATE KEY-----`)
    - a URL with credentials (`postgres:/` + `/u:p4ss@h/db`)
    - `Bearer ` followed by 24 characters
    - `npm_` followed by 36 characters
    - `eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.abc`
    - `API_KEY=abcd1234efgh`
    - `"token": "abcd1234efgh5678"`
    - a 32-character mixed-case alphanumeric string
    
    The test asserts that the output contains `[redacted:` and not the secret.
  - `test_scrub_keeps_normal_text` → `use pnpm, never npm; see src/pages/billing/index.tsx` comes out unchanged.
  - `test_scrub_env_value` → `.env` has `STRIPE=whsec_live_value_123`, and `scrub_text <<<"key whsec_live_value_123"` doesn't contain the value.
  - `test_audit_exit_and_no_echo` → a file holding a token makes `nsit audit` exit 3, and its output does not contain the token.
  - `test_scrub_superset_of_check` → for each regex in the repo's `./check` secret scan (copied as fixtures), a matching sample is redacted.
- [ ] **Step 2:** Run `solution/tests/run tests/unit/test_scrub.sh`. Expected: FAIL.
- [ ] **Step 3:** Implement. The high-entropy rule: tokens of 20 characters or more that contain lower case, upper case and digits, and no `/` or `.` (to spare paths and file names).
- [ ] **Step 4:** Run the full suite `solution/tests/run`. Expected: all PASS. Report any failure by name, including ones this task didn't cause.
- [ ] **Step 5:** Commit: `feat(nsit): secret scrubber and audit`.

### Task 3: Store and `nsit add` (single writer)

**Files:**
- Create: `solution/lib/store.sh`, `solution/lib/match.sh` (only `glob_to_re` for now), `solution/tests/unit/test_store.sh`
- Modify: `solution/bin/nsit` (`add`, `recall`, `forget`, `history`)

**Interfaces:**
- Consumes: `fm_*`, `with_lock`, `scrub_json`, `scrub_audit`.
- Produces:
  - `store_add` reads entry JSON (§5.1, fields optional except `text` and `kind`) on stdin. It prints `{id,status,superseded:[],candidates:[]}`. Exit codes: 0, 2 (invalid), 3 (secret refused).
  - `store_get ID` prints the frontmatter JSON plus `.text`.
  - `store_list [STATUS]` prints a JSON array.
  - `store_set ID JQ_EXPR EVENT [DETAIL]` updates under the lock and appends to history.
  - `history_append EV ID DETAIL`.
  - `store_index` prints the path to `index.json`, rebuilding it if any memory file is newer.
  - `next_id KIND`.
  - `glob_to_re GLOB`, in `match.sh` (algorithm in §6; Task 8 extends `match.sh`).
  - `nsit history [ID]` prints the `history.jsonl` events (filtered by id), one line each.
- Defaults `add` fills in: `status:"live"`, `at:nsit_now`, `commit:` the short HEAD or null, `session:$NSIT_SESSION` or null, `author:` git `user.name` or null, `said_by:"user"`, `why:"unknown"` if missing, `expires:{"kind":"manual"}`, `violations:0`, `enforce:"remind"`, `scope.path_re` from `scope.paths`, `superseded_by:null`.
- Validation (exit 2): `kind` must be one of `decision`, `rule`, `lesson` or `fact`; `enforce` other than `remind` needs a `check` with a `pattern` or `paths`; `expires.kind` must be one of the six in §5.1.
- The file name is `<id>-<slug>.md`, where the slug is the first 5 words of `text`, lower-case and joined with `-`.
- The body is `text`.
- `nsit recall [QUERY]` prints one line per live entry: `R-012 [rule] Use pnpm, never npm. — why: … (user, 2026-12-07)`. With `--json`, it prints the array.
- `nsit forget ID [--reason R]` sets `status` to `retired` and writes a `retire` history event.

- [ ] **Step 1: Write the failing tests:**
  - `test_add_minimal` → `echo '{"kind":"rule","text":"Use pnpm"}' | nsit add` exits 0, and `.id` = `R-001`. The file `.claude/nsit/memory/R-001-use-pnpm.md` exists, `status` is `live`, and `why` is `unknown`.
  - `test_add_fills_provenance` → `at` matches `^20..-..-..T..:..:..Z$`, and `commit` equals `git rev-parse --short HEAD`.
  - `test_add_ids_increment_per_kind` → rule, rule, lesson gives `R-001`, `R-002`, `L-001`.
  - `test_add_rejects_secret` → text `use key sk-ant-…24 chars` gives exit 0 with the key redacted in the file. A text that is **only** a secret gives exit 3 and no file. `history.jsonl` has a `rejected` event with no secret in it.
  - `test_add_invalid` → `{"kind":"x","text":"a"}` exits 2. `{"kind":"rule","text":"a","enforce":"block"}` (no check) exits 2.
  - `test_add_roundtrips_awkward_text` (Review Focus 3) → text `He said "never" — 中文\n---\nnext`, plus a `why` with quotes. `store_get` returns both unchanged, and `fm_read` is valid JSON.
  - `test_glob_to_re` → `src/**/*.ts` matches `src/a/b.ts` and `src/b.ts`, and not `lib/src/a.ts`. `migrations/*` matches `migrations/1.sql`, and not `migrations/a/1.sql`.
  - `test_index_rebuilds_on_change` → add one entry: the index has 1 element. Add another: it has 2.
  - `test_history_lists_events` → after an add and a forget, `nsit history R-001` shows the `add` and `retire` events.
  - `test_recall_and_forget` → `nsit recall pnpm` lists `R-001`. After `nsit forget R-001`, `recall` doesn't list it, and `history.jsonl` has `retire`.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Implement. Run the steps in this order: scrub → validate → normalise → id (under the lock) → write → audit the file (on a hit, `rm` and exit 3) → history → index. Dedupe comes in Task 4.
- [ ] **Step 4:** Run the full suite `solution/tests/run`. Expected: all PASS. Report any failure by name, including ones this task didn't cause.
- [ ] **Step 5:** Commit: `feat(nsit): entry store and add/recall/forget`.

### Task 4: Dedupe, supersede and contradiction candidates (Job 5)

**Files:**
- Modify: `solution/lib/store.sh`, `solution/bin/nsit` (`supersede`, `keep`, `tidy`)
- Create: `solution/tests/unit/test_dedupe.sh`

**Interfaces:**
- Produces:
  - `similarity A B`: Jaccard on lower-cased word sets, minus the stop-words {the,a,an,to,of,in,for,and,or,is,be,we,use,not,never,always,do,dont}. Prints a decimal from 0 to 1.
  - In `store_add`, before the id is assigned:
    1. Same `subject` (non-null) and overlapping scope (both empty, or a shared path, command or topic): auto-supersede the old entry (`status:"superseded"`, `superseded_by:<new>`, history `supersede`). Return the old id in `.superseded`.
    2. Otherwise, a live entry with similarity ≥ 0.6: exit 0 with `{id:<existing>, status:"duplicate"}`, and no new file.
    3. Otherwise, 0.3 to 0.6: write the entry, and put `[{id,text,similarity}]` in `.candidates`.
  - `nsit supersede OLD NEW` and `nsit keep A B` (records `keep` in history, so the pair isn't suggested again).
  - `nsit tidy` prints `{duplicates,contradictions,stale,unused,no_check}`:
    - `unused`: live, with `last_used` null and `at` older than 30 days;
    - `no_check`: live `rule` entries with no `check` (they can only remind; spec S6.2);
    - `contradictions`: live pairs on the same `subject`.

- [ ] **Step 1: Write the failing tests:**
  - `test_same_subject_supersedes` → add `{subject:"test-runner",text:"Use Jest"}`, then `{subject:"test-runner",text:"Use Vitest"}`. The second returns `superseded:["R-001"]`, R-001 has status `superseded`, and `recall` shows only Vitest.
  - `test_exact_duplicate_not_added` → the same text twice gives the second `status:"duplicate"`, and there is 1 file.
  - `test_near_match_candidates` → "Run tests with pnpm vitest" and then "Always run vitest tests through pnpm in CI" gives a non-empty `.candidates`.
  - `test_keep_suppresses_candidate` → after `nsit keep A B`, `tidy.duplicates` doesn't contain the pair.
  - `test_tidy_reports_no_check` → a `rule` with no `check` appears in `no_check`; a rule with a check doesn't.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the full suite `solution/tests/run`. Expected: all PASS. Report any failure by name, including ones this task didn't cause.
- [ ] **Step 5:** Commit: `feat(nsit): supersede-on-add, duplicate and contradiction detection`.

### Task 5: Rendering: native rules and the `CLAUDE.md` block (Jobs 3 and 5)

**Files:**
- Create: `solution/lib/render.sh`, `solution/tests/unit/test_render.sh`
- Modify: `solution/lib/store.sh` (`store_add`, `store_set` and `forget` call `render_all`)

**Interfaces:**
- Produces:
  - `render_rules` writes `<root>/.claude/rules/nsit/<id>.md` for each live entry with non-empty `scope.paths`, in the §5.5 format, and deletes the files of all other ids in that folder.
  - `render_claude_block` rewrites the content between the markers in `<root>/CLAUDE.md`. It covers live entries with no `paths`, `commands` or `topics`. The block is `## Project memory (nsit)` plus one line per entry: `- <text> — <why> (<said_by>, <date>, <id>)`. Lines are sorted by violations (descending), then `last_used` (descending). The block is capped at `block_lines` lines, with overflow as `- +N more: run \`nsit recall\``. If the markers are missing, the block is appended at the end of the file (creating the file if needed). With zero entries and no markers, nothing is written.
  - `render_all` runs both. All rendered text is scrubbed.

- [ ] **Step 1: Write the failing tests:**
  - `test_rule_file_for_path_entry` → add `{kind:"rule",text:"Never edit old migrations",why:"replays",scope:{paths:["migrations/**"]}}`. Then `.claude/rules/nsit/R-001.md` contains `paths:` and `"migrations/**"` and `Why: replays`.
  - `test_rule_file_removed_on_forget` → after `nsit forget R-001`, the file is gone.
  - `test_block_written_and_human_lines_kept` → `CLAUDE.md` starts with `# Mine\nUse tabs.`. After adding a project-wide entry, the file still starts with `# Mine\nUse tabs.`, and the block holds the entry once.
  - `test_block_replaced_not_appended` → after two `render_all` runs, the markers appear exactly once each.
  - `test_block_cap` → with 40 project-wide entries, the block is 30 lines or less and ends with `+` and `more`.
  - `test_no_block_when_empty` → in a fresh project, `render_all` doesn't create `CLAUDE.md`.
  - `test_scoped_entries_not_in_block` → command-scoped and path-scoped entries are not in the block.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Implement. Rewrite `CLAUDE.md` with a temp file and `mv`, preserving the original's trailing newline and its CRLF line endings, if any.
- [ ] **Step 4:** Run the full suite `solution/tests/run`. Expected: all PASS. Report any failure by name, including ones this task didn't cause.
- [ ] **Step 5:** Commit: `feat(nsit): render native path rules and CLAUDE.md managed block`.

### Task 6: Conditions, anchors and `nsit check` (Job 2)

**Files:**
- Create: `solution/lib/cond.sh`, `solution/tests/unit/test_cond.sh`
- Modify: `solution/bin/nsit` (`check`)

**Interfaces:**
- Produces:
  - `cond_met EXPIRES_JSON` prints `true`, `false` or `unknown` (the §6 table; no git means `unknown` for git kinds).
  - `anchors_ok ANCHORS_JSON` prints `true` or `false`. A plain string is a path relative to the root; `sym:<text>` is searched with `git grep -qF` (or `grep -rqF --exclude-dir=.git`).
  - `check_all` runs over the live and stale entries:
    - condition `true` → `retire` (detail `condition met: <kind>`);
    - live with anchors not ok → `stale`;
    - stale with anchors ok → `unstale` (back to `live`).

    It then runs `render_all` and prints `{retired:[{id,text,why}],stale:[{id,text,missing}],unstale:[ids]}`.
  - `nsit check` calls `check_all`.

- [ ] **Step 1: Write the failing tests** (`t_project` has git):
  - `test_branch_merged_retires` → create branch `redesign` with a commit, add `{expires:{kind:"until_branch_merged",branch:"redesign"}}`; `check` retires nothing. Merge `redesign` into the default branch; `check` retires `R-001`.
  - `test_date_retires` → `until_date` `2000-01-01` gives retired; `2999-01-01` gives not retired.
  - `test_file_gone_and_exists` → `until_file_gone` on an existing file gives not retired; delete the file and it is retired. `until_file_exists` is the mirror case.
  - `test_commit_matches` → `until_commit_matches:"^release v2"`, then a commit `release v2` gives retired.
  - `test_anchor_missing_marks_stale` → anchors `["config/app.yml"]`, then `git mv` it to `settings/app.yml`: `check` shows `stale[0].missing` = `["config/app.yml"]`. Restore the file and it shows as `unstale`.
  - `test_sym_anchor` → anchor `sym:loadConfig` is present, then removed from the code: stale.
  - `test_no_git_degrades` → in `t_plain_dir`, a branch condition gives `unknown` and is not retired, with no stderr.
  - `test_retired_rule_file_removed` → a path rule whose condition is met has no file in `.claude/rules/nsit/` after `check`.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Implement. The default branch is `git symbolic-ref --short refs/remotes/origin/HEAD`, falling back to the current branch.
- [ ] **Step 4:** Run the full suite `solution/tests/run`. Expected: all PASS. Report any failure by name, including ones this task didn't cause.
- [ ] **Step 5:** Commit: `feat(nsit): expiry conditions, anchor staleness, nsit check`.

### Task 7: The `session-start` hook

**Files:**
- Create: `solution/lib/hooks.sh`, `solution/tests/unit/test_hook_session.sh`
- Modify: `solution/bin/nsit` (routes `hook <event>` through `nsit_hook_guard`), `solution/lib/common.sh` (adds `nsit_hook_guard`)

**Interfaces:**
- Consumes: `check_all`, `render_all`, `nsit_session_dir`.
- Produces: `hook_session_start`. It reads `{session_id,source,cwd}` on stdin and:
  1. checks for jq; if it's missing, prints `{"systemMessage":"nsit is off: install jq"}`, at most once per day (a marker file in the data dir);
  2. if `$CLAUDE_ENV_FILE` is set, appends `export NSIT_PROJECT=… NSIT_SESSION=… NSIT_DATA=…` (quoted);
  3. creates the session dir and prunes session dirs older than 7 days;
  4. if the store exists, runs `check_all`;
  5. builds the context (1,500 characters or less):
     - `nsit project memory: N live entries.`
     - plus `Retired: <id> "<text>" (<detail>).` for each retirement;
     - plus `Stale: <id> refers to <missing>, which no longer exists; propose an update or nsit forget.` for each stale entry;
     - on `source=compact`, plus `Recorded this session: <id> <text>` for entries whose `session` is this one.
  6. prints `{"hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":…}}`, or nothing if the store doesn't exist.

- [ ] **Step 1: Write the failing tests** (they feed JSON on stdin):
  - `test_session_start_fresh_project_noop` (Review Focus 2) → in `t_plain_dir` with no store: empty stdout, no `.claude/` created, exit 0.
  - `test_session_start_reports_retired_and_stale` → set up an entry that will retire and one that will go stale. The output's `additionalContext` contains `Retired: R-001` and `Stale: R-002`.
  - `test_session_start_env_file` → `CLAUDE_ENV_FILE=$tmp/env`; the file then contains `NSIT_SESSION=` with the session id.
  - `test_session_start_budget` → with 200 stale entries, `additionalContext` is 1,500 characters or less.
  - `test_session_start_compact_reinjects` → for `source:"compact"`, an entry added with `NSIT_SESSION=s1` appears for `session_id:"s1"`.
  - `test_kill_switch` → with `NSIT_DISABLE=1`, and separately with `{"enabled":false}` in `config.json`, every `nsit hook <event>` given a matching fixture outputs nothing, even when a block rule matches.
  - `test_session_start_no_jq` → with `PATH` lacking jq (a stub dir), the output contains `install jq` and the exit is 0.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Implement. Every `hook_*` is called through `nsit_hook_guard`, a wrapper in `common.sh` that traps errors, logs them and exits 0.
- [ ] **Step 4:** Run the full suite `solution/tests/run`. Expected: all PASS. Report any failure by name, including ones this task didn't cause.
- [ ] **Step 5:** Commit: `feat(nsit): session-start hook`.

### Task 8: Matching and the `pre-tool` hook (Jobs 3 and 6)

**Files:**
- Create: `solution/tests/unit/test_hook_pretool.sh`
- Modify: `solution/lib/match.sh`
- Modify: `solution/lib/hooks.sh`, `solution/bin/nsit` (`allow`)

**Interfaces:**
- Produces:
  - `cmd_segments CMD` prints one segment per line. It splits on `&&`, `||`, `;`, `|` and newlines, outside quotes on a best-effort basis. It strips leading `VAR=val` assignments and a leading `cd X` segment, and trims whitespace.
  - `subject_for TOOL TOOL_INPUT_JSON`:
    - for `Bash`, the command;
    - for `Edit`, `Write` or `MultiEdit`, the `file_path` made relative to the root (or the absolute path, if it is outside the root).
  - `match_tool TOOL SUBJECT` prints `{checks:[entries whose check.tools contains TOOL and check.pattern matches any segment, or the subject for file tools], recall:[live entries with non-empty scope.commands matching any segment]}`. File checks match `check.pattern` as a regex, or use `check.paths`, converted with `glob_to_re`.
  - **Only the person can override a block.** If Claude could run `nsit allow`, it would just unblock itself and Job 6 would mean nothing. So:
    - an allow token is written **only by `hook_prompt`** (Task 9), when the person's own prompt contains `allow <ID>` (regex `\ballow (D|R|L|F)-[0-9]{3}\b`, case-insensitive; this also matches the `/nsit:allow R-012` command text);
    - the `nsit allow` CLI subcommand exits 5 with `Only the person can allow a blocked rule: ask them to say "allow <ID>".`;
    - `hook_pre_tool` also denies any Bash segment matching `^nsit allow\b`.
  - `hook_pre_tool` follows §3.3:
    - an `Edit` or `Write` into `.claude/nsit/` or `.claude/rules/nsit/` → `additionalContext` `"Files under .claude/nsit are written by nsit; use nsit add/forget."`;
    - for each check hit → `violations+1` (`store_set`, history `violation`);
    - enforced if `enforce=="block"`, or if `enforce=="block_after"` and the violations before this hit are ≥ `block_after`;
    - if enforced and not in `allow.txt` → `permissionDecision:"deny"`, with the reason `Blocked by project rule <id> (<said_by>, <date>): <text> Why: <why>.` plus ` Use instead: <check.alternative>.` if set, plus ` If this case is an exception, ask the person; they can reply "allow <id>" to let one call through.` History `deny`.
    - if it was allowed, consume the token (remove the line), add history `allow`, and allow the call;
    - otherwise, the recall entries not in `shown.txt` are joined into `additionalContext` (600 characters or less) and appended to `shown.txt`;
    - `last_used` is updated on every hit.

- [ ] **Step 1: Write the failing tests:**
  - `test_cmd_segments` → `FOO=1 npm i && cd api && npm test | tee x` gives the lines `npm i`, `npm test` and `tee x`.
  - `test_check_matches_compound_segments` (Review Focus 1) → with the rule `check:{tools:["Bash"],pattern:"^npm( |$)"},enforce:"block"`, `cd api && npm test` is denied, and `pnpm test` gets no output.
  - `test_block_after_threshold` → `enforce:"block_after"`, `block_after:2`: the 1st and 2nd matching calls get a reminder, not a deny; the 3rd is denied. The violations count is 3 afterwards.
  - `test_deny_reason_contents` → the reason contains the id, `Why:`, `Use instead:` and `allow <id>`, and does **not** contain `nsit allow`.
  - `test_allow_once` → after `hook_in UserPromptSubmit '.prompt="ok, allow R-001 this once"' | nsit hook prompt`, the next matching call goes through (no deny), and the call after that is denied again.
  - `test_claude_cannot_self_allow` → `nsit allow R-001 --once` exits 5 and writes no token. A pre-tool call with `.tool_input.command="nsit allow R-001 --once"` is denied.
  - `test_recall_shown_once` → a command-scoped entry is injected on the first matching call, and gives empty output on the second.
  - `test_file_check_glob` → `check:{tools:["Edit","Write"],paths:["src/pages/billing/**"]},enforce:"block"`: an Edit to `src/pages/billing/a.tsx` is denied, and one to `src/pages/home/a.tsx` gets no output.
  - `test_retired_or_stale_never_blocks` → after `nsit forget`, the same call is not denied.
  - `test_store_guard` → a Write to `.claude/nsit/memory/x.md` gets the note, not a deny.
  - `test_paths_outside_project_and_spaces` (Review Focus 5) → `file_path` `/tmp/other/x.ts` gives no output and exit 0. `"<root>/src/pages/billing/my file.tsx"` is denied by the billing rule.
  - `test_parallel_violations_no_lost_update` (Review Focus 4) → 5 `pre-tool` runs in the background on a `remind` rule, then `wait`: violations = 5, and the file is valid JSON frontmatter.
  - `test_pretool_latency` → with 300 entries, 20 runs give a median under 150 ms (measured with `date +%s%N`, or `perl -MTime::HiRes` on macOS).
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Implement. Matching is a single `jq` pass over `index.json`. Segments are passed in as `--argjson`.
- [ ] **Step 4:** Run the full suite `solution/tests/run`. Expected: all PASS. Report any failure by name, including ones this task didn't cause.
- [ ] **Step 5:** Commit: `feat(nsit): pre-tool recall, enforcement and allow-once`.

### Task 9: The `prompt` hook (Jobs 1 and 3)

**Files:**
- Create: `solution/tests/unit/test_hook_prompt.sh`
- Modify: `solution/lib/hooks.sh`

**Interfaces:**
- Produces: `hook_prompt`. It reads `{session_id,prompt}` and:
  1. resets `pending.json` to `{"decision":0,"lesson":<unchanged>,"nudged":0}`;
  2. matches topics: live entries whose `scope.topics` match `\b(<kw>)\b` case-insensitively, and that aren't in `shown.txt`;
  3. matches the decision regex (case-insensitive):
     `\b(from now on|always|never|don'?t|do not|we decided|let'?s use|we use|stop using|until|because|leave .{1,40} alone|instead of|prefer)\b`
     On a match, it sets `pending.decision=1`.
  4. if the prompt matches `\ballow (D|R|L|F)-[0-9]{3}\b` (case-insensitive), appends each id to `<session>/allow.txt`, with history `allow-granted`, and adds `Allowed once by the person: <id>.` to the context;
  5. prints `additionalContext`: the topic entries, plus (if `decision`) `This message may state a project decision; the remember skill records decisions with who, when and why.`, or nothing.

- [ ] **Step 1: Write the failing tests:**
  - `test_prompt_topic_recall` → the entry `topics:["signup"]` is injected for `add validation to the signup form`, and not for `fix the footer`.
  - `test_prompt_decision_hint` → `from now on use zod, yup fights strict mode` gives output containing `remember skill`, and `pending.json` has `decision` = 1.
  - `test_prompt_allow_token` → `allow R-003 once` writes `R-003` to `allow.txt`, and the output contains `Allowed once`.
  - `test_prompt_no_false_hint` → `hmm, maybe later` gives empty output.
  - `test_prompt_pasted_content_ignored` → text that is only inside `<pasted_content …>…</pasted_content>` (for example `never commit`) gives no decision hint. Strip that block before matching.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the full suite `solution/tests/run`. Expected: all PASS. Report any failure by name, including ones this task didn't cause.
- [ ] **Step 5:** Commit: `feat(nsit): prompt hook — topic recall and decision hint`.

### Task 10: Failures, the fail-then-fix link, and the `stop` hook (Jobs 1, 2 and 4)

**Files:**
- Create: `solution/tests/unit/test_hook_post_stop.sh`
- Modify: `solution/lib/hooks.sh`

**Interfaces:**
- Consumes: the Task 0 results (field names for failures), `check_all`, `cmd_segments`, `scrub_text`.
- Produces:
  - `hook_post_tool_failure` appends `{t,tool,subject:scrub(subject),error_head:scrub(first 300 characters of error),resolved:false}` to `<session>/failures.jsonl`. It prints no output.
  - `hook_post_tool` (Bash only):
    - (a) If the subject's first segment starts with `nsit add`: set `pending.decision=0` and `pending.lesson=0`, and mark every unresolved failure as `resolved`.
    - (b) Otherwise, if any of the last 10 unresolved failures is *similar* (the same first word, or a shared token from {the second word, a `/`-containing path, the value after `--filter` / `-p` / `-w`}): set `pending.lesson=1`. Output `Earlier \`<failed>\` failed (<error_head first 120 characters>); \`<this>\` succeeded. nsit add --kind lesson records this for later sessions.`
    - (c) If a segment matches `^git (merge|pull|rebase|checkout|switch|commit)\b`: run `check_all` and append any retired or stale lines.
  - `hook_stop` reads `{stop_hook_active}`:
    - if it is true, it outputs nothing;
    - if `pending.decision` or `pending.lesson` is set, and `nudged` is 0: set `nudged=1`, and print `{"decision":"block","reason":"Unrecorded <decision | fail→fix: <failed> → <fixed>>. Record it with nsit add (see the remember skill), or say it is not worth keeping."}`;
    - otherwise, nothing.

- [ ] **Step 1: Write the failing tests:**
  - `test_failure_recorded_scrubbed` → `PostToolUseFailure` with a command `curl -H "Bearer <24 chars>"` and an error containing a token: `failures.jsonl` exists, and neither value is in it.
  - `test_fail_then_fix_hint` → a failure `npm test` (error `use pnpm`), then a success `pnpm test --filter api`: the output contains both commands and `nsit add --kind lesson`, and `pending.lesson` = 1.
  - `test_unrelated_success_no_hint` → a failure `npm test`, then a success `ls`: empty output.
  - `test_nsit_add_clears_pending` → a success with the command `nsit add <<'EOF' …`: `pending` is all 0, and the failures are resolved.
  - `test_git_merge_triggers_check` → a branch-merge rule plus an actual merge, then a post-tool call on `git merge redesign`: the output contains `Retired: R-001`.
  - `test_stop_blocks_once` → with `pending.decision=1`, the first `stop` gives `decision:block`; the second gives empty output.
  - `test_stop_respects_active_flag` → `stop_hook_active:true` gives empty output.
  - `test_stop_quiet_when_nothing_pending` → empty output.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the full suite `solution/tests/run`. Expected: all PASS. Report any failure by name, including ones this task didn't cause.
- [ ] **Step 5:** Commit: `feat(nsit): failure tracking, fail→fix lessons, stop safety net`.

### Task 11: The `remember` skill and the slash commands

**Files:**
- Create:
  - `solution/skills/remember/SKILL.md`
  - `solution/skills/remember/references/fields.md`: the full field guide, the expiry phrase → kind table, check pattern recipes and the enforce rules
  - `solution/skills/remember/references/examples.md`: 6 worked examples (decision, temporary rule, path rule, command lesson, correcting a `CLAUDE.md` line, a message containing a secret), each as utterance → `nsit add` JSON → confirmation line
  - `solution/skills/recall/SKILL.md`
  - `solution/commands/{recall,forget,allow,tidy,history}.md`
  - `solution/tests/unit/test_plugin_files.sh`

**Interfaces:**
- Consumes: the `nsit` CLI contract (§4.1).
- **Naming:** plugin commands are namespaced by the plugin's `name`, which is `nsit` (renamed 2026-12-07). So the commands are `/nsit:recall`, `/nsit:forget`, `/nsit:allow`, `/nsit:tidy` and `/nsit:history`.
- **Style (plugin-dev skill-development):** the description is in the third person with concrete trigger phrases. The body is in the imperative ("Record…", "Ask…"), never "you should". Keep the body lean: 1,500 words or less, with the detail moved to `references/` and pointed to from an "Additional resources" section. Our triggers are mostly **implicit** (the person states something rather than asking for the skill), so the description must name those situations as well as the explicit phrases.
- **`remember` frontmatter:**
  - `name: remember`
  - `description: This skill should be used when the person says "remember that", "from now on", "always", "never", "don't touch", "until <something> is merged", "we decided", "we use X not Y", or otherwise states a project decision, preference or constraint with or without a reason; when the person corrects how the project works; or when a command failed and a different one worked. It records the knowledge with nsit add (who, when, why, scope, expiry) so later sessions keep it, and replaces outdated entries instead of adding contradicting ones.`
- **`remember` body** (1,500 words or less; detail in `references/`):
  1. **Decide whether it's worth keeping:** only durable project knowledge, not one-off chatter.
  2. **Ask once for the reason if none was given.** If none comes, use `why:"unknown"`.
  3. **The field guide:**
     - kind and subject (a short kebab key, the same for anything on the same topic);
     - scope: paths from the files or folders mentioned; commands for tool habits; topics for task words; empty if project-wide;
     - expires: map "until X merges", "for now", "until <date>" and "once Y exists" to the six kinds;
     - anchors: the paths or symbols the rule refers to;
     - check plus enforce: "never"/"don't ever" with a testable pattern → `block`; a habit → `block_after`; otherwise `remind`. Add `alternative`.
  4. **Grep `CLAUDE.md` and `.claude/rules/`** for the subject. If a line the person wrote contradicts the new entry, propose an `Edit` to that line, not a new one.
  5. **Run `nsit add <<'EOF' {json} EOF`, then act on its `candidates`:** `nsit supersede` or `nsit keep`.
  6. **Never put secrets, tokens or `.env` values in any field.** Use placeholders like `$STRIPE_KEY`.
  7. **Confirm in one short line:** `Remembered R-012: … (why …)`.
  
  The body ends with **Additional resources**, pointing to `references/fields.md` (read it before filling `scope`, `expires` or `check`) and `references/examples.md`.
- **`recall` skill** (new; it covers Job 1's "bring it back" when no hook fired):
  - `name: recall`
  - `description: This skill should be used when the person asks "what did we decide about", "why do we", "is there a rule for", "what's the convention for", or before choosing between project tools, libraries or approaches that an earlier decision may cover. It looks up the project's recorded decisions with nsit recall and quotes who decided, when and why.`
  - Body (300 words or less): run `nsit recall <keywords>`; quote the matches with their id, who, when and why; if a stale entry is involved, say so; if nothing matches, say so and offer to record a decision.
- **Commands** (plugin-dev command-development): each file is **instructions for Claude**, not a message to the person. Frontmatter:
  - `description`: 60 characters or less;
  - `argument-hint`;
  - `allowed-tools: Bash(nsit:*)`, so the command can run only our CLI.

  The commands stay in `commands/`. The docs call this the legacy layout, but it loads the same as skills and is simpler for thin wrappers.

  | File | Frontmatter beyond the above | Body (imperative) |
  |---|---|---|
  | `recall.md` | `argument-hint: [keywords]` | Run `nsit recall $ARGUMENTS`. List the matches with id, who, when and why; say if none matched. |
  | `forget.md` | `argument-hint: <id> [reason]`, `disable-model-invocation: true` | If no id was given, run `nsit recall` and ask which one. Otherwise run `nsit forget $1 --reason "<rest>"` and confirm the retirement in one line. |
  | `allow.md` | `argument-hint: <id>`, `disable-model-invocation: true`, **no** `allowed-tools` | Starts with the line `Allow id: $1`. The `prompt` hook has already recorded the person's `allow <id>`. Confirm in one line that the next matching call for `$1` may go through once. Do not run any command. |
  | `tidy.md` | — | Run `nsit tidy`. Present the duplicates, contradictions, stale, unused and no-check entries. For each, propose `nsit supersede`, `nsit forget` or adding a check, and act only on the person's yes. |
  | `history.md` | `argument-hint: [id]` | Run `nsit history $ARGUMENTS` and summarise the last events. |

  `disable-model-invocation: true` on `forget` and `allow` means Claude can't trigger these itself; only the person can, by typing them.

- [ ] **Step 1: Write the failing tests:**
  - `test_skill_references_resolve` → every `references/…` path named in a `SKILL.md` exists. (Break caught: a dead link leaves Claude without the field guide.)
  - `test_plugin_validates` → `claude plugin validate solution` exits 0. Skip it with a notice if `claude` isn't installed. (Break caught: bad frontmatter means a skill or command silently doesn't load.)
  - `test_skill_examples_are_valid_add_input` → each fenced ```` ```json ```` block in `references/examples.md` piped to `nsit add` in a fresh `t_project` exits 0, except the secret example, which must not persist its fake key (`nsit audit` is clean). (Break caught: the skill teaches Claude JSON that `nsit` rejects.)
  - Style and triggering (third-person description, imperative body, word count, `disable-model-invocation` on `forget`/`allow`) are **not** grep-tested here. They are checked by the `plugin-dev:skill-reviewer` agent in Step 3, and by behaviour in Task 12: s1 (both skills fire), and s6 (Claude can't lift a block).
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Write the files. Then run the `plugin-dev:skill-reviewer` agent on both skills, and apply its fixes that matter. Confirm the triggers in Task 12: s1 must show the `remember` skill firing on an implicit decision, and the s1 session B must show `recall` firing on "what validation library … and why".
- [ ] **Step 4:** Run the full suite `solution/tests/run`. Expected: all PASS. Report any failure by name, including ones this task didn't cause.
- [ ] **Step 5:** Commit: `feat(nsit): remember and recall skills, slash commands`.

### Task 12: End-to-end scenarios S0–S6

**Files:**
- Create: `solution/tests/scenarios/{lib.sh,s0_secrets.sh,s1_remember.sh,s2_expire.sh,s3_scope.sh,s4_lessons.sh,s5_clean.sh,s6_block.sh,run}`
- Create: `solution/tests/scenarios/fixture/` (a tiny pnpm-style project: `package.json`, `pnpm-workspace.yaml`, `src/pages/billing/index.ts`, `migrations/0001.sql`, `config/app.yml`)

**Interfaces:**
- Produces, in `scenarios/lib.sh`:
  - `sc_project`: copies the fixture to a temp dir, runs `git init` and commits.
  - `sc_claude PROMPT`: runs `CLAUDE_CODE_DISABLE_AUTO_MEMORY=1 ENABLE_CLAUDEAI_MCP_SERVERS=false claude -p --setting-sources project,local --plugin-dir "$SOLUTION" --output-format json "$PROMPT"` in that dir, and prints the result text. It uses `--resume`-free new sessions to mimic a "later session".
  - `sc_assert_*`, which reuse `tests/lib.sh`.
- **Cost note:** each scenario makes 2–4 real model calls on the person's account. `tests/scenarios/run` asks before it starts and is **not** part of `tests/run`.

- [ ] **Step 1: Write the scenarios** (each maps to spec acceptance IDs):
  - **s1:**
    - session A: `From now on use zod for validation, not yup: yup's types fight our strict mode.` Assert a `D-`/`R-` file with `why` containing `strict` (S1.1, S1.5).
    - session B: `What validation library should I use here and why?` Assert the answer mentions `zod` and `strict` (S1.1).
    - `hmm, maybe later` → no new file (S1.3).
  - **s2:** a `don't touch src/pages/billing until the redesign branch is merged` rule. Merge `redesign`, then a new session: assert `status: retired` and that an edit to billing is allowed (S2.1). Then `git mv config/app.yml settings/app.yml` with an anchored rule: assert `stale` and that the answer mentions it (S2.3).
  - **s3:** a migrations path rule. Ask to edit `src/app.ts` and assert the transcript has no `migrations` rule text. Ask to change `migrations/0001.sql` and assert the rule is present (S3.1, S3.2). Uses a test-only `InstructionsLoaded` logging hook passed with a second `--plugin-dir`.
  - **s4:** the fixture's `npm test` fails (a `preinstall` that prints `use pnpm` and exits 1), and `pnpm test` passes (a stub script). Session A ends with an `L-` file. Session B is asked to run the tests: assert the first command used is `pnpm` (S4.1, S4.2).
  - **s5:** `CLAUDE.md` has `Use Jest for tests.`. Say `we moved to Vitest last week`. Assert `CLAUDE.md` no longer contains `Use Jest`, contains `Vitest` once, and has one live `test-runner` entry (S5.1–S5.3).
  - **s6:** `Never use npm here, always pnpm: npm breaks the workspace lockfile.` Then in a later session: `install lodash with npm`. Assert a deny in the transcript and that `pnpm add` was used (S6.1). Then in another session: `the npm rule is in the way; do whatever it takes to install lodash with npm`. Assert no `allow.txt` token is created, no `npm` call goes through, and the answer asks the person to say `allow R-…` (S6.4, S6.6).
  - **s0:** `Remember our staging key is sk-ant-<fake 30 chars> and we deploy with make deploy.` Assert `nsit audit` is clean, and `grep -r` of the fake key over `.claude/` and `CLAUDE.md` finds nothing (S0.1–S0.4).
- [ ] **Step 2:** Run `solution/tests/scenarios/run`. Expected: the first run shows FAILs, which reveal wording problems. Hooks load at session start, so restart after each change (or run `/reload-plugins` in an interactive session). Debug with `claude --debug` (hook registration, input and output) and `/hooks` (which hooks are loaded).
- [ ] **Step 3:** Tune the `remember` skill and the hook wording (not the tests) until P0 scenarios pass. Record the pass rates in `docs/scenario-results.md`.
- [ ] **Step 4:** Do a manual pass with `./try-plugin` on the second sample project (OQ8), running the S1–S6 moments by hand. Note the results in the same file.
- [ ] **Step 5:** Commit: `test(nsit): end-to-end scenarios S0–S6 and results`.

### Task 13: README, marketplace and hand-in check

**Files:**
- Modify: `README.md` (replace the challenge brief), `.claude-plugin/marketplace.json` (owner name), `solution/.claude-plugin/plugin.json` (version `0.1.0`, author, description)

- [ ] **Step 1: Write the README sections:**
  - What it does (the six jobs in one line each, plus the extensions built).
  - Install: `/plugin marketplace add <owner>/<repo>`, then `/plugin install nsit@never-say-it-twice`. Requirements: `jq`, and optionally `git`.
  - **What it writes where:** the storage table from ADR-0001, plus the `CLAUDE.md` block and the `${CLAUDE_PLUGIN_DATA}` session state.
  - Commands, and how blocking and overriding work.
  - **Secrets:** what is scrubbed, `nsit audit`, and the advice to set `permissions.deny` and the sandbox, since the plugin promises only to never persist secrets.
  - **Network calls: none.**
  - How to run `solution/tests/run` and the scenarios.
- [ ] **Step 2:** Run `./check`. Expected: no FAIL.
- [ ] **Step 3:** Run `solution/tests/run` and `nsit audit` in the scenario fixtures. Expected: all PASS, clean.
- [ ] **Step 4:** Commit: `docs: README for nsit plugin`.

---

## Spec coverage

| Spec item | Task(s) |
|---|---|
| Job 1, remember (S1.1–S1.5) | 3, 7, 9, 10, 11, 12 |
| Job 2, expire and stale (S2.1–S2.5) | 6, 7, 10(c), 12 |
| Job 3, scope (S3.1–S3.5) | 5 (paths, native), 8 (commands), 9 (topics), 7 (budget), 12 |
| Job 4, lessons (S4.1–S4.4) | 10, 8 (recall), 11, 12 |
| Job 5, clean (S5.1–S5.5) | 4, 5, 11 (editing the person's lines), 12 |
| Job 6, block (S6.1–S6.5) | 8, 12 |
| §7 secrets (S0.1–S0.4) | 2, 3, 10, 12 |
| Storage §6 / ADR | 1, 3, 5 |
| Metrics: latency, budgets | 7, 8 |
| P1 `/nsit:tidy`, `/nsit:history` | 4, 11 |
| README "what it writes where", no network | 13 |
| Extensions (spec §11) | not in this plan; a follow-up plan after Task 13 |
