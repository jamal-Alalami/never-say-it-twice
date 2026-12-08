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

# cmd_segments CMD : one simple command per line, as the shell would run
# it (best effort; a guard rail, not a sandbox).
#  - splits on && || ; | & ( ) { } ` and newlines outside quotes (not
#    the & of a redirection such as 2>&1 or &>);
#  - strips leading VAR=val assignments (quoted values too) and drops
#    "cd X" segments;
#  - unwraps the first word: a leading backslash or quotes, a directory
#    (/usr/bin/npm -> npm) and wrappers that run their argument (command,
#    builtin, exec, env, sudo, time, nice, nohup, xargs, with their flags;
#    `command -v X` is a lookup and stays as it is);
#  - looks inside `sh -c '...'` (and bash, zsh, dash), $(...) and `...`.
cmd_segments() {
  local depth="${2:-0}" line sub
  _cmd_split "$1" | while IFS= read -r line; do
    case "$line" in
      $'\001'*) [ "$depth" -lt 3 ] && cmd_segments "${line#?}" $((depth + 1)) ;;
      *) printf '%s\n' "$line" ;;
    esac
  done
  [ "$depth" -lt 3 ] || return 0
  printf '%s' "$1" | grep -oE '\$\([^()]*\)|`[^`]*`' | while IFS= read -r sub; do
    sub="${sub#\$(}"; sub="${sub%)}"; sub="${sub#\`}"; sub="${sub%\`}"
    cmd_segments "$sub" $((depth + 1))
  done
}

