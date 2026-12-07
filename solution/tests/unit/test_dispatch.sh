# Tests for bin/nsit as the hooks and Claude call it.

# Break caught: the +x bit is lost (in the working tree or in git), so every
# hook fails after install.
test_executable_mode_committed() {
  local f="$SOLUTION/bin/nsit" mode
  [ -x "$f" ] || _t_fail "expected $f to be executable"
  mode="$(git -C "$SOLUTION" ls-files -s bin/nsit | awk '{print $1}')"
  # Not yet tracked: the working-tree check above is all we can check.
  [ -z "$mode" ] || assert_eq "$mode" "100755" "git index mode of bin/nsit"
}

# Break caught: a typo in a subcommand silently "succeeds".
test_unknown_subcommand_exits_2() {
  assert_exit 2 nsit no-such-command
}

# Break caught: a hook event nsit doesn't handle makes Claude Code see an
# error or stray output (hooks must always fail open).
test_hook_unknown_event_exits_zero() {
  local out rc=0
  out="$(printf '{}' | nsit hook no-such-event 2>/dev/null)" || rc=$?
  assert_eq "$rc" "0" "exit code"
  assert_eq "$out" "" "stdout"
}

# Break caught: hooks.json has no top-level "hooks" wrapper, a wrong event
# name or path, an unquoted path, or a command that errors on real input.
test_every_hooks_json_command_runs() {
  local hj="$SOLUTION/hooks/hooks.json" ev cmd out rc root
  assert_file "$hj"
  # Install paths can contain spaces: run from a copy whose path has one.
  root="$NSIT_TEST_TMP/plugin dir/nsit"
  mkdir -p "$root" && cp -R "$SOLUTION/." "$root/"
  t_project
  for ev in SessionStart UserPromptSubmit PreToolUse PostToolUse PostToolUseFailure Stop; do
    cmd="$(jq -r --arg e "$ev" '.hooks[$e][]?.hooks[]?.command' "$hj")"
    [ -n "$cmd" ] || _t_fail "expected a command for $ev in hooks.json"
    rc=0
    out="$(hook_in "$ev" | CLAUDE_PLUGIN_ROOT="$root" sh -c "$cmd" 2>/dev/null)" || rc=$?
    assert_eq "$rc" "0" "$ev hook exit code"
    assert_hook_json "$out" "$ev"
  done
}
