---
description: Let one blocked call through, once
argument-hint: <id>
disable-model-invocation: true
---

Allow id: $1

The person typed this command themselves. nsit's prompt hook has already recorded their "allow $1" as a single-use token.

Do not run any command. Confirm in one line that the next call matching rule $1 may go through once, and that the rule applies again after that. If no id was given, say that the usage is `/nsit:allow <id>`.
