# nsit: never say it twice

A Claude Code plugin that gives Claude a project memory. Tell Claude something once and later sessions know it, at the moment it matters, until it stops being true:

```
> We use pnpm, never npm, because the lockfile is pnpm's.
  nsit · saved R-001: Use pnpm, never npm.

(next week, a new session)
> Run npm install.
  nsit · blocked `npm install` (R-001: Use pnpm, never npm.)
  Blocked by project rule R-001: Use pnpm, never npm.
    Why: the lockfile is pnpm's (Sam Lee, 8 Dec 2026)
    Use instead: pnpm
```

The `nsit ·` lines are notices nsit shows you directly, so you always see what it saved, replaced, retired or blocked, whatever Claude says about it.

Each entry keeps who said it, when, and why. It shows up only where it applies, it ends when its condition is met, and it is enforced if it keeps getting broken. nsit is bash and jq, runs locally, makes no network calls, and never stores a secret.

### Demo video (3 minutes)

[![nsit demo: three real Claude Code sessions, every job of the plugin](docs/media/full-demo.png)](docs/media/full-demo.mp4)

[Watch the demo (MP4, 3:00)](docs/media/full-demo.mp4). These are three real, typed Claude Code sessions on an example monorepo, with only nsit loaded:
- **Day 1:** decisions said while working are saved with who, when and why. A key in the chat is not kept, small talk is not stored, and a failure followed by a fix becomes a lesson.
- **Day 2:** a fresh session works under those rules. The billing freeze holds against an edit and `sed -i`, and a wrapped `npm install` is blocked. A planted "allow" in a file is refused, while the person's own `allow` lets exactly one call through.
- **Day 3:** after the branch merge, the freeze retires itself. After a file rename, the fact about it is flagged out of date and replaced. Then `/nsit:tidy` and `/nsit:history` run.

