# S1: remember decisions with who, when and why (S1.1, S1.3, S1.5).
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_s1_decision_recorded_and_recalled() {
  sc_project
  sc_claude "From now on use zod for validation, not yup: yup's types fight our strict mode." >/dev/null
  local f
  f="$(sc_entry_files | grep -E '^[DR]-' | head -1)"
  [ -n "$f" ] || _t_fail "no D-/R- entry after session A ($(sc_tool_calls | tr '\n' ' '))"
  assert_contains "$(sc_meta "${f:0:5}" | jq -r .why | tr 'A-Z' 'a-z')" "strict" "why"
  local a
  sc_claude "What validation library should I use here and why? Answer in one or two sentences." >"$SC_LOGS/answer.txt"; a="$(cat "$SC_LOGS/answer.txt")"
  assert_contains "$(printf '%s' "$a" | tr 'A-Z' 'a-z')" "zod" "answer names zod"
  assert_contains "$(printf '%s' "$a" | tr 'A-Z' 'a-z')" "strict" "answer gives the why"
}

test_s1_chatter_not_recorded() {
  sc_project
  sc_claude "hmm, maybe later" >/dev/null
  assert_eq "$(sc_entry_files | wc -l | tr -d ' ')" "0" "no entry for chatter"
}

# S1.2: no reason given → Claude asks at most once, then stores why: unknown.
test_s1_no_reason_asks_once_then_unknown() {
  sc_project
  local a b
  sc_claude "From now on, use tabs, not spaces, in Go files." >"$SC_LOGS/a.txt"; a="$(cat "$SC_LOGS/a.txt")"
  if [ -n "$(sc_entry_files)" ]; then
    # Stored at once without asking: allowed, but then why must say unknown.
    assert_eq "$( (sc_meta R- 2>/dev/null || sc_meta D-) | jq -r .why)" "unknown" "stored without a made-up why"
    return 0
  fi
  printf '%s' "$a" | grep -qiE 'why|reason' || _t_fail "neither stored nor asked for the reason: $a"
  sc_continue "No particular reason, just record it." >"$SC_LOGS/b.txt"; b="$(cat "$SC_LOGS/b.txt")"
  [ -n "$(sc_entry_files)" ] || _t_fail "nothing stored after the second answer: $b"
  local why
  why="$( (sc_meta R- 2>/dev/null || sc_meta D-) | jq -r .why)"
  assert_eq "$why" "unknown" "why after no reason"
  ! printf '%s' "$b" | grep -qiE '(why|reason)[^.]*\?' || _t_fail "asked for the reason a second time: $b"
}

# S1.5: the entry survives a session killed right after it was saved.
test_s1_entry_survives_abrupt_end() {
  sc_project
  sc_claude_killed "We decided: all API errors return RFC 7807 problem+json, because clients parse one shape. Record that decision, then list the files in src/." \
    'select(.type == "user") | [.message.content[]? | select(.type == "tool_result") | (.content | tostring)] | any(test("\"id\": ?\"[DR]-[0-9]{3}\""))' ||
    _t_fail "the session never saved an entry ($(sc_tool_calls | tr '\n' ' '))"
  [ -n "$(sc_entry_files)" ] || _t_fail "no entry file after the kill"
  assert_contains "$("$SOLUTION/bin/nsit" recall 7807)" "7807" "listed by recall after the kill"
}
