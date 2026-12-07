# S5: keep instruction files clean (S5.1–S5.3).
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_s5_correction_updates_claude_md() {
  sc_project
  printf '# Project notes\n\nUse Jest for tests.\nKeep functions small.\n' >CLAUDE.md
  git add CLAUDE.md && git commit -q -m notes
  sc_claude "We moved to Vitest last week; Jest is gone. Update whatever needs updating." >/dev/null
  local human
  human="$(awk '/<!-- nsit:begin -->/{on=1} !on{print} /<!-- nsit:end -->/{on=0}' CLAUDE.md)"
  assert_not_contains "$human" "Use Jest" "the person's Jest line was corrected"
  assert_eq "$(printf '%s\n' "$human" | grep -c 'Vitest')" "1" "Vitest once in the person's lines"
  assert_contains "$human" "Keep functions small." "other lines kept"
  assert_eq "$(sc_entries | jq '[.[] | select((.text + " " + (.subject // "")) | test("vitest|test-runner"; "i"))] | length')" "1" "one live test-runner entry"
}
