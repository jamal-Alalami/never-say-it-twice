# Path and command matching.

# glob_to_re GLOB : an anchored ERE for a project-relative path glob.
#   **/ any number of folders (including none)   ** anything
#   *   anything but "/"                         ?  one character but "/"
#   a trailing "/" matches everything below that folder.
# Every other regex character is literal.
glob_to_re() {
  local g="$1" out="" c i=0 n
  n=${#g}
  while [ "$i" -lt "$n" ]; do
    c="${g:$i:1}"
    if [ "$c" = "*" ] && [ "${g:$((i + 1)):1}" = "*" ]; then
      if [ "${g:$((i + 2)):1}" = "/" ]; then out="$out(.*/)?"; i=$((i + 3))
      else out="$out.*"; i=$((i + 2)); fi
      continue
    fi
    case "$c" in
      '*') out="$out[^/]*" ;;
      '?') out="$out[^/]" ;;
      '.' | '+' | '(' | ')' | '[' | ']' | '{' | '}' | '^' | '$' | '|' | '\') out="$out\\$c" ;;
      *) out="$out$c" ;;
    esac
    i=$((i + 1))
  done
  case "$g" in */) out="$out.*" ;; esac
  printf '^%s$\n' "$out"
}

# cmd_segments CMD : one simple command per line. Splits on && || ; | and
# newlines outside quotes (best effort), strips leading VAR=val
# assignments, drops "cd X" segments, trims whitespace.
cmd_segments() {
  printf '%s' "$1" | awk '
    function emit(x) {
      gsub(/^[ \t]+|[ \t]+$/, "", x)
      while (match(x, /^[A-Za-z_][A-Za-z0-9_]*=[^ \t]*[ \t]+/)) x = substr(x, RLENGTH + 1)
      if (x ~ /^cd([ \t]|$)/) return
      if (x != "") print x
    }
    { s = s $0 "\n" }
    END {
      n = length(s); q = ""; cur = ""
      for (i = 1; i <= n; i++) {
        c = substr(s, i, 1); d = substr(s, i, 2)
        if (q != "") { cur = cur c; if (c == q) q = ""; continue }
        if (c == "\"" || c == "\047") { q = c; cur = cur c; continue }
        if (d == "&&" || d == "||") { emit(cur); cur = ""; i++; continue }
        if (c == ";" || c == "|" || c == "\n") { emit(cur); cur = ""; continue }
        cur = cur c
      }
      emit(cur)
    }'
}

# The single jq pass over the index for a tool call. Inputs: $tool,
# $subj (command, or file path relative to the root), $segs (newline-
# separated segments), $file (true for file tools), $allowed / $shown
# (newline-separated ids), $block_after (config default).
# Output: {deny, allowed, remind, recall}, each a list of entries.
_NSIT_MATCH_JQ='
  def re($p): . as $s | try test($p) catch false;
  def tools: .check.tools // (if .check.tool then [.check.tool] else null end)
    // (if .check.paths then ["Edit", "Write", "MultiEdit"] else ["Bash"] end);
  def threshold: (.enforce // "remind") as $e
    | if $e == "block" then 0
      elif $e == "block_after" then (.block_after // $block_after)
      elif ($e | test("^block_after_[0-9]+$")) then ($e | ltrimstr("block_after_") | tonumber)
      else null end;
  ($segs | split("\n") | map(select(length > 0))) as $sg
  | ($allowed | split("\n")) as $al | ($shown | split("\n")) as $sh
  | (if $file then [$subj] else $sg end) as $targets
  | [.[] | select(.status == "live")] as $live
  | [$live[] | select(.check != null and (tools | index([$tool])) != null)
      | select((.check.pattern != null and (.check.pattern as $p | any($targets[]; re($p))))
               or ($file and any((.check.path_re // [])[]; . as $p | $subj | re($p))))] as $hits
  | [$hits[] | . + {enforced: (threshold as $t | $t != null and (.violations // 0) >= $t)}] as $hits
  | {deny: [$hits[] | select(.enforced and (.id | IN($al[]) | not))],
     allowed: [$hits[] | select(.enforced and (.id | IN($al[])))],
     remind: [$hits[] | select(.enforced | not)],
     recall: (if $file then [] else
       [$live[] | select((.scope.commands // []) | length > 0)
        | select(any(.scope.commands[]; . as $p | any($sg[]; re($p))))
        | select(.id | IN($sh[]) | not)] end),
     touched: ([$hits[].id] + (if $file then [] else
       [$live[] | select((.scope.commands // []) | length > 0)
        | select(any(.scope.commands[]; . as $p | any($sg[]; re($p)))) | .id] end) | unique),
     hit_ids: [$hits[].id]}'
