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

# _hook_read : reads hook stdin into globals H_TOOL, H_SID, H_SUBJ, H_PROMPT
# with one jq (NUL-separated, so newlines in commands survive).
_hook_read() {
  local in
  in="$(cat)"
  {
    IFS= read -r -d '' H_TOOL; IFS= read -r -d '' H_SID
    IFS= read -r -d '' H_SUBJ; IFS= read -r -d '' H_PROMPT
  } < <(printf '%s' "$in" | jq -j '(.tool_name // ""), "\u0000", (.session_id // ""), "\u0000",
      (.tool_input.command // .tool_input.file_path // ""), "\u0000", (.prompt // ""), "\u0000"')
}

# hook_pre_tool : scoped recall, enforcement and allow-once (§3.3).
hook_pre_tool() {
  local root sdir file=false rel segs idx res allowed="" shown="" ctx deny id now
  _hook_read
  root="$(nsit_root)"
  [ -d "$(nsit_store)/memory" ] || return 0
  sdir="$(nsit_session_dir "${H_SID:-none}")"
  case "$H_TOOL" in
    Edit | Write | MultiEdit | NotebookEdit)
      file=true
      rel="$H_SUBJ"
      case "$rel" in "$root"/*) rel="${rel#"$root"/}" ;; esac
      case "$rel" in
        .claude/nsit/* | .claude/rules/nsit/*)
          _ctx_out PreToolUse "Files under .claude/nsit are written by nsit; use nsit add/forget."
          return 0 ;;
      esac
      segs="" ;;
    Bash)
      rel="$H_SUBJ"
      segs="$(cmd_segments "$H_SUBJ")"
      if printf '%s\n' "$segs" | grep -qE '(^|/)nsit allow( |$)'; then
        jq -nc '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny",
          permissionDecisionReason: "Only the person can allow a blocked rule: ask them to say \"allow <ID>\"."}}'
        return 0
      fi ;;
    *) return 0 ;;
  esac
  [ -f "$sdir/allow.txt" ] && allowed="$(cat "$sdir/allow.txt")"
  [ -f "$sdir/shown.txt" ] && shown="$(cat "$sdir/shown.txt")"
  idx="$(store_index)"
  res="$(jq -c --arg tool "$H_TOOL" --arg subj "$rel" --arg segs "$segs" --argjson file "$file" \
    --arg allowed "$allowed" --arg shown "$shown" --argjson block_after "$(nsit_config block_after)" \
    "$_NSIT_MATCH_JQ" "$idx")" || return 1
  [ "$(printf '%s' "$res" | jq -r '.touched | length')" = 0 ] && return 0

  # Record the hits: violations for checks, last_used for everything.
  now="$(nsit_now)"
  export NSIT_BATCH=1
  for id in $(printf '%s' "$res" | jq -r '.hit_ids[]'); do
    store_set "$id" ".violations = ((.violations // 0) + 1) | .last_used = \"$now\"" violation "$(printf '%s' "$H_SUBJ" | head -1 | cut -c1-120)"
  done
  for id in $(printf '%s' "$res" | jq -r '.touched - .hit_ids | .[]'); do
    store_set "$id" ".last_used = \"$now\"" ""
  done

  deny="$(printf '%s' "$res" | jq -r '[.deny[] | "Blocked by project rule \(.id) (\(.said_by), \(.at[0:10])): \(.text | split("\n") | join(" ")) Why: \(.why)."
      + (if .check.alternative then " Use instead: \(.check.alternative)." else "" end)
      + " If this case is an exception, ask the person; they can reply \"allow \(.id)\" to let one call through."] | join(" ")')"
  if [ -n "$deny" ]; then
    for id in $(printf '%s' "$res" | jq -r '.deny[].id'); do history_append deny "$id" ""; done
    jq -nc --arg r "$deny" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
    return 0
  fi
  # Allowed once: consume each token used.
  for id in $(printf '%s' "$res" | jq -r '.allowed[].id'); do
    grep -vx "$id" "$sdir/allow.txt" >"$sdir/allow.txt.$$" || true
    mv "$sdir/allow.txt.$$" "$sdir/allow.txt"
    history_append allow "$id" "allowed once by the person"
  done
  mkdir -p "$sdir"
  printf '%s' "$res" | jq -r '.recall[].id' >>"$sdir/shown.txt"
  ctx="$(printf '%s' "$res" | jq -r --argjson b "$(nsit_config inject_budget)" '
    def one: .text | split("\n") | join(" ");
    ([.allowed[] | "Allowed once by the person: \(.id) \(one)."]
     + [.remind[] | "Project rule \(.id): \(one) Why: \(.why)."
        + (if .check.alternative then " Use instead: \(.check.alternative)." else "" end)]
     + [.recall[] | "Project memory \(.id): \(one) Why: \(.why)."]) | join("\n")
    | if length > $b then .[0:($b - 1)] + "…" else . end')"
  [ -n "$ctx" ] && _ctx_out PreToolUse "$ctx"
  return 0
}

# hook_prompt : the person's own words (pasted content stripped first).
#  - topic recall: live entries whose scope.topics appear as whole words;
#  - decision hint: sets pending.decision for the Stop safety net;
#  - "allow R-012": a one-call allow token, the only way a block is lifted.
hook_prompt() {
  local sdir store=0 res id ctx shown="" lesson=0 idx=/dev/null
  _hook_read
  sdir="$(nsit_session_dir "${H_SID:-none}")"
  mkdir -p "$sdir"
  [ -f "$sdir/pending.json" ] && lesson="$(jq -r '.lesson // 0' "$sdir/pending.json" 2>/dev/null || echo 0)"
  [ -f "$sdir/shown.txt" ] && shown="$(cat "$sdir/shown.txt")"
  [ -d "$(nsit_store)/memory" ] && { store=1; idx="$(store_index)"; }
  res="$(printf '%s' "$H_PROMPT" | jq -R -s -c --arg shown "$shown" --slurpfile idx "$idx" '
    def esc: gsub("(?<c>[.*+?^${}()|\\[\\]\\\\/])"; "\\\(.c)");
    gsub("<pasted_content[^>]*>[\\s\\S]*?</pasted_content>"; "") as $p
    | ($shown | split("\n")) as $sh
    | {decision: ($p | test("\\b(from now on|always|never|don'"'"'?t|do not|we decided|let'"'"'?s use|we use|stop using|until|because|leave .{1,40} alone|instead of|prefer)\\b"; "i")),
       allow: [$p | scan("(?i)\\ballow ([DRLF]-[0-9]{3})\\b")[0] | ascii_upcase] | unique,
       topics: [($idx[0] // [])[] | select(.status == "live" and ((.scope.topics // []) | length > 0))
                | select(.id | IN($sh[]) | not)
                | select(any(.scope.topics[]; . as $k | $p | test("\\b" + ($k | esc) + "\\b"; "i")))]}')" || return 1
  jq -nc --argjson d "$(printf '%s' "$res" | jq '.decision | if . then 1 else 0 end')" --argjson l "$lesson" \
    '{decision: $d, lesson: $l, nudged: 0}' >"$sdir/pending.json"
  ctx=""
  if [ "$store" = 1 ]; then
    for id in $(printf '%s' "$res" | jq -r '.allow[]'); do
      _store_file "$id" >/dev/null || continue
      printf '%s\n' "$id" >>"$sdir/allow.txt"
      history_append allow-granted "$id" "the person said allow $id"
      ctx="${ctx}Allowed once by the person: $id."$'\n'
    done
    printf '%s' "$res" | jq -r '.topics[].id' >>"$sdir/shown.txt"
    export NSIT_BATCH=1
    for id in $(printf '%s' "$res" | jq -r '.topics[].id'); do store_set "$id" ".last_used = \"$(nsit_now)\"" ""; done
  fi
  ctx="$ctx$(printf '%s' "$res" | jq -r --argjson b "$(nsit_config inject_budget)" '
    [.topics[] | "Project memory \(.id): \(.text | split("\n") | join(" ")) Why: \(.why)."]
    + (if .decision then ["This message may state a project decision; the remember skill records decisions with who, when and why."] else [] end)
    | join("\n") | if length > $b then .[0:($b - 1)] + "…" else . end')"
  ctx="${ctx%$'\n'}"
  [ -n "$ctx" ] && _ctx_out UserPromptSubmit "$ctx"
  return 0
}
