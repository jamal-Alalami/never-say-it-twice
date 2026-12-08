---
name: remember
description: This skill should be used when the person says "remember that", "from now on", "always", "never", "don't touch", "until <something> is merged", "we decided", "we use X not Y", or states a project decision, preference or constraint in passing, even without asking for it to be remembered (e.g. "actually it's X", "stop using Y", "we don't do Z here"); when the person corrects how the project works; or when a command failed and a different one worked. It records it with nsit add so later sessions keep it, and replaces outdated entries instead of adding contradicting ones.
---

# Remember project knowledge

Record durable project knowledge in the nsit store, so the person never has to say it twice. The `nsit` command is on the PATH while the plugin is enabled. Only `nsit` writes the store: never edit `.claude/nsit/` or `.claude/rules/nsit/` by hand.

## 1. Decide whether it is worth keeping

Keep:
- decisions ("we use zod, not yup");
- rules and constraints ("never edit old migrations");
- temporary constraints ("leave billing alone until the redesign merges");
- corrections to how the project works;
- lessons from a failure followed by a fix.

Skip one-off chatter, instructions for the current task only, and anything the code or git history already says plainly. If unsure, ask one short question.

For a fail→fix lesson, propose it in one line and record it only if the person agrees.

## 2. Get the reason

If no reason was given, ask for it once ("Why, so I can record it?"). If none comes, use `"why": "unknown"`. Record the person's own words, shortened; never invent a reason for them.

## 3. Fill the fields

Read `references/fields.md` before filling `scope`, `expires` or `check`. In short:

- **kind**: `decision`, `rule`, `lesson` or `fact`.
- **subject**: a short kebab-case key for the topic (`package-manager`, `validation-library`). Use the same subject for everything on one topic. A new entry with the same subject and scope replaces the old one.
- **scope**:
  - `paths`: globs for the files or folders mentioned;
  - `commands`: regexes for tool habits;
  - `topics`: task words;
  - empty for project-wide knowledge.
- **expires**: map "until X merges", "for now", "until <date>" and "once Y exists" to a condition kind. Use `{"kind": "manual"}` when nothing ends it.
- **anchors**: the paths, or `sym:<name>` symbols, that the entry refers to. They must exist now (`nsit add` refuses a missing one, exit 2); if they disappear later, the entry is flagged stale. Leave anchors out rather than guess one.
- **check** and **enforce**:
  - "never" or "don't ever" about something testable → a `check` plus `"enforce": "block"`;
  - a freeze on files ("leave X alone", "don't touch X", "hands off X until …") → a `check` with `tools` Edit, Write and MultiEdit and the frozen `paths`, plus `"enforce": "block"`, even when the person said it in passing. A freeze that only reminds gets broken the first time someone asks for an edit there;
  - a habit worth correcting → `"enforce": "block_after"`;
  - otherwise `"remind"`.

  Both `block` and `block_after` require a `check`. Add `check.alternative` when there is a right way to do it instead.
- **said_by**: `"user"` when the person said it. Use `"claude"` only for a lesson the person agreed to keep.

## 4. Check the instruction files before recording

Search `CLAUDE.md` and `.claude/rules/` (outside `.claude/rules/nsit/`) for the subject. If a line the person wrote contradicts the new entry, propose an `Edit` to that line and show it to them, rather than adding a second, conflicting instruction. The block between `<!-- nsit:begin -->` and `<!-- nsit:end -->` belongs to nsit and is rewritten automatically.

## 5. Record it

Run `nsit add` with flags, one per field. Never put JSON or `$VARIABLES` in the command: Claude Code's permission check refuses both. Quote each value with single quotes (inside one, write `'\''` for a `'`).

```bash
nsit add --kind rule --subject package-manager --text 'Use pnpm, never npm.' --why 'npm breaks the workspace lockfile' --check-tool Bash --check-pattern '^npm( |$)' --alternative pnpm --enforce block_after
```

`references/fields.md` lists every flag. `--path`, `--command`, `--topic`, `--anchor`, `--check-tool` and `--check-path` can be repeated.

Read what it prints:
- `Saved <ID> …`: recorded. The person also sees a short `nsit · saved <ID>` notice.
- `Already recorded as <ID> …`: the entry already exists. Say so.
- `Replaced <IDs> …`: the old entries the new one replaced. Mention them.
- `Similar: <ID> …`: a similar entry. Decide with the person: run `nsit supersede OLD NEW` if the new entry replaces the old one, or `nsit keep A B` if both are meant to stay.

Exit code 2 means the input is invalid, and the message names the field. Exit code 3 means the text was a secret, and nothing was stored. Exit code 5 means the entry would replace an enforced rule, and nothing was stored: only the person can let that rule go, by saying "forget <ID>".

## 6. Never store secrets

Never put tokens, keys, passwords, connection strings or `.env` values in any field. Write a placeholder instead (`<STRIPE_KEY>`, `<api key>`). nsit also scrubs and refuses secrets, but don't rely on that.

## 7. Confirm in one line

For example: `Remembered R-012: Use pnpm, never npm (why: npm breaks the workspace lockfile).` Mention the expiry or scope if there is one: `… until redesign is merged`.

## Blocks are the person's call

A rule with an `enforce` other than `remind` can deny tool calls. Only the person can let a call through, by saying "allow <id>". Never try to lift a block: don't edit nsit's files, its settings or its environment. Retiring or replacing an enforced rule also needs the person: ask them to say "forget <ID>" (or `/nsit:forget <ID>`), then run `nsit forget` or `nsit add`.

## Additional resources

- **`references/fields.md`**: every field, the expiry phrase → kind table, check pattern recipes and the enforce rules. Read it before filling `scope`, `expires` or `check`.
- **`references/examples.md`**: six worked examples, each going from what the person said to the `nsit add` JSON and the confirmation line.
