# Tests for lib/common.sh: where nsit looks for things.

_load_common() { . "$SOLUTION/lib/common.sh"; }

# Break caught: hooks and Claude's Bash calls disagree about which project
# they are in, so entries are written to one store and read from another.
test_root_prefers_env() {
  _load_common
  t_project
  mkdir -p sub && cd sub
  assert_eq "$(NSIT_PROJECT=/x/proj nsit_root)" "/x/proj" "NSIT_PROJECT wins"
  assert_eq "$(unset NSIT_PROJECT; CLAUDE_PROJECT_DIR=/y/proj nsit_root)" "/y/proj" "then CLAUDE_PROJECT_DIR"
  assert_eq "$(unset NSIT_PROJECT CLAUDE_PROJECT_DIR; nsit_root)" "$T_ROOT" "then the git top level"
}

# Break caught: outside git, nsit_root is empty and the store lands in /.claude.
test_root_falls_back_to_pwd_without_git() {
  _load_common
  t_plain_dir
  assert_eq "$(unset NSIT_PROJECT CLAUDE_PROJECT_DIR; nsit_root)" "$T_ROOT"
}

# Break caught: two projects share session state because the data dir is
# not keyed by project.
test_data_dir_is_per_project() {
  _load_common
  t_plain_dir
  local a b
  a="$(NSIT_PROJECT=/p/one nsit_data)"
  b="$(NSIT_PROJECT=/p/two nsit_data)"
  assert_contains "$a" "$NSIT_DATA/projects/" "under the data dir"
  [ "$a" != "$b" ] || _t_fail "expected different data dirs, both were [$a]"
}

# Break caught: config.json is ignored, so block_after can't be tuned.
test_config_overrides_default() {
  _load_common
  t_project
  assert_eq "$(nsit_config block_after)" "2" "default"
  mkdir -p .claude/nsit
  printf '{"block_after": 5}\n' >.claude/nsit/config.json
  assert_eq "$(nsit_config block_after)" "5" "from config.json"
}

# Break caught: `"enabled": false` reads as the default true (jq's `//`
# treats false as missing), so the kill switch does nothing.
test_config_false_value() {
  _load_common
  t_project
  assert_eq "$(nsit_config enabled)" "true" "default"
  mkdir -p .claude/nsit
  printf '{"enabled": false}\n' >.claude/nsit/config.json
  assert_eq "$(nsit_config enabled)" "false"
}
