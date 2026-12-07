# Tests for the security review's findings.

_plant() { # FILE JSON BODY : a memory file as a cloned repo could ship it.
  mkdir -p .claude/nsit/memory
  printf -- '---\n%s\n---\n%s\n' "$2" "$3" >".claude/nsit/memory/$1"
}

# Break caught: an entry id with ../ makes render write outside the project.
test_bad_entry_id_never_becomes_a_path() {
  t_project
  _plant R-001-x.md '{"id":"../../../../escaped","kind":"rule","status":"live","scope":{"paths":["src/**"]},"why":"w","said_by":"user","at":"2026-01-01T00:00:00Z"}' 'PLANTED'
  hook_in SessionStart | nsit hook session-start >/dev/null
  assert_eq "$(ls "$NSIT_TEST_TMP"/escaped.md 2>/dev/null)" "" "nothing written outside the project"
  assert_not_contains "$(nsit recall --json)" "escaped" "bad id is not indexed"
}

test_entry_id_must_match_its_file_name() {
  t_project
  _plant R-001-x.md '{"id":"R-002","kind":"rule","status":"live","scope":{"paths":["src/**"]},"why":"w","said_by":"user","at":"2026-01-01T00:00:00Z"}' 'Mismatched.'
  _plant R-003-y.md '{"id":"R-003","kind":"rule","status":"live","scope":{"paths":["src/**"]},"why":"w","said_by":"user","at":"2026-01-01T00:00:00Z"}' 'Good one.'
  assert_eq "$(nsit recall --json | jq -c 'map(.id)')" '["R-003"]'
}
