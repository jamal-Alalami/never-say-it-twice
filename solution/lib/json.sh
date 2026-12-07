# Entry files: markdown with JSON frontmatter between two `---` lines.
# JSON is valid YAML, so the file still reads as ordinary frontmatter,
# and jq parses it without a YAML parser in bash.

# fm_read FILE : prints the frontmatter JSON.
fm_read() {
  awk 'NR == 1 && $0 == "---" { inside = 1; next }
       inside && $0 == "---" { exit }
       inside { print }' "$1"
}

# fm_body FILE : prints everything after the closing fence.
fm_body() {
  awk 'fences < 2 && $0 == "---" { fences++; next }
       fences >= 2 { print }' "$1"
}

# fm_write FILE JSON BODY : writes atomically (temp file, then mv).
# Returns 2, writing nothing, if JSON doesn't parse.
fm_write() {
  local file="$1" json="$2" body="$3" pretty tmp
  pretty="$(printf '%s' "$json" | jq . 2>/dev/null)" || return 2
  [ -n "$pretty" ] || return 2
  tmp="$file.tmp.$$"
  { printf -- '---\n%s\n---\n' "$pretty"; printf '%s\n' "$body"; } >"$tmp" && mv "$tmp" "$file"
}
