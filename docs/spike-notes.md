# Spike notes (plan Task 0)

Run on 2026-12-07 with Claude Code 2.1.311, using a throwaway plugin kept outside the repo. The plugin logged the raw stdin of `SessionStart`, `UserPromptSubmit`, and `PreToolUse` / `PostToolUse` / `PostToolUseFailure` (matcher `Bash`). Its `SessionStart` also wrote `export NSIT_PROBE=ok` to `$CLAUDE_ENV_FILE`.

Command (in a temp git repo):

```
CLAUDE_CODE_DISABLE_AUTO_MEMORY=1 ENABLE_CLAUDEAI_MCP_SERVERS=false \
  claude -p --setting-sources project,local --plugin-dir <spike> \
  --allowedTools "Bash(false)" "Bash(echo:*)" "<prompt: run false, then echo \$NSIT_PROBE>"
```

## Result

On the first run the CLI could not sign in ("OAuth session expired"). Only `SessionStart` and `UserPromptSubmit` fired, which was enough for A4. After the person signed in again, two more runs covered A1 and A2.

| | Assumption | Status | Evidence |
|---|---|---|---|
| A1 | A failing Bash call fires `PostToolUseFailure`, with `error` containing `Exit code 1` | **verified** | `false` gave `PostToolUseFailure` with `"error": "Exit code 1"`, `"is_interrupt": false`, `"duration_ms"`, plus `tool_name`, `tool_input.command` and `tool_use_id`. No `PostToolUse` fired for it. |
| A2 | `CLAUDE_ENV_FILE` exports from `SessionStart` reach later Bash calls | **verified** | `printenv NSIT_PROBE` printed `ok`. The env file is `~/.claude/session-env/<session_id>/sessionstart-hook-0.sh`. |
| A4 | The `UserPromptSubmit` `prompt` field holds the typed `/plugin:allow R-001` text, not the expanded command body | **verified** (in `-p` mode) | `"prompt": "/spike:allow R-001"` |

Other facts seen:
- A successful Bash call's `PostToolUse.tool_response` is `{stdout, stderr, interrupted, isImage, noOutputExpected}`. It has **no exit-code field**, so a failure can't be read from `PostToolUse`.
- Hook inputs also carry `prompt_id`, `permission_mode`, `effort` and `scratchpad_dir`.
- `SessionStart` input keys: `session_id`, `transcript_path`, `cwd`, `hook_event_name`, `source` (`"startup"`).
- Claude Code's permission layer refuses a Bash command holding a shell variable (`echo $NSIT_PROBE`): "A variable in this command can't be checked before it runs." Skills and commands must not tell Claude to run `nsit` with `$VARS` in the command line.

## What this means for the plan

- **A1:** Task 10 detects failures from `PostToolUseFailure.error` only. `PostToolUse` carries no exit code to fall back on.
- **A2:** `NSIT_PROJECT`, `NSIT_SESSION` and `NSIT_DATA` reach Claude's Bash calls, so `nsit add` records the session id.
- **A4:** no change. Task 9 matches `\ballow (D|R|L|F)-[0-9]{3}\b`, which matches `/nsit:allow R-001`.
- **Task 11:** skill and command text pass entry JSON on stdin (`nsit add <<'EOF' … EOF`), with no `$VAR` in the command.
