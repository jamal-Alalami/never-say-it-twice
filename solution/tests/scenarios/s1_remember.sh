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
