# Tests for lib/json.sh (entry files) and lib/lock.sh (one writer at a time).

_load() { . "$SOLUTION/lib/common.sh"; . "$SOLUTION/lib/json.sh"; . "$SOLUTION/lib/lock.sh"; }

# Break caught: metadata or body is lost or mangled on the way through an
# entry file (quotes, unicode, a "---" line inside the body).
test_fm_roundtrip() {
  _load
  t_plain_dir
  local body
  body="$(printf 'Line one "quoted" — 中文\n---\nlast line')"
  fm_write e.md '{"id":"R-001","why":"he said \"never\""}' "$body"
  assert_eq "$(fm_read e.md | jq -r .id)" "R-001" "id"
  assert_eq "$(fm_read e.md | jq -r .why)" 'he said "never"' "why"
  assert_eq "$(fm_body e.md)" "$body" "body"
}

# Break caught: the file on disk is not markdown with frontmatter that
# people and YAML tools can read.
test_fm_file_shape() {
  _load
  t_plain_dir
  fm_write e.md '{"id":"R-001"}' 'Body'
  assert_eq "$(head -1 e.md)" "---" "opening fence"
  assert_eq "$(tail -1 e.md)" "Body" "body last"
  assert_eq "$(grep -c '^---$' e.md)" "2" "two fences"
}

# Break caught: invalid JSON is written, leaving an entry nothing can parse.
test_fm_write_rejects_invalid_json() {
  _load
  t_plain_dir
  assert_exit 2 fm_write e.md '{not json' 'Body'
  assert_no_file e.md
}

# Break caught: two writers interleave, so violation counts are lost.
test_lock_serialises() {
  _load
  t_project
  ( with_lock sh -c 'echo start-A >>log; sleep 0.4; echo end-A >>log' ) &
  sleep 0.1
  ( with_lock sh -c 'echo start-B >>log; sleep 0.1; echo end-B >>log' ) &
  wait
  assert_eq "$(tr '\n' ' ' <log)" "start-A end-A start-B end-B "
}

# Break caught: the lock is never released, so every later write times out.
test_lock_released_and_exit_code_kept() {
  _load
  t_project
  assert_exit 3 with_lock sh -c 'exit 3'
  assert_exit 0 with_lock true
  assert_no_file "$(nsit_store)/.lock"
}

# Break caught: a lock left by a crashed process blocks writes forever.
test_lock_times_out_with_75() {
  _load
  t_project
  mkdir -p "$(nsit_store)/.lock"
  NSIT_LOCK_WAIT=3 assert_exit 75 with_lock true
}
