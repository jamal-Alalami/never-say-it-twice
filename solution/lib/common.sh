# nsit common helpers: where things live, time, config, logging.
# Sourced by bin/nsit. Plain bash 3.2.

# The project root: set by our SessionStart env file, or by Claude Code for
# hooks, or found through git, or the current directory.
nsit_root() {
  if [ -n "${NSIT_PROJECT:-}" ]; then
    printf '%s\n' "$NSIT_PROJECT"
  elif [ -n "${CLAUDE_PROJECT_DIR:-}" ]; then
    printf '%s\n' "$CLAUDE_PROJECT_DIR"
  elif git rev-parse --show-toplevel 2>/dev/null; then
    :
  else
    pwd -P
  fi
}

# The committed store, inside the project.
nsit_store() { printf '%s/.claude/nsit\n' "$(nsit_root)"; }

_nsit_hash() {
  if command -v shasum >/dev/null 2>&1; then
    printf '%s' "$1" | shasum | cut -c1-16
  else
    printf '%s' "$1" | sha1sum | cut -c1-16
  fi
}

# Per-machine state, outside the project: <data>/projects/<hash of root>.
nsit_data_base() { printf '%s\n' "${NSIT_DATA:-${CLAUDE_PLUGIN_DATA:-$HOME/.claude/plugins/data/nsit}}"; }
nsit_data() {
  local r
  r="$(nsit_root)"
  # Cached per root for the life of the process (hooks call this often).
  if [ "${_NSIT_DATA_ROOT:-}" = "$r|$(nsit_data_base)" ] && [ -n "${_NSIT_DATA_DIR:-}" ]; then
    printf '%s\n' "$_NSIT_DATA_DIR"; return
  fi
  printf '%s/projects/%s\n' "$(nsit_data_base)" "$(_nsit_hash "$r")"
}
nsit_session_dir() { printf '%s/sessions/%s\n' "$(nsit_data)" "$1"; }

nsit_now() { date -u +%Y-%m-%dT%H:%M:%SZ; }

# nsit_config KEY : the value from .claude/nsit/config.json, else the default.
nsit_config() {
  local key="$1" file def
  file="$(nsit_store)/config.json"
  case "$key" in
    enabled) def=true ;;
    block_after) def=2 ;;
    session_budget) def=1500 ;;
    inject_budget) def=600 ;;
    block_lines) def=30 ;;
    *) def="" ;;
  esac
  if [ -f "$file" ] && command -v jq >/dev/null 2>&1; then
    # `has` rather than `//`, which would treat false as missing.
    jq -r --arg k "$key" --arg d "$def" 'if has($k) then .[$k] else $d end' "$file" 2>/dev/null && return 0
  fi
  printf '%s\n' "$def"
}

# nsit_hook_guard FN : runs a hook function with stdin, and always exits 0.
# Honours the kill switch (NSIT_DISABLE=1, or "enabled": false in config).
# A hook that fails prints nothing; its stderr goes, scrubbed, to the log.
nsit_hook_guard() {
  local fn="$1" input out rc log
  input="$(cat 2>/dev/null || true)"
  [ "${NSIT_DISABLE:-}" = 1 ] && exit 0
  type "$fn" >/dev/null 2>&1 || exit 0
  if ! command -v jq >/dev/null 2>&1; then
    [ "$fn" = hook_session_start ] && _nsit_no_jq
    exit 0
  fi
  if [ -z "${NSIT_PROJECT:-}${CLAUDE_PROJECT_DIR:-}" ]; then
    local cwd
    cwd="$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)"
    [ -n "$cwd" ] && [ -d "$cwd" ] && cd "$cwd" 2>/dev/null
  fi
  [ "$(nsit_config enabled)" = false ] && exit 0
  _NSIT_DATA_DIR="$(nsit_data)"; _NSIT_DATA_ROOT="$(nsit_root)|$(nsit_data_base)"
  export _NSIT_DATA_DIR _NSIT_DATA_ROOT
  log="$_NSIT_DATA_DIR/nsit.log"
  mkdir -p "$(nsit_data)" 2>/dev/null
  local sid before=0 note h base merged
  sid="$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null)"
  h="$(nsit_store)/history.jsonl"
  [ -f "$h" ] && before="$(wc -l <"$h" | tr -d ' ')"
  rc=0
  out="$(printf '%s' "$input" | "$fn" 2>"$log.err.$$")" || rc=$?
  [ "$rc" = 0 ] || out=""
  # Tell the person what nsit just did (saved, replaced, retired, blocked…)
  # with a systemMessage: additionalContext reaches only Claude. If this
  # fails, the hook's own output still goes out unchanged.
  note="$(nsit_notices "$sid" "$before" 2>>"$log.err.$$")" || note=""
  if [ -n "$note" ]; then
    base="$out"
    [ -n "$base" ] || base='{}'
    merged="$(printf '%s' "$base" | jq -c --arg m "$note" \
      '.systemMessage = (if .systemMessage then .systemMessage + "\n" + $m else $m end)' 2>>"$log.err.$$")" &&
      [ -n "$merged" ] && out="$merged"
  fi
  if [ -s "$log.err.$$" ] || [ "$rc" != 0 ]; then
    { printf '%s %s exit %s\n' "$(nsit_now)" "$fn" "$rc"; cat "$log.err.$$"; } | scrub_text >>"$log" 2>/dev/null
  fi
  rm -f "$log.err.$$"
  # NSIT_TRACE=FILE (tests only): keep a copy of every hook output, since
  # `claude -p` streams only the SessionStart hook's.
  [ -n "${NSIT_TRACE:-}" ] && [ -n "$out" ] && printf '%s\t%s\n' "$fn" "$out" >>"$NSIT_TRACE" 2>/dev/null
  [ -n "$out" ] && printf '%s\n' "$out"
  exit 0
}

# Without jq nsit can't work: say so to the person, at most once a day.
_nsit_no_jq() {
  local d mark
  d="$(nsit_data_base)"
  mark="$d/no-jq-$(date -u +%Y-%m-%d)"
  [ -e "$mark" ] && return 0
  mkdir -p "$d" 2>/dev/null && : >"$mark" 2>/dev/null
  printf '%s\n' '{"systemMessage":"nsit is off: install jq"}'
}
