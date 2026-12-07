# Secret scrubbing in bash: thin wrappers around lib/scrub.jq.
# Needs NSIT_HOME (set by bin/nsit) or falls back to this file's folder.

_nsit_lib() { printf '%s\n' "${NSIT_HOME:+$NSIT_HOME/lib}"; }
_nsit_scrub_lib() {
  local d
  d="$(_nsit_lib)"
  [ -n "$d" ] && [ -f "$d/scrub.jq" ] && { printf '%s\n' "$d"; return; }
  (cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
}

# scrub_env_values : JSON array of values (6+ characters) from the project's
# .env files, skipping *.example, *.sample and *.template. A plain
# lower-case word of 12 letters or less (production, development) is
# skipped too, since it appears in ordinary text, unless its key looks
# secret (PASS, SECRET, TOKEN, KEY, CREDENTIAL, AUTH, PRIVATE): those
# values are always redacted. Held in memory by the caller only; never
# written anywhere.
scrub_env_values() {
  local root f tab
  root="$(nsit_root)"
  tab="$(printf '\t')"
  for f in "$root"/.env "$root"/.env.*; do
    [ -f "$f" ] || continue
    case "$f" in *.example | *.sample | *.template) continue ;; esac
    sed -n -e "s/^[[:space:]]*\(export[[:space:]]\{1,\}\)\{0,1\}\([A-Za-z_][A-Za-z0-9_]*\)[[:space:]]*=[[:space:]]*/\2$tab/p" "$f"
  done | jq -R -s -c '
    split("\n") | map(select(contains("\t")) | split("\t") | {k: .[0], v: (.[1:] | join("\t"))}
      | .v |= (sub("^\"(?<x>.*)\"\\s*$"; "\(.x)") | sub("^\u0027(?<x>.*)\u0027\\s*$"; "\(.x)"))
      | select((.v | length) >= 6)
      | select((.k | test("PASS|SECRET|TOKEN|KEY|CREDENTIAL|AUTH|PRIVATE"; "i")) or (.v | test("^[a-z]{1,12}$") | not))
      | .v) | unique'
}

# scrub_text : stdin to stdout, with secrets redacted.
scrub_text() {
  jq -R -s -j -L "$(_nsit_scrub_lib)" --argjson e "$(scrub_env_values)" \
    'include "scrub"; scrub($e)'
}

# scrub_json : stdin JSON to stdout JSON, with every string value redacted.
scrub_json() {
  jq -c -L "$(_nsit_scrub_lib)" --argjson e "$(scrub_env_values)" \
    'include "scrub"; walk(if type == "string" then scrub($e) else . end)'
}

# scrub_audit FILE... : prints the names of files holding a secret, never the
# values. Returns 3 if any file has a hit, 0 otherwise.
scrub_audit() {
  local f e rc=0 lib
  e="$(scrub_env_values)"
  lib="$(_nsit_scrub_lib)"
  for f in "$@"; do
    [ -f "$f" ] || continue
    if [ "$(jq -R -s -L "$lib" --argjson e "$e" 'include "scrub"; has_secret($e)' "$f")" = "true" ]; then
      printf '%s\n' "$f"
      rc=3
    fi
  done
  return "$rc"
}

# nsit_audit : audits the store, the rendered rules and the CLAUDE.md block.
# Prints {"clean": bool, "files": [relative paths]}; returns 3 on any hit.
nsit_audit() {
  local root tmp hits rc=0 f
  root="$(nsit_root)"
  tmp="$(mktemp "${TMPDIR:-/tmp}/nsit-audit.XXXXXX")"
  hits="$(
    {
      for f in "$root/.claude/nsit" "$root/.claude/rules/nsit"; do
        [ -d "$f" ] && find "$f" -type f ! -name '*.tmp.*'
      done
    } | while IFS= read -r f; do scrub_audit "$f"; done
    if [ -f "$root/CLAUDE.md" ]; then
      awk '/<!-- nsit:begin -->/{on=1} on{print} /<!-- nsit:end -->/{on=0}' "$root/CLAUDE.md" >"$tmp"
      scrub_audit "$tmp" >/dev/null && : || printf '%s\n' "$root/CLAUDE.md"
    fi
  )"
  rm -f "$tmp"
  [ -n "$hits" ] && rc=3
  printf '%s\n' "$hits" | sed -e "s#^$root/##" -e '/^$/d' |
    jq -R -s -c '{clean: (split("\n") | map(select(length > 0)) | length == 0), files: (split("\n") | map(select(length > 0)))}'
  return "$rc"
}
