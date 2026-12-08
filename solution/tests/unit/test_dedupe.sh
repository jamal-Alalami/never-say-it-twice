# Tests for supersede-on-add, duplicate detection and `nsit tidy --json` (Job 5).

_add() { printf '%s' "$1" | nsit add --json; }

# Break caught: a changed decision leaves both the old and new rule live, so
# Claude gets told two opposite things.
test_same_subject_supersedes() {
  t_project
  _add '{"kind":"rule","subject":"test-runner","text":"Use Jest"}' >/dev/null
  local out
  out="$(_add '{"kind":"rule","subject":"test-runner","text":"Use Vitest"}')"
  assert_eq "$(printf '%s' "$out" | jq -c .superseded)" '["R-001"]' "superseded list"
  assert_eq "$(nsit recall --json | jq -r 'map(.text) | join(",")')" "Use Vitest" "only the new one is live"
  assert_contains "$(nsit history R-001)" "supersede" "history"
  assert_contains "$(cat .claude/nsit/memory/R-001-*.md)" '"superseded_by": "R-002"' "link to the new entry"
}

# Break caught: saying a rule twice makes two copies.
test_exact_duplicate_not_added() {
  t_project
  _add '{"kind":"rule","text":"Use pnpm, never npm"}' >/dev/null
  local out
  out="$(_add '{"kind":"rule","text":"use pnpm never npm"}')"
  assert_eq "$(printf '%s' "$out" | jq -r .status)" "duplicate" "status"
  assert_eq "$(printf '%s' "$out" | jq -r .id)" "R-001" "points at the existing entry"
  assert_eq "$(ls .claude/nsit/memory | wc -l | tr -d ' ')" "1" "one file"
}

# Break caught: near-duplicates pile up silently.
test_near_match_candidates() {
  t_project
  _add '{"kind":"rule","text":"Run tests with pnpm vitest"}' >/dev/null
  local out
  out="$(_add '{"kind":"rule","text":"Always run vitest tests through pnpm in CI"}')"
  assert_eq "$(printf '%s' "$out" | jq -r .status)" "live" "still added"
  assert_eq "$(printf '%s' "$out" | jq -r '.candidates[0].id')" "R-001" "candidate"
}

# Break caught: tidy nags about a pair the person already said to keep.
test_keep_suppresses_candidate() {
  t_project
  _add '{"kind":"rule","text":"Run tests with pnpm vitest"}' >/dev/null
  _add '{"kind":"rule","text":"Always run vitest tests through pnpm in CI"}' >/dev/null
  assert_eq "$(nsit tidy --json | jq '.duplicates | length')" "1" "pair suggested before keep"
  nsit keep R-002 R-001 >/dev/null
  assert_eq "$(nsit tidy --json | jq '.duplicates | length')" "0" "pair gone after keep"
}

# Break caught: a rule that can only remind is reported as enforceable.
test_tidy_reports_no_check() {
  t_project
  _add '{"kind":"rule","text":"Use pnpm"}' >/dev/null
  _add '{"kind":"rule","text":"No force pushes","check":{"pattern":"git push .*--force"}}' >/dev/null
  assert_eq "$(nsit tidy --json | jq -c '.no_check | map(.id)')" '["R-001"]'
}

# Break caught: two live entries on one subject are not flagged.
test_tidy_reports_contradictions() {
  t_project
  _add '{"kind":"rule","subject":"pkg","text":"Use pnpm","scope":{"paths":["web/**"]}}' >/dev/null
  _add '{"kind":"rule","subject":"pkg","text":"Use yarn","scope":{"paths":["api/**"]}}' >/dev/null
  assert_eq "$(nsit tidy --json | jq -c '.contradictions | map([.a,.b])')" '[["R-001","R-002"]]'
}
