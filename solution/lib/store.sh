# The entry store: one markdown file per entry under .claude/nsit/memory/,
# with JSON frontmatter and the entry's text as the body.
# history.jsonl is the append-only trail; index.json (per machine, in the
# data dir) is a cache rebuilt whenever a memory file changes.

_nsit_mem() { printf '%s/memory\n' "$(nsit_store)"; }

_kind_prefix() {
  case "$1" in
    decision) echo D ;; rule) echo R ;; lesson) echo L ;; fact) echo F ;; *) return 1 ;;
  esac
}

# next_id KIND : the next free id for that kind, e.g. R-003.
next_id() {
  local p max=0 f n
  p="$(_kind_prefix "$1")" || return 2
  for f in "$(_nsit_mem)/$p"-[0-9][0-9][0-9]-*.md; do
    [ -f "$f" ] || continue
    n="${f##*/$p-}"; n="${n%%-*}"
    n=$((10#$n))
    [ "$n" -gt "$max" ] && max=$n
  done
  printf '%s-%03d\n' "$p" $((max + 1))
}

_slug() {
  printf '%s' "$1" | tr '\n\t' '  ' |
    awk '{for (i = 1; i <= 5 && i <= NF; i++) printf "%s%s", (i > 1 ? " " : ""), $i}' |
    LC_ALL=C tr 'A-Z' 'a-z' | LC_ALL=C sed -e 's/[^a-z0-9]\{1,\}/-/g' -e 's/^-//' -e 's/-$//' | cut -c1-40
}

# _store_file ID : the entry's file, or nothing.
_store_file() {
  local f
  case "$1" in [DRLF]-[0-9][0-9][0-9]) ;; *) return 1 ;; esac
  for f in "$(_nsit_mem)/$1"-*.md; do [ -f "$f" ] && { printf '%s\n' "$f"; return 0; }; done
  return 1
}

# history_append EV ID DETAIL : one scrubbed line in history.jsonl.
history_append() {
  local store
  store="$(nsit_store)"
  mkdir -p "$store"
  jq -nc --arg at "$(nsit_now)" --arg ev "$1" --arg id "$2" --arg d "${3:-}" --arg s "${NSIT_SESSION:-}" \
    '{at: $at, ev: $ev, id: (if $id == "" then null else $id end), detail: $d,
      session: (if $s == "" then null else $s end)}' | scrub_json >>"$store/history.jsonl"
}

