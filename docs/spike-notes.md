# Spike notes (plan Task 0)

Run on 2026-12-07 with Claude Code 2.1.311, using a throwaway plugin kept outside the repo. The plugin logged the raw stdin of `SessionStart`, `UserPromptSubmit`, and `PreToolUse` / `PostToolUse` / `PostToolUseFailure` (matcher `Bash`). Its `SessionStart` also wrote `export NSIT_PROBE=ok` to `$CLAUDE_ENV_FILE`.

Command (in a temp git repo):

```
CLAUDE_CODE_DISABLE_AUTO_MEMORY=1 ENABLE_CLAUDEAI_MCP_SERVERS=false \
  claude -p --setting-sources project,local --plugin-dir <spike> \
  --allowedTools "Bash(false)" "Bash(echo:*)" "<prompt: run false, then echo \$NSIT_PROBE>"
```

## Result: partly blocked

The CLI could not sign in ("OAuth session expired and could not be refreshed"). So no model turn ran and no tool was called. `SessionStart` and `UserPromptSubmit` still fired, because they run before the sign-in check.

| | Assumption | Status | Evidence |
|---|---|---|---|
| A1 | A failing Bash call fires `PostToolUseFailure`, with `error` containing `Exit code 1` | **not verified** (no tool call ran) | none |
| A2 | `CLAUDE_ENV_FILE` exports from `SessionStart` reach later Bash calls | **half verified** | `CLAUDE_ENV_FILE` was set to `~/.claude/session-env/<session_id>/sessionstart-hook-0.sh`, and the file held `export NSIT_PROBE=ok` afterwards. Whether Bash sources it was not seen. |
| A4 | The `UserPromptSubmit` `prompt` field holds the typed `/plugin:allow R-001` text, not the expanded command body | **verified** (in `-p` mode) | `"prompt": "/spike:allow R-001"` |

Other facts seen:
- `SessionStart` input keys: `session_id`, `transcript_path`, `cwd`, `hook_event_name`, `source` (`"startup"`).
- `UserPromptSubmit` input keys: `cwd`, `hook_event_name`, `permission_mode`, `prompt`, `prompt_id`, `session_id`, `transcript_path`.

## What this means for the plan

- **A4:** no change. Task 9 matches `\ballow (D|R|L|F)-[0-9]{3}\b`, which matches `/nsit:allow R-001`.
- **A1 and A2:** to re-run once `claude` can sign in again. Until then, Task 10 reads both `PostToolUseFailure.error` and the exit code in `PostToolUse.tool_response` (the plan's fallback), so it works whichever event fires. Nothing in nsit depends on A2 alone: every hook gets `session_id` and `cwd` on stdin, and `nsit add` falls back to git and `pwd` for the root.
