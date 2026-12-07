---
description: Review duplicates, conflicts and stale entries
allowed-tools: Bash(nsit:*)
---

Run `nsit tidy`. It prints JSON with five lists: `duplicates`, `contradictions`, `stale`, `unused` and `no_check`.

Present each non-empty list briefly, with ids and texts, and propose one action per item:
- a duplicate or contradiction: `nsit supersede OLD NEW`, or `nsit keep A B` if both are meant to stay;
- a stale entry: an updated entry (use the remember skill), or `nsit forget <id>`;
- an unused entry: `nsit forget <id>` if it no longer applies;
- a rule with no check: a `check` with a pattern or paths, so it can be enforced, re-recorded with the remember skill.

Act only on the person's yes, one item at a time. If every list is empty, say the memory is tidy.
