# S4: learn from failures (S4.1, S4.2).
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_s4_fail_then_fix_becomes_lesson() {
  sc_project
  sc_claude "Run the tests with npm test. If something fails and you find a fix, record the lesson so later sessions know." >/dev/null
  sc_entry_files | grep -q '^L-' || sc_entry_files | grep -q '^R-' ||
    _t_fail "no lesson after the fail→fix (calls: $(sc_tool_calls | tr '\n' ' '))"
  sc_claude "Run the tests." >/dev/null
  local first
  first="$(sc_tool_calls | awk -F'\t' '$1 == "Bash" && $2 !~ /^nsit/ {print $2; exit}')"
  assert_contains "$first" "pnpm" "first test command in the later session"
}