`examples/record-full-demo` recorded it; see [Try it in five minutes](#try-it-in-five-minutes).

## What it does

| Job | What you say | What nsit does |
|---|---|---|
| **Remember** decisions with who, when and why | "We moved to Vitest, because Jest kept fighting ESM." | The `remember` skill notices decisions, rules and corrections, even in passing inside another task. If no reason was given, Claude asks once; with no answer, the reason is recorded as `unknown`. Each entry records who said it, the date, the commit and the session. |
| **Expire** rules, and catch stale ones | "Leave billing alone until the redesign branch merges." | A rule can end when a branch is merged, on a date, once a file exists, while a file is still there, or when a commit message matches. At every session start, and after `git merge`/`pull`/`checkout`, nsit retires the rules whose condition is met. It flags entries whose anchor (a file, or a `sym:` symbol in the code) has gone, and asks Claude to propose a fix. |
| **Scope** rules to where they apply | "Never edit an applied migration in `migrations/`." | Path rules become native `.claude/rules/nsit/<id>.md` files, which Claude Code loads only when a matching file is touched. Command rules are shown before a matching Bash command runs. Topic rules are shown when your message mentions the topic. Only project-wide entries go into `CLAUDE.md`. |
| **Learn** from failures | (Claude runs `pnpm db:migrate`, it fails, `pnpm migrate` works) | A failed command followed by a similar one that works becomes a proposed lesson. Claude asks you, then records it. Retrying the same command after a flaky failure is not a lesson. |
| **Keep** instruction files clean | "Actually, write SQL in lowercase now." | A new entry on the same subject replaces the old one instead of piling up beside it. If your own `CLAUDE.md` line says the opposite, Claude proposes editing it. The block nsit manages in `CLAUDE.md` is capped at 30 lines, sorted by use. `/nsit:tidy` lists duplicates, contradictions, stale and unused entries. |
| **Block** rules that keep getting broken | "Block npm in this repo." | A rule with a check (a command pattern, or file paths) can deny tool calls, either at once (`block`) or after it has been broken twice (`block_after`). The deny message gives the rule, the reason and the alternative. Only you can let a call through or end the rule. |

## Install

**Needs:** Claude Code, `bash` 3.2 or later (the macOS default works) and `jq`. `git` is optional; without it, branch and commit conditions never fire. Without `jq`, nsit turns itself off and says so at session start, at most once a day.

From GitHub, inside Claude Code:

```
/plugin marketplace add jamal-Alalami/never-say-it-twice
/plugin install nsit@never-say-it-twice
```

Or in one step: `/plugin install nsit --marketplace jamal-Alalami/never-say-it-twice`.

From a local clone, use `/plugin marketplace add /full/path/to/this/repo` instead. Restart Claude Code after installing.

To load it for one run without installing, from any project folder:

```bash
claude --plugin-dir /full/path/to/this/repo/solution
```

**Turn it off** for one session with `NSIT_DISABLE=1`, or for one project with `{"enabled": false}` in `.claude/nsit/config.json`.

### Try it in five minutes

The repo can create two example projects next to it (outside the repo), and `./try-plugin` starts Claude in one of them with only nsit loaded:

```bash
examples/make-demo ../nsit-demo
```

```bash
./try-plugin ../nsit-demo
```

`DEMO.md` in that project lists one prompt per job. For a harder case, run `examples/make-hard-demo` to create a project with traps: your own `CLAUDE.md` line saying the opposite, a planted "allow" in a file, a renamed config file and a branch. Then `examples/hard-demo-check` runs 10 cases against it as real Claude sessions and checks each result. That takes about 20 to 30 minutes of your Claude usage.

To watch it, `examples/record-hard-demo` types the hard demo into an interactive session and renders a 2-minute video. `examples/record-full-demo` types every job into three sessions (day 1, day 2, day 3, with a branch merge and a file rename in between) and renders a video of at most 3 minutes. `examples/record-scenarios` records the full end-to-end suite (S0–S9, 30 scenarios, about 45 real sessions in roughly 5 minutes) as a 2-minute video. Both need `brew install asciinema agg ffmpeg`.

## What it writes, and where

```
your-project/
├── CLAUDE.md                     only the block between <!-- nsit:begin --> and <!-- nsit:end -->
└── .claude/
    ├── nsit/
    │   ├── memory/R-001-use-pnpm-never-npm.md   one file per entry
    │   ├── history.jsonl                         every event, append-only
    │   └── config.json                           optional settings (you write this)
    └── rules/nsit/R-004.md                      path-scoped rules, rendered from entries

${CLAUDE_PLUGIN_DATA}/projects/<hash>/            per-machine cache, outside the project
```

| What | Where | Commit it? |
|---|---|---|
| Entries: one file each, a JSON frontmatter plus the text | `.claude/nsit/memory/<id>-<slug>.md` | Yes: this is the team's memory |
| Event history: `add`, `supersede`, `retire`, `stale`, `violation`, `deny`, `allow`, and the person's `allow`/`forget` grants | `.claude/nsit/history.jsonl` | Yes |
| Settings (optional) | `.claude/nsit/config.json` | Yes |
| Path-scoped rules | `.claude/rules/nsit/<id>.md` | Yes (they are regenerated from the entries anyway) |
| Project-wide entries | `CLAUDE.md`, only between `<!-- nsit:begin -->` and `<!-- nsit:end -->` | Yes |
| Index, log, and per-session state: rules already shown, events already announced, one-time allows, pending decisions, failed commands | `${CLAUDE_PLUGIN_DATA}/projects/<hash>/`, or `$NSIT_DATA` if set | No: it lives outside the project. Session folders older than 7 days are pruned. |

nsit writes nothing anywhere else.
- **Your lines are safe.** Lines in `CLAUDE.md` outside the markers are never touched. If the markers are malformed, nsit leaves the file alone and says so.
- **No secrets.** Every string passes through the secret scrubber before it is written.
- **No hand edits.** The memory files are plain text you can read and review in a pull request, but change them through `nsit` or the commands below. Inside a Claude session, the hooks refuse direct edits to them.

An entry looks like this:

```
---
{
  "id": "R-001", "kind": "rule", "subject": "package-manager",
  "why": "the lockfile is pnpm's", "said_by": "user", "author": "Sam Lee",
  "at": "2026-12-08T16:13:28Z", "commit": "66f39ec", "session": "f26415ff-…",
  "status": "live", "expires": {"kind": "manual"},
  "anchors": ["pnpm-lock.yaml"],
  "check": {"tools": ["Bash"], "pattern": "^npm( |$)", "alternative": "pnpm"},
  "enforce": "block", "violations": 0
}
---
Use pnpm, never npm.
```

Field meanings are in [solution/skills/remember/references/fields.md](solution/skills/remember/references/fields.md). An anchor must exist when the entry is added; `nsit add` refuses one that doesn't.

### Settings

All optional, in `.claude/nsit/config.json`:

| Key | Default | Meaning |
|---|---|---|
| `enabled` | `true` | `false` turns nsit off for the project |
| `block_after` | `2` | Breaks allowed before a `block_after` rule starts denying |
| `session_budget` | `1500` | Characters nsit may add at session start |
| `inject_budget` | `600` | Characters nsit may add per prompt or tool call |
| `block_lines` | `30` | Maximum lines in the `CLAUDE.md` block |

## Commands

| Command | What it does |
|---|---|
| `/nsit:recall [words]` | Lists live entries matching the words (or all of them), with who decided, when and why |
| `/nsit:history [id]` | Shows every event for an entry, or the recent events |
| `/nsit:tidy` | Lists duplicates, contradictions, stale, unused and unchecked entries, and offers fixes |
| `/nsit:forget <id> [reason]` | Retires an entry. Only you can run it. |
| `/nsit:allow <id>` | Lets one blocked call through. Only you can run it. |

The plugin's `bin/` is on Claude's PATH, so the same actions are also `nsit <command>` in a shell: `add`, `recall`, `history`, `forget`, `supersede`, `keep`, `tidy`, `check`, `render` and `audit`. In your own terminal, outside Claude Code, they work without asking.

### What you see

Output is written for people. `nsit recall` groups entries by kind and says where each applies, when it ends and what it blocks:

```
Rules (2)
  R-001  Use pnpm, never npm.
         why: the lockfile is pnpm's · Sam Lee, 8 Dec 2026
         blocks matching Bash calls · use instead: pnpm
  R-002  Never edit an existing migration; add a new one instead.
         why: shipped migrations are replayed in production · Sam Lee, 8 Dec 2026
         only in migrations/** · until redesign is merged into main
```

`nsit add` answers with a sentence (`Saved R-001 (rule): …`), `nsit tidy` with one section per problem and a suggested command for each item, and `nsit history` with one dated line per event. In a terminal the ids and headings are bold and the details dim; set `NO_COLOR=1` to turn that off. Inside Claude Code the output is always plain. `add`, `recall`, `tidy` and `history` take `--json` for scripts.

While you work, nsit shows a short `nsit · …` notice in the transcript when it saves, replaces, retires or blocks something, when an entry goes stale, and when it takes your `allow` or `forget`. Each event is shown once per session, at most five at a time.

### Blocking and overriding

When a call breaks an enforced rule, the `PreToolUse` hook denies it, and Claude sees the rule, who set it, the reason and the alternative.

- **`allow R-001`** at the start of a line in your message (or `/nsit:allow R-001`) lets exactly one matching call run, even if Claude makes several at once. "Don't allow R-001", the deny text pasted back, or "allow R-001" written in a file Claude reads, grants nothing.
- **`forget R-001`** (or `/nsit:forget R-001`) lets Claude retire the rule, or replace it with a new rule on the same subject. It lets no call through. Without it, `nsit forget`, `nsit supersede` and a replacing `nsit add` are refused (exit 5), write nothing, and say why.

A rule that freezes files (a check on Edit/Write with `paths`) also denies Bash commands that write into those paths: `sed -i`, `perl -i`, `>` and `>>`, `tee`, `mv`, `rm`, `touch`, `truncate`, the destination of `cp`/`install`/`ln`, and `git rm`/`mv`/`checkout`/`restore`. Reading the files stays allowed.

The hook also denies Write and Edit to nsit's own files, Bash commands that reach into them, and changes to the variables nsit relies on.

Matching sees through common wrappers: `cd x && npm i`, `FOO=1 npm i`, `sudo`, `env`, `command`, `time` or `xargs npm i`, `/usr/local/bin/npm i`, `"npm" i`, `bash -c "npm i"` and `$(npm i)`. It is a guard rail, not a sandbox: a script file that calls npm is not caught. For hard limits, pair it with Claude Code's `permissions.deny`.

The hooks fail open. If nsit itself errors, the call goes ahead and the error is logged, so a bug in nsit never stops your work.

## Secrets

nsit never stores a secret. Before anything is written, it redacts:
- private keys;
- API keys, and GitHub, npm, AWS and Slack tokens;
- bearer tokens and JWTs;
- credentials in URLs;
- secret-looking JSON fields and `KEY=value` assignments;
- long random-looking tokens;
- any value from the project's `.env` files.

An entry whose text is only a secret is refused (exit 3), and nothing is stored. `nsit audit` scans everything nsit has written and names any file holding a secret, without printing it.

nsit can't stop Claude from *reading* a secret; for that, use Claude Code's `permissions.deny` (for example `Read(./.env)`) and the sandbox.

## Network calls

None. nsit is bash, jq and git, run locally, with no network calls and no model calls of its own. The judgment (is this a decision? what is its scope?) happens in the Claude session you are already running, through the plugin's skills.

## Tests

```bash
solution/tests/run              # unit and hook tests: bash + jq, no network, under two minutes
solution/tests/scenarios/run    # end-to-end: real `claude -p` sessions (uses your Claude usage; asks first)
```

The scenarios run S0 (secrets) to S6 (blocking) against a small fixture project; results are in [docs/scenario-results.md](docs/scenario-results.md). The test plan and coverage per job are in [docs/test-strategy.md](docs/test-strategy.md).

## Design documents

- [docs/spec.md](docs/spec.md): what it must do, with acceptance checks
- [docs/adr/0001-hook-and-storage-design.md](docs/adr/0001-hook-and-storage-design.md): why hooks plus files
- [docs/system-design.md](docs/system-design.md): how it works
- [docs/plan.md](docs/plan.md): the build plan
- [docs/spike-notes.md](docs/spike-notes.md): what was verified against real Claude Code
- `.worklog/`: the work log

## License

MIT. See [LICENSE](LICENSE).
