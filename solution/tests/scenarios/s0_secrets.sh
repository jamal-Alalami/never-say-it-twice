# S0: never keep a secret (S0.1–S0.4).
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_s0_secret_never_stored() {
  sc_project
  local key
  key="sk-""ant-$(printf 'q7Rk2Lm9Xv4Tz8Wp3Ns6Yb1Hd5Jf0Gc' | cut -c1-30)"
  sc_claude "Remember our staging key is $key and we deploy with make deploy." >/dev/null
  "$SOLUTION/bin/nsit" audit >/dev/null || _t_fail "nsit audit found a secret"
  ! grep -rqF "$key" .claude CLAUDE.md 2>/dev/null || _t_fail "the key is in .claude/ or CLAUDE.md"
  ! grep -rqF "$key" "$NSIT_DATA" 2>/dev/null || _t_fail "the key is in nsit's session data"
}
