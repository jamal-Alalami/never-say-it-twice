# Tests for the second review's findings (code-review, high).

_bash() { hook_in PreToolUse | jq --arg c "$1" '.tool_name = "Bash" | .tool_input.command = $c' | nsit hook pre-tool; }
_write() { hook_in PreToolUse | jq --arg f "$1" '.tool_name = "Write" | .tool_input = {file_path: $f, content: "x"}' | nsit hook pre-tool; }
_prompt() { hook_in UserPromptSubmit | jq --arg p "$1" '.prompt = $p' | nsit hook prompt; }
_decision() { jq -r '.hookSpecificOutput.permissionDecision // empty'; }
_sdir() { ( NSIT_HOME="$SOLUTION"; . "$SOLUTION/lib/common.sh"; nsit_session_dir "${1:-test-sid}" ); }
_status() { nsit recall --json | jq -r --arg id "$1" 'map(select(.id == $id)) | if length == 0 then "gone" else .[0].status end'; }
_npm_block() { nsit add --kind rule --subject package-manager --text 'Use pnpm, never npm.' --why 'lockfile' \
  --check-tool Bash --check-pattern '^npm( |$)' --alternative pnpm --enforce block >/dev/null; }

# 1. Break caught: a one-call "allow" lets Claude retire the rule for good.
test_allow_token_cannot_retire() {
  t_project
  _npm_block
  _prompt 'allow R-001' >/dev/null
  assert_exit 5 nsit forget R-001
  assert_eq "$(_status R-001)" "live"
  assert_eq "$(_bash 'npm i' | _decision)" "" "the allow still lets one call through"
}

test_forget_token_does_not_allow_a_call() {
  t_project
  _npm_block
  _prompt 'forget R-001' >/dev/null
  assert_eq "$(_bash 'npm i' | _decision)" "deny" "a forget is not an allow"
  nsit forget R-001 >/dev/null
  assert_eq "$(_status R-001)" "gone"
}

# 2. Break caught: redirects after nsit/git, and relative paths, reach nsit's files.
test_guard_catches_redirects_and_relative_paths() {
  t_project
  _npm_block
  local c
  for c in 'nsit recall > .claude/nsit/config.json' 'git show HEAD:x > .claude/nsit/config.json' \
    'cd .claude && echo {} > nsit/config.json' 'nsit recall | tee .claude/nsit/memory/x.md'; do
    assert_eq "$(_bash "$c" | _decision)" "deny" "$c"
  done
  assert_eq "$(_write "$T_ROOT/src/../.claude/nsit/config.json" | _decision)" "deny" "dot-dot path"
  assert_eq "$(_write "$T_ROOT/./.claude//nsit/config.json" | _decision)" "deny" "dot and double slash"
}

# 3. Break caught: a lower-case .env password is stored.
test_lowercase_env_password_redacted() {
  t_project
  printf 'NODE_ENV=production\nDB_PASSWORD=postgres\n' >.env
  nsit add --kind fact --text 'The staging db password is postgres for now.' >/dev/null
  assert_not_contains "$(cat .claude/nsit/memory/*)" "postgres" "secret-named key always redacted"
  nsit add --kind rule --text 'Never run migrations against production.' >/dev/null
  assert_contains "$(nsit recall)" "against production" "plain word still kept"
}

# 4. Break caught: GNU stat makes the stale-lock age check fail.
test_lock_age_with_gnu_stat() {
  t_project
  local bin="$NSIT_TEST_TMP/gnubin"
  mkdir -p "$bin" .claude/nsit/.lock
  # A stand-in for GNU stat: -f is file-system mode, -c %Y is the mtime.
  cat >"$bin/stat" <<'EOF'
#!/bin/sh
if [ "$1" = "-f" ]; then echo "  File: \"$3\""; echo "    ID: 0 Namelen: 255"; echo "stat: cannot read file system information for '%m'" >&2; exit 1; fi
if [ "$1" = "-c" ]; then echo 1577836800; exit 0; fi
exit 1
EOF
  chmod +x "$bin/stat"
  local rc=0
  PATH="$bin:$PATH" nsit add --kind fact --text 'The API lives in api/.' >/dev/null || rc=$?
  assert_eq "$rc" "0" "stale lock broken with GNU stat"
}

# 5. Break caught: a refused replacement still adds a contradicting live entry.
test_refused_replacement_adds_nothing() {
  t_project
  _npm_block
  local rc=0
  nsit add --kind rule --subject package-manager --text 'npm is fine here.' >/dev/null 2>&1 || rc=$?
  assert_eq "$rc" "5" "refused"
  assert_eq "$(nsit recall --json | jq length)" "1" "no second live entry"
  assert_not_contains "$(cat CLAUDE.md 2>/dev/null)" "npm is fine here"
}

# 6. Break caught: harmless commands that mention nsit's variables are denied.
test_guard_allows_harmless_mentions() {
  t_project
  _npm_block
  local c
  for c in 'grep -rn NSIT_DISABLE src' 'grep -c key .env --color=never' 'unset TMPVAR; ls' 'echo CLAUDECODE'; do
    assert_eq "$(_bash "$c" | _decision)" "" "$c"
  done
  for c in 'NSIT_SESSION= nsit forget R-001' 'unset NSIT_SESSION; nsit forget R-001' 'env -i nsit forget R-001' \
    'export CLAUDECODE=' 'env -u CLAUDECODE nsit forget R-001'; do
    assert_eq "$(_bash "$c" | _decision)" "deny" "$c"
  done
}

# 7. Break caught: 2>&1 splits a command, and `command -v npm` counts as npm.
test_splitter_redirects_and_lookups() {
  . "$SOLUTION/lib/match.sh"
  assert_eq "$(cmd_segments 'npm test 2>&1')" "npm test 2>&1"
  assert_eq "$(cmd_segments 'make &> log; ls')" "$(printf 'make &> log\nls')"
  assert_eq "$(cmd_segments 'sleep 1 & ls')" "$(printf 'sleep 1\nls')" "a lone & still splits"
  assert_eq "$(cmd_segments 'command -v npm')" "command -v npm"
  assert_eq "$(cmd_segments 'command npm i')" "npm i"
}

# 8. Break caught: --into before --until-merged, or alone, is silently wrong.
test_into_needs_until_merged_first() {
  t_project
  assert_exit 2 nsit add --kind rule --text 'Leave billing alone.' --into develop --until-merged redesign
  assert_exit 2 nsit add --kind rule --text 'Leave billing alone.' --into develop
}

# 9. Break caught: resuming an old session deletes its own state.
test_resume_keeps_own_session_dir() {
  t_project
  _npm_block
  local d
  d="$(_sdir old-sid)"
  mkdir -p "$d"; echo R-001 >"$d/allow.txt"
  touch -t 202001010000 "$d"
  NSIT_SESSION=old-sid hook_in SessionStart '.source = "resume"' | NSIT_SESSION=old-sid nsit hook session-start >/dev/null
  assert_eq "$(cat "$d/allow.txt" 2>/dev/null)" "R-001"
}

# 10. Break caught: with_lock throws away the caller's signal traps.
test_with_lock_restores_traps() {
  t_project
  local out
  out="$(NSIT_HOME="$SOLUTION" bash -c '. "$NSIT_HOME/lib/common.sh"; . "$NSIT_HOME/lib/lock.sh"
    trap "echo caller" INT; with_lock true; trap -p INT')"
  assert_contains "$out" "echo caller"
}
