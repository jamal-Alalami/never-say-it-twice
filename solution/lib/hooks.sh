# Hook handlers. Each reads the hook's JSON on stdin and prints the hook's
# JSON output, or nothing. They are only ever run through nsit_hook_guard.

# _ctx_out EVENT TEXT : the additionalContext output for EVENT.
_ctx_out() {
  jq -nc --arg e "$1" --arg c "$2" '{hookSpecificOutput: {hookEventName: $e, additionalContext: $c}}'
}

hook_session_start() {
  local in sid src d store check budget ctx
  in="$(cat)"
  sid="$(printf '%s' "$in" | jq -r '.session_id // empty')"
  src="$(printf '%s' "$in" | jq -r '.source // "startup"')"
  [ -n "$sid" ] && export NSIT_SESSION="$sid"
  if [ -n "${CLAUDE_ENV_FILE:-}" ]; then
    printf 'export NSIT_PROJECT=%q NSIT_SESSION=%q NSIT_DATA=%q\n' \
      "$(nsit_root)" "${sid:-}" "$(nsit_data_base)" >>"$CLAUDE_ENV_FILE"
  fi
  d="$(nsit_data)/sessions"
  if [ -n "$sid" ]; then
    mkdir -p "$(nsit_session_dir "$sid")"
    find "$d" -mindepth 1 -maxdepth 1 -type d -mtime +7 -exec rm -rf {} + 2>/dev/null
  fi
  store="$(nsit_store)"
  [ -d "$store/memory" ] || return 0
  check="$(check_all)"
  budget="$(nsit_config session_budget)"
  ctx="$(store_list | jq -r --argjson c "$check" --arg sid "$sid" --arg src "$src" --argjson budget "$budget" '
    def one: split("\n") | join(" ");
    ([.[] | select(.status == "live")] | length) as $n
    | ["nsit project memory: \($n) live entries."]
      + [$c.retired[] | "Retired: \(.id) \"\(.text | one)\" (condition met)."]
      + [$c.stale[] | "Stale: \(.id) refers to \(.missing | join(", ")), which no longer exists; propose an update or nsit forget."]
      + (if $src == "compact" and $sid != "" then
           [.[] | select(.status == "live" and .session == $sid) | "Recorded this session: \(.id) \(.text | one)"]
         else [] end)
    | . as $lines
    | reduce range(0; length) as $i ({out: [], len: 0, cut: 0};
        ($lines[$i] | length + 1) as $l
        | if .cut == 0 and .len + $l <= $budget - 40 then .out += [$lines[$i]] | .len += $l
          else .cut += 1 end)
    | .out + (if .cut > 0 then ["…and \(.cut) more: run nsit tidy."] else [] end)
    | join("\n")')"
  _ctx_out SessionStart "$ctx"
}
