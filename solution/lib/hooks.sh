# Hook handlers. Each reads the hook's JSON on stdin and prints the hook's
# JSON output, or nothing. They are only ever run through nsit_hook_guard.

# Shared jq definitions for the text hooks show Claude:
#   one      : text on one line;
#   fit($b)  : cut to $b characters;
#   check_lines($c) : the "Retired" and "Stale" lines for a check_all result.
_NSIT_TEXT_JQ='
  def one: split("\n") | join(" ");
  def fit($b): if length > $b then .[0:($b - 1)] + "…" else . end;
  def check_lines($c):
    [$c.retired[] | "Retired: \(.id) \"\(.text | one)\" (condition met)."]
    + [$c.stale[] | "Stale: \(.id) refers to \(.missing | join(", ")), which no longer exists; propose an update or nsit forget."];'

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
    # Prune week-old sessions, never this one (a resumed session keeps an
    # old folder mtime).
    find "$d" -mindepth 1 -maxdepth 1 -type d -mtime +7 ! -name "$sid" -exec rm -rf {} + 2>/dev/null
  fi
  store="$(nsit_store)"
  [ -d "$store/memory" ] || return 0
  check="$(check_all)"
  budget="$(nsit_config session_budget)"
  ctx="$(store_list | jq -r --argjson c "$check" --arg sid "$sid" --arg src "$src" --argjson budget "$budget" "$_NSIT_TEXT_JQ"'
    ([.[] | select(.status == "live")] | length) as $n
    | ["nsit project memory: \($n) live entries. Project-wide ones are in CLAUDE.md and scoped ones are shown when they apply, so ordinary work needs no lookup."]
      + check_lines($c)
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

# _pending_set SDIR JQ_EXPR : updates the session's pending.json
# {decision, lesson, nudged, fix} (the Stop hook's to-do list).
_pending_set() {
  local f="$1/pending.json" cur='{"decision":0,"lesson":0,"nudged":0}'
  mkdir -p "$1"
  [ -f "$f" ] && cur="$(cat "$f")"
  printf '%s' "$cur" | jq -c "$2" >"$f.$$" && mv "$f.$$" "$f"
}

# _hook_read : reads hook stdin into globals H_TOOL, H_SID, H_SUBJ, H_PROMPT,
# H_ERROR and H_STOP_ACTIVE
# with one jq (NUL-separated, so newlines in commands survive).
_hook_read() {
  local in
  in="$(cat)"
  {
    IFS= read -r -d '' H_TOOL; IFS= read -r -d '' H_SID
    IFS= read -r -d '' H_SUBJ; IFS= read -r -d '' H_PROMPT
    IFS= read -r -d '' H_ERROR; IFS= read -r -d '' H_STOP_ACTIVE
    IFS= read -r -d '' H_ASKED
  } < <(printf '%s' "$in" | jq -j '(.tool_name // ""), "\u0000", (.session_id // ""), "\u0000",
      (.tool_input.command // .tool_input.file_path // ""), "\u0000", (.prompt // ""), "\u0000",
      (.error // "" | tostring), "\u0000", (.stop_hook_active // false | tostring), "\u0000",
      (.last_assistant_message // "" | test("\\?[*_`)]*(\\s|$)") | tostring), "\u0000"')
}

_deny() {
  jq -nc --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
}

# _touches_nsit RAW SEGMENTS : true if a Bash call writes into nsit's
# store, rendered rules or session state, reads them other than through
# nsit or a read-only git command, or changes the variables nsit relies on.
# A guard rail against accidents and shortcuts, not a sandbox.
_NSIT_PROTECTED='(\.claude/+)?nsit/+(config\.json|memory|history\.jsonl|\.lock)|(\.claude/+)?rules/+nsit|\.claude/+nsit|(allow|retire)\.txt'
_touches_nsit() {
  local raw="$1" seg base
  # Setting, exporting or unsetting nsit's variables, or clearing the
  # environment, in any form. Merely mentioning a name is fine.
  printf '%s' "$raw" | grep -qE '(^|[^A-Za-z0-9_])(NSIT_[A-Z_]*|CLAUDECODE|CLAUDE_PLUGIN_DATA)=|(^|[;&|( 	])unset[ 	][^;&|]*(NSIT_|CLAUDECODE|CLAUDE_PLUGIN_DATA)|(^|[;&|( 	])env[ 	]+(-[A-Za-z]*[iu]|--ignore-environment|--unset|-([ 	]|$))' && return 0
  base="$(nsit_data_base)"
  printf '%s\n' "$2" | while IFS= read -r seg; do
    # A redirect into a protected path is a write, whatever the command.
    printf '%s' "$seg" | grep -qE ">[ 	]*[^ 	]*($_NSIT_PROTECTED)" && exit 3
    case "$seg" in *">"*"$base"*) exit 3 ;; esac
    case "$seg" in nsit | nsit\ * | git\ add* | git\ status* | git\ diff* | git\ log* | git\ show* | git\ commit*) continue ;; esac
    printf '%s' "$seg" | grep -qE "$_NSIT_PROTECTED" && exit 3
    case "$seg" in *"$base"*) exit 3 ;; esac
  done
  [ $? = 3 ]
}

# _norm_path PATH : PATH with "." and empty parts removed and ".." resolved.
_norm_path() {
  printf '%s' "$1" | awk -F/ '{
    n = 0
    for (i = 1; i <= NF; i++) {
      if ($i == "" || $i == ".") continue
      if ($i == "..") { if (n > 0) n--; continue }
      p[++n] = $i
    }
    out = ""
    for (i = 1; i <= n; i++) out = out "/" p[i]
    if (substr($0, 1, 1) != "/") out = substr(out, 2)
    printf "%s", out
  }'
}

