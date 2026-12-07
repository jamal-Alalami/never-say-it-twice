# Test helpers for nsit. Sourced by tests/run before each test file.
# Plain bash 3.2: no associative arrays, no mapfile.

SOLUTION="${SOLUTION:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export SOLUTION

# Assertions print "expected X, got Y" to stderr and exit 99, which the
# runner reports as FAIL (any other non-zero exit is an ERROR).
_t_fail() { printf '%s\n' "$*" >&2; exit 99; }

assert_eq() {
  [ "$1" = "$2" ] || _t_fail "expected [$2], got [$1]${3:+ ($3)}"
}

assert_contains() {
  case "$1" in *"$2"*) ;; *) _t_fail "expected to contain [$2], got [$1]${3:+ ($3)}" ;; esac
}

assert_not_contains() {
  case "$1" in *"$2"*) _t_fail "expected not to contain [$2], got [$1]${3:+ ($3)}" ;; esac
}

# assert_exit CODE CMD... : runs CMD (output discarded), checks its exit code.
assert_exit() {
  local want="$1" got=0 had_e=0
  shift
  # Not `if "$@"`: under set -e, bash 3.2 reports 1 for a failing function
  # in a condition. Turn errexit off around the call instead.
  case "$-" in *e*) had_e=1 ;; esac
  set +e
  "$@" >/dev/null 2>&1
  got=$?
  [ "$had_e" = 1 ] && set -e
  [ "$got" = "$want" ] || _t_fail "expected exit $want, got $got from: $*"
}

assert_file() { [ -e "$1" ] || _t_fail "expected file $1 to exist"; }
assert_no_file() { [ ! -e "$1" ] || _t_fail "expected file $1 not to exist"; }

# assert_hook_json OUT EVENT : OUT is empty, or one JSON object whose
# hookSpecificOutput (if any) names EVENT.
assert_hook_json() {
  local out="$1" event="$2"
  [ -z "$out" ] && return 0
  printf '%s' "$out" | jq -e -s 'length == 1 and (.[0] | type == "object")' >/dev/null 2>&1 ||
    _t_fail "expected one JSON object from $event hook, got [$out]"
  printf '%s' "$out" | jq -e --arg e "$event" \
    '(.hookSpecificOutput // null) as $h | ($h == null) or ($h.hookEventName == $e)' >/dev/null 2>&1 ||
    _t_fail "expected hookSpecificOutput.hookEventName [$event] in [$out]"
}

# Runs the plugin's CLI.
nsit() { "$SOLUTION/bin/nsit" "$@"; }

# hook_in EVENT [JQ_FILTER] : realistic hook stdin for EVENT, with cwd set to
# the current directory and the optional jq filter applied.
hook_in() {
  jq --arg cwd "$PWD" --arg sid "${NSIT_SESSION:-test-sid}" \
    ".cwd = \$cwd | .session_id = \$sid | ${2:-.}" "$SOLUTION/tests/fixtures/hooks/$1.json"
}

# t_project : make a temp git repo with one commit, export the nsit
# environment for it and cd into it. Sets T_ROOT.
t_project() {
  t_plain_dir
  git init -q .
  git config user.name "Test User"
  git config user.email "test@example.invalid"
  git config commit.gpgsign false
  printf 'test project\n' >README.md
  git add README.md
  git commit -q -m init
}

# t_plain_dir : the same as t_project, without git.
t_plain_dir() {
  T_ROOT="$(mktemp -d "$NSIT_TEST_TMP/proj.XXXXXX")"
  T_ROOT="$(cd "$T_ROOT" && pwd -P)"
  export NSIT_PROJECT="$T_ROOT" CLAUDE_PROJECT_DIR="$T_ROOT"
  export NSIT_DATA="$NSIT_TEST_TMP/data" CLAUDE_PLUGIN_DATA="$NSIT_TEST_TMP/data"
  export NSIT_SESSION="test-sid"
  cd "$T_ROOT" || exit 1
}
