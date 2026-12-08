# nsit entry fields

These are the fields of an nsit entry. Pass them to `nsit add` as flags (below). Only `kind` and `text` are required. nsit fills in `id`, `status`, `at`, `commit`, `session`, `author`, `violations` and `superseded_by` itself.

| Field | Type | Notes |
|---|---|---|
| `kind` | `decision` \| `rule` \| `lesson` \| `fact` | A decision is a choice between alternatives. A rule says what to do or not do. A lesson was learned from a failure. A fact says how the project is. |
| `text` | string | One or two sentences. Write rules in the imperative ("Use pnpm, never npm."). |
| `why` | string | The person's reason, shortened. Use `"unknown"` if they gave none. |
| `subject` | kebab-case string | One key per topic. A new entry with the same subject and an overlapping scope supersedes the old one. |
| `said_by` | `user` \| `claude` | Use `claude` only for a lesson the person agreed to keep. |
| `scope.paths` | globs | `src/pages/billing/**`, `migrations/*`, `docs/`. Rendered to a native `.claude/rules/nsit/<id>.md`, which loads when a matching file is touched. |
| `scope.commands` | regexes | Matched against each command in a Bash call (`cd x && npm i` is checked as `npm i`). Shown once per session. |
| `scope.topics` | words | Matched against the person's message as whole words, case-insensitively. |
| `expires` | object | See below. Defaults to `{"kind": "manual"}`. |
| `anchors` | strings | Paths from the project root, or `sym:<text>`, which is searched for in the code. Each must exist when the entry is added, or `nsit add` refuses it (exit 2). If one goes missing later, the entry is marked stale. |
| `check` | object | See below. Required for any `enforce` other than `remind`. |
| `enforce` | `remind` \| `block_after` \| `block_after_N` \| `block` | See below. |
| `block_after` | number | Optional threshold for `enforce: "block_after"`. The default comes from config (2). |

An entry with no `paths`, `commands` or `topics` is project-wide. It goes in the `CLAUDE.md` block that nsit manages.

## Flags

| Flag | Sets |
|---|---|
| `--kind K`, `--text T`, `--why W`, `--subject S`, `--said-by U`, `--enforce E` | the field of the same name |
| `--path GLOB`, `--command RE`, `--topic WORD` | `scope.paths`, `scope.commands`, `scope.topics` (repeatable) |
| `--anchor A` | `anchors` (repeatable) |
| `--check-tool T`, `--check-path GLOB` | `check.tools`, `check.paths` (repeatable) |
| `--check-pattern RE`, `--alternative A` | `check.pattern`, `check.alternative` |
| `--block-after N` | the threshold for `--enforce block_after` |
| `--until-merged B` (then `--into MAIN` if needed), `--until-date D`, `--until-exists P`, `--until-gone P`, `--until-commit RE` | `expires` |

`nsit add` with no flags reads the same fields as one JSON object on stdin, for scripts. Add `--json` to get the result as JSON (`id`, `status`, `superseded`, `candidates`) instead of sentences.

## Expiry: phrase → kind

| The person says | `expires` |
|---|---|
| "until the redesign branch is merged" | `--until-merged redesign` → `{"kind": "until_branch_merged", "branch": "redesign"}`. Add `--into main` after it if the target isn't the default branch. |
| "until Friday", "until 1 March" | `{"kind": "until_date", "date": "2026-12-11"}` (YYYY-MM-DD; the rule ends on that day). |
| "until we add an eslint config", "once X exists" | `{"kind": "until_file_exists", "path": ".eslintrc.json"}` |
| "while the legacy folder is still there" | `{"kind": "until_file_gone", "path": "legacy"}` |
| "until v2 is released" | `{"kind": "until_commit_matches", "pattern": "^release v2"}`: an ERE matched against messages of commits made after the entry. |
| "for now", with no condition | Ask what ends it. If nothing does, use `{"kind": "manual"}` and say it can be forgotten with `/nsit:forget`. |

Commits and merges from before the entry was recorded don't count, so a fresh branch doesn't count as "merged" the moment the rule is saved.

## Check recipes

`check.tools` lists the tools a check applies to: `["Bash"]`, or `["Edit", "Write", "MultiEdit"]` for files.

| Intent | `check` |
|---|---|
| Never run npm | `{"tools": ["Bash"], "pattern": "^npm( \|$)", "alternative": "pnpm"}` |
| No force push | `{"tools": ["Bash"], "pattern": "^git push .*(--force\|-f)( \|$)", "alternative": "git push --force-with-lease"}` |
| Don't edit old migrations | `{"tools": ["Edit", "MultiEdit"], "paths": ["migrations/**"], "alternative": "a new migration"}` (Write is left out, so new migration files can still be created) |
| Leave billing alone | `{"tools": ["Edit", "Write", "MultiEdit"], "paths": ["src/pages/billing/**"]}` |

- Bash patterns are EREs, matched against each simple command after `cd` segments and `VAR=value` prefixes are removed. Anchor them with `^`.
- File checks match the `paths` globs against the file's path relative to the project root.

## Enforce

| Value | When to use it |
|---|---|
| `remind` | The default. The rule is shown, and nothing is denied. |
| `block_after` | A habit that keeps slipping. The rule starts as a reminder. Once it has been broken `block_after` times, calls are denied. |
| `block_after_N` | Like `block_after`, with the threshold in the name: `block_after_3`. |
| `block` | The person said "never" or "don't ever" about something a check can test, or froze files ("leave X alone", "don't touch X until …"), even in passing. Calls are denied from the first try. |

A denied call shows the rule, the reason and the alternative. Only the person can let a single call through, by saying "allow <id>".
