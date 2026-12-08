# Tests for the session-start hook and the hook guard / kill switch.

_add() { printf '%s' "$1" | nsit add >/dev/null; }
_ctx() { jq -r '.hookSpecificOutput.additionalContext'; }

# Break caught (Review Focus 2): installing the plugin litters a project
# that never used it, or prints noise into every session.
test_session_start_fresh_project_noop() {
  t_plain_dir
  local out rc=0
  out="$(hook_in SessionStart | nsit hook session-start)" || rc=$?
  assert_eq "$rc" "0" "exit"
  assert_eq "$out" "" "stdout"
  assert_no_file .claude
}

# Break caught: retirements and stale entries happen silently (Job 2).
test_session_start_reports_retired_and_stale() {
  t_project
  _add '{"kind":"rule","text":"Freeze deploys","expires":{"kind":"until_date","date":"2000-01-01"}}'
  mkdir config && echo a >config/app.yml
  _add '{"kind":"rule","text":"Edit config/app.yml by hand","anchors":["config/app.yml"]}'
  rm config/app.yml
  local out
  out="$(hook_in SessionStart | nsit hook session-start)"
  assert_hook_json "$out" SessionStart
  assert_contains "$(printf '%s' "$out" | _ctx)" 'Retired: R-001 "Freeze deploys"' "retired"
  assert_contains "$(printf '%s' "$out" | _ctx)" "Stale: R-002 refers to config/app.yml" "stale"
  assert_contains "$(printf '%s' "$out" | _ctx)" "nsit project memory: 0 live entries." "count"
  assert_contains "$(printf '%s' "$out" | _ctx)" "shown when they apply" "says lookups are not needed"
}

# Break caught: later Bash calls (nsit add) don't know their session, so
# provenance is lost.
test_session_start_env_file() {
  t_project
  export CLAUDE_ENV_FILE="$T_ROOT/../envfile.$$"
  hook_in SessionStart '.session_id = "sess-42"' | nsit hook session-start >/dev/null
  assert_contains "$(cat "$CLAUDE_ENV_FILE")" "NSIT_SESSION=sess-42"
  assert_contains "$(cat "$CLAUDE_ENV_FILE")" "export NSIT_PROJECT="
  ( . "$CLAUDE_ENV_FILE"; assert_eq "$NSIT_PROJECT" "$T_ROOT" "sourceable and quoted" )
}

# Break caught: a big store floods Claude's context at every start.
test_session_start_budget() {
  t_project
  local i
  mkdir -p .claude/nsit/memory
  ( NSIT_HOME="$SOLUTION"; for l in common json lock scrub; do . "$SOLUTION/lib/$l.sh"; done
    for i in $(seq 1 200); do
      fm_write ".claude/nsit/memory/F-$(printf %03d "$i")-x.md" \
        "{\"id\":\"F-$(printf %03d "$i")\",\"kind\":\"fact\",\"status\":\"live\",\"why\":\"w\",\"said_by\":\"user\",\"at\":\"2026-12-07T00:00:00Z\",\"anchors\":[\"gone/file-$i.txt\"],\"expires\":{\"kind\":\"manual\"}}" \
        "Fact number $i about a file that moved"
    done )
  local ctx
  ctx="$(hook_in SessionStart | nsit hook session-start | _ctx)"
  assert_contains "$ctx" "Stale: F-001" "some stale lines"
  [ "${#ctx}" -le 1500 ] || _t_fail "context is ${#ctx} characters"
  assert_contains "$ctx" "more" "says what was cut"
}

# Break caught: after /compact, what was decided this session is lost.
test_session_start_compact_reinjects() {
  t_project
  NSIT_SESSION=s1 _add '{"kind":"decision","text":"Use zod for parsing"}'
  NSIT_SESSION=s2 _add '{"kind":"decision","text":"Ship on Fridays"}'
  local ctx
  ctx="$(hook_in SessionStart '.source = "compact" | .session_id = "s1"' | nsit hook session-start | _ctx)"
  assert_contains "$ctx" "Recorded this session: D-001 Use zod for parsing"
  assert_not_contains "$ctx" "Ship on Fridays"
  ctx="$(hook_in SessionStart '.source = "startup" | .session_id = "s1"' | nsit hook session-start | _ctx)"
  assert_not_contains "$ctx" "Recorded this session"
}

# Break caught: the person can't turn nsit off.
test_kill_switch() {
  t_project
  _add '{"kind":"rule","text":"No force pushes","enforce":"block","check":{"tool":"Bash","pattern":"^ls"}}'
  local ev out
  for ev in SessionStart UserPromptSubmit PreToolUse PostToolUse PostToolUseFailure Stop; do
    out="$(hook_in "$ev" | NSIT_DISABLE=1 nsit hook "$(_ev_arg "$ev")")"
    assert_eq "$out" "" "NSIT_DISABLE=1 $ev"
  done
  echo '{"enabled": false}' >.claude/nsit/config.json
  for ev in SessionStart UserPromptSubmit PreToolUse PostToolUse PostToolUseFailure Stop; do
    out="$(hook_in "$ev" | nsit hook "$(_ev_arg "$ev")")"
    assert_eq "$out" "" "enabled:false $ev"
  done
  rm .claude/nsit/config.json
  out="$(hook_in SessionStart | nsit hook session-start)"
  [ -n "$out" ] || _t_fail "with the switch off, session-start should speak"
}
_ev_arg() {
  case "$1" in
    SessionStart) echo session-start ;; UserPromptSubmit) echo prompt ;; PreToolUse) echo pre-tool ;;
    PostToolUse) echo post-tool ;; PostToolUseFailure) echo post-tool-failure ;; Stop) echo stop ;;
  esac
}

# Break caught: without jq nsit silently does nothing, or crashes the hook.
test_session_start_no_jq() {
  t_project
  _add '{"kind":"rule","text":"Use pnpm"}'
  local stub="$NSIT_TEST_TMP/nojq" f out rc=0 input
  mkdir -p "$stub"
  for f in /bin/* /usr/bin/*; do
    case "${f##*/}" in jq) continue ;; esac
    [ -e "$stub/${f##*/}" ] || ln -s "$f" "$stub/${f##*/}"
  done
  input="$(hook_in SessionStart)"
  out="$(printf '%s' "$input" | PATH="$stub" "$SOLUTION/bin/nsit" hook session-start)" || rc=$?
  assert_eq "$rc" "0" "exit"
  assert_contains "$out" "install jq"
  out="$(printf '%s' "$input" | PATH="$stub" "$SOLUTION/bin/nsit" hook session-start)"
  assert_eq "$out" "" "only once a day"
}

# Break caught: a hook that errors blocks or breaks the person's session,
# or half its output reaches Claude.
test_hook_guard_fails_open() {
  t_project
  local out rc=0
  out="$(printf '{}' | ( NSIT_HOME="$SOLUTION"; for l in common json lock scrub; do . "$SOLUTION/lib/$l.sh"; done
    hook_boom() { echo '{"partial":'; echo "boom detail" >&2; return 7; }
    nsit_hook_guard hook_boom ))" || rc=$?
  assert_eq "$rc" "0" "exit"
  assert_eq "$out" "" "no partial output"
  assert_contains "$(cat "$NSIT_DATA"/projects/*/nsit.log)" "hook_boom exit 7" "logged"
}
