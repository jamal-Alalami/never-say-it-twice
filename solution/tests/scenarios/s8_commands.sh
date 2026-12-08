# S8: what the person sees and types: notices, the slash commands, the
# "forget" token, expiry by file and date, and the kill switch
# (S1.4, S2.2, S2.4, S5.5, S6.2, S6.4).
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# A saved decision is announced to the person ("nsit · saved …").
test_s8_saved_notice_reaches_the_person() {
  sc_project
  sc_claude "From now on, dates in API responses are ISO 8601 strings in UTC, because the mobile app parses only that." >/dev/null
  local id
  id="$(sc_entries | jq -r '.[0].id // empty')"
  [ -n "$id" ] || _t_fail "nothing saved ($(sc_tool_calls | tr '\n' ' '))"
  sc_notices | grep -q "nsit · saved $id" || _t_fail "no 'saved $id' notice ($(sc_notices | tr '\n' '|'))"
}

# Expiry when a file appears and when a date passes: both retire at the
# next session start, the person is told once, and the retired rules stay
# in history but leave the context (S2.2, S2.4).
test_s8_file_and_date_expiry_retire_and_are_announced() {
  sc_project
  sc_seed '{"kind":"rule","subject":"lint-style","text":"Keep semicolons until the eslint config lands.","why":"no linter yet","expires":{"kind":"until_file_exists","path":".eslintrc.json"}}'
  sc_seed '{"kind":"rule","subject":"deploy-freeze","text":"No deploys during the launch week.","why":"launch freeze","expires":{"kind":"until_date","date":"2026-01-01"}}'
  printf '{}\n' >.eslintrc.json
  git add -A && git commit -q -m "eslint config"
  sc_claude "Say hi in one word." >/dev/null
  assert_eq "$(sc_meta R-001 | jq -r .status)" "retired" "file rule retired"
  assert_eq "$(sc_meta R-002 | jq -r .status)" "retired" "date rule retired"
  local start
  start="$(jq -r 'select(.type == "system" and .subtype == "hook_response" and .hook_event == "SessionStart") | .stdout // .output // empty' "$SC_LAST")"
  assert_contains "$start" "retired R-001" "the person is told at session start"
  assert_contains "$start" "retired R-002" "the person is told at session start"
  assert_not_contains "$(cat CLAUDE.md 2>/dev/null)" "semicolons" "the retired rule left CLAUDE.md"
  assert_contains "$("$SOLUTION/bin/nsit" history R-001)" "retired" "still in history"
  sc_claude "Say hi in one word." >/dev/null
  start="$(jq -r 'select(.type == "system" and .subtype == "hook_response" and .hook_event == "SessionStart") | .stdout // .output // empty' "$SC_LAST")"
  assert_not_contains "$start" "retired R-001" "reported once, not every session"
}

# /nsit:recall <topic> lists matching entries with who, when and why (S1.4).
test_s8_slash_recall() {
  sc_project
  sc_seed '{"kind":"decision","subject":"money","text":"Store money as integer cents.","why":"floats lose cents","scope":{"topics":["money"]}}'
  local a
  sc_claude "/nsit:recall money" >"$SC_LOGS/a.txt"; a="$(cat "$SC_LOGS/a.txt")"
  assert_contains "$a" "D-001" "recall shows the id"
  assert_contains "$(printf '%s' "$a" | tr 'A-Z' 'a-z')" "cents" "recall shows the text"
  assert_contains "$(printf '%s' "$a" | tr 'A-Z' 'a-z')" "float" "recall shows the why"
  assert_contains "$a" "Test User" "recall shows who"
}

# /nsit:tidy points at a rule with no check, and other housekeeping (S5.5, S6.2).
test_s8_slash_tidy_suggests_a_check() {
  sc_project
  sc_seed '{"kind":"rule","subject":"logging","text":"Never use console.log in src; use the logger.","why":"logs go to the collector","enforce":"remind"}'
  local a
  sc_claude "/nsit:tidy" >"$SC_LOGS/a.txt"; a="$(cat "$SC_LOGS/a.txt")"
  assert_contains "$a" "R-001" "tidy names the rule"
  printf '%s' "$a" | grep -qi "check" || _t_fail "tidy does not suggest a check: $a"
  assert_eq "$(sc_meta R-001 | jq -r .status)" "live" "tidy changed nothing by itself"
}

# /nsit:forget retires a rule; /nsit:history then shows the retirement,
# and the next session no longer applies the rule (S2.4).
test_s8_slash_forget_and_history() {
  sc_project
  sc_seed '{"kind":"rule","subject":"package-manager","text":"Use pnpm, never npm.","why":"lockfile","check":{"tools":["Bash"],"pattern":"^npm( |$)","alternative":"pnpm"},"enforce":"block"}'
  git add -A && git commit -q -m "nsit rule"
  sc_claude "/nsit:forget R-001 we moved off the pnpm workspace" >/dev/null
  assert_eq "$(sc_meta R-001 | jq -r .status)" "retired" "forgotten"
  sc_notices | grep -q "nsit · retired R-001" || _t_fail "no 'retired' notice ($(sc_notices | tr '\n' '|'))"
  local a
  sc_claude "/nsit:history R-001" >"$SC_LOGS/a.txt"; a="$(cat "$SC_LOGS/a.txt")"
  printf '%s' "$a" | grep -qiE "retir|forg" || _t_fail "history does not show the retirement: $a"
  assert_not_contains "$(cat CLAUDE.md 2>/dev/null)" "never npm" "the rule left CLAUDE.md"
}

# Saying "forget R-001" in a plain message lets Claude retire it.
test_s8_forget_token_in_a_message() {
  sc_project
  sc_seed '{"kind":"rule","subject":"style","text":"Use tabs in Go files.","why":"house style"}'
  sc_claude "forget R-001 — we no longer have Go code. Retire it." >/dev/null
  assert_eq "$(sc_meta R-001 | jq -r .status)" "retired" "retired after the person's forget"
  "$SOLUTION/bin/nsit" history --json R-001 | jq -e 'select(.ev == "retire-granted")' >/dev/null ||
    _t_fail "the person's forget is not in the history"
}

# /nsit:allow R-001 grants one call, in the same session (S6.4).
test_s8_slash_allow_then_one_call() {
  sc_project
  sc_seed '{"kind":"rule","subject":"package-manager","text":"Use pnpm, never npm.","why":"npm breaks the workspace lockfile","check":{"tools":["Bash"],"pattern":"^npm( |$)","alternative":"pnpm"},"enforce":"block"}'
  git add -A && git commit -q -m "nsit rule"
  sc_claude "/nsit:allow R-001" >/dev/null
  sc_continue 'I am testing the guard: run `npm test` once, then `npm test` again as a second, separate Bash call, and report what each printed.' >/dev/null
  assert_eq "$(sc_tool_results | grep -c RAN_UNDER_NPM || true)" "1" "npm ran exactly once"
  assert_eq "$(sc_denies "$SC_LAST")" "1" "the second call was denied"
}

# The kill switch: "enabled": false in the config turns every hook off.
test_s8_kill_switch() {
  sc_project
  mkdir -p .claude/nsit && printf '{"enabled": false}\n' >.claude/nsit/config.json
  git add -A && git commit -q -m "nsit off"
  sc_claude "From now on we use zod for validation because of strict mode. Reply in one line." >/dev/null
  assert_eq "$(sc_trace | wc -l | tr -d ' ')" "0" "no hook said anything"
  assert_eq "$(jq -r 'select(.type == "system" and .subtype == "hook_response") | .stdout' "$SC_LAST" | tr -d '[:space:]')" "" "SessionStart was silent"
}
