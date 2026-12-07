# nsit: never say it twice

A Claude Code plugin that gives Claude a project memory. Tell Claude something once ("we use zod, not yup, because…", "leave billing alone until the redesign merges", "never use npm here") and later sessions know it, at the moment it matters, until it stops being true.

## What it does

| Job | How |
|---|---|
| **Remember decisions** with who, when and why | The `remember` skill notices decisions, rules and corrections, even in passing, asks for the reason if none was given, and records them with `nsit add`. Each entry keeps who said it, the date, the commit and the session. |
| **Expire rules** and notice stale ones | Rules can end "until branch X is merged", "until <date>", "once file X exists", "while X is still there", or "until a commit matches". At every session start, nsit retires entries whose condition has been met and flags entries whose anchor (a file or a `sym:` symbol) has gone. |
| **Scope rules** to where they apply | Path rules become native `.claude/rules/nsit/<id>.md` files with `paths:`, which Claude Code loads only when a matching file is touched. Command rules are shown before a matching Bash command runs, once per session. Topic rules are shown when the person's message mentions the topic. Only project-wide entries go into `CLAUDE.md`. |
| **Learn from failures** | A failed command followed by a similar one that works becomes a proposed lesson. Claude asks the person, then records it. |
| **Keep instruction files clean** | A new entry on the same subject replaces the old one, instead of piling up beside it. Before recording, the skill checks the person's own `CLAUDE.md` lines and proposes an edit rather than adding a contradiction. The block nsit manages in `CLAUDE.md` is capped (30 lines by default) and sorted by use. `/nsit:tidy` lists duplicates, contradictions, stale and unused entries. |
| **Block rules that keep getting broken** | A rule with a check (a command pattern, or file paths) can deny tool calls: at once (`block`), or once it has been broken N times (`block_after`). The deny message gives the rule, the reason and the alternative. Only the person can let a single call through. |

## Install

In Claude Code:

```
/plugin marketplace add <github-user>/<this-repo>
/plugin install nsit@never-say-it-twice
```

A local clone works too: `/plugin marketplace add /path/to/this/repo`. Restart Claude Code after installing.

**Needs** `bash` (3.2 or later, so the macOS default works) and `jq`. `git` is optional: without it, branch and commit conditions never fire. Without `jq`, nsit turns itself off and says so once a day at session start.

**Turn it off** for one session with `NSIT_DISABLE=1`, or for a project with `{"enabled": false}` in `.claude/nsit/config.json`.

## What it writes, and where

| What | Where | Commit it? |
|---|---|---|
| Entries: one file each, JSON frontmatter plus the text | `.claude/nsit/memory/<id>-<slug>.md` | Yes, it is the team's memory |
| Event history (added, superseded, violated, denied, allowed, retired) | `.claude/nsit/history.jsonl` | Yes |
| Optional settings | `.claude/nsit/config.json` | Yes |
| Path-scoped rules, rendered from entries | `.claude/rules/nsit/<id>.md` | Yes (they are regenerated anyway) |
| Project-wide entries | `CLAUDE.md`, only between `<!-- nsit:begin -->` and `<!-- nsit:end -->`. Lines outside the markers are never touched. | Yes |
| Per-machine cache and session state: the index, a log, and per session the rules already shown, one-time allows, pending decisions and failed commands | `${CLAUDE_PLUGIN_DATA}/projects/<hash>/` (or `$NSIT_DATA` if set). Session folders older than 7 days are pruned. | No: it lives outside the project |

nsit writes nothing anywhere else. Every string it writes passes through the secret scrubber first.

Settings in `.claude/nsit/config.json` (all optional):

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
| `/nsit:history [id]` | Shows every event for an entry, or recent events |
| `/nsit:tidy` | Lists duplicates, contradictions, stale, unused and unchecked entries, and offers fixes |
| `/nsit:forget <id> [reason]` | Retires an entry. Only the person can run it. |
| `/nsit:allow <id>` | Lets one blocked call through. Only the person can run it. |

The same actions are available as `nsit <command>` in a shell inside a session, because the plugin's `bin/` is on Claude's PATH: `add`, `recall`, `history`, `forget`, `supersede`, `keep`, `tidy`, `check`, `render` and `audit`.

### Blocking and overriding

When a call breaks an enforced rule, the `PreToolUse` hook denies it. Claude sees: `Blocked by project rule R-001 (user, 2026-12-07): Use pnpm, never npm. Why: npm breaks the workspace lockfile. Use instead: pnpm. …`

To let one call through, the person starts a line of their message with `allow R-001` (or types `/nsit:allow R-001`). The hook reads it from the prompt and lets exactly one matching call run, even if Claude makes several at once. "Don't allow R-001", or the deny text pasted back, grants nothing.

Only the person can end an enforced rule: they say `forget R-001` (or `/nsit:forget R-001`), and Claude can then retire it, or replace it with a new rule on the same subject. An `allow` never does this: it lets one call through and nothing more, and a `forget` lets no call through. Without that, `nsit forget`, `nsit supersede` and a replacing `nsit add` are refused (exit 5), write nothing, and say why. The pre-tool hook also denies Write/Edit to nsit's files, Bash commands that reach into them, and changes to the variables nsit relies on. In your own terminal, outside Claude Code, the `nsit` commands work without asking.

Matching sees through common wrappers: `cd x && npm i`, `FOO=1 npm i`, `sudo`/`env`/`command`/`time`/`xargs npm i`, `/usr/local/bin/npm i`, `"npm" i`, `bash -c "npm i"`, `$(npm i)`. It is a guard rail, not a sandbox: a determined workaround (a script file that calls npm) is not caught. Pair it with Claude Code's `permissions.deny` for hard limits.

The hooks fail open. If nsit itself errors, the call goes ahead and the error is logged, so a bug in nsit never stops your work.

## Secrets

nsit never stores secrets. Before anything is written, it redacts:
- private keys;
- API keys, and GitHub, npm, AWS and Slack tokens;
- bearer tokens and JWTs;
- credentials in URLs;
- secret-looking JSON fields and `KEY=value` assignments;
- long random-looking tokens;
- any value from the project's `.env` files.

An entry whose text is only a secret is refused (exit 3), and nothing is stored. `nsit audit` scans everything nsit has written and names any file holding a secret, without printing the secret.

nsit promises only that it never persists a secret. It can't stop Claude from reading one. For that, use Claude Code's own `permissions.deny` (for example `Read(./.env)`) and the sandbox.

## Network calls

None. nsit is bash, jq and git, run locally. It makes no network calls and no model calls of its own. The judgment (is this a decision? what is its scope?) happens in the Claude session you are already running, through the skills.

## Tests

```bash
solution/tests/run                      # unit and hook tests (bash + jq, no network)
solution/tests/scenarios/run            # end-to-end: real `claude -p` sessions (uses your Claude usage; asks first)
```

The scenarios run S0 (secrets) to S6 (blocking) against a small fixture project. Results and pass rates are in [docs/scenario-results.md](docs/scenario-results.md).

## Design documents

- [docs/spec.md](docs/spec.md): what it must do
- [docs/adr/0001-hook-and-storage-design.md](docs/adr/0001-hook-and-storage-design.md): why hooks plus files
- [docs/system-design.md](docs/system-design.md): how
- [docs/plan.md](docs/plan.md): the build plan
- [docs/spike-notes.md](docs/spike-notes.md): what was verified against real Claude Code
- `.worklog/`: the work log
