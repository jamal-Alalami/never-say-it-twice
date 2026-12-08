# Tests for lib/store.sh and the add / recall / forget / history commands.

_mix() { local s=""; while [ ${#s} -lt "$1" ]; do s="${s}aB3"; done; printf '%s' "${s:0:$1}"; }
_add() { printf '%s' "$1" | nsit add --json; }
_file_of() { ls .claude/nsit/memory/"$1"-*.md 2>/dev/null | head -1; }
_meta() { . "$SOLUTION/lib/common.sh"; . "$SOLUTION/lib/json.sh"; fm_read "$(_file_of "$1")"; }

# Break caught: add doesn't write a readable entry, or forgets the defaults
# later steps rely on (status, why).
test_add_minimal() {
  t_project
  local out
  out="$(_add '{"kind":"rule","text":"Use pnpm"}')"
  assert_eq "$(printf '%s' "$out" | jq -r .id)" "R-001" "id"
  assert_file .claude/nsit/memory/R-001-use-pnpm.md
  assert_eq "$(_meta R-001 | jq -r .status)" "live" "status"
  assert_eq "$(_meta R-001 | jq -r .why)" "unknown" "why"
  assert_eq "$(tail -1 .claude/nsit/memory/R-001-use-pnpm.md)" "Use pnpm" "body is the text"
}

# Break caught: the "when" of who/when/why is missing or not tied to the code.
test_add_fills_provenance() {
  t_project
  _add '{"kind":"decision","text":"Use zod","why":"yup fights strict mode"}' >/dev/null
  assert_contains "$(_meta D-001 | jq -r .at)" "T" "timestamp"
  _meta D-001 | jq -e '.at | test("^20[0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z$")' >/dev/null ||
    _t_fail "expected an ISO UTC timestamp, got $(_meta D-001 | jq -r .at)"
  assert_eq "$(_meta D-001 | jq -r .commit)" "$(git rev-parse --short HEAD)" "commit"
  assert_eq "$(_meta D-001 | jq -r .session)" "test-sid" "session"
  assert_eq "$(_meta D-001 | jq -r .author)" "Test User" "author from git"
}

# Break caught: ids collide, or one kind's counter advances another's.
test_add_ids_increment_per_kind() {
  t_project
  local a b c
  a="$(_add '{"kind":"rule","text":"one"}' | jq -r .id)"
  b="$(_add '{"kind":"rule","text":"two"}' | jq -r .id)"
  c="$(_add '{"kind":"lesson","text":"three"}' | jq -r .id)"
  assert_eq "$a $b $c" "R-001 R-002 L-001"
}

# Break caught: a secret in the text reaches the committed file, or a
# secret-only entry is kept as "[redacted]".
test_add_rejects_secret() {
  t_project
  local key rc=0
  key="sk-""ant-$(_mix 24)"
  _add "$(jq -n --arg t "deploy with key $key via make deploy" '{kind:"fact",text:$t}')" >/dev/null
  assert_not_contains "$(cat .claude/nsit/memory/F-001-*.md)" "$key" "key redacted in file"
  assert_contains "$(cat .claude/nsit/memory/F-001-*.md)" "make deploy" "rest kept"
  _add "$(jq -n --arg t "$key" '{kind:"fact",text:$t}')" >/dev/null || rc=$?
  assert_eq "$rc" "3" "secret-only text refused"
  assert_eq "$(ls .claude/nsit/memory | wc -l | tr -d ' ')" "1" "no file for the refused entry"
  assert_contains "$(cat .claude/nsit/history.jsonl)" '"rejected"' "rejected event"
  assert_not_contains "$(cat .claude/nsit/history.jsonl)" "$key" "no secret in history"
}

# Break caught: malformed entries are stored and later crash the hooks, or
# a rule claims to block with nothing to check.
test_add_invalid() {
  t_project
  assert_exit 2 _add '{"kind":"x","text":"a"}'
  assert_exit 2 _add '{"kind":"rule","text":"a","enforce":"block"}'
  assert_exit 2 _add '{"kind":"rule","text":"a","expires":{"kind":"someday"}}'
  assert_exit 2 _add '{"kind":"rule"}'
  assert_exit 2 _add 'not json'
  assert_no_file .claude/nsit/memory/R-001-a.md
}

# Break caught (Review Focus 3): quotes, unicode or a "---" line corrupt
# the entry file.
test_add_roundtrips_awkward_text() {
  t_project
  local text why
  text="$(printf 'He said "never" — 中文\n---\nnext')"
  why='because "it broke" twice'
  _add "$(jq -n --arg t "$text" --arg w "$why" '{kind:"rule",text:$t,why:$w}')" >/dev/null
  assert_eq "$(nsit recall --json | jq -r '.[0].text')" "$text" "text"
  assert_eq "$(_meta R-001 | jq -r .why)" "$why" "why"
}

# Break caught: path scopes match the wrong files.
test_glob_to_re() {
  . "$SOLUTION/lib/match.sh"
  local re
  re="$(glob_to_re 'src/**/*.ts')"
  printf 'src/a/b.ts' | grep -qE "$re" || _t_fail "src/a/b.ts should match $re"
  printf 'src/b.ts' | grep -qE "$re" || _t_fail "src/b.ts should match $re"
  printf 'lib/src/a.ts' | grep -qE "$re" && _t_fail "lib/src/a.ts should not match $re"
  re="$(glob_to_re 'migrations/*')"
  printf 'migrations/1.sql' | grep -qE "$re" || _t_fail "migrations/1.sql should match $re"
  printf 'migrations/a/1.sql' | grep -qE "$re" && _t_fail "migrations/a/1.sql should not match $re"
  re="$(glob_to_re 'docs/')"
  printf 'docs/x/y.md' | grep -qE "$re" || _t_fail "a folder glob should match below it: $re"
  re="$(glob_to_re 'a.b')"
  printf 'axb' | grep -qE "$re" && _t_fail "dots are literal: $re"
  return 0
}

# Break caught: hooks read a stale index and miss a new entry.
test_index_rebuilds_on_change() {
  t_project
  _add '{"kind":"rule","text":"one"}' >/dev/null
  assert_eq "$(nsit recall --json | jq length)" "1"
  _add '{"kind":"rule","text":"two"}' >/dev/null
  assert_eq "$(nsit recall --json | jq length)" "2"
}

# Break caught: path scopes are stored without their regex, so hooks can't
# match them.
test_add_derives_path_regex() {
  t_project
  _add '{"kind":"rule","text":"no edits","scope":{"paths":["migrations/*"]}}' >/dev/null
  assert_eq "$(_meta R-001 | jq -r '.scope.path_re[0]')" '^migrations/[^/]*$'
}

# Break caught: there is no trail of what happened to an entry.
test_history_lists_events() {
  t_project
  _add '{"kind":"rule","text":"Use pnpm"}' >/dev/null
  nsit forget R-001 --reason "moved to bun" >/dev/null
  local h
  h="$(nsit history R-001)"
  assert_contains "$h" "add" "add event"
  assert_contains "$h" "retire" "retire event"
  assert_contains "$h" "moved to bun" "reason"
}

# Break caught: a forgotten entry still comes back.
test_recall_and_forget() {
  t_project
  _add '{"kind":"rule","text":"Use pnpm, never npm","why":"lockfile"}' >/dev/null
  _add '{"kind":"rule","text":"Tabs for Go"}' >/dev/null
  local r
  r="$(nsit recall pnpm)"
  assert_contains "$r" "R-001  Use pnpm, never npm" "listed"
  assert_contains "$r" "why: lockfile" "with why"
  assert_not_contains "$r" "R-002" "query filters"
  nsit forget R-001 >/dev/null
  assert_not_contains "$(nsit recall pnpm)" "R-001" "gone after forget"
  assert_contains "$(cat .claude/nsit/history.jsonl)" '"retire"'
  assert_exit 4 nsit forget R-999
}

# Break caught (Task 12 finding): Claude Code's permission layer refuses
# JSON in a command line ("brace with quote character"), so Claude needs a
# brace-free way to add an entry.
test_add_with_flags() {
  t_project
  mkdir migrations
  nsit add --kind rule --subject migrations --text 'Never edit a shipped migration; say "add one".' \
    --why "replayed in prod" --path 'migrations/**' --check-tool Edit --check-tool MultiEdit \
    --check-path 'migrations/**' --alternative "a new migration" --enforce block \
    --until-merged redesign --anchor migrations >/dev/null
  local m
  m="$(nsit recall --json | jq -c '.[0]')"
  assert_eq "$(printf '%s' "$m" | jq -r .text)" 'Never edit a shipped migration; say "add one".' "text"
  assert_eq "$(printf '%s' "$m" | jq -c '[.kind, .subject, .why, .enforce]')" '["rule","migrations","replayed in prod","block"]'
  assert_eq "$(printf '%s' "$m" | jq -c '.scope.paths')" '["migrations/**"]' "paths"
  assert_eq "$(printf '%s' "$m" | jq -c '.check | [.tools, .paths, .alternative]')" '[["Edit","MultiEdit"],["migrations/**"],"a new migration"]' "check"
  assert_eq "$(printf '%s' "$m" | jq -c '.expires | {kind, branch}')" '{"kind":"until_branch_merged","branch":"redesign"}' "expires"
  assert_eq "$(printf '%s' "$m" | jq -c '.anchors')" '["migrations"]' "anchors"
}

test_add_flags_reject_unknown() {
  t_project
  assert_exit 2 nsit add --kind rule --text a --bogus x
  assert_exit 2 nsit add --kind rule --text
}

test_add_flags_commands_topics_and_dates() {
  t_project
  nsit add --kind fact --text "Deploy with make deploy" --command '^make deploy' --topic deploy --topic release \
    --until-date 2999-01-01 --said-by claude >/dev/null
  assert_eq "$(nsit recall --json | jq -c '.[0] | [.scope.commands, .scope.topics, .expires, .said_by]')" \
    '[["^make deploy"],["deploy","release"],{"kind":"until_date","date":"2999-01-01"},"claude"]'
}
