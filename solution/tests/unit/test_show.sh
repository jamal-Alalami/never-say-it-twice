# Tests for the human-readable output (lib/show.sh) and the systemMessage
# notices the hook guard adds, so the person sees what nsit did.

_add() { printf '%s' "$1" | nsit add >/dev/null; }
_msg() { jq -r '.systemMessage // empty'; }
_npm() { _add '{"kind":"rule","subject":"pm","text":"Use pnpm, never npm.","why":"lockfile","check":{"tools":["Bash"],"pattern":"^npm( |$)","alternative":"pnpm"},"enforce":"block"}'; }
_bash() { hook_in PreToolUse | jq --arg c "$1" '.tool_name = "Bash" | .tool_input.command = $c' | nsit hook pre-tool; }

# Break caught: `nsit add` answers with JSON the person has to decode.
test_add_says_what_was_saved() {
  t_project
  local out
  out="$(nsit add --kind rule --subject pm --text 'Use pnpm, never npm.' --why lockfile \
    --check-tool Bash --check-pattern '^npm( |$)' --alternative pnpm --enforce block)"
  assert_contains "$out" "Saved R-001 (rule): Use pnpm, never npm."
  assert_contains "$out" "why: lockfile"
  assert_contains "$out" "blocks matching Bash calls · use instead: pnpm"
  out="$(nsit add --kind rule --subject pm2 --text 'Use pnpm, never npm.')"
  assert_eq "$out" "Already recorded as R-001: Use pnpm, never npm. Nothing added." "duplicate"
  assert_eq "$(nsit add --json --kind rule --text 'Tabs for Go' | jq -r .id)" "R-002" "--json keeps the raw result"
}

test_add_names_what_it_replaced() {
  t_project
  _add '{"kind":"decision","subject":"runner","text":"Use Jest"}'
  assert_contains "$(nsit add --kind decision --subject runner --text 'Use Vitest')" "Replaced D-001, which is no longer live."
}

test_recall_groups_by_kind() {
  t_project
  _add '{"kind":"rule","text":"Never edit a migration.","why":"replayed in prod","scope":{"paths":["migrations/**"]},"expires":{"kind":"until_branch_merged","branch":"redesign"}}'
  _add '{"kind":"decision","text":"Use zod.","why":"strict types"}'
  local r
  r="$(nsit recall)"
  assert_contains "$r" "Decisions (1)"
  assert_contains "$r" "Rules (1)"
  assert_contains "$r" "only in migrations/** · until redesign is merged"
  # Decisions come before rules.
  [ "$(printf '%s\n' "$r" | grep -n 'Decisions' | cut -d: -f1)" -lt "$(printf '%s\n' "$r" | grep -n 'Rules' | cut -d: -f1)" ] ||
    _t_fail "decisions should be listed first"
  assert_eq "$(nsit recall nothing-like-this)" 'No live entry matches "nothing-like-this".'
}

test_tidy_reads_as_sections() {
  t_project
  assert_contains "$(nsit tidy)" "Nothing to tidy"
  _add '{"kind":"rule","text":"Leave billing alone."}'
  local t
  t="$(nsit tidy)"
  assert_contains "$t" "Rules with no check, so they can only remind (1)"
  assert_contains "$t" "R-001  Leave billing alone."
  assert_eq "$(nsit tidy --json | jq -c '.no_check | map(.id)')" '["R-001"]' "--json keeps the raw lists"
}

test_history_is_readable() {
  t_project
  _add '{"kind":"rule","text":"Use pnpm"}'
  nsit forget R-001 --reason "moved to bun" >/dev/null
  local h
  h="$(nsit history R-001)"
  assert_contains "$h" "R-001: Use pnpm  (retired)" "header"
  assert_contains "$h" "added         Use pnpm"
  assert_contains "$h" "retired       moved to bun"
  assert_not_contains "$h" "T" "no raw ISO timestamps"
  assert_eq "$(nsit history --json R-001 | jq -s 'map(.ev)' -c)" '["add","retire"]'
  assert_eq "$(nsit history R-404)" "No history for R-404."
}

# Break caught: colour codes leak into what Claude reads.
test_no_colour_when_piped() {
  t_project
  _add '{"kind":"rule","text":"Use pnpm"}'
  assert_not_contains "$(nsit recall; nsit tidy; nsit history)" $'\033' "plain text"
}

# Break caught: the deny reason is one long line.
test_deny_reason_on_separate_lines() {
  t_project
  _npm
  local r
  r="$(_bash 'npm i' | jq -r '.hookSpecificOutput.permissionDecisionReason')"
  assert_eq "$(printf '%s\n' "$r" | head -1)" "Blocked by project rule R-001: Use pnpm, never npm."
  assert_contains "$r" $'\n  Why: lockfile'
  assert_contains "$r" $'\n  Use instead: pnpm'
}

# Break caught: the person never sees that a call was blocked or why.
test_notice_on_block() {
  t_project
  _npm
  hook_in SessionStart | nsit hook session-start >/dev/null
  assert_eq "$(_bash 'npm i' | _msg)" 'nsit · blocked `npm i` (R-001: Use pnpm, never npm.)'
}

# Break caught: an entry Claude records is invisible to the person.
test_notice_on_save_shown_once() {
  t_project
  hook_in SessionStart | nsit hook session-start >/dev/null
  _add '{"kind":"decision","text":"Use zod."}'
  local post
  post() { hook_in PostToolUse '.tool_name = "Bash" | .tool_input.command = "nsit add --kind decision"' | nsit hook post-tool; }
  assert_eq "$(post | _msg)" "nsit · saved D-001: Use zod."
  assert_eq "$(post | _msg)" "" "not repeated"
}

# Break caught: a rule retired at session start goes unnoticed.
test_notice_on_retire_at_session_start() {
  t_project
  _add '{"kind":"rule","text":"Freeze deploys","expires":{"kind":"until_date","date":"2000-01-01"}}'
  local out
  out="$(hook_in SessionStart | nsit hook session-start)"
  assert_eq "$(printf '%s' "$out" | _msg)" "nsit · retired R-001: Freeze deploys (condition met: until 2000-01-01)"
  assert_contains "$(printf '%s' "$out" | jq -r .hookSpecificOutput.additionalContext)" "Retired: R-001" "Claude still told"
}

# Break caught: a new session replays the whole project history.
test_new_session_starts_quiet() {
  t_project
  _add '{"kind":"decision","text":"Use zod."}'
  assert_eq "$(NSIT_SESSION=other hook_in SessionStart | nsit hook session-start | _msg)" "" "old events not shown"
}
