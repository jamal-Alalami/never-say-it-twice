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
  elif ((.enforce // "remind") | type != "string" or (test("^(remind|block|block_after_[0-9]+)$") | not)) then "enforce must be remind, block or block_after_N"
  elif ((.enforce // "remind") != "remind") and ((.check.pattern // null) == null) and ((.check.paths // null) == null)
    then "enforce other than remind needs check.pattern or check.paths"
  elif ((.expires.kind // "manual") | IN("manual", "until_date", "until_branch_merged", "until_file_exists", "until_file_gone", "until_commit_matches") | not)
    then "expires.kind must be manual, until_date, until_branch_merged, until_file_exists, until_file_gone or until_commit_matches"
  else empty end'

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

# store_add : entry JSON on stdin; prints {id,status,superseded,candidates}.
# Exits 0, 2 (invalid) or 3 (refused: a secret).
store_add() {
  local in json err paths res id file root commit author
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
  json="$(printf '%s' "$json" | jq -c --arg at "$(nsit_now)" --arg c "$commit" --arg a "$author" \
    --arg s "${NSIT_SESSION:-}" --argjson re "$paths" '
      def nn: if . == "" then null else . end;
      . + {status: "live", at: $at, commit: ($c | nn), session: ($s | nn), author: ($a | nn),
           said_by: (.said_by // "user"), why: (.why // "unknown"), expires: (.expires // {kind: "manual"}),
           violations: 0, enforce: (.enforce // "remind"), superseded_by: null}
      | .scope = ((.scope // {}) + {path_re: $re})')"
  mkdir -p "$(_nsit_mem)"
  res="$(with_lock _store_write_new "$json")" || return $?
  id="${res%%	*}"; file="${res#*	}"
  if ! scrub_audit "$file" >/dev/null; then
    rm -f "$file"
    history_append rejected "$id" "the entry still held a secret after scrubbing"
    echo "nsit: refused: the entry still held a secret" >&2
    return 3
  fi
  history_append add "$id" "$(printf '%s' "$json" | jq -r '.text | split("\n")[0] | .[0:80]')"
  store_index >/dev/null
  jq -nc --arg id "$id" '{id: $id, status: "live", superseded: [], candidates: []}'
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
  [ -d "$mem" ] && n="$(find "$mem" -name '[DRLF]-*.md' -type f | wc -l | tr -d ' ')"
  have=-1
  [ -f "$idx" ] && have="$(jq length "$idx" 2>/dev/null || echo -1)"
  if [ "$have" != "$n" ] || { [ -d "$mem" ] && [ -n "$(find "$mem" -name '*.md' -newer "$idx" 2>/dev/null | head -1)" ]; }; then
    {
      for f in "$mem"/[DRLF]-*.md; do
        [ -f "$f" ] && store_get "$(basename "$f" | cut -c1-5)"
      done
    } | jq -s -c 'sort_by(.id)' >"$idx.tmp.$$" && mv "$idx.tmp.$$" "$idx"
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
  history_append "$3" "$1" "${4:-}"
  store_index >/dev/null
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
