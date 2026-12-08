# Tests for failure tracking, the fail-then-fix hint and the stop safety net
# (Jobs 1, 2 and 4).

_mix() { local s=""; while [ ${#s} -lt "$1" ]; do s="${s}aB3"; done; printf '%s' "${s:0:$1}"; }
_add() { printf '%s' "$1" | nsit add >/dev/null; }
_fail() { hook_in PostToolUseFailure | jq --arg c "$1" --arg e "$2" '.tool_name = "Bash" | .tool_input.command = $c | .error = $e' | nsit hook post-tool-failure; }
_ok() { hook_in PostToolUse | jq --arg c "$1" '.tool_name = "Bash" | .tool_input.command = $c' | nsit hook post-tool; }
_stop() { hook_in Stop "${1:-.}" | nsit hook stop; }
_ctx() { jq -r '.hookSpecificOutput.additionalContext // empty'; }
_sdir() { ( NSIT_HOME="$SOLUTION"; . "$SOLUTION/lib/common.sh"; nsit_session_dir test-sid ); }
_pending() { jq -c "$1" "$(_sdir)/pending.json"; }

# Break caught: a secret in a failing command or its error is written to
# disk (README: never keep a secret).
test_failure_recorded_scrubbed() {
  t_project
  local tok key out
  tok="$(_mix 24)"; key="sk-""ant-$(_mix 26)"
  out="$(_fail "curl -H \"Authorization: Bearer $tok\" https://api.example.invalid" "401: bad key $key")"
  assert_eq "$out" "" "no output"
  assert_file "$(_sdir)/failures.jsonl"
  assert_not_contains "$(cat "$(_sdir)/failures.jsonl")" "$tok" "token"
  assert_not_contains "$(cat "$(_sdir)/failures.jsonl")" "$key" "key"
  assert_contains "$(cat "$(_sdir)/failures.jsonl")" "curl" "rest kept"
}

# Break caught: a fix after a failure is never offered as a lesson (Job 4).
test_fail_then_fix_hint() {
  t_project
  _fail "npm test" "Exit code 1: use pnpm" >/dev/null
  local c
  c="$(_ok "pnpm test --filter api" | _ctx)"
  assert_contains "$c" "Earlier \`npm test\` failed (Exit code 1: use pnpm); \`pnpm test --filter api\` succeeded."
  assert_contains "$c" 'nsit add --kind lesson'
  assert_eq "$(_pending .lesson)" "1"
  assert_eq "$(_ok "pnpm test --filter web")" "" "hinted once per failure"
}

test_unrelated_success_no_hint() {
  t_project
  _fail "npm test" "Exit code 1" >/dev/null
  assert_eq "$(_ok "ls")" ""
}

# Break caught: after Claude records the lesson, the stop hook still nags.
test_nsit_add_clears_pending() {
  t_project
  _fail "npm test" "Exit code 1" >/dev/null
  _ok "pnpm test" >/dev/null
  _ok "nsit add <<'EOF'
{\"kind\":\"lesson\",\"text\":\"use pnpm\"}
EOF" >/dev/null
  assert_eq "$(_pending '[.decision, .lesson]')" "[0,0]"
  assert_eq "$(jq -s -c 'map(.resolved) | unique' "$(_sdir)/failures.jsonl")" "[true]"
  assert_eq "$(_stop)" "" "stop quiet"
}

# Break caught: a merge mid-session leaves the rule enforced until restart.
test_git_merge_triggers_check() {
  t_project
  local main
  main="$(git rev-parse --abbrev-ref HEAD)"
  git checkout -q -b redesign && echo x >r && git add r && git commit -q -m work && git checkout -q "$main"
  _add '{"kind":"rule","text":"Leave billing alone","expires":{"kind":"until_branch_merged","branch":"redesign"}}'
  git merge -q --no-ff -m "Merge redesign" redesign
  assert_contains "$(_ok "git merge redesign" | _ctx)" "Retired: R-001"
}

# Break caught: a decision said in passing is lost, or Claude is nagged
# forever (Job 1).
test_stop_blocks_once() {
  t_project
  hook_in UserPromptSubmit '.prompt = "from now on we use zod"' | nsit hook prompt >/dev/null
  local o
  o="$(_stop)"
  assert_eq "$(printf '%s' "$o" | jq -r .decision)" "block"
  assert_contains "$(printf '%s' "$o" | jq -r .reason)" "project decision that is not recorded"
  assert_eq "$(_stop)" "" "second stop quiet"
}

test_stop_names_the_fix() {
  t_project
  _fail "npm test" "Exit code 1" >/dev/null
  _ok "pnpm test" >/dev/null
  assert_contains "$(_stop | jq -r .reason)" '`npm test` failed and then `pnpm test` worked'
}

# Break caught: an endless stop loop.
test_stop_respects_active_flag() {
  t_project
  hook_in UserPromptSubmit '.prompt = "from now on we use zod"' | nsit hook prompt >/dev/null
  assert_eq "$(_stop '.stop_hook_active = true')" ""
}

test_stop_quiet_when_nothing_pending() {
  t_project
  assert_eq "$(_stop)" ""
}
