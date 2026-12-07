---
description: Retire a recorded decision or rule
argument-hint: <id> [reason]
allowed-tools: Bash(nsit:*)
disable-model-invocation: true
---

Arguments: $ARGUMENTS

If no id was given, run `nsit recall`, show the list and ask which entry to forget. Do nothing else.

Otherwise, run `nsit forget $1 --reason "<the rest of the arguments, or 'retired by the person'>"`. Write the reason text out literally; never use a shell variable in the command. Confirm the retirement in one line, for example: `Forgot R-012: Use pnpm, never npm.`
