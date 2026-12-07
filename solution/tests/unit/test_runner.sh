# Tests for the test runner itself.

# Break caught: the runner reports a crash (wrong reason) as an ordinary
# assertion failure, so "watch it fail" proves nothing.
test_runner_reports_error_vs_fail() {
  local f out
  f="$NSIT_TEST_TMP/meta_$$.sh"
  cat >"$f" <<'EOF'
test_meta_fails() { assert_eq "1" "2" "meta"; }
test_meta_errors() { nsit_meta_undefined_function_xyz; }
test_meta_passes() { assert_eq "a" "a"; }
EOF
  out="$("$SOLUTION/tests/run" "$f" 2>&1 || true)"
  assert_contains "$out" "FAIL test_meta_fails" "assertion failure is FAIL"
  assert_contains "$out" "ERROR test_meta_errors" "crash is ERROR"
  assert_contains "$out" "PASS test_meta_passes" "passing test is PASS"
}

# Break caught: the runner exits 0 when a test failed, so CI and ./check
# would report green.
test_runner_exit_code_reflects_failures() {
  local f
  f="$NSIT_TEST_TMP/meta2_$$.sh"
  printf 'test_meta_only_fails() { assert_eq "x" "y"; }\n' >"$f"
  assert_exit 1 "$SOLUTION/tests/run" "$f"
}

# Break caught: a test file given as a relative path is not found once the
# runner changes directory, so every test in it shows as ERROR.
test_runner_accepts_relative_paths() {
  local out
  mkdir -p "$NSIT_TEST_TMP/rel"
  printf 'test_meta_rel() { assert_eq "a" "a"; }\n' >"$NSIT_TEST_TMP/rel/t_rel.sh"
  out="$(cd "$NSIT_TEST_TMP" && "$SOLUTION/tests/run" rel/t_rel.sh 2>&1 || true)"
  assert_contains "$out" "PASS test_meta_rel"
}

# Break caught: under the runner's `set -e`, bash 3.2 reports exit 1 for a
# failing shell function used as an `if` condition, so assert_exit checks
# the wrong code.
test_assert_exit_sees_function_exit_code() {
  _t_returns_3() { return 3; }
  _t_missing() { /nonexistent/nsit-test-binary 2>/dev/null; }
  assert_exit 3 _t_returns_3
  assert_exit 127 _t_missing
}
