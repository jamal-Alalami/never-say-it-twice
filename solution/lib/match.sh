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
