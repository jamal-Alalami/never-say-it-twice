# Human-readable output: what the person reads in a terminal, what Claude
# reads and passes on, and the short notices hooks show in the transcript.
# Every command keeps a --json form for scripts and tests.

# nsit_colors : JSON of ANSI codes (bold, dim, red, yellow, reset), all
# empty unless nsit's stdout is a terminal (NSIT_TTY, set by bin/nsit before
# any $(…) hides it) and NO_COLOR is unset. Inside Claude Code, command
# output is not a terminal, so Claude always gets plain text.
nsit_colors() {
  if [ "${NSIT_TTY:-}" = 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-dumb}" != dumb ]; then
    printf '%s\n' '{"b":"\u001b[1m","d":"\u001b[2m","r":"\u001b[31m","y":"\u001b[33m","x":"\u001b[0m"}'
  else
    printf '%s\n' '{"b":"","d":"","r":"","y":"","x":""}'
  fi
}

# Shared jq definitions for describing entries and events in words.
_NSIT_SHOW_JQ='
  def one: split("\n") | join(" ");
  def fit($n): if length > $n then .[0:($n - 1)] + "…" else . end;
  def pad($n): if length < $n then . + (" " * ($n - length)) else . end;
  def day: (.[0:10] | split("-")) as $d
    | "\($d[2] | tonumber) \(["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"][($d[1] | tonumber) - 1]) \($d[0])";
  def stamp: "\(.[0:10]) \(.[11:16])";
  def who: if (.said_by // "user") == "user" then (.author // "user") else .said_by end;
  def ends: (.expires // {}) as $x
    | if ($x.kind // "manual") == "manual" then empty
      elif $x.kind == "until_date" then "until \($x.date)"
      elif $x.kind == "until_branch_merged" then "until \($x.branch) is merged" + (if $x.into then " into \($x.into)" else "" end)
      elif $x.kind == "until_file_exists" then "until \($x.path) exists"
      elif $x.kind == "until_file_gone" then "while \($x.path) exists"
      elif $x.kind == "until_commit_matches" then "until a commit message matches \($x.pattern)"
      else empty end;
  def where:
    ((.scope.paths // []) | select(length > 0) | "only in " + join(", ")),
    ((.scope.commands // []) | select(length > 0) | "before commands matching " + join(", ")),
    ((.scope.topics // []) | select(length > 0) | "when you mention " + join(", "));
  def limit($ba): (.enforce // "remind") as $e
    | if $e == "block_after" then (.block_after // $ba)
      elif ($e | startswith("block_after_")) then ($e | ltrimstr("block_after_"))
      else null end;
  def guards($ba):
    (.check // null) as $c | (.enforce // "remind") as $e
    | if $c == null then empty else
        (if (($c.paths // []) | length) > 0 then "edits to " + ($c.paths | join(", ")) else "matching \(($c.tools // ["Bash"]) | join("/")) calls" end) as $what
        | if $e == "block" then "blocks \($what)"
          elif ($e | startswith("block_after")) then "blocks \($what) after \(limit($ba)) breaks (\(.violations // 0) so far)"
          else "reminds before \($what)" end,
          ($c.alternative // empty | "use instead: \(.)")
      end;
  def details($ba): [where, ends, guards($ba)] | join(" · ");
  def kind_title: {decision: "Decisions", rule: "Rules", lesson: "Lessons", fact: "Facts"}[.] // .;
  def kind_order: {decision: 0, rule: 1, lesson: 2, fact: 3}[.] // 9;
  # One entry, as an indented block: id and text, then why/who/when, then
  # where it applies, when it ends and what it blocks.
  def entry($C; $ba):
    "  \($C.b)\(.id)\($C.x)  \(.text | split("\n") | join("\n         "))",
    "         \($C.d)why: \(.why // "unknown") · \(who), \(.at | day)\($C.x)",
    (details($ba) | select(. != "") | "         \($C.d)\(.)\($C.x)");
  def verb: {add: "added", supersede: "replaced", retire: "retired", stale: "marked stale",
             unstale: "current again", violation: "broken", deny: "blocked", allow: "allowed once",
             "allow-granted": "allow given", "retire-granted": "forget given", keep: "kept beside",
             rejected: "refused"}[.] // .;'

# show_entries C BLOCK_AFTER QUERY : the entries on stdin, grouped by kind.
show_entries() {
  jq -r --argjson C "$1" --argjson ba "$2" --arg q "$3" "$_NSIT_SHOW_JQ"'
    if length == 0 then
      (if $q == "" then "No live entries yet." else "No live entry matches \"\($q)\"." end)
    else
      group_by(.kind | kind_order)
      | map(["\($C.b)\(.[0].kind | kind_title) (\(length))\($C.x)"] + [.[] | entry($C; $ba)] | join("\n"))
      | join("\n\n")
    end'
}

# show_add RESULT_JSON : what `nsit add` prints for the person.
show_add() {
  local res="$1" id e
  id="$(printf '%s' "$res" | jq -r .id)"
  e="$(store_get "$id")" || { printf '%s\n' "$res"; return 0; }
  jq -nr --argjson r "$res" --argjson e "$e" --argjson C "$(nsit_colors)" --argjson ba "$(nsit_config block_after)" "$_NSIT_SHOW_JQ"'
    if $r.status == "duplicate" then
      "Already recorded as \($C.b)\($e.id)\($C.x): \($e.text | one | rtrimstr(".")). Nothing added."
    else
      ["Saved \($C.b)\($e.id)\($C.x) (\($e.kind)): \($e.text | one)",
       "  why: \($e.why // "unknown")",
       ($e | details($ba) | select(. != "") | "  \(.)"),
       ($r.superseded | select(length > 0) | "  Replaced \(join(", ")), which is no longer live."),
       ($r.candidates[] | "  Similar: \(.id) \"\(.text | one | fit(70))\". If \($e.id) replaces it: nsit supersede \(.id) \($e.id). To keep both: nsit keep \(.id) \($e.id).")]
      | join("\n")
    end'
}

# show_tidy TIDY_JSON : the tidy report, one section per non-empty list.
show_tidy() {
  jq -nr --argjson t "$1" --argjson live "$(store_list live)" --argjson C "$(nsit_colors)" "$_NSIT_SHOW_JQ"'
    ($live | map({key: .id, value: (.text | one | fit(70))}) | from_entries) as $txt
    | def sec($title; $items; f): if ($items | length) > 0
        then ["\($C.b)\($title) (\($items | length))\($C.x)"] + [$items[] | f] | join("\n") else empty end;
    [sec("Look alike"; $t.duplicates;
         "  \(.a) and \(.b), \(.similarity * 100 | floor)% the same words",
         "    \(.a): \($txt[.a] // "")",
         "    \(.b): \($txt[.b] // "")",
         "    \($C.d)→ nsit supersede \(.a) \(.b) if \(.b) replaces \(.a); nsit keep \(.a) \(.b) to keep both\($C.x)"),
     sec("Same subject, may contradict"; $t.contradictions;
         "  \(.a) and \(.b) are both about \(.subject)",
         "    \(.a): \($txt[.a] // "")",
         "    \(.b): \($txt[.b] // "")",
         "    \($C.d)→ nsit supersede \(.a) \(.b) if \(.b) replaces \(.a); nsit keep \(.a) \(.b) to keep both\($C.x)"),
     sec("Out of date: a file or symbol they refer to is gone"; $t.stale;
         "  \(.id)  \(.text | one | fit(70))",
         "    \($C.d)→ record an updated entry, or nsit forget \(.id)\($C.x)"),
     sec("Not used in 30 days"; $t.unused;
         "  \(.id)  \(.text | one | fit(70))",
         "    \($C.d)→ nsit forget \(.id) if it no longer applies\($C.x)"),
     sec("Rules with no check, so they can only remind"; $t.no_check;
         "  \(.id)  \(.text | one | fit(70))",
         "    \($C.d)→ record it again with --check-pattern or --check-path to make it enforceable\($C.x)")]
    | if length == 0 then "Nothing to tidy: no look-alikes, contradictions, stale, unused or unchecked entries."
      else join("\n\n") end'
}

# show_history ID : history.jsonl lines on stdin, as a readable list.
show_history() {
  local id="$1" e='null'
  [ -n "$id" ] && e="$(store_get "$id" 2>/dev/null || echo null)"
  jq -s -r --arg id "$id" --argjson e "$e" --argjson C "$(nsit_colors)" "$_NSIT_SHOW_JQ"'
    if length == 0 then (if $id == "" then "No history yet." else "No history for \($id)." end)
    else
      (if $e != null then ["\($C.b)\($e.id)\($C.x): \($e.text | one)  \($C.d)(\($e.status))\($C.x)"] else [] end)
      + [.[] | "\($C.d)\(.at | stamp)\($C.x)  "
              + (if $id == "" then "\((.id // "-") | pad(6)) " else "" end)
              + (.ev | verb | pad(14)) + (.detail // "" | one)]
      | join("\n")
    end'
}

# nsit_notices SID BEFORE : the history events added since this session last
# looked (or since BEFORE, the line count when the hook started, for a new
# session), as short lines for the person: the hook's systemMessage.
nsit_notices() {
  local sid="$1" before="$2" h f seen n
  [ -n "$sid" ] || return 0
  h="$(nsit_store)/history.jsonl"
  f="$(nsit_session_dir "$sid")/history.seen"
  # No history yet: everything that comes later in this session is new.
  if [ ! -f "$h" ]; then
    [ -f "$f" ] || { mkdir -p "${f%/*}" && printf '0\n' >"$f"; }
    return 0
  fi
  n="$(wc -l <"$h" | tr -d ' ')"
  seen="$before"
  [ -f "$f" ] && read -r seen <"$f"
  case "$seen" in '' | *[!0-9]*) seen="$n" ;; esac
  [ "$seen" -gt "$n" ] && seen="$n"
  mkdir -p "${f%/*}" && printf '%s\n' "$n" >"$f"
  [ "$n" -gt "$seen" ] || return 0
  sed -n "$((seen + 1)),${n}p" "$h" | jq -s -r --slurpfile idx "$(store_index)" "$_NSIT_SHOW_JQ"'
    (($idx[0] // []) | map({key: .id, value: (.text | one | fit(70))}) | from_entries) as $txt
    | map(select(.ev | IN("violation", "keep") | not)
      | (.id // "") as $i | ($txt[$i] // "") as $t | (.detail // "") as $d
      | if .ev == "add" then "saved \($i): \($t)"
        elif .ev == "supersede" then "\($i) \($d | sub("^by "; "replaced by ")): \($t)"
        elif .ev == "retire" then "retired \($i): \($t)" + (if $d != "" then " (\($d))" else "" end)
        elif .ev == "stale" then "\($i) may be out of date: \($d | sub("^missing: "; "")) is gone"
        elif .ev == "unstale" then "\($i) is current again: \($t)"
        elif .ev == "deny" then "blocked " + (if $d != "" then "`\($d | fit(60))` " else "" end) + "(\($i): \($t))"
        elif .ev == "allow" then "let one call through (\($i))"
        elif .ev == "allow-granted" then "allow \($i) noted: one matching call may run"
        elif .ev == "retire-granted" then "forget \($i) noted: Claude may now retire it"
        elif .ev == "rejected" then "refused to store a secret"
        else "\(.ev) \($i)" end)
    | if length > 5 then .[0:5] + ["…and \(length - 5) more: nsit history"] else . end
    | map("nsit · " + .) | join("\n")'
}
