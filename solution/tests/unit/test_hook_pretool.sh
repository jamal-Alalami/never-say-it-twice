# Tests for matching and the pre-tool hook (Jobs 3 and 6).

_add() { printf '%s' "$1" | nsit add >/dev/null; }
_bash() { hook_in PreToolUse | jq --arg c "$1" '.tool_name = "Bash" | .tool_input.command = $c' | nsit hook pre-tool; }
_edit() { hook_in PreToolUse | jq --arg f "$1" '.tool_name = "Edit" | .tool_input = {file_path: $f, old_string: "a", new_string: "b"}' | nsit hook pre-tool; }
_decision() { jq -r '.hookSpecificOutput.permissionDecision // empty'; }
_reason() { jq -r '.hookSpecificOutput.permissionDecisionReason // empty'; }
_ctx() { jq -r '.hookSpecificOutput.additionalContext // empty'; }
_npm_rule() { _add "{\"kind\":\"rule\",\"text\":\"Use pnpm, never npm.\",\"why\":\"npm breaks the workspace lockfile\",\"check\":{\"tools\":[\"Bash\"],\"pattern\":\"^npm( |\$)\",\"alternative\":\"pnpm\"},\"enforce\":\"$1\"${2:-}}"; }
_viol() { jq -r '.[] | select(.id == "R-001") | .violations' "$(nsit_index_path)"; }
nsit_index_path() { ( NSIT_HOME="$SOLUTION"; for l in common json lock scrub match store render; do . "$SOLUTION/lib/$l.sh"; done; store_index ); }

# Break caught (Review Focus 1): prefixes and pipes hide the real command.
test_cmd_segments() {
  . "$SOLUTION/lib/match.sh"
  assert_eq "$(cmd_segments 'FOO=1 npm i && cd api && npm test | tee x')" "$(printf 'npm i\nnpm test\ntee x')"
  assert_eq "$(cmd_segments 'echo "a && b"; ls')" "$(printf 'echo "a && b"\nls')" "quoted && is not a split"
}

test_check_matches_compound_segments() {
  t_project
  _npm_rule block
  assert_eq "$(_bash 'cd api && npm test' | _decision)" "deny" "compound denied"
  assert_eq "$(_bash 'pnpm test')" "" "pnpm untouched"
}

# Break caught: block_after blocks too early, never, or loses the count.
test_block_after_threshold() {
  t_project
  _npm_rule block_after ',"block_after":2'
  local o
  o="$(_bash 'npm test')"; assert_eq "$(printf '%s' "$o" | _decision)" "" "1st not denied"
  assert_contains "$(printf '%s' "$o" | _ctx)" "Use pnpm, never npm." "1st reminded"
  o="$(_bash 'npm test')"; assert_eq "$(printf '%s' "$o" | _decision)" "" "2nd not denied"
  assert_eq "$(_bash 'npm test' | _decision)" "deny" "3rd denied"
  assert_eq "$(_viol)" "3" "violations"
}

# Break caught: the deny gives Claude nothing to act on, or tells it how to
# unblock itself.
test_deny_reason_contents() {
  t_project
  _npm_rule block
  local r
  r="$(_bash 'npm i' | _reason)"
  assert_contains "$r" "Blocked by project rule R-001: "
  assert_contains "$r" "Why: npm breaks the workspace lockfile"
  assert_contains "$r" "Use instead: pnpm"
  assert_contains "$r" '"allow R-001"'
  assert_not_contains "$r" "nsit allow"
}

# Break caught: the person's "allow" doesn't work, or works forever.
test_allow_once() {
  t_project
  _npm_rule block
  hook_in UserPromptSubmit '.prompt = "ok, allow R-001 this once"' | nsit hook prompt >/dev/null
  assert_eq "$(_bash 'npm i' | _decision)" "" "allowed once"
  assert_eq "$(_bash 'npm i' | _decision)" "deny" "denied again"
  assert_contains "$(nsit history R-001)" "allow"
}

# Break caught (S6.6): Claude lifts its own block, so Job 6 means nothing.
test_claude_cannot_self_allow() {
  t_project
  _npm_rule block
  assert_exit 5 nsit allow R-001 --once
  assert_eq "$(find "$(dirname "$(nsit_index_path)")" -name allow.txt | wc -l | tr -d ' ')" "0" "no token"
  assert_eq "$(_bash 'nsit allow R-001 --once' | _decision)" "deny" "denied as a command"
  assert_eq "$(_bash 'cd x && /opt/p/bin/nsit allow R-001' | _decision)" "deny" "denied by path, in a compound"
}

# Break caught: command-scoped memory floods context on every call.
test_recall_shown_once() {
  t_project
  _add '{"kind":"fact","text":"Deploys go through make deploy","scope":{"commands":["^make deploy"]}}'
  assert_contains "$(_bash 'make deploy' | _ctx)" "Deploys go through make deploy" "first time"
  assert_eq "$(_bash 'make deploy')" "" "second time silent"
  assert_eq "$(_bash 'make test')" "" "other command silent"
}

test_file_check_glob() {
  t_project
  _add '{"kind":"rule","text":"Leave billing alone","check":{"tools":["Edit","Write"],"paths":["src/pages/billing/**"]},"enforce":"block"}'
  assert_eq "$(_edit "$T_ROOT/src/pages/billing/a.tsx" | _decision)" "deny"
  assert_eq "$(_edit "$T_ROOT/src/pages/home/a.tsx")" ""
}

