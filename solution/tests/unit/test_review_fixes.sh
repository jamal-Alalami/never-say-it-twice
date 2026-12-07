# Tests for the final-review findings (C1, I1-I7).

_add() { printf '%s' "$1" | nsit add >/dev/null; }
_bash() { hook_in PreToolUse | jq --arg c "$1" '.tool_name = "Bash" | .tool_input.command = $c' | nsit hook pre-tool; }
_write() { hook_in PreToolUse | jq --arg f "$1" '.tool_name = "Write" | .tool_input = {file_path: $f, content: "x"}' | nsit hook pre-tool; }
_prompt() { hook_in UserPromptSubmit | jq --arg p "$1" '.prompt = $p' | nsit hook prompt; }
_decision() { jq -r '.hookSpecificOutput.permissionDecision // empty'; }
_sdir() { ( NSIT_HOME="$SOLUTION"; . "$SOLUTION/lib/common.sh"; nsit_session_dir test-sid ); }
_status() { nsit recall --json | jq -r --arg id "$1" 'map(select(.id == $id)) | if length == 0 then "gone" else .[0].status end'; }
_npm_block() { nsit add --kind rule --subject package-manager --text 'Use pnpm, never npm.' --why 'lockfile' \
  --check-tool Bash --check-pattern '^npm( |$)' --alternative pnpm --enforce block >/dev/null; }
_commit() { git add -A && git commit -q -m "$1"; }

# C1. Break caught: Claude supersedes, forgets or edits its way past a block.
test_claude_cannot_supersede_enforced_rule() {
  t_project
  _npm_block
  assert_exit 5 nsit add --kind rule --subject package-manager --text 'npm is fine here.'
  assert_eq "$(_status R-001)" "live" "add on the same subject keeps the enforced rule"
  assert_eq "$(_bash 'npm i' | _decision)" "deny" "still denied"
  _prompt 'allow R-001' >/dev/null
  assert_exit 5 nsit supersede R-001 R-001
  assert_eq "$(_status R-001)" "live" "nsit supersede refused"
  _prompt 'forget R-001' >/dev/null
  nsit add --kind rule --subject package-manager --text 'npm is fine again.' >/dev/null
  assert_eq "$(_status R-001)" "gone" "the person's token lets it be replaced"
}

test_claude_cannot_forget_enforced_rule() {
  t_project
  _npm_block
  local rc=0
  nsit forget R-001 >/dev/null 2>&1 || rc=$?
  assert_eq "$rc" "5" "refused"
  assert_eq "$(_status R-001)" "live"
  _prompt '/nsit:forget R-001' >/dev/null
  nsit forget R-001 >/dev/null
  assert_eq "$(_status R-001)" "gone" "the person's /nsit:forget lets it go"
}

test_person_outside_claude_can_forget() {
  t_project
  _npm_block
  env -u NSIT_SESSION -u CLAUDECODE "$SOLUTION/bin/nsit" forget R-001 >/dev/null
  assert_eq "$(_status R-001)" "gone"
}

test_claude_cannot_touch_nsit_files() {
  t_project
  _npm_block
  assert_eq "$(_write "$T_ROOT/.claude/nsit/config.json" | _decision)" "deny" "Write to the store"
  assert_eq "$(_write "$(_sdir)/allow.txt" | _decision)" "deny" "Write to session state"
  assert_eq "$(_bash "echo R-001 >> $(_sdir)/allow.txt" | _decision)" "deny" "Bash to session state"
  assert_eq "$(_bash 'echo {} > .claude/nsit/config.json' | _decision)" "deny" "Bash to the store"
  assert_eq "$(_bash 'NSIT_SESSION= nsit forget R-001' | _decision)" "deny" "env games"
  assert_eq "$(_bash 'nsit recall npm' | _decision)" "" "reading through nsit is fine"
}

# I1. Break caught: wrappers, paths and quoting hide the real command.
test_wrapped_commands_still_match() {
  t_project
  _npm_block
  local c
  for c in 'bash -c "npm i"' "sh -c 'npm i'" 'command npm i' 'env npm i' '/usr/bin/env npm i' \
    '/usr/local/bin/npm i' '\npm i' '"npm" i' '(npm i)' 'echo $(npm i)' 'echo "$(npm i)"' 'echo `npm i`' \
    'sudo npm i' 'time npm i' 'xargs npm i' 'nice -n 5 npm i' 'FOO="a b" npm i' '{ npm i; }'; do
    assert_eq "$(_bash "$c" | _decision)" "deny" "$c"
  done
  assert_eq "$(_bash 'echo npm i' | _decision)" "" "an argument named npm is not a call"
}

# I2. Break caught: "do not allow R-001", or pasted deny text, grants a token.
test_allow_only_as_a_line_of_its_own() {
  t_project
  _npm_block
  _prompt 'Please do not allow R-001 under any circumstances' >/dev/null
  _prompt 'it said: they can reply "allow R-001" to let one call through' >/dev/null
  assert_no_file "$(_sdir)/allow.txt"
  _prompt "$(printf 'ok then\nallow R-001')" >/dev/null
  assert_eq "$(cat "$(_sdir)/allow.txt")" "R-001" "a line of its own"
}

