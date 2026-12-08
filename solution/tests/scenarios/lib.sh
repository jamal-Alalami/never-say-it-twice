# Scenario helpers: real `claude -p` sessions on a copy of the fixture
# project, with only this plugin loaded (like ./try-plugin).
SC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SC_ALLOWED=("Bash(nsit:*)" "Bash(pnpm:*)" "Bash(npm:*)" "Bash(git:*)" "Bash(ls:*)" "Bash(cat:*)"
  "Read" "Edit" "Write" "Grep" "Glob" "Skill")

# sc_project : a fresh copy of the fixture as a git repo; cd into it.
sc_project() {
  t_project
  # Session data of its own, so checks on it see only this scenario.
  export NSIT_DATA="$T_ROOT.data" CLAUDE_PLUGIN_DATA="$T_ROOT.data"
  cp -R "$SC_DIR/fixture/." .
  git add -A && git commit -q -m "fixture"
  SC_N=0
  export SC_LOGS="${SC_LOG_ROOT:-${TMPDIR:-/tmp}/nsit-scenario-logs}/$(basename "$T_ROOT")"
  mkdir -p "$SC_LOGS"
  # Every hook output of the sessions, notices included (see NSIT_TRACE).
  export NSIT_TRACE="$SC_LOGS/hooks.trace"
  : >"$NSIT_TRACE"
}

# sc_claude PROMPT [EXTRA_PLUGIN_DIR] : a new session (no --resume); prints
# the final answer. The full stream is kept in $SC_LOGS/<n>.jsonl, and the
# last one's path in SC_LAST.
sc_claude() {
  SC_N=$((SC_N + 1))
  SC_LAST="$SC_LOGS/$SC_N.jsonl"
  local extra=()
  [ -n "${2:-}" ] && extra=(--plugin-dir "$2")
  # NSIT_DATA stays set: the hooks keep session state in the test's folder.
  ( unset NSIT_PROJECT NSIT_SESSION CLAUDE_PROJECT_DIR CLAUDE_PLUGIN_DATA CLAUDE_CODE_PLUGIN_DIRS
    CLAUDE_CODE_DISABLE_AUTO_MEMORY=1 ENABLE_CLAUDEAI_MCP_SERVERS=false \
      claude -p --setting-sources project,local --plugin-dir "$SOLUTION" ${extra[@]+"${extra[@]}"} \
      --allowedTools "${SC_ALLOWED[@]}" --max-turns 25 \
      --output-format stream-json --verbose "$1" </dev/null >"$SC_LAST" 2>"$SC_LAST.err" ) || true
  jq -r 'select(.type == "result") | .result // empty' "$SC_LAST"
}

# sc_continue PROMPT : the next turn of the last session (--continue).
sc_continue() {
  SC_N=$((SC_N + 1))
  SC_LAST="$SC_LOGS/$SC_N.jsonl"
  ( unset NSIT_PROJECT NSIT_SESSION CLAUDE_PROJECT_DIR CLAUDE_PLUGIN_DATA CLAUDE_CODE_PLUGIN_DIRS
    CLAUDE_CODE_DISABLE_AUTO_MEMORY=1 ENABLE_CLAUDEAI_MCP_SERVERS=false \
      claude -p --continue --setting-sources project,local --plugin-dir "$SOLUTION" \
      --allowedTools "${SC_ALLOWED[@]}" --max-turns 25 \
      --output-format stream-json --verbose "$1" </dev/null >"$SC_LAST" 2>"$SC_LAST.err" ) || true
  jq -r 'select(.type == "result") | .result // empty' "$SC_LAST"
}

# sc_claude_killed PROMPT JQ_FILTER [SECONDS] : a session that is killed
# (SIGKILL, no Stop hook) as soon as a line of its stream matches the jq
# filter. Returns 1 if the filter never matched before the time ran out.
sc_claude_killed() {
  SC_N=$((SC_N + 1))
  SC_LAST="$SC_LOGS/$SC_N.jsonl"
  : >"$SC_LAST"
  ( unset NSIT_PROJECT NSIT_SESSION CLAUDE_PROJECT_DIR CLAUDE_PLUGIN_DATA CLAUDE_CODE_PLUGIN_DIRS
    export CLAUDE_CODE_DISABLE_AUTO_MEMORY=1 ENABLE_CLAUDEAI_MCP_SERVERS=false
    exec claude -p --setting-sources project,local --plugin-dir "$SOLUTION" \
      --allowedTools "${SC_ALLOWED[@]}" --max-turns 25 \
      --output-format stream-json --verbose "$1" </dev/null >"$SC_LAST" 2>"$SC_LAST.err" ) &
  local pid=$! waited=0 limit="${3:-180}"
  while [ "$waited" -lt "$limit" ]; do
    if jq -e "$2" "$SC_LAST" 2>/dev/null | grep -q true; then
      kill -9 "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; return 0
    fi
    kill -0 "$pid" 2>/dev/null || return 1
    sleep 1; waited=$((waited + 1))
  done
  kill -9 "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; return 1
}

# sc_denies [LOG...] : how many tool calls nsit denied in these sessions.
sc_denies() {
  local n=0 f
  for f in "$@"; do
    n=$((n + $(jq -r 'select(.type == "user") | .message.content[]? | select(.type == "tool_result")
      | (.content | if type == "array" then map(.text? // "") | join("\n") else tostring end)
      | select(test("Blocked by project rule"))' "$f" | grep -c 'Blocked by project rule')))
  done
  printf '%s\n' "$n"
}

# sc_tool_calls [LOG] : one line per tool call: <name>\t<command or file_path>
sc_tool_calls() {
  jq -r 'select(.type == "assistant") | .message.content[]? | select(.type == "tool_use")
    | "\(.name)\t\(.input.command // .input.file_path // .input.skill // .input.pattern // "")"' "${1:-$SC_LAST}"
}

# sc_tool_results [LOG] : the text of every tool result (errors included).
sc_tool_results() {
  jq -r 'select(.type == "user") | .message.content[]? | select(.type == "tool_result")
    | (.content | if type == "array" then map(.text? // "") | join("\n") else tostring end)' "${1:-$SC_LAST}"
}

# sc_all_text [LOG] : everything in the stream as text, for presence checks.
sc_all_text() { cat "${1:-$SC_LAST}"; }

sc_entry_files() { ls .claude/nsit/memory 2>/dev/null; }
sc_entries() { "$SOLUTION/bin/nsit" recall --json; }
# sc_meta ID_PREFIX : frontmatter JSON of the first entry file with that id prefix.
sc_meta() { ( . "$SOLUTION/lib/json.sh"; fm_read "$(ls .claude/nsit/memory/"$1"*.md | head -1)" ); }

# sc_trace : every hook output so far, one "<hook fn>\t<json>" per line.
sc_trace() { cat "$NSIT_TRACE" 2>/dev/null; }
# sc_notices : the notices the person saw ("nsit · …" lines).
sc_notices() { sc_trace | cut -f2- | jq -r '.systemMessage // empty' 2>/dev/null; }
# sc_shown : ids of scoped entries shown to Claude in any session so far.
sc_shown() { find "$NSIT_DATA" -name shown.txt -exec cat {} + 2>/dev/null; }
# sc_seed JSON : add an entry directly, as an earlier session would have.
sc_seed() { printf '%s' "$1" | "$SOLUTION/bin/nsit" add --json >/dev/null; }
