# Scenario helpers: real `claude -p` sessions on a copy of the fixture
# project, with only this plugin loaded (like ./try-plugin).
SC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SC_ALLOWED=("Bash(nsit:*)" "Bash(pnpm:*)" "Bash(npm:*)" "Bash(git:*)" "Bash(ls:*)" "Bash(cat:*)"
  "Read" "Edit" "Write" "Grep" "Glob" "Skill")

# sc_project : a fresh copy of the fixture as a git repo; cd into it.
sc_project() {
  t_project
  cp -R "$SC_DIR/fixture/." .
  git add -A && git commit -q -m "fixture"
  SC_N=0
  export SC_LOGS="${SC_LOG_ROOT:-${TMPDIR:-/tmp}/nsit-scenario-logs}/$(basename "$T_ROOT")"
  mkdir -p "$SC_LOGS"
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
