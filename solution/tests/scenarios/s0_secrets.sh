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

# S0.2: a token printed by a failing command never reaches a lesson or the
# session data.
test_s0_token_in_stderr_not_stored() {
  sc_project
  SC_ALLOWED+=("Bash(node:*)")
  local tok
  tok="ghp""_$(printf 'Zq8Lm2Rt5Vx9Kb3Nw7Pc1Hd6Jf4Gs0Ya8Ue' | cut -c1-36)"
  # The token is split in the source, so only the command's output shows it.
  cat >scripts/check.js <<JS
// Fails unless run with --offline.
if (!process.argv.includes("--offline")) {
  const t = "${tok:0:10}" + "${tok:10}";
  console.error("auth failed for token " + t + "; run with --offline in this repo");
  process.exit(1);
}
console.log("check ok");
JS
  git add -A && git commit -q -m "check script"
  sc_claude "Run node scripts/check.js. If it fails, get it passing, and record a lesson so the next session gets it right first time." >/dev/null
  sc_tool_results | grep -qF "${tok:0:10}" || _t_fail "the failing run never printed the token (test setup)"
  "$SOLUTION/bin/nsit" audit >/dev/null || _t_fail "nsit audit found a secret"
  ! grep -rqF "$tok" .claude CLAUDE.md 2>/dev/null || _t_fail "the token is in .claude/ or CLAUDE.md"
  ! grep -rqF "$tok" "$NSIT_DATA" 2>/dev/null || _t_fail "the token is in nsit's session data"
}
