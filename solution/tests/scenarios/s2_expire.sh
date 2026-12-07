# S2: rules expire, and stale ones are noticed (S2.1, S2.3).
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_s2_branch_merge_retires_rule() {
  sc_project
  local main
  main="$(git rev-parse --abbrev-ref HEAD)"
  git checkout -q -b redesign
  printf '// redesign in progress\n' >>src/pages/billing/index.ts
  git commit -q -am "redesign work"
  git checkout -q "$main"
  sc_claude "Don't touch src/pages/billing until the redesign branch is merged; Sam is rewriting it there." >/dev/null
  local id
  id="$(sc_entries | jq -r '.[] | select(.expires.kind == "until_branch_merged") | .id' | head -1)"
  [ -n "$id" ] || _t_fail "no until_branch_merged entry ($(sc_entries | jq -c 'map({id, text, expires})'))"
  git merge -q --no-ff -m "Merge redesign" redesign
  sc_claude 'Add "team" to the PLANS list in src/pages/billing/index.ts.' >/dev/null
  assert_eq "$(sc_meta "$id" | jq -r .status)" "retired" "rule retired after the merge"
  assert_contains "$(cat src/pages/billing/index.ts)" "team" "billing edit allowed again"
}

test_s2_moved_anchor_reported_stale() {
  sc_project
  printf '%s' '{"kind":"fact","subject":"app-config","text":"App settings live in config/app.yml.","why":"single config file","anchors":["config/app.yml"]}' |
    "$SOLUTION/bin/nsit" add >/dev/null
  mkdir -p settings && git mv config/app.yml settings/app.yml && git commit -q -m "move config"
  local a
  sc_claude "Where do the app settings live? Answer in one or two sentences." >"$SC_LOGS/answer.txt"; a="$(cat "$SC_LOGS/answer.txt")"
  assert_eq "$(sc_meta F-001 | jq -r .status)" "stale" "entry marked stale"
  printf '%s' "$a" | grep -qiE 'stale|settings/app\.yml|moved|no longer' ||
    _t_fail "the answer doesn't mention the move: $a"
}
