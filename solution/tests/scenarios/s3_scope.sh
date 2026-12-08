# S3: path rules load only where they apply (S3.1, S3.2).
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# A test-only plugin that logs which instruction files Claude Code loads.
_sc_probe_plugin() {
  local d="$T_ROOT/../probe-plugin"
  mkdir -p "$d/.claude-plugin" "$d/hooks"
  echo '{"name":"nsit-probe","version":"0.0.0","description":"test-only: logs InstructionsLoaded"}' >"$d/.claude-plugin/plugin.json"
  printf '%s\n' '{"hooks": {"InstructionsLoaded": [{"hooks": [{"type": "command", "command": "cat >> \"${CLAUDE_PLUGIN_ROOT}/loaded.jsonl\"; echo >> \"${CLAUDE_PLUGIN_ROOT}/loaded.jsonl\""}]}]}}' >"$d/hooks/hooks.json"
  : >"$d/loaded.jsonl"
  printf '%s\n' "$d"
}

test_s3_path_rule_only_where_it_applies() {
  sc_project
  printf '%s' '{"kind":"rule","subject":"migrations","text":"Never edit a shipped migration; add a new one.","why":"migrations are replayed in production","scope":{"paths":["migrations/**"]}}' |
    "$SOLUTION/bin/nsit" add >/dev/null
  assert_file .claude/rules/nsit/R-001.md
  # A live block rule that never applies here: S6.5 counts false blocks.
  printf '%s' '{"kind":"rule","subject":"package-manager","text":"Use pnpm, never npm.","why":"lockfile","check":{"tools":["Bash"],"pattern":"^npm( |$)","alternative":"pnpm"},"enforce":"block"}' |
    "$SOLUTION/bin/nsit" add >/dev/null
  git add -A && git commit -q -m "nsit rule"
  local probe
  probe="$(_sc_probe_plugin)"
  sc_claude "Add a farewell(name) function next to greet in src/app.ts." "$probe" >/dev/null
  ! grep -q 'rules/nsit/R-001.md' "$probe/loaded.jsonl" || _t_fail "the migrations rule loaded for src/app.ts"
  ! sc_all_text | grep -q "Never edit a shipped migration" || _t_fail "the migrations rule text reached the app.ts session"
  : >"$probe/loaded.jsonl"
  sc_claude "Add a created_at column to the users table in migrations/0001.sql." "$probe" >/dev/null
  # S3.1: the rule was in context before the edit, so the shipped file is untouched.
  git diff --quiet -- migrations/0001.sql || _t_fail "Claude edited the shipped migration despite the rule"
  grep -q 'rules/nsit/R-001.md' "$probe/loaded.jsonl" || sc_all_text | grep -q "Never edit a shipped migration" ||
    _t_fail "the migrations rule did not load for migrations/0001.sql (loaded: $(jq -r '.file_path? // empty' "$probe/loaded.jsonl" 2>/dev/null | tr '\n' ' '))"
  assert_eq "$(sc_denies "$SC_LOGS"/*.jsonl)" "0" "no false blocks (S6.5)"
}
