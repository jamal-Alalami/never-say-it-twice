# Rendering: path-scoped entries become native rule files that Claude Code
# loads when a matching file is touched; project-wide entries go in a
# managed block in CLAUDE.md. Everything rendered is scrubbed. Lines the
# person wrote in CLAUDE.md are never touched.

NSIT_BEGIN='<!-- nsit:begin -->'
NSIT_END='<!-- nsit:end -->'

# render_rules : one .claude/rules/nsit/<id>.md per live path-scoped entry;
# files of any other id in that folder are deleted.
render_rules() {
  local dir live ids f id
  dir="$(nsit_root)/.claude/rules/nsit"
  live="$(store_list live | jq -c '[.[] | select((.scope.paths // []) | length > 0)]')"
  ids=" $(printf '%s' "$live" | jq -r '.[].id' | tr '\n' ' ') "
  if [ -d "$dir" ]; then
    for f in "$dir"/*.md; do
      [ -f "$f" ] || continue
      id="$(basename "$f" .md)"
      case "$ids" in *" $id "*) ;; *) rm -f "$f" ;; esac
    done
  fi
  [ "$ids" = "  " ] && return 0
  mkdir -p "$dir"
  printf '%s' "$live" | jq -c '.[]' | while IFS= read -r e; do
    id="$(printf '%s' "$e" | jq -r .id)"
    case "$id" in [DRLF]-[0-9][0-9][0-9]) ;; *) continue ;; esac # never a path
    printf '%s' "$e" | jq -r '
      def expiry: .expires // {} | if (.kind // "manual") == "manual" then ""
        else " Expires: \(.kind | sub("^until_"; "until ") | gsub("_"; " ")) \(.date // .branch // .path // .pattern // "")." end;
      "---", "paths:", (.scope.paths[] | "  - " + tojson), "---", .text, "",
      "Why: \(.why) (\(.said_by), \(.at[0:10]), \(.id)).\(expiry)"' | scrub_text >"$dir/$id.md.tmp.$$" &&
      mv "$dir/$id.md.tmp.$$" "$dir/$id.md"
  done
}

# _claude_block : the block text (markers included, LF endings), or nothing
# when there are no project-wide entries.
_claude_block() {
  local cap
  cap="$(nsit_config block_lines)"
  store_list live | jq -r --argjson cap "$cap" --arg b "$NSIT_BEGIN" --arg e "$NSIT_END" '
    [.[] | select(((.scope.paths // []) + (.scope.commands // []) + (.scope.topics // [])) | length == 0)]
    | sort_by(.last_used // "") | reverse | sort_by(-(.violations // 0))
    | map("- \(.text | split("\n") | join(" ")) — \(.why) (\(.said_by), \(.at[0:10]), \(.id))") as $l
    | if ($l | length) == 0 then empty
      else ($cap - 3) as $room
      | (if ($l | length) <= $room then $l
         else $l[0:($room - 1)] + ["- +\(($l | length) - $room + 1) more: run `nsit recall`"] end) as $shown
      | $b, "## Project memory (nsit)", $shown[], $e end' | scrub_text
}

# render_claude_block : rewrites the managed block in CLAUDE.md, keeping
# every other line, CRLF endings and a missing final newline as they were.
render_claude_block() {
  local md block tmp crlf=0 nl=1 has=0
  md="$(nsit_root)/CLAUDE.md"
  block="$(_claude_block)"
  if [ -f "$md" ]; then
    # Only whole lines count as markers, so prose that mentions them is
    # left alone. Anything but one begin line before one end line (or
    # none at all) is malformed: the file is not touched.
    has="$(awk -v b="$NSIT_BEGIN" -v e="$NSIT_END" '
      { sub(/\r$/, "") } $0 == b { nb++; if (!lb) lb = NR } $0 == e { ne++; if (!le) le = NR }
      END { if (!nb && !ne) print 0; else if (nb == 1 && ne == 1 && lb < le) print 1; else print 2 }' "$md")"
    if [ "$has" = 2 ]; then
      echo "nsit: CLAUDE.md has unmatched nsit markers; the block was not updated" >&2
      return 0
    fi
    grep -q $'\r$' "$md" && crlf=1
    [ -s "$md" ] && [ "$(tail -c1 "$md" | od -An -c | tr -d ' ')" != '\n' ] && nl=0
  fi
  [ -z "$block" ] && [ "$has" = 0 ] && return 0
  [ -z "$block" ] && block="$NSIT_BEGIN"$'\n'"$NSIT_END"
  tmp="$md.tmp.$$"
  {
    if [ "$has" = 1 ]; then
      BLOCK="$block" awk -v b="$NSIT_BEGIN" -v e="$NSIT_END" '
        { line = $0; sub(/\r$/, "", line) }
        line == b && !done { print ENVIRON["BLOCK"]; skip = 1; next }
        skip && line == e { skip = 0; done = 1; next }
        !skip { sub(/\r$/, ""); print }' "$md"
    else
      if [ -s "$md" ]; then
        tr -d '\r' <"$md"
        [ "$nl" = 0 ] && echo
        echo
      fi
      printf '%s\n' "$block"
    fi
  } | if [ "$crlf" = 1 ]; then sed $'s/$/\r/'; else cat; fi >"$tmp" || { rm -f "$tmp"; return 1; }
  [ "$nl" = 0 ] && perl -0 -pi -e 's/\r?\n\z//' "$tmp"
  mv "$tmp" "$md"
}

render_all() {
  render_rules
  render_claude_block
}
