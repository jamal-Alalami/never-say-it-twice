---
description: Review duplicates, conflicts and stale entries
allowed-tools: Bash(nsit:*)
---

Run `nsit tidy`. It prints one section per kind of problem (look-alikes, same subject, out of date, not used in 30 days, rules with no check), each item with its ids, texts and a suggested command, or "Nothing to tidy".

Show the person the report as it is, and propose one action per item:
- look-alikes or the same subject: `nsit supersede OLD NEW`, or `nsit keep A B` if both are meant to stay;
- out of date: an updated entry (use the remember skill), or `nsit forget <id>`;
- not used: `nsit forget <id>` if it no longer applies;
- no check: a `check` with a pattern or paths, so it can be enforced, re-recorded with the remember skill.

Act only on the person's yes, one item at a time.
