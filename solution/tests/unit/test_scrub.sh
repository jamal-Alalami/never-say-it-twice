# Tests for lib/scrub.jq and lib/scrub.sh: nothing secret is ever persisted.
# Fake secrets are built at runtime from pieces, so no file in this repo
# holds a secret-shaped literal (./check scans every file).

_load() { . "$SOLUTION/lib/common.sh"; . "$SOLUTION/lib/scrub.sh"; }

# _mix N : N characters of mixed case and digits ("aB3aB3...").
_mix() { local s=""; while [ ${#s} -lt "$1" ]; do s="${s}aB3"; done; printf '%s' "${s:0:$1}"; }

_samples() {
  printf '%s\n' \
    "sk-""ant-$(_mix 24)" \
    "gh""p_$(_mix 36)" \
    "github""_pat_$(_mix 30)" \
    "AK""IAABCDEFGHIJ234567" \
    "xo""xb-1234567890-abc" \
    "-----BEGIN RSA ""PRIVATE KEY-----" \
    "postgres:/""/u:p4ss@h/db" \
    "Bear""er $(_mix 24)" \
    "np""m_$(_mix 36)" \
    "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.abc" \
    "API_KEY=abcd1234efgh" \
    '"token": "abcd1234efgh5678"' \
    "$(_mix 32)"
}

# Break caught: a known secret format passes through unredacted and lands
# in a committed memory file.
test_scrub_patterns() {
  _load
  t_plain_dir
  local s out secret
  while IFS= read -r s; do
    out="$(printf 'note %s end' "$s" | scrub_text)"
    assert_contains "$out" "[redacted:" "redaction marker for sample #${#s} chars"
    case "$s" in
      postgres*) secret="u:p4ss" ;;
      '"token"'*) secret="abcd1234efgh5678" ;;
      API_KEY*) secret="abcd1234efgh" ;;
      *) secret="$s" ;;
    esac
    assert_not_contains "$out" "$secret" "secret survived"
    assert_contains "$out" "note " "surrounding text kept"
  done <<EOF2
$(_samples)
EOF2
}

# Break caught: the scrubber is so eager it destroys ordinary rules, paths
# and commands.
test_scrub_keeps_normal_text() {
  _load
  t_plain_dir
  local s
  for s in "use pnpm, never npm; see src/pages/billing/index.tsx" \
           "run pnpm test --filter api from packages/api" \
           "Never edit migrations/0042_create_users_table.sql in place"; do
    assert_eq "$(printf '%s' "$s" | scrub_text)" "$s"
  done
}

# Break caught: a project's own .env value, mentioned in chat, is persisted.
test_scrub_env_value() {
  _load
  t_plain_dir
  printf 'export STRIPE="whsec_live_value_123"\nSHORT=abc\n' >.env
  printf 'IGNORED=example_value_999\n' >.env.example
  assert_not_contains "$(printf 'key whsec_live_value_123 ok' | scrub_text)" "whsec_live_value_123"
  assert_eq "$(printf 'example_value_999 abc' | scrub_text)" "example_value_999 abc" "examples and short values kept"
}

# Break caught: secrets inside JSON fields (the entry metadata) survive.
test_scrub_json_walks_strings() {
  _load
  t_plain_dir
  local out
  out="$(jq -n --arg k "Bear""er $(_mix 24)" '{why: $k, scope: {topics: [$k]}, n: 3}' | scrub_json)"
  assert_not_contains "$out" "$(_mix 24)"
  assert_eq "$(printf '%s' "$out" | jq -r .n)" "3" "non-strings untouched"
}

# Break caught: audit misses a secret, or prints the secret it found.
test_audit_exit_and_no_echo() {
  _load
  t_project
  local tok out rc=0
  tok="gh""p_$(_mix 36)"
  mkdir -p .claude/nsit/memory
  printf -- '---\n{"id":"R-001"}\n---\nclean entry\n' >.claude/nsit/memory/R-001-a.md
  assert_exit 0 nsit audit
  printf 'token %s\n' "$tok" >>.claude/nsit/memory/R-001-a.md
  out="$(nsit audit 2>&1)" || rc=$?
  assert_eq "$rc" "3" "audit exit code"
  assert_contains "$out" "R-001-a.md" "names the file"
  assert_not_contains "$out" "$tok" "never prints the value"
  assert_eq "$(printf '%s' "$out" | jq -r .clean)" "false" "clean flag"
}

# Break caught: audit ignores the CLAUDE.md managed block.
test_audit_checks_claude_md_block_only() {
  _load
  t_project
  printf 'Human line with %s\n<!-- nsit:begin -->\n- ok\n<!-- nsit:end -->\n' "$(_mix 32)" >CLAUDE.md
  assert_exit 0 nsit audit
  printf '<!-- nsit:begin -->\n- %s\n<!-- nsit:end -->\n' "$(_mix 32)" >CLAUDE.md
  assert_exit 3 nsit audit
}

# Break caught: ./check flags a format our scrubber doesn't know, so a
# kept memory would fail the hand-in scan.
test_scrub_superset_of_check() {
  _load
  t_plain_dir
  local check="$SOLUTION/../check" re n_alt n_samples s
  [ -f "$check" ] || return 0   # installed plugin: no ./check to compare with
  re="$(grep -A1 'grep -IlE' "$check" | tail -1 | sed -e "s/^[[:space:]]*'//" -e "s/' .*//")"
  n_alt="$(printf '%s' "$re" | awk '{d=0;n=1;for(i=1;i<=length($0);i++){c=substr($0,i,1);if(c=="(")d++;else if(c==")")d--;else if(c=="|"&&d==0)n++}print n}')"
  n_samples=0
  while IFS= read -r s; do
    if printf '%s\n' "$s" | grep -qE "$re"; then
      n_samples=$((n_samples + 1))
      assert_contains "$(printf '%s' "$s" | scrub_text)" "[redacted:" "check-format sample"
    fi
  done <<EOF2
$(_samples)
EOF2
  assert_eq "$n_samples" "$n_alt" "one sample per ./check pattern"
}