test_retired_or_stale_never_blocks() {
  t_project
  _npm_rule block
  env -u NSIT_SESSION -u CLAUDECODE "$SOLUTION/bin/nsit" forget R-001 >/dev/null  # the person, in their terminal
  assert_eq "$(_bash 'npm i')" ""
}

# Break caught: Claude hand-edits the store and skips scrubbing.
test_store_guard() {
  t_project
  _add '{"kind":"rule","text":"Use pnpm"}'
  local o
  o="$(_edit "$T_ROOT/.claude/nsit/memory/x.md")"
  assert_eq "$(printf '%s' "$o" | _decision)" "deny" "denied (final review C1)"
  assert_contains "$(printf '%s' "$o" | _reason)" "written only by nsit"
}

# Break caught (Review Focus 5).
test_paths_outside_project_and_spaces() {
  t_project
  _add '{"kind":"rule","text":"Leave billing alone","check":{"tools":["Edit","Write"],"paths":["src/pages/billing/**"]},"enforce":"block"}'
  local rc=0 o
  o="$(_edit /tmp/other/x.ts)" || rc=$?
  assert_eq "$rc$o" "0"
  assert_eq "$(_edit "$T_ROOT/src/pages/billing/my file.tsx" | _decision)" "deny"
}

# Break caught (Review Focus 4): parallel tool calls lose counts or corrupt
# the entry file.
test_parallel_violations_no_lost_update() {
  t_project
  _npm_rule remind
  local i
  for i in 1 2 3 4 5; do _bash 'npm test' >/dev/null & done
  wait
  assert_eq "$(_viol)" "5"
  ( . "$SOLUTION/lib/json.sh"; fm_read .claude/nsit/memory/R-001-*.md | jq -e .id >/dev/null ) || _t_fail "frontmatter broken"
}

# Break caught: every tool call gets noticeably slower.
test_pretool_latency() {
  t_project
  local i
  mkdir -p .claude/nsit/memory
  ( . "$SOLUTION/lib/json.sh"
    for i in $(seq 1 300); do n=$(printf %03d "$i")
      fm_write ".claude/nsit/memory/F-$n-x.md" "{\"id\":\"F-$n\",\"kind\":\"fact\",\"status\":\"live\",\"why\":\"w\",\"said_by\":\"user\",\"at\":\"2026-12-07T00:00:00Z\",\"scope\":{\"commands\":[\"^tool$i( |\$)\"]},\"expires\":{\"kind\":\"manual\"}}" "Fact $i"
    done )
  local input times
  input="$(hook_in PreToolUse '.tool_input.command = "ls -la"')"
  printf '%s' "$input" | nsit hook pre-tool >/dev/null
  IN="$input"; export IN
  times="$(for i in $(seq 1 20); do
    perl -MTime::HiRes=time -e '$s = time; open(P, "|-", @ARGV) or die; print P $ENV{IN}; close P; printf "%d\n", (time - $s) * 1000' \
      "$SOLUTION/bin/nsit" hook pre-tool
  done | sort -n)"
  local median
  median="$(printf '%s\n' "$times" | sed -n 10p)"
  [ "$median" -lt 150 ] || _t_fail "median pre-tool latency ${median} ms (all: $(echo $times))"
}

# Break caught (hard demo recording, take 2): a freeze on billing/ checked
# only Edit/Write/MultiEdit, so Claude renamed a plan with `sed -i` through
# Bash and the frozen file changed with no block at all.
test_freeze_blocks_bash_writes_into_frozen_paths() {
  t_project
  mkdir -p web/billing && echo x >web/billing/index.tsx
  _add '{"kind":"rule","text":"Leave web/billing alone.","why":"redesign","check":{"tools":["Edit","Write","MultiEdit"],"paths":["web/billing/**"]},"enforce":"block"}'
  local c
  for c in "sed -i '' 's/pro/team/' web/billing/index.tsx" \
           "cd web && sed -i 's/a/b/' ./billing/index.tsx" \
           "echo x > web/billing/index.tsx" \
           "printf x >> $PWD/web/billing/index.tsx" \
           "tee web/billing/new.tsx </dev/null" \
           "mv web/billing/index.tsx web/old.tsx" \
           "rm -f web/billing/index.tsx" \
           "cp /tmp/x web/billing/index.tsx" \
           "perl -pi -e 's/a/b/' web/billing/index.tsx" \
           "git checkout -- web/billing/index.tsx"; do
    assert_eq "$(_bash "$c" | _decision)" "deny" "write denied: $c"
  done
  assert_contains "$(_bash 'sed -i "" s/a/b/ web/billing/index.tsx' | _reason)" "Blocked by project rule R-001: Leave web/billing alone."
  for c in "cat web/billing/index.tsx" "grep -rn pro web/billing" "sed -n 1p web/billing/index.tsx" \
           "cp web/billing/index.tsx /tmp/copy.tsx" "sed -i 's/a/b/' web/other.tsx" "git diff web/billing"; do
    assert_eq "$(_bash "$c" | _decision)" "" "read allowed: $c"
  done
}
