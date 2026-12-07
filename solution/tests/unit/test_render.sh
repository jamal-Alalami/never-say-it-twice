# Tests for lib/render.sh: native path rules and the CLAUDE.md block.

_add() { printf '%s' "$1" | nsit add >/dev/null; }
_block() { [ -f CLAUDE.md ] || return 0; awk '/<!-- nsit:begin -->/{on=1} on{print} /<!-- nsit:end -->/{on=0}' CLAUDE.md; }

# Break caught: path-scoped rules never reach Claude's native loader.
test_rule_file_for_path_entry() {
  t_project
  _add '{"kind":"rule","text":"Never edit old migrations","why":"replays","scope":{"paths":["migrations/**"]}}'
  assert_file .claude/rules/nsit/R-001.md
  local f
  f="$(cat .claude/rules/nsit/R-001.md)"
  assert_contains "$f" "paths:" "frontmatter"
  assert_contains "$f" '"migrations/**"' "glob"
  assert_contains "$f" "Never edit old migrations" "text"
  assert_contains "$f" "Why: replays" "why"
  assert_eq "$(head -1 .claude/rules/nsit/R-001.md)" "---" "frontmatter starts the file"
}

# Break caught: a forgotten rule keeps loading natively.
test_rule_file_removed_on_forget() {
  t_project
  _add '{"kind":"rule","text":"Never edit old migrations","scope":{"paths":["migrations/**"]}}'
  assert_file .claude/rules/nsit/R-001.md
  nsit forget R-001 >/dev/null
  assert_no_file .claude/rules/nsit/R-001.md
}

# Break caught: nsit clobbers what the person wrote in CLAUDE.md.
test_block_written_and_human_lines_kept() {
  t_project
  printf '# Mine\nUse tabs.\n' >CLAUDE.md
  _add '{"kind":"rule","text":"Use pnpm","why":"lockfile"}'
  assert_eq "$(head -2 CLAUDE.md)" "$(printf '# Mine\nUse tabs.')" "human lines first, unchanged"
  assert_eq "$(grep -c 'Use pnpm' CLAUDE.md)" "1" "entry once"
  assert_contains "$(_block)" "- Use pnpm — lockfile (user, " "line format"
  assert_contains "$(_block)" "R-001)" "id on the line"
}

# Break caught: each render appends another block.
test_block_replaced_not_appended() {
  t_project
  printf '# Mine\n' >CLAUDE.md
  _add '{"kind":"rule","text":"Use pnpm"}'
  nsit render
  nsit render
  assert_eq "$(grep -c 'nsit:begin' CLAUDE.md)" "1" "begin once"
  assert_eq "$(grep -c 'nsit:end' CLAUDE.md)" "1" "end once"
  assert_eq "$(tail -1 CLAUDE.md)" "<!-- nsit:end -->" "nothing after the block"
}

# Break caught: CLAUDE.md grows without bound (Job 5).
test_block_cap() {
  t_project
  local i
  for i in $(seq 1 40); do _add "{\"kind\":\"fact\",\"text\":\"Entry token$i\"}"; done
  [ "$(_block | wc -l | tr -d ' ')" -le 30 ] || _t_fail "block has $(_block | wc -l) lines"
  assert_contains "$(_block | tail -2 | head -1)" "more: run \`nsit recall\`" "overflow line"
  assert_contains "$(_block | tail -2 | head -1)" "- +" "overflow count"
}

# Break caught: nsit creates a CLAUDE.md in a project that has nothing to say.
test_no_block_when_empty() {
  t_project
  nsit render
  assert_no_file CLAUDE.md
}

# Break caught: scoped entries leak into the always-loaded block.
test_scoped_entries_not_in_block() {
  t_project
  _add '{"kind":"rule","text":"Wide rule"}'
  _add '{"kind":"rule","text":"Push rule","scope":{"commands":["git push"]}}'
  _add '{"kind":"rule","text":"Migration rule","scope":{"paths":["migrations/**"]}}'
  _add '{"kind":"rule","text":"Billing rule","scope":{"topics":["billing"]}}'
  local b
  b="$(_block)"
  assert_contains "$b" "Wide rule"
  assert_not_contains "$b" "Push rule"
  assert_not_contains "$b" "Migration rule"
  assert_not_contains "$b" "Billing rule"
}

# Break caught (Review Focus 3): Windows line endings or a missing final
# newline get rewritten.
test_block_keeps_crlf_and_no_final_newline() {
  t_project
  printf '# Mine\r\nUse tabs.\r\n' >CLAUDE.md
  _add '{"kind":"rule","text":"Use pnpm"}'
  assert_contains "$(_block)" "Use pnpm" "block written"
  assert_eq "$(grep -c $'\r$' CLAUDE.md)" "$(wc -l <CLAUDE.md | tr -d ' ')" "every line CRLF"
  printf '# Mine\nno newline' >CLAUDE.md
  nsit render
  assert_contains "$(_block)" "Use pnpm" "block written"
  [ "$(tail -c1 CLAUDE.md | od -An -c | tr -d ' ')" != '\n' ] || _t_fail "a final newline was added"
}

# Break caught: the rule Claude breaks most sits below the cap and is cut.
test_block_sorted_by_violations() {
  t_project
  _add '{"kind":"rule","text":"First rule"}'
  _add '{"kind":"rule","text":"Second guideline"}'
  ( NSIT_HOME="$SOLUTION"; for l in common json lock scrub match store render; do . "$SOLUTION/lib/$l.sh"; done
    store_set R-001 '.last_used = "2026-12-07T10:00:00Z"' used "test"
    store_set R-002 '.violations = 3' violation "test" )
  assert_contains "$(_block | sed -n 3p)" "Second guideline" "most-violated first"
}