_cmd_split() {
  printf '%s' "$1" | awk '
    function rest(x) { sub(/^[^ \t]*[ \t]*/, "", x); return x }
    function first(x) { match(x, /^[^ \t]*/); return substr(x, 1, RLENGTH) }
    function emit(x,   w, f, inner, guard) {
      for (guard = 0; guard < 20; guard++) {
        gsub(/^[ \t]+|[ \t]+$/, "", x)
        if (match(x, /^[A-Za-z_][A-Za-z0-9_]*=("[^"]*"|\047[^\047]*\047|[^ \t]*)[ \t]+/)) { x = substr(x, RLENGTH + 1); continue }
        if (x ~ /^\\/) { x = substr(x, 2); continue }
        if (match(x, /^"[^"]*"/) || match(x, /^\047[^\047]*\047/)) { x = substr(x, 2, RLENGTH - 2) substr(x, RLENGTH + 1); continue }
        w = first(x)
        # command -v X only looks X up, it does not run it.
        if (w == "command" && first(rest(x)) ~ /^-[vV]$/) break
        if (w ~ /^(command|builtin|exec|env|sudo|time|nice|nohup|xargs)$/) {
          x = rest(x)
          while (x ~ /^-/) {
            f = first(x); x = rest(x)
            if (f ~ /^-(n|u|g|p|C|I|L|P|s)$/) x = rest(x)
          }
          continue
        }
        if (w ~ /\//) { sub(/^[^ \t]*\//, "", x); continue }
        break
      }
      if (x ~ /^cd([ \t]|$)/) return
      if (match(x, /^(ba|z|da)?sh[ \t]+-[a-z]*c[ \t]+/)) {
        inner = substr(x, RLENGTH + 1)
        if (inner ~ /^".*"$/ || inner ~ /^\047.*\047$/) inner = substr(inner, 2, length(inner) - 2)
        printf "\001%s\n", inner
        return
      }
      if (x != "") print x
    }
    { s = s $0 "\n" }
    END {
      n = length(s); q = ""; cur = ""
      for (i = 1; i <= n; i++) {
        c = substr(s, i, 1); d = substr(s, i, 2)
        if (q != "") { cur = cur c; if (c == q) q = ""; continue }
        if (c == "\\") { cur = cur d; i++; continue }
        if (c == "\"" || c == "\047") { q = c; cur = cur c; continue }
        if (d == "&&" || d == "||") { emit(cur); cur = ""; i++; continue }
        # & in a redirection (2>&1, &>, <&) is not a command separator.
        if (c == "&" && (cur ~ /[<>]$/ || substr(s, i + 1, 1) == ">")) { cur = cur c; continue }
        if (c ~ /[;|&(){}`\n]/) { emit(cur); cur = ""; continue }
        cur = cur c
      }
      emit(cur)
    }'
}

# The single jq pass over the index for a tool call. Inputs: $tool,
# $subj (command, or file path relative to the root), $segs (newline-
# separated segments), $file (true for file tools), $allowed / $shown
# (newline-separated ids), $block_after (config default).
# Output: {deny, allowed, remind, recall, touched, hit_ids}, or nothing
# when no entry is touched.
_NSIT_MATCH_JQ='
  def re($p): . as $s | try test($p) catch false;
  def tools: .check.tools // (if .check.tool then [.check.tool] else null end)
    // (if .check.paths then ["Edit", "Write", "MultiEdit"] else ["Bash"] end);
  def threshold: (.enforce // "remind") as $e
    | if $e == "block" then 0
      elif $e == "block_after" then (.block_after // $block_after)
      elif ($e | test("^block_after_[0-9]+$")) then ($e | ltrimstr("block_after_") | tonumber)
      else null end;
  # The files a Bash segment writes: redirect targets, the files of sed -i /
  # perl -i / tee / mv / rm / touch / truncate, the destination of cp /
  # install / ln, and git rm / mv / checkout / restore. Paths are made
  # relative to the project root; after a leading `cd DIR &&` a relative
  # path is also tried as DIR/path. Reading a file is never a write.
  def unq: gsub("^[\"\\x27]+|[\"\\x27]+$"; "");
  def norm: unq | ltrimstr($root + "/") | gsub("/\\./"; "/") | sub("^\\./"; "") | sub("/+$"; "");
  def args: .[1:] | map(select(startswith("-") | not));
  def wtargets: . as $s | [splits("\\s+")] | map(select(length > 0)) as $w
    | (($w[0] // "") | sub(".*/"; "")) as $c
    | ([$s | scan(">>?\\s*([^\\s;&|<>]+)") | .[0]]
       + (if ($c | IN("sed", "gsed", "perl")) and any($w[1:][]; test("^-[a-zA-Z]*i")) then ($w | args)
          elif ($c | IN("tee", "mv", "rm", "touch", "truncate", "unlink")) then ($w | args)
          elif ($c | IN("cp", "install", "ln")) then [$w[-1]]
          elif $c == "git" and (($w[1] // "") | IN("rm", "mv", "checkout", "restore")) then ($w[1:] | args)
          else [] end))
    | map(norm);
  (($raw | capture("^\\s*cd\\s+(?<d>[^\\s;&|]+)\\s*(&&|;)") | .d | norm) // "") as $cdir
  | ($segs | split("\n") | map(select(length > 0))) as $sg
  | ($allowed | split("\n")) as $al | ($shown | split("\n")) as $sh
  | (if $file then [$subj] else $sg end) as $targets
  | [$sg[] | wtargets[] | ., (select($cdir != "" and (startswith("/") | not)) | "\($cdir)/\(.)" | norm)] as $written
  | [.[] | select(.status == "live")] as $live
  | [$live[] | select(.check != null)
      | select(((tools | index([$tool])) != null
                and ((.check.pattern != null and (.check.pattern as $p | any($targets[]; re($p))))
                     or ($file and any((.check.path_re // [])[]; . as $p | $subj | re($p)))))
               # A freeze on files also covers Bash writing into them.
               or ($tool == "Bash" and any(tools[]; IN("Edit", "Write", "MultiEdit", "NotebookEdit"))
                   and any((.check.path_re // [])[]; . as $p | any($written[]; re($p)))))] as $hits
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
     hit_ids: [$hits[].id]}
  | if (.touched | length) == 0 then empty else . end'
