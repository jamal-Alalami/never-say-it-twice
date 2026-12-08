---
name: recall
description: This skill should be used when the person asks "what did we decide about", "why do we", "is there a rule for", "what's the convention for", "which X do we use", "should I use X or Y", "how do we usually…", or before picking a library, tool or package manager that the person didn't name. It looks up the project's recorded decisions with nsit recall and quotes who decided, when and why. Not for ordinary edits: project-wide decisions are already in CLAUDE.md, and scoped ones arrive on their own when they apply.
---

# Recall project decisions

Look up what the project already decided before answering, or before picking a library or tool the person did not name. Skip it for ordinary edits; nsit brings relevant rules in by itself.

1. Run `nsit recall <keywords>` with two or three words from the question, for example `nsit recall validation library`. Run plain `nsit recall` to list every live entry. Never put `$VARIABLES` in the command.
2. Entries are grouped under `Decisions`, `Rules`, `Lessons` and `Facts`. Each has its id and text, then a `why: <why> · <who>, <date>` line, then where it applies, when it ends and what it blocks, if any. Quote the matching entries with their id, who decided, when and why. For example: "D-001 (Sam Lee, 7 Dec 2026): use zod, not yup, because yup fights strict mode."
3. Follow the recorded decision. If the person now wants something different, use the remember skill: the new entry with the same subject replaces the old one.
4. If a session-start note said an entry is stale (it refers to a file or symbol that is gone), say so, and propose an update or `nsit forget <id>`.
5. If nothing matches, say that no decision is recorded, and offer to record one once the person decides.

For full history, `nsit history <id>` lists every event for an entry: when it was added, superseded, violated, denied or retired.