_NSIT_VALIDATE='
  if (type != "object") then "the entry must be a JSON object"
  elif ((.kind // "") | IN("decision", "rule", "lesson", "fact") | not) then "kind must be decision, rule, lesson or fact"
  elif ((.text | type) != "string") or ((.text | gsub("\\s"; "")) == "") then "text is required"
  elif ((.enforce // "remind") | type != "string" or (test("^(remind|block|block_after|block_after_[0-9]+)$") | not)) then "enforce must be remind, block, block_after or block_after_N"
  elif ((.enforce // "remind") != "remind") and ((.check.pattern // null) == null) and ((.check.paths // null) == null)
    then "enforce other than remind needs check.pattern or check.paths"
  elif ((.expires.kind // "manual") | IN("manual", "until_date", "until_branch_merged", "until_file_exists", "until_file_gone", "until_commit_matches") | not)
    then "expires.kind must be manual, until_date, until_branch_merged, until_file_exists, until_file_gone or until_commit_matches"
  else empty end'

# Shared jq definitions: word-set similarity and scope overlap.
_NSIT_JQ_DEFS='
  def _words: ascii_downcase | [scan("[a-z0-9]+")]
    | map(select(IN("the","a","an","to","of","in","for","and","or","is","be","we","use","not","never","always","do","dont") | not))
    | unique;
  def similarity($a; $b): ($a | _words) as $x | ($b | _words) as $y
    | (($x + $y) | unique | length) as $u
    | if $u == 0 then 0 else ([$x[] | select(IN($y[]))] | length) / $u end;
  def _sc: [(.paths // []), (.commands // []), (.topics // [])];
  def scope_overlap($a; $b): ($a // {} | _sc) as $x | ($b // {} | _sc) as $y
    | (($x | add | length) == 0 and ($y | add | length) == 0)
      or any(range(0; 3); . as $i | any($x[$i][]; . as $v | $y[$i] | index([$v]) != null));'

# similarity A B : Jaccard of the two texts' word sets (stop-words removed).
similarity() { jq -n --arg a "$1" --arg b "$2" "$_NSIT_JQ_DEFS"' similarity($a; $b)'; }

# _store_compare NEW_JSON : {supersede: [ids], duplicate: id|null, candidates: [...]}
_store_compare() {
  store_list live | jq -c --argjson n "$1" "$_NSIT_JQ_DEFS"'
    . as $live
    | [$live[] | select($n.subject != null and .subject == $n.subject and scope_overlap(.scope; $n.scope)) | .id] as $sup
    | [$live[] | {id, text, similarity: similarity(.text; $n.text)}] as $sims
    | {supersede: $sup,
       duplicate: (if $sup == [] then ([$sims[] | select(.similarity >= 0.6)] | max_by(.similarity) | .id?) else null end),
       candidates: (if $sup == [] then [$sims[] | select(.similarity >= 0.3 and .similarity < 0.6)] else [] end)}'
}

# _store_write_new JSON : picks the id and writes the file (run under the lock).
_store_write_new() {
  local json="$1" kind id text file
  kind="$(printf '%s' "$json" | jq -r .kind)"
  id="$(next_id "$kind")" || return 2
  text="$(printf '%s' "$json" | jq -r .text)"
  file="$(_nsit_mem)/$id-$(_slug "$text").md"
  case "$file" in */"$id"-.md) file="$(_nsit_mem)/$id-entry.md" ;; esac
  fm_write "$file" "$(printf '%s' "$json" | jq -c --arg id "$id" '{id: $id} + del(.text)')" "$text" || return 2
  printf '%s\t%s\n' "$id" "$file"
}

# nsit_add_args ARGS... : the entry JSON for `nsit add --flag value ...`.
# A brace-free form: Claude Code refuses JSON in a command line. Repeatable:
# --path --command --topic --anchor --check-tool --check-path.
nsit_add_args() {
  local j='{}' flag val key
  while [ $# -gt 0 ]; do
    flag="$1"
    [ $# -ge 2 ] || { echo "nsit: $flag needs a value" >&2; return 2; }
    val="$2"; shift 2
    case "$flag" in
      --kind | --text | --why | --subject | --enforce)
        key="${flag#--}"; j="$(printf '%s' "$j" | jq -c --arg k "$key" --arg v "$val" '.[$k] = $v')" ;;
      --said-by) j="$(printf '%s' "$j" | jq -c --arg v "$val" '.said_by = $v')" ;;
      --block-after) j="$(printf '%s' "$j" | jq -c --arg v "$val" '.block_after = ($v | tonumber? // $v)')" ;;
      --path | --command | --topic)
        key="${flag#--}s"; j="$(printf '%s' "$j" | jq -c --arg k "$key" --arg v "$val" '.scope[$k] += [$v]')" ;;
      --anchor) j="$(printf '%s' "$j" | jq -c --arg v "$val" '.anchors += [$v]')" ;;
      --check-tool) j="$(printf '%s' "$j" | jq -c --arg v "$val" '.check.tools += [$v]')" ;;
      --check-path) j="$(printf '%s' "$j" | jq -c --arg v "$val" '.check.paths += [$v]')" ;;
      --check-pattern) j="$(printf '%s' "$j" | jq -c --arg v "$val" '.check.pattern = $v')" ;;
      --alternative) j="$(printf '%s' "$j" | jq -c --arg v "$val" '.check.alternative = $v')" ;;
      --until-merged) j="$(printf '%s' "$j" | jq -c --arg v "$val" '.expires = {kind: "until_branch_merged", branch: $v}')" ;;
      --into)
        [ "$(printf '%s' "$j" | jq -r '.expires.kind // ""')" = until_branch_merged ] ||
          { echo "nsit: --into must come after --until-merged" >&2; return 2; }
        j="$(printf '%s' "$j" | jq -c --arg v "$val" '.expires.into = $v')" ;;
      --until-date) j="$(printf '%s' "$j" | jq -c --arg v "$val" '.expires = {kind: "until_date", date: $v}')" ;;
      --until-exists) j="$(printf '%s' "$j" | jq -c --arg v "$val" '.expires = {kind: "until_file_exists", path: $v}')" ;;
      --until-gone) j="$(printf '%s' "$j" | jq -c --arg v "$val" '.expires = {kind: "until_file_gone", path: $v}')" ;;
      --until-commit) j="$(printf '%s' "$j" | jq -c --arg v "$val" '.expires = {kind: "until_commit_matches", pattern: $v}')" ;;
      *) echo "nsit: unknown option $flag" >&2; return 2 ;;
    esac
  done
  printf '%s\n' "$j"
}

