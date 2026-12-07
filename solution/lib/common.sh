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
nsit_data() { printf '%s/projects/%s\n' "$(nsit_data_base)" "$(_nsit_hash "$(nsit_root)")"; }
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
