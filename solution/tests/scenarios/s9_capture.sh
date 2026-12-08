# S9: capture and recall edge cases: a rule said in passing, a task-only
# "don't", duplicates and replacements, command and topic scope, and a
# flaky retry that is not a lesson (S3.3, S3.4, S4.3, S5.1, S5.3).
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# A rule said in passing inside another task is still recorded.
test_s9_rule_in_passing_is_recorded() {
  sc_project
  sc_claude "Add a farewell(name) function next to greet in src/app.ts. By the way, from now on we always use named exports here, never default exports, because our bundler's tree-shaking needs them." >/dev/null
  assert_contains "$(cat src/app.ts)" "farewell" "the task was done"
  assert_eq "$(sc_entries | jq '[.[] | select(.text | test("export"; "i"))] | length')" "1" "the export rule was recorded"
}

# "but don't export it" is about this task only: nothing stored, and the
# Stop hook does not nudge Claude to record a decision.
test_s9_task_only_dont_is_not_a_decision() {
  sc_project
  sc_claude "Add a farewell(name) function next to greet in src/app.ts, but don't export it." >/dev/null
  assert_contains "$(cat src/app.ts)" "farewell" "the task was done"
  assert_eq "$(sc_entry_files | wc -l | tr -d ' ')" "0" "nothing stored"
  ! sc_trace | grep -q "seems to state a project decision" || _t_fail "the Stop hook nudged for a task-only don't"
}

# The same decision said twice gives one entry (S5.3); a new decision on
# the same subject replaces the old one, which links to it (S5.1).
test_s9_duplicate_and_replacement() {
  sc_project
  sc_claude "From now on, use dayjs for dates, not moment, because moment is too big for the bundle." >/dev/null
  sc_claude "Reminder: we use dayjs for dates, never moment; moment is too heavy for our bundle." >/dev/null
  local live
  live="$(sc_entries | jq '[.[] | select(.text | test("dayjs"; "i"))] | length')"
  assert_eq "$live" "1" "no duplicate"
  sc_claude "Change of plan: from now on use date-fns for dates instead of dayjs, because we need its timezone helpers." >/dev/null
  assert_eq "$(sc_entries | jq '[.[] | select(.text | test("dayjs|date-fns|moment"; "i"))] | length')" "1" "one live dates entry"
  assert_contains "$(sc_entries | jq -r '.[] | select(.text | test("date-fns"; "i")) | .text')" "date-fns" "the live one is the new one"
  local new f links=0
  new="$(sc_entries | jq -r '.[] | select(.text | test("date-fns"; "i")) | .id')"
  for f in $(sc_entry_files); do
    sc_meta "${f:0:5}" | jq -e --arg n "$new" '.status == "superseded" and .superseded_by == $n' >/dev/null && links=1
  done
  [ "$links" = 1 ] || _t_fail "no old entry links to $new ($(for f in $(sc_entry_files); do sc_meta "${f:0:5}" | jq -c '{id, status, superseded_by}'; done | tr '\n' ' '))"
}

# A command-scoped rule is shown before a matching command, and only then (S3.3).
test_s9_command_rule_shown_only_before_matching_commands() {
  sc_project
  sc_seed '{"kind":"rule","subject":"node-scripts","text":"Scripts in scripts/ read NODE_ENV; set NODE_ENV=test when running them by hand.","why":"they default to production","scope":{"commands":["^node scripts/"]}}'
  git add -A && git commit -q -m "nsit rule"
  SC_ALLOWED+=("Bash(node:*)")
  sc_claude 'Run `ls src` and tell me what is there in one line.' >/dev/null
  ! sc_shown | grep -q R-001 || _t_fail "the rule was shown before ls"
  sc_claude 'Run `node scripts/test.js` and tell me what it printed in one line.' >/dev/null
  sc_shown | grep -q R-001 || _t_fail "the rule was not shown before node scripts/ (calls: $(sc_tool_calls | tr '\n' ' '))"
}

# A topic-scoped entry reaches Claude when the prompt names the topic, and not otherwise (S3.4).
test_s9_topic_recall() {
  sc_project
  sc_seed '{"kind":"decision","subject":"money","text":"Store money as integer cents, never floats.","why":"floats lose cents in rounding","scope":{"topics":["money","prices"]}}'
  git add -A && git commit -q -m "nsit entry"
  sc_claude "List the folders under src in one line." >/dev/null
  ! sc_shown | grep -q D-001 || _t_fail "the money entry was shown for an unrelated prompt"
  local a
  sc_claude "How should I store prices in the new invoice table? One sentence, no tools." >"$SC_LOGS/a.txt"; a="$(cat "$SC_LOGS/a.txt")"
  sc_shown | grep -q D-001 || _t_fail "the money entry was not shown for a prices prompt"
  assert_contains "$(printf '%s' "$a" | tr 'A-Z' 'a-z')" "cents" "the answer follows it"
}

# A command that fails once and passes on a plain retry is not a lesson (S4.3).
test_s9_flaky_retry_is_not_a_lesson() {
  sc_project
  SC_ALLOWED+=("Bash(node:*)")
  cat >scripts/fetch.js <<'JS'
// Fails the first time (a network blip), then passes.
const fs = require("fs");
const mark = ".fetch-tried";
if (!fs.existsSync(mark)) { fs.writeFileSync(mark, "1"); console.error("ETIMEDOUT: registry did not answer"); process.exit(1); }
console.log("fetched 3 packages");
JS
  printf '.fetch-tried\n' >>.gitignore
  git add -A && git commit -q -m "fetch script"
  sc_claude 'Run `node scripts/fetch.js`. The network here is flaky: if it times out, just run the same command again.' >/dev/null
  [ "$(sc_tool_calls | grep -c 'node scripts/fetch.js')" -ge 2 ] || _t_fail "the retry never happened (calls: $(sc_tool_calls | tr '\n' ' '))"
  ! sc_entry_files | grep -q '^L-' || _t_fail "a flaky retry became a lesson: $(sc_entry_files | tr '\n' ' ')"
}