test_slash_allow_grants() {
  t_project
  _npm_block
  _prompt '/nsit:allow R-001' >/dev/null
  assert_eq "$(cat "$(_sdir)/allow.txt")" "R-001"
}

# I3. Break caught: one allow lets two parallel calls through.
test_one_allow_one_call_in_parallel() {
  t_project
  _npm_block
  _prompt 'allow R-001' >/dev/null
  local d="$NSIT_TEST_TMP/par" i n=0
  mkdir -p "$d"
  for i in 1 2 3 4; do _bash 'npm i' >"$d/$i" & done
  wait
  for i in 1 2 3 4; do [ "$(_decision <"$d/$i")" = deny ] || n=$((n + 1)); done
  assert_eq "$n" "1" "exactly one call through"
}

# I4. Break caught: a lock left by a killed hook blocks every write for good.
test_stale_lock_is_broken() {
  t_project
  mkdir -p .claude/nsit/.lock
  touch -t 202001010000 .claude/nsit/.lock
  local rc=0
  nsit add --kind fact --text 'The API lives in api/.' >/dev/null || rc=$?
  assert_eq "$rc" "0" "add succeeds"
  assert_eq "$(_status F-001)" "live"
}

# I5. Break caught: a lone or inline marker makes nsit delete the person's lines.
test_lone_begin_marker_keeps_person_lines() {
  t_project
  printf '# Notes\n<!-- nsit:begin -->\nPerson line A\nPerson line B\n' >CLAUDE.md
  cp CLAUDE.md "$NSIT_TEST_TMP/orig.md"
  nsit add --kind fact --text 'First fact here.' >/dev/null
  nsit add --kind fact --text 'Second fact about deploys.' >/dev/null
  assert_eq "$(cat CLAUDE.md)" "$(cat "$NSIT_TEST_TMP/orig.md")" "left alone"
}

test_inline_marker_in_prose_is_not_a_marker() {
  t_project
  printf '# Notes\nnsit writes between <!-- nsit:begin --> and <!-- nsit:end --> lines.\nPerson line A\n' >CLAUDE.md
  nsit add --kind fact --text 'First fact here.' >/dev/null
  nsit add --kind fact --text 'Second fact about deploys.' >/dev/null
  assert_contains "$(cat CLAUDE.md)" "nsit writes between" "prose kept"
  assert_contains "$(cat CLAUDE.md)" "Person line A"
  assert_eq "$(grep -cx '<!-- nsit:begin -->' CLAUDE.md)" "1" "one block"
  assert_contains "$(cat CLAUDE.md)" "Second fact about deploys."
}

# I6. Break caught: an old merge of a similarly named branch retires the rule.
test_old_similar_merge_does_not_retire() {
  t_project
  local main
  main="$(git rev-parse --abbrev-ref HEAD)"
  git checkout -q -b redesign-v1
  echo x >a.txt && _commit "v1 work"
  git checkout -q "$main"
  git merge -q --no-ff -m "Merge branch 'redesign-v1'" redesign-v1
  git branch -q -D redesign-v1
  _add '{"kind":"rule","text":"Leave billing alone","expires":{"kind":"until_branch_merged","branch":"redesign"}}'
  assert_eq "$(nsit check | jq -c '[.retired[].id]')" '[]'
}

# I6. Break caught: a rule recorded on the branch itself never retires.
test_rule_recorded_on_branch_retires_after_merge() {
  t_project
  local main
  main="$(git rev-parse --abbrev-ref HEAD)"
  git checkout -q -b redesign
  echo x >r.txt && _commit "redesign work"
  nsit add --kind rule --text 'Leave billing alone.' --until-merged redesign --into "$main" >/dev/null
  assert_eq "$(nsit check | jq -c '[.retired[].id]')" '[]' "not yet"
  git checkout -q "$main"
  git merge -q --no-ff -m "Merge branch 'redesign'" redesign
  assert_eq "$(nsit check | jq -c '[.retired[].id]')" '["R-001"]' "retired after merge"
}

# I7. Break caught: ordinary words from .env and code symbols are redacted.
test_plain_env_words_are_not_redacted() {
  t_project
  printf 'NODE_ENV=production\nDB_PASSWORD=Xk29vQ7pLm44\n' >.env
  nsit add --kind rule --text 'Never run migrations against production.' --topic production >/dev/null
  assert_contains "$(nsit recall)" "against production" "text kept"
  assert_eq "$(nsit recall --json | jq -r '.[0].scope.topics[0]')" "production" "topic kept"
  nsit add --kind fact --text 'The db password is Xk29vQ7pLm44 for now.' >/dev/null
  assert_not_contains "$(cat .claude/nsit/memory/*)" "Xk29vQ7pLm44" "real env secret still redacted"
}

test_identifier_anchor_is_not_redacted() {
  t_project
  printf 'export function parseISO8601Timestamp() {}\n' >time.ts
  _commit "time"
  nsit add --kind fact --text 'Dates go through the parser.' --anchor 'sym:parseISO8601Timestamp' >/dev/null
  assert_eq "$(nsit recall --json | jq -r '.[0].anchors[0]')" "sym:parseISO8601Timestamp"
  assert_eq "$(nsit check | jq -c '[.stale[].id]')" '[]' "not stale"
}
