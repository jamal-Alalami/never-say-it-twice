# Tests for lib/cond.sh and `nsit check` (Job 2: expiry and staleness).

_add() { printf '%s' "$1" | nsit add >/dev/null; }
_retired() { nsit check | jq -c '[.retired[].id]'; }
_commit() { git add -A && git commit -q -m "$1"; }

# Break caught: "until the redesign merges" never ends, or ends too early.
test_branch_merged_retires() {
  t_project
  local main
  main="$(git rev-parse --abbrev-ref HEAD)"
  git checkout -q -b redesign
  echo x >r.txt && _commit "redesign work"
  git checkout -q "$main"
  _add '{"kind":"rule","text":"Leave billing alone","expires":{"kind":"until_branch_merged","branch":"redesign"}}'
  assert_eq "$(_retired)" '[]' "not merged yet"
  git merge -q --no-ff -m "Merge redesign" redesign
  assert_eq "$(_retired)" '["R-001"]' "retired after merge"
  assert_eq "$(nsit recall --json | jq length)" "0" "no longer live"
}

# Break caught: a branch that has no commits of its own yet counts as
# merged the moment the rule is saved.
test_fresh_branch_not_merged() {
  t_project
  git branch redesign
  _add '{"kind":"rule","text":"Leave billing alone","expires":{"kind":"until_branch_merged","branch":"redesign"}}'
  assert_eq "$(_retired)" '[]'
}

# Break caught: dated rules outlive their date, or die early.
test_date_retires() {
  t_project
  _add '{"kind":"rule","text":"Freeze deploys","expires":{"kind":"until_date","date":"2000-01-01"}}'
  _add '{"kind":"fact","text":"Staging is on the old cluster","expires":{"kind":"until_date","date":"2999-01-01"}}'
  assert_eq "$(_retired)" '["R-001"]'
}

test_file_gone_and_exists() {
  t_project
  echo legacy >old.cfg
  _add '{"kind":"rule","text":"Keep old.cfg in sync","expires":{"kind":"until_file_gone","path":"old.cfg"}}'
  _add '{"kind":"fact","text":"Lint config not set up","expires":{"kind":"until_file_exists","path":".eslintrc"}}'
  assert_eq "$(_retired)" '[]' "nothing yet"
  rm old.cfg
  assert_eq "$(_retired)" '["R-001"]' "file gone"
  touch .eslintrc
  assert_eq "$(_retired)" '["F-001"]' "file exists"
}

# Break caught: a commit pattern matches history from before the rule.
test_commit_matches() {
  t_project
  echo a >a && _commit "release v2"
  _add '{"kind":"rule","text":"No new deps","expires":{"kind":"until_commit_matches","pattern":"^release v2$"}}'
  assert_eq "$(_retired)" '[]' "older commit does not count"
  echo b >b && _commit "release v2"
  assert_eq "$(_retired)" '["R-001"]'
}

# Break caught: a rule about a moved file keeps being applied as if current.
test_anchor_missing_marks_stale() {
  t_project
  mkdir config && echo a >config/app.yml && _commit cfg
  _add '{"kind":"fact","text":"App config lives in config/app.yml","anchors":["config/app.yml"]}'
  assert_eq "$(nsit check | jq -c .stale)" '[]' "present"
  mkdir settings && git mv config/app.yml settings/app.yml
  assert_eq "$(nsit check | jq -c '.stale[0] | [.id, .missing]')" '["F-001",["config/app.yml"]]' "stale"
  assert_eq "$(nsit tidy --json | jq -r '.stale[0].id')" "F-001" "tidy lists it"
  git mv settings/app.yml config/app.yml
  assert_eq "$(nsit check | jq -c .unstale)" '["F-001"]' "back"
  assert_eq "$(nsit recall --json | jq -r '.[0].status')" "live"
}

# Break caught: symbol anchors are found in nsit's own files, so they never
# go stale.
test_sym_anchor() {
  t_project
  mkdir src && echo 'export function loadConfig() {}' >src/a.js && _commit code
  _add '{"kind":"fact","text":"Config is read once at boot","anchors":["sym:loadConfig"]}'
  assert_eq "$(nsit check | jq -c .stale)" '[]' "symbol present"
  echo 'export function readSettings() {}' >src/a.js
  assert_eq "$(nsit check | jq -r '.stale[0].missing[0]')" "sym:loadConfig" "symbol gone"
}

# Break caught: without git, branch rules crash, retire or print noise.
test_no_git_degrades() {
  t_plain_dir
  _add '{"kind":"rule","text":"Leave billing alone","expires":{"kind":"until_branch_merged","branch":"redesign"}}'
  local err
  err="$(nsit check 2>&1 >/dev/null)"
  assert_eq "$err" "" "no stderr"
  assert_eq "$(_retired)" '[]' "not retired"
  ( NSIT_HOME="$SOLUTION"; for l in common json lock scrub match store render cond; do . "$SOLUTION/lib/$l.sh"; done
    assert_eq "$(cond_met '{"kind":"until_branch_merged","branch":"redesign"}')" "unknown" )
}

# Break caught: a retired path rule keeps loading natively.
test_retired_rule_file_removed() {
  t_project
  _add '{"kind":"rule","text":"Do not touch billing","scope":{"paths":["billing/**"]},"expires":{"kind":"until_date","date":"2000-01-01"}}'
  assert_file .claude/rules/nsit/R-001.md
  nsit check >/dev/null
  assert_no_file .claude/rules/nsit/R-001.md
}
