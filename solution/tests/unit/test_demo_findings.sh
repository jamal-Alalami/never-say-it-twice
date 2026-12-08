# Tests for problems found by trying nsit on the bookshelf demo project.

_add() { printf '%s' "$1" | nsit add >/dev/null; }
_prompt() { hook_in UserPromptSubmit | jq --arg p "$1" '.prompt = $p' | nsit hook prompt; }
_sdir() { ( NSIT_HOME="$SOLUTION"; . "$SOLUTION/lib/common.sh"; nsit_session_dir test-sid ); }

# Break caught: Claude anchored "use pnpm" to pnpm-lock.yaml, which the
# project never had. The rule went stale at the next session start and
# stopped being shown or enforced. An anchor must exist when it is added.
test_add_refuses_missing_anchor() {
  t_project
  assert_exit 2 _add '{"kind":"rule","text":"Use pnpm.","anchors":["pnpm-lock.yaml"]}'
  assert_contains "$(printf '%s' '{"kind":"rule","text":"Use pnpm.","anchors":["pnpm-lock.yaml"]}' | nsit add 2>&1 >/dev/null || true)" "pnpm-lock.yaml"
  assert_eq "$(nsit recall --json | jq length)" "0" "nothing stored"
  assert_exit 2 nsit add --kind fact --text 'Boot reads config once.' --anchor 'sym:noSuchSymbolAnywhere'
  echo x >pnpm-lock.yaml
  _add '{"kind":"rule","text":"Use pnpm.","anchors":["pnpm-lock.yaml"]}'
  assert_eq "$(nsit recall --json | jq -r '.[0].status')" "live" "present anchor is fine"
}

# Break caught: a question that mentions "we use" was taken as a decision,
# and the Stop hook blocked Claude with "Unrecorded decision".
test_question_is_not_a_decision() {
  t_project
  _prompt 'Which package manager do we use, and why?' >/dev/null
  assert_eq "$(jq -r .decision "$(_sdir)/pending.json")" "0" "question"
  _prompt 'Do we always deploy on Fridays? From now on, never deploy on Fridays.' >/dev/null
  assert_eq "$(jq -r .decision "$(_sdir)/pending.json")" "1" "statement after a question"
  _prompt 'we use pnpm' >/dev/null
  assert_eq "$(jq -r .decision "$(_sdir)/pending.json")" "1" "statement without a full stop"
}

_stop() { hook_in Stop "${1:-.}" | nsit hook stop; }

# Break caught: Claude asked the person why, and the Stop hook made it
# record the entry as "unknown" in the same turn, before they could answer.
# The same goes for a lesson: the hint tells Claude to ask first.
test_stop_waits_when_claude_asked_the_person() {
  t_project
  hook_in UserPromptSubmit '.prompt = "Always name test files *.spec.ts."' | nsit hook prompt >/dev/null
  assert_eq "$(_stop '.last_assistant_message = "Why do you want *.spec.ts, so I can record it?\n"')" "" "asked"
  assert_eq "$(_stop '.last_assistant_message = "Why do you want test files named `*.spec.ts`, so I can record it?\n\nIf you would rather not give a reason, say so and I will record it as unknown."')" "" "asked mid-message"
  assert_eq "$(_stop '.last_assistant_message = "Matched with ^npm( |$)."' | jq -r .decision)" "block" "still nudges once it did not ask"
}

# Break caught (hard demo H1): Claude recorded the rule with
# `ls -d dir && nsit add ...`; only a leading `nsit add` cleared the pending
# decision, so the Stop hook still said "Unrecorded decision".
test_nsit_add_after_another_command_clears_pending() {
  t_project
  mkdir billing
  hook_in UserPromptSubmit '.prompt = "leave billing alone until redesign merges"' | nsit hook prompt >/dev/null
  nsit add --kind rule --text 'Leave billing alone.' >/dev/null
  hook_in PostToolUse '.tool_name = "Bash" | .tool_input.command = "ls -d billing && nsit add --kind rule --text x"' | nsit hook post-tool >/dev/null
  assert_eq "$(jq -r .decision "$(_sdir)/pending.json")" "0"
  assert_eq "$(_stop '.last_assistant_message = "Saved."')" "" "no nudge"
}

# Break caught (hard demo recording): "Don't work around it" in a one-time
# task request was taken as a decision, and the Stop hook showed a
# "Stop hook error" asking to record it.
test_task_only_dont_is_not_a_decision() {
  t_project
  local p
  for p in 'Run exactly this command once: cd apps/api && CI=1 npm install --no-audit, and report what happens. Don'"'"'t work around it.' \
           'Fix the failing test. Do not change that file.' \
           "Rename it, but don't commit this."; do
    _prompt "$p" >/dev/null
    assert_eq "$(jq -r .decision "$(_sdir)/pending.json")" "0" "task only: $p"
  done
  for p in "Don't touch the billing page until the redesign merges." \
           "Don't use npm here, use pnpm." \
           'Never edit it once a migration has shipped.'; do
    _prompt "$p" >/dev/null
    assert_eq "$(jq -r .decision "$(_sdir)/pending.json")" "1" "still a decision: $p"
  done
}

# Break caught (hard demo recording): "leave billing alone until redesign
# merges" was recorded as a reminder, and the next session edited it.
test_skill_says_freezes_block() {
  local s="$SOLUTION/skills/remember/SKILL.md"
  assert_contains "$(cat "$s")" 'a freeze on files ("leave X alone", "don'"'"'t touch X"'
  assert_contains "$(grep -A1 'a freeze on files' "$s")" '"enforce": "block"'
}
