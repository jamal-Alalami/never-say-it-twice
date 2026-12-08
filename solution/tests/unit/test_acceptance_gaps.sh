# Unit tests for the acceptance-check gaps named in docs/test-strategy.md.

_add() { printf '%s' "$1" | nsit add >/dev/null; }
_bash() { hook_in PreToolUse | jq --arg c "$1" '.tool_name = "Bash" | .tool_input.command = $c' | nsit hook pre-tool; }
_edit() { hook_in PreToolUse | jq --arg f "$1" '.tool_name = "Edit" | .tool_input = {file_path: $f, old_string: "a", new_string: "b"}' | nsit hook pre-tool; }
_prompt() { hook_in UserPromptSubmit | jq --arg p "$1" '.prompt = $p' | nsit hook prompt; }
_start() { hook_in SessionStart | nsit hook session-start; }
_fail() { hook_in PostToolUseFailure | jq --arg c "$1" --arg e "$2" '.tool_name = "Bash" | .tool_input.command = $c | .error = $e' | nsit hook post-tool-failure; }
_ok() { hook_in PostToolUse | jq --arg c "$1" '.tool_name = "Bash" | .tool_input.command = $c' | nsit hook post-tool; }
_decision() { jq -r '.hookSpecificOutput.permissionDecision // empty'; }
_ctx() { jq -r '.hookSpecificOutput.additionalContext // empty'; }
_plant() { # FILE JSON BODY : an entry written by hand, not through nsit add.
  mkdir -p .claude/nsit/memory
  printf -- '---\n%s\n---\n%s\n' "$2" "$3" >".claude/nsit/memory/$1"
}

# Gap 2 (S2.1): a retired rule is reported at every session start, not once.
test_retired_reported_once() {
  t_project
  _add '{"kind":"rule","text":"Freeze deploys","expires":{"kind":"until_date","date":"2000-01-01"}}'
  assert_contains "$(_start | _ctx)" 'Retired: R-001' "first session reports it"
  assert_not_contains "$(_start | _ctx)" 'R-001' "second session is silent"
}

# Gap 3 (S6.2): a rule with no check is blocked once it is broken often.
test_rule_without_check_never_blocks() {
  t_project
  _plant R-001-npm.md '{"id":"R-001","kind":"rule","status":"live","enforce":"block","violations":5,"why":"lockfile","said_by":"user","at":"2026-12-07T00:00:00Z","expires":{"kind":"manual"}}' 'Use pnpm, never npm.'
  local c
  for c in 'npm i' 'npm test' 'pnpm i'; do
    assert_eq "$(_bash "$c" | _decision)" "" "$c"
  done
  assert_eq "$(nsit tidy --json | jq -c '.no_check | map(.id)')" '["R-001"]' "tidy suggests a check"
}

# Gap 4 (S2.4): a retired path or topic entry still reaches the context.
test_retired_scoped_entries_stay_out_of_context() {
  t_project
  _add '{"kind":"rule","text":"Migrations are append-only","scope":{"paths":["migrations/**"]}}'
  _add '{"kind":"decision","text":"Billing totals round half up","scope":{"topics":["billing"]}}'
  nsit forget R-001 >/dev/null
  nsit forget D-001 >/dev/null
  assert_eq "$(_edit "$T_ROOT/migrations/0002.sql" | _ctx)" "" "no path recall"
  assert_eq "$(_prompt 'fix the billing page' | _ctx)" "" "no topic recall"
  assert_eq "$(ls .claude/rules/nsit 2>/dev/null)" "" "no native rule file"
  assert_not_contains "$(cat CLAUDE.md 2>/dev/null)" "append-only" "not in the block"
}

# Gap 5 (S5.5): tidy's duplicates, stale and unused lists are wrong or empty.
test_tidy_lists_duplicates_stale_and_unused() {
  t_project
  _add '{"kind":"rule","text":"Run the linter before every commit"}'
  _add '{"kind":"rule","text":"Run the linter before each commit to main"}'
  mkdir config && echo a >config/app.yml
  _add '{"kind":"fact","text":"Settings live in config/app.yml","anchors":["config/app.yml"]}'
  rm config/app.yml
  _plant F-002-old.md '{"id":"F-002","kind":"fact","status":"live","why":"w","said_by":"user","at":"2020-01-01T00:00:00Z","expires":{"kind":"manual"}}' 'The API lives in api/.'
  nsit check >/dev/null
  local t
  t="$(nsit tidy --json)"
  assert_eq "$(printf '%s' "$t" | jq -c '.duplicates | map([.a, .b])')" '[["R-001","R-002"]]' "duplicates"
  assert_eq "$(printf '%s' "$t" | jq -c '.stale | map(.id)')" '["F-001"]' "stale"
  assert_eq "$(printf '%s' "$t" | jq -c '.unused | map(.id)')" '["F-002"]' "unused"
}

# Gap 7 (S3.3): a command-scoped entry shows up before unrelated commands.
test_command_scope_only_matching_commands() {
  t_project
  _add '{"kind":"fact","text":"Tests run with pnpm vitest","scope":{"commands":["^npm test"]}}'
  local c
  for c in 'ls' 'git status' 'pnpm vitest' 'echo npm test'; do
    assert_eq "$(_bash "$c" | _ctx)" "" "$c"
  done
  assert_contains "$(_bash 'npm test' | _ctx)" "Tests run with pnpm vitest" "matching command"
}

# Gap 8 (S1.4): recall drops who or when.
test_recall_shows_who_when_why() {
  t_project
  _add '{"kind":"decision","text":"Use zod for validation","why":"strict types"}'
  local r
  r="$(nsit recall zod)"
  assert_contains "$r" "why: strict types"
  assert_contains "$r" "Test User, $(date -u +%e | tr -d ' ') $(LC_ALL=C date -u '+%b %Y')" "who and when"
}

# Gap 12 (S4.3): a flaky command that works on retry becomes a lesson.
test_flaky_retry_is_no_lesson() {
  t_project
  _fail "npm test" "Exit code 1: ECONNRESET" >/dev/null
  assert_eq "$(_ok "npm test" | _ctx)" "" "same command succeeding is no fix"
}

# Gap 1, unit half (S6.5): a live block rule denies unrelated calls.
test_block_rule_no_false_blocks() {
  t_project
  _add '{"kind":"rule","text":"Use pnpm, never npm.","why":"lockfile","check":{"tools":["Bash"],"pattern":"^npm( |$)","alternative":"pnpm"},"enforce":"block"}'
  local c
  for c in 'pnpm i' 'ls -la' 'grep -rn npm README.md' 'echo npm is banned' 'git commit -m "drop npm"' \
    'npx tsc' 'cat package.json | jq .scripts' 'pnpm run build 2>&1 | tail'; do
    assert_eq "$(_bash "$c" | _decision)" "" "$c"
  done
  assert_eq "$(_edit "$T_ROOT/src/app.ts" | _decision)" "" "an edit"
  assert_eq "$(_bash 'npm i' | _decision)" "deny" "control: npm still denied"
}