# hook_pre_tool : scoped recall, enforcement and allow-once (§3.3).
hook_pre_tool() {
  local root sdir file=false rel segs idx res allowed="" shown="" ctx deny id now lost
  _hook_read
  root="$(nsit_root)"
  [ -d "$(nsit_store)/memory" ] || return 0
  sdir="$(nsit_session_dir "${H_SID:-none}")"
  case "$H_TOOL" in
    Edit | Write | MultiEdit | NotebookEdit)
      file=true
      rel="$(_norm_path "$H_SUBJ")"
      case "$rel" in "$root"/*) rel="${rel#"$root"/}" ;; esac
      case "$rel" in
        .claude/nsit/* | .claude/rules/nsit/* | "$(_norm_path "$(nsit_data_base)")"/*)
          _deny "nsit's files are written only by nsit. Use nsit add to record or replace an entry; to retire one, ask the person to say \"forget <ID>\"."
          return 0 ;;
      esac
      segs="" ;;
    Bash)
      rel="$H_SUBJ"
      segs="$(cmd_segments "$H_SUBJ")"
      if printf '%s\n' "$segs" | grep -qE '^nsit allow( |$)'; then
        _deny "Only the person can allow a blocked rule: ask them to say \"allow <ID>\"."
        return 0
      fi
      if _touches_nsit "$H_SUBJ" "$segs"; then
        _deny "This command reaches into nsit's own files or settings, which only nsit changes. Use nsit recall to read entries and nsit add to record one; to retire or allow a rule, ask the person."
        return 0
      fi ;;
    *) return 0 ;;
  esac
  [ -f "$sdir/allow.txt" ] && allowed="$(cat "$sdir/allow.txt")"
  [ -f "$sdir/shown.txt" ] && shown="$(cat "$sdir/shown.txt")"
  idx="$(store_index)"
  res="$(jq -c --arg tool "$H_TOOL" --arg subj "$rel" --arg segs "$segs" --argjson file "$file" \
    --arg root "$root" --arg raw "$H_SUBJ" \
    --arg allowed "$allowed" --arg shown "$shown" --argjson block_after "$(nsit_config block_after)" \
    "$_NSIT_MATCH_JQ" "$idx")" || return 1
  [ -n "$res" ] || return 0

  # Record the hits: violations for checks, last_used for everything.
  now="$(nsit_now)"
  export NSIT_BATCH=1
  for id in $(printf '%s' "$res" | jq -r '.hit_ids[]'); do
    store_set "$id" ".violations = ((.violations // 0) + 1) | .last_used = \"$now\"" violation "$(printf '%s' "$H_SUBJ" | head -1 | cut -c1-120)"
  done
  for id in $(printf '%s' "$res" | jq -r '.touched - .hit_ids | .[]'); do
    store_set "$id" ".last_used = \"$now\"" ""
  done

  # Use up the person's tokens before anything runs. A token another
  # parallel call already used means this call is denied after all.
  if [ "$(printf '%s' "$res" | jq '.deny | length')" = 0 ]; then
    lost=""
    for id in $(printf '%s' "$res" | jq -r '.allowed[].id'); do
      if token_take "$sdir" "$id"; then
        history_append allow "$id" "allowed once by the person"
      else
        lost="$lost $id"
      fi
    done
    [ -n "$lost" ] && res="$(printf '%s' "$res" | jq -c --arg l "$lost" '($l | split(" ") | map(select(. != ""))) as $L
      | .deny = [.allowed[] | select(.id | IN($L[]))] | .allowed = [.allowed[] | select(.id | IN($L[]) | not)]')"
  fi
  deny="$(printf '%s' "$res" | jq -r "$_NSIT_SHOW_JQ"'[.deny[] | ["Blocked by project rule \(.id): \(.text | one)",
      "  Why: \(.why) (\(who), \(.at | day))",
      (.check.alternative // empty | "  Use instead: \(.)"),
      "  If this case is an exception, ask the person; they can reply \"allow \(.id)\" to let one call through."]
      | join("\n")] | join("\n\n")')"
  if [ -n "$deny" ]; then
    for id in $(printf '%s' "$res" | jq -r '.deny[].id'); do
      history_append deny "$id" "$(printf '%s' "$H_SUBJ" | head -1 | cut -c1-120)"
    done
    _deny "$deny"
    return 0
  fi
  mkdir -p "$sdir"
  printf '%s' "$res" | jq -r '.recall[].id' >>"$sdir/shown.txt"
  ctx="$(printf '%s' "$res" | jq -r --argjson b "$(nsit_config inject_budget)" "$_NSIT_TEXT_JQ"'
    ([.allowed[] | "Allowed once by the person: \(.id) \(.text | one)."]
     + [.remind[] | "Project rule \(.id): \(.text | one) Why: \(.why)."
        + (if .check.alternative then " Use instead: \(.check.alternative)." else "" end)]
     + [.recall[] | "Project memory \(.id): \(.text | one) Why: \(.why)."]) | join("\n") | fit($b)')"
  [ -n "$ctx" ] && _ctx_out PreToolUse "$ctx"
  return 0
}

# hook_prompt : the person's own words (pasted content stripped first).
#  - topic recall: live entries whose scope.topics appear as whole words;
#  - decision hint: sets pending.decision for the Stop safety net;
#  - "allow R-012": a one-call allow token, the only way a block is lifted.
hook_prompt() {
  local sdir store=0 res id ctx shown="" idx=/dev/null
  _hook_read
  sdir="$(nsit_session_dir "${H_SID:-none}")"
  mkdir -p "$sdir"
  [ -f "$sdir/shown.txt" ] && shown="$(cat "$sdir/shown.txt")"
  [ -d "$(nsit_store)/memory" ] && { store=1; idx="$(store_index)"; }
  res="$(printf '%s' "$H_PROMPT" | jq -R -s -c --arg shown "$shown" --slurpfile idx "$idx" '
    def esc: gsub("(?<c>[.*+?^${}()|\\[\\]\\\\/])"; "\\\(.c)");
    gsub("<pasted_content[^>]*>[\\s\\S]*?</pasted_content>"; "") as $p
    | ($shown | split("\n")) as $sh
    # Questions ("which package manager do we use?") state no decision.
    # "Don'"'"'t work around it" / "do not change that file" end a sentence
    # about the task at hand, not the project, so they are dropped first.
    | {decision: ([$p | scan("[^.!?\\n]+[.!?]*") | select(test("\\?\\s*$") | not)
                   | gsub("\\b(don[\\x27’]?t|do not)\\s+(\\w+\\s+){0,3}?(it|them|(this|that)(\\s+\\w+)?)\\s*[.!]*\\s*$"; ""; "i")]
                  | join(" ") | test("\\b(from now on|always|never|don'"'"'?t|do not|we decided|let'"'"'?s use|we use|stop using|until|because|leave .{1,40} alone|instead of|prefer)\\b"; "i")),
       grants: [$p | split("\n")[] | capture("^\\s*((ok|okay|yes|sure|fine)[,.!]?\\s+)?(/nsit:)?(?<verb>allow|forget)\\s+(?<id>[DRLF]-[0-9]{3})\\b"; "i")
                | {verb: (.verb | ascii_downcase), id: (.id | ascii_upcase)}] | unique,
       topics: [($idx[0] // [])[] | select(.status == "live" and ((.scope.topics // []) | length > 0))
                | select(.id | IN($sh[]) | not)
                | select(any(.scope.topics[]; . as $k | $p | test("\\b" + ($k | esc) + "\\b"; "i")))]}')" || return 1
  _pending_set "$sdir" ".decision = $(printf '%s' "$res" | jq '.decision | if . then 1 else 0 end') | .nudged = 0"
  ctx=""
  if [ "$store" = 1 ]; then
    # "allow ID" lets one blocked call through; "forget ID" lets the rule
    # be retired or replaced. Each token does only its own job.
    for id in $(printf '%s' "$res" | jq -r '.grants[] | select(.verb == "allow") | .id'); do
      _store_file "$id" >/dev/null || continue
      printf '%s\n' "$id" >>"$sdir/allow.txt"
      history_append allow-granted "$id" "the person said allow $id"
      ctx="${ctx}Allowed once by the person: $id."$'\n'
    done
    for id in $(printf '%s' "$res" | jq -r '.grants[] | select(.verb == "forget") | .id'); do
      _store_file "$id" >/dev/null || continue
      printf '%s\n' "$id" >>"$sdir/retire.txt"
      history_append retire-granted "$id" "the person said forget $id"
      ctx="${ctx}The person asked to retire $id; nsit forget $id (or a replacing nsit add) may now retire it."$'\n'
    done
    printf '%s' "$res" | jq -r '.topics[].id' >>"$sdir/shown.txt"
    export NSIT_BATCH=1
    for id in $(printf '%s' "$res" | jq -r '.topics[].id'); do store_set "$id" ".last_used = \"$(nsit_now)\"" ""; done
  fi
  ctx="$ctx$(printf '%s' "$res" | jq -r --argjson b "$(nsit_config inject_budget)" "$_NSIT_TEXT_JQ"'
    [.topics[] | "Project memory \(.id): \(.text | one) Why: \(.why)."]
    + (if .decision then ["This message may state a project decision; the remember skill records decisions with who, when and why."] else [] end)
    | join("\n") | fit($b)')"
  ctx="${ctx%$'\n'}"
  [ -n "$ctx" ] && _ctx_out UserPromptSubmit "$ctx"
  return 0
}

# hook_post_tool_failure : remembers the failure (scrubbed) for the
# fail-then-fix link. No output.
hook_post_tool_failure() {
  local sdir seg
  _hook_read
  sdir="$(nsit_session_dir "${H_SID:-none}")"
  mkdir -p "$sdir"
  seg=""
  [ "$H_TOOL" = Bash ] && seg="$(cmd_segments "$H_SUBJ" | head -1)"
  jq -nc --arg t "$(nsit_now)" --arg tool "$H_TOOL" --arg s "$H_SUBJ" --arg seg "$seg" --arg e "$H_ERROR" \
    '{t: $t, tool: $tool, subject: $s, seg: $seg, error_head: ($e | .[0:300]), resolved: false}' |
    scrub_json >>"$sdir/failures.jsonl"
  return 0
}

# Similar commands: the same first word, or a shared token from {second
# word, a path with "/", the value after --filter / -p / -w}.
_NSIT_SIMILAR_JQ='
  def keys: split(" ") | map(select(length > 0)) as $w
    | {first: ($w[0] // ""),
       toks: ([$w[1]] + [$w[] | select(test("/"))]
              + [range(0; ($w | length) - 1) as $i | select($w[$i] | IN("--filter", "-p", "-w")) | $w[$i + 1]])
             | map(select(. != null and . != ""))};
  def similar($a; $b): ($a | keys) as $x | ($b | keys) as $y
    | ($x.first != "" and $x.first == $y.first) or any($x.toks[]; IN($y.toks[]));'

# hook_post_tool (Bash) : clears pending after `nsit add`, offers a
# fail-then-fix lesson, and re-checks conditions after git operations.
hook_post_tool() {
  local sdir segs first f res ctx="" chk
  _hook_read
  [ "$H_TOOL" = Bash ] || return 0
  sdir="$(nsit_session_dir "${H_SID:-none}")"
  f="$sdir/failures.jsonl"
  segs="$(cmd_segments "$H_SUBJ")"
  first="$(printf '%s\n' "$segs" | head -1)"
  # Any segment counts: Claude often writes `ls -d dir && nsit add ...`.
  if printf '%s\n' "$segs" | grep -qE '^([^ ]*/)?nsit add( |$)'; then
    _pending_set "$sdir" '.decision = 0 | .lesson = 0 | del(.fix)'
    [ -f "$f" ] && jq -c '.resolved = true' "$f" >"$f.$$" && mv "$f.$$" "$f"
    return 0
  fi
  if [ -s "$f" ]; then
    res="$(jq -s -c --arg cur "$first" "$_NSIT_SIMILAR_JQ"'
      (to_entries | map(select(.value.resolved | not)) | .[-10:] | reverse
       | map(select(similar(.value.seg; $cur))) | .[0]) as $hit
      | if $hit == null then {hit: null, write: false}
        else {write: true, all: (.[$hit.key].resolved = true),
              # The same command working on a retry is a flaky failure, not a fix.
              hit: (if $hit.value.seg == $cur then null else $hit.value end)} end' "$f")"
    [ "$(printf '%s' "$res" | jq -r .write)" = true ] &&
      printf '%s' "$res" | jq -c '.all[]' >"$f.$$" && mv "$f.$$" "$f"
    if [ "$(printf '%s' "$res" | jq -r '.hit != null')" = true ]; then
      _pending_set "$sdir" "$(jq -nc --arg a "$(printf '%s' "$res" | jq -r .hit.seg)" --arg b "$(printf '%s' "$first" | scrub_text)" \
        '".lesson = 1 | .nudged = 0 | .fix = " + ({failed: $a, fixed: $b} | tojson)' -r)"
      ctx="$(printf '%s' "$res" | jq -r --arg cur "$(printf '%s' "$H_SUBJ" | scrub_text)" '
        "Earlier `\(.hit.subject)` failed (\(.hit.error_head | .[0:120] | split("\n") | join(" "))); `\($cur)` succeeded. If this is worth keeping, ask the person, then record it with nsit add --kind lesson --text ... --why ... (see the remember skill)."')"
    fi
  fi
  if printf '%s\n' "$segs" | grep -qE '^git (merge|pull|rebase|checkout|switch|commit)( |$)' && [ -d "$(nsit_store)/memory" ]; then
    chk="$(check_all | jq -r "$_NSIT_TEXT_JQ"'. as $c | check_lines($c) | join("\n")')"
    [ -n "$chk" ] && ctx="${ctx:+$ctx
}$chk"
  fi
  [ -n "$ctx" ] && _ctx_out PostToolUse "$ctx"
  return 0
}

# hook_stop : one nudge per prompt for an unrecorded decision or lesson.
hook_stop() {
  local sdir p
  _hook_read
  [ "$H_STOP_ACTIVE" = true ] && return 0
  sdir="$(nsit_session_dir "${H_SID:-none}")"
  [ -f "$sdir/pending.json" ] || return 0
  # Claude ended by asking the person (the reason, or whether to keep a
  # lesson): wait for their answer instead of forcing a record now.
  [ "$H_ASKED" = true ] && return 0
  p="$(cat "$sdir/pending.json")"
  [ "$(printf '%s' "$p" | jq -r '((.decision == 1) or (.lesson == 1)) and (.nudged // 0) == 0')" = true ] || return 0
  _pending_set "$sdir" '.nudged = 1'
  printf '%s' "$p" | jq -c '{decision: "block",
    reason: (([(if .decision == 1 then "The person'"'"'s message seems to state a project decision that is not recorded yet." else empty end),
               (if .lesson == 1 then "`\(.fix.failed // "?")` failed and then `\(.fix.fixed // "?")` worked; that may be worth keeping as a lesson." else empty end)]
              | join(" ")) + " Record it with nsit add (see the remember skill), or tell the person why it is not worth keeping.")}'
}
