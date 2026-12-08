# Tests for the plugin's skills and commands (Task 11).

# Break caught: a dead link leaves Claude without the field guide.
test_skill_references_resolve() {
  local f ref n=0
  for f in "$SOLUTION"/skills/*/SKILL.md; do
    [ -f "$f" ] || _t_fail "no skills found"
    for ref in $(grep -oE 'references/[A-Za-z0-9_.-]+\.md' "$f" | sort -u); do
      n=$((n + 1))
      assert_file "$(dirname "$f")/$ref"
    done
  done
  [ "$n" -gt 0 ] || _t_fail "no references/ links found in any SKILL.md"
}

# Break caught: bad frontmatter means a skill or command silently doesn't load.
test_plugin_validates() {
  if ! command -v claude >/dev/null 2>&1; then echo "SKIP: claude not installed" >&2; return 0; fi
  local out
  out="$(claude plugin validate "$SOLUTION" 2>&1)" || _t_fail "validate failed: $out"
  assert_not_contains "$out" "rror" "no errors"
}

# Break caught: the skill teaches Claude an nsit add command that nsit
# rejects, or a secret in an example gets stored.
test_skill_examples_are_valid_add_commands() {
  t_project
  local ex="$SOLUTION/skills/remember/references/examples.md" n=0 block rc
  assert_file "$ex"
  mkdir -p src/pages/billing && touch vitest.config.ts # the examples' anchors
  while IFS= read -r -d $'\x1e' block; do
    case "$block" in "nsit add "*) ;; *) continue ;; esac
    n=$((n + 1))
    rc=0
    ( PATH="$SOLUTION/bin:$PATH"; eval "$block" ) </dev/null >/dev/null 2>&1 || rc=$?
    [ "$rc" = 0 ] || _t_fail "example $n: exited $rc: $block"
  done < <(awk '/^```bash$/{on=1; next} /^```$/{if (on) printf "\x1e"; on=0; next} on' "$ex")
  [ "$n" -ge 6 ] || _t_fail "expected at least 6 nsit add examples, found $n"
  nsit audit >/dev/null || _t_fail "audit found a secret after adding the examples"
}