# store_add : entry JSON on stdin; prints {id,status,superseded,candidates}.
# Exits 0, 2 (invalid), 3 (refused: a secret) or 5 (it would replace an
# enforced rule the person has not let go).
store_add() {
  local in json err paths cpaths res id file root commit author cmp dup old done_ids kept
  in="$(cat)"
  printf '%s' "$in" | jq -e 'type == "object"' >/dev/null 2>&1 || { echo "nsit: the entry must be a JSON object" >&2; return 2; }
  json="$(printf '%s' "$in" | scrub_json)" || return 2
  err="$(printf '%s' "$json" | jq -r "$_NSIT_VALIDATE")"
  [ -n "$err" ] && { echo "nsit: $err" >&2; return 2; }
  if printf '%s' "$json" | jq -e '.text | gsub("\\[redacted:[a-z-]+\\]"; "") | test("[[:alnum:]]") | not' >/dev/null; then
    history_append rejected "" "the text was only a secret"
    echo "nsit: refused: the text is a secret, and secrets are never stored" >&2
    return 3
  fi
  root="$(nsit_root)"
  commit="$(git -C "$root" rev-parse --short HEAD 2>/dev/null || true)"
  author="$(git -C "$root" config user.name 2>/dev/null || true)"
  paths="$(printf '%s' "$json" | jq -r '.scope.paths // [] | .[] | strings' | while IFS= read -r p; do glob_to_re "$p"; done |
    jq -R -s -c 'split("\n") | map(select(length > 0))')"
  cpaths="$(printf '%s' "$json" | jq -r '.check.paths // [] | .[] | strings' | while IFS= read -r p; do glob_to_re "$p"; done |
    jq -R -s -c 'split("\n") | map(select(length > 0))')"
  json="$(printf '%s' "$json" | jq -c --arg at "$(nsit_now)" --arg c "$commit" --arg a "$author" \
    --arg s "${NSIT_SESSION:-}" --argjson re "$paths" --argjson cre "$cpaths" '
      def nn: if . == "" then null else . end;
      . + {status: "live", at: $at, commit: ($c | nn), session: ($s | nn), author: ($a | nn),
           said_by: (.said_by // "user"), why: (.why // "unknown"), expires: (.expires // {kind: "manual"}),
           violations: 0, enforce: (.enforce // "remind"), superseded_by: null}
      | .scope = ((.scope // {}) + {path_re: $re})
      | if .check != null then .check += {path_re: $cre} else . end')"
  json="$(printf '%s' "$json" | jq -c --argjson e "$(branch_capture "$(printf '%s' "$json" | jq -c '.expires')")" '.expires = $e')"
  mkdir -p "$(_nsit_mem)"
  cmp="$(_store_compare "$json")" && [ -n "$cmp" ] || { echo "nsit: could not compare with existing entries" >&2; return 1; }
  dup="$(printf '%s' "$cmp" | jq -r '.duplicate // empty')"
  if [ -n "$dup" ]; then
    jq -nc --arg id "$dup" '{id: $id, status: "duplicate", superseded: [], candidates: []}'
    return 0
  fi
  # An enforced entry this one would replace needs the person's say-so;
  # without it nothing is written (no contradicting second entry).
  for old in $(printf '%s' "$cmp" | jq -r '.supersede[]'); do
    _may_retire "$old" peek || { _refuse_retire "$old"; return 5; }
  done
  res="$(with_lock _store_write_new "$json")" || return $?
  id="${res%%	*}"; file="${res#*	}"
  if ! scrub_audit "$file" >/dev/null; then
    rm -f "$file"
    history_append rejected "$id" "the entry still held a secret after scrubbing"
    echo "nsit: refused: the entry still held a secret" >&2
    return 3
  fi
  history_append add "$id" "$(printf '%s' "$json" | jq -r '.text | split("\n")[0] | .[0:80]')"
  done_ids=""; kept=""
  for old in $(printf '%s' "$cmp" | jq -r '.supersede[]'); do
    if _may_retire "$old"; then
      _store_supersede "$old" "$id" && done_ids="$done_ids $old"
    else
      _refuse_retire "$old"; kept="$kept $old"
    fi
  done
  store_index >/dev/null
  render_all
  printf '%s' "$cmp" | jq -c --arg id "$id" --arg d "$done_ids" --arg k "$kept" '
    {id: $id, status: "live", superseded: ($d | split(" ") | map(select(. != ""))),
     candidates: (.candidates + ($k | split(" ") | map(select(. != ""))))}
    + (if $k != "" then {kept_enforced: ($k | split(" ") | map(select(. != "")))} else {} end)'
}

# token_take SDIR ID : uses up one "allow ID" token the person gave in
# this session. Returns 1 if there is none left. Under the lock, so two
# parallel calls can't both use one token.
# FILE (default allow.txt) is retire.txt for "forget ID" tokens.
_token_take() {
  local f="$1/${3:-allow.txt}"
  [ -f "$f" ] && grep -qx "$2" "$f" || return 1
  awk -v id="$2" '$0 == id && !d { d = 1; next } { print }' "$f" >"$f.$$" && mv "$f.$$" "$f"
}
token_take() { with_lock _token_take "$@"; }

# _may_retire ID [peek] : may this process retire or replace entry ID?
# Entries with enforce "remind" always. An enforced entry, inside a Claude
# Code session, only with a retire token the person gave in their own
# prompt ("forget ID" or /nsit:forget ID), which is used up ("peek" only
# looks). An "allow ID" token never counts: it lets one call through, not
# the rule go. Outside a session (the person in their own terminal), always.
_may_retire() {
  local enf sdir
  enf="$(store_get "$1" 2>/dev/null | jq -r '.enforce // "remind"')"
  [ "$enf" = remind ] && return 0
  [ -z "${NSIT_SESSION:-}" ] && [ -z "${CLAUDECODE:-}" ] && return 0
  [ -n "${NSIT_SESSION:-}" ] || return 1
  sdir="$(nsit_session_dir "$NSIT_SESSION")"
  if [ "${2:-}" = peek ]; then
    [ -f "$sdir/retire.txt" ] && grep -qx "$1" "$sdir/retire.txt"
  else
    token_take "$sdir" "$1" retire.txt
  fi
}
_refuse_retire() {
  echo "nsit: $1 is an enforced rule; only the person can retire or replace it. Ask them to say \"forget $1\" (or /nsit:forget $1)." >&2
}

_store_supersede() {
  store_set "$1" ".status = \"superseded\" | .superseded_by = \"$2\"" supersede "by $2"
}

# nsit supersede OLD NEW
nsit_supersede() {
  _store_file "${1:-}" >/dev/null && _store_file "${2:-}" >/dev/null || { echo "nsit: usage: nsit supersede OLD NEW (both must exist)" >&2; return 4; }
  _may_retire "$1" || { _refuse_retire "$1"; return 5; }
  _store_supersede "$1" "$2" && echo "$1 superseded by $2"
}

# nsit keep A B : the pair is intended; tidy stops suggesting it.
nsit_keep() {
  _store_file "${1:-}" >/dev/null && _store_file "${2:-}" >/dev/null || { echo "nsit: usage: nsit keep A B (both must exist)" >&2; return 4; }
  history_append keep "$1" "$2" && echo "keeping $1 and $2"
}

# nsit tidy : {duplicates, contradictions, stale, unused, no_check}
nsit_tidy() {
  local h keeps
  h="$(nsit_store)/history.jsonl"
  keeps='[]'
  [ -f "$h" ] && keeps="$(jq -s -c 'map(select(.ev == "keep") | [.id, .detail] | sort)' "$h")"
  local stale
  stale="$(store_list stale | jq -c 'map({id, text})')"
  store_list live | jq -c --argjson keeps "$keeps" --argjson stale "$stale" "$_NSIT_JQ_DEFS"'
    . as $l
    | [range(0; length) as $i | range($i + 1; length) as $j | [$l[$i], $l[$j]]] as $pairs
    | {duplicates: [$pairs[] | {a: .[0].id, b: .[1].id, similarity: similarity(.[0].text; .[1].text)}
                    | select(.similarity >= 0.3)
                    | select(([.a, .b] | sort) as $p | any($keeps[]; . == $p) | not)],
       contradictions: [$pairs[] | select(.[0].subject != null and .[0].subject == .[1].subject)
                        | {a: .[0].id, b: .[1].id, subject: .[0].subject}],
       stale: $stale,
       unused: [$l[] | select(.last_used == null and ((.at | fromdateiso8601) < (now - 30 * 86400))) | {id, text}],
       no_check: [$l[] | select(.kind == "rule" and .check == null) | {id, text}]}'
}

# store_get ID : the entry as JSON (frontmatter plus text), exit 4 if unknown.
store_get() {
  local f
  f="$(_store_file "$1")" || return 4
  fm_body "$f" | jq -R -s -c --argjson m "$(fm_read "$f")" '$m + {text: sub("\n$"; "")}'
}

# store_index : path to index.json, rebuilt if any memory file is newer or
# the number of files changed.
store_index() {
  local idx mem n have f
  idx="$(nsit_data)/index.json"
  mem="$(_nsit_mem)"
  mkdir -p "$(dirname "$idx")"
  n=0
  for f in "$mem"/[DRLF]-*.md; do [ -f "$f" ] && n=$((n + 1)); done
  have=-1
  [ -f "$idx" ] && [ -f "$idx.count" ] && read -r have <"$idx.count"
  if [ "$have" != "$n" ] || { [ -d "$mem" ] && [ -n "$(find "$mem" -name '*.md' -newer "$idx" 2>/dev/null | head -1)" ]; }; then
    if [ "$n" = 0 ]; then
      echo '[]' >"$idx.tmp.$$"
    else
      # One jq for all files: frontmatter between the first two "---" lines,
      # the body after. A file that doesn't parse is left out.
      find "$mem" -name '[DRLF]-*.md' -type f -print0 | xargs -0 jq -nR -c '
        reduce inputs as $l ({}; .[input_filename] += [$l])
        | [.[] | . as $ls
           | ([range(1; $ls | length) | select($ls[.] == "---")][0]) as $b
           | select($ls[0] == "---" and $b != null)
           | try (($ls[1:$b] | join("\n") | fromjson) + {text: ($ls[$b + 1:] | join("\n"))}) catch empty]
        | sort_by(.id)' >"$idx.tmp.$$"
    fi
    mv "$idx.tmp.$$" "$idx"
    printf '%s\n' "$n" >"$idx.count.$$" && mv "$idx.count.$$" "$idx.count"
  fi
  printf '%s\n' "$idx"
}

# store_list [STATUS] : JSON array of entries (all, or one status).
store_list() {
  jq -c --arg s "${1:-}" 'map(select($s == "" or .status == $s))' "$(store_index)"
}

# store_set ID JQ_EXPR EVENT [DETAIL] : changes an entry under the lock.
store_set() {
  local f
  f="$(_store_file "$1")" || return 4
  with_lock _store_set "$f" "$2" || return $?
  [ -n "${3:-}" ] && history_append "$3" "$1" "${4:-}"
  # NSIT_BATCH=1: the caller re-indexes and re-renders once at the end.
  [ "${NSIT_BATCH:-}" = 1 ] && return 0
  store_index >/dev/null
  render_all
}
_store_set() {
  local m
  m="$(fm_read "$1" | jq -c "$2")" || return 2
  fm_write "$1" "$m" "$(fm_body "$1")"
}

# nsit recall [--json] [QUERY]
nsit_recall() {
  local json=0 q=""
  while [ $# -gt 0 ]; do
    case "$1" in --json) json=1 ;; *) q="${q:+$q }$1" ;; esac
    shift
  done
  local list
  list="$(store_list live | jq -c --arg q "$q" '
    ($q | ascii_downcase | split(" ") | map(select(length > 0))) as $w
    | map(select(. as $e | ([$e.id, $e.kind, $e.text, $e.why] | map(tostring) | join(" ") | ascii_downcase) as $h
                 | all($w[]; . as $t | $h | contains($t))))')"
  if [ "$json" = 1 ]; then printf '%s\n' "$list"; return 0; fi
  printf '%s' "$list" | jq -r '.[] | "\(.id) [\(.kind)] \(.text | split("\n") | join(" ")) — why: \(.why) (\(.said_by), \(.at[0:10]))"'
}

# nsit forget ID [--reason TEXT]
nsit_forget() {
  local id="${1:-}" reason=""
  shift || true
  [ "${1:-}" = "--reason" ] && reason="${2:-}"
  _store_file "$id" >/dev/null || { echo "nsit: no entry $id" >&2; return 4; }
  _may_retire "$id" || { _refuse_retire "$id"; return 5; }
  store_set "$id" '.status = "retired"' retire "$reason"
  echo "retired $id"
}

# nsit history [ID]
nsit_history() {
  local h
  h="$(nsit_store)/history.jsonl"
  [ -f "$h" ] || return 0
  jq -r --arg id "${1:-}" 'select($id == "" or .id == $id) | "\(.at) \(.ev) \(.id // "-") \(.detail)"' "$h"
}
