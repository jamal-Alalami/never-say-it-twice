# Expiry conditions and anchors (Job 2). Everything here is read-only git
# and file tests; no git means "unknown" for the git kinds, never an error.

_git() { git -C "$(nsit_root)" "$@" 2>/dev/null; }
_has_git() { _git rev-parse --git-dir >/dev/null; }

# _default_branch : origin's HEAD branch, else a local main, master or
# trunk, else the current branch.
_default_branch() {
  local b
  b="$(_git symbolic-ref --short refs/remotes/origin/HEAD)" && { printf '%s\n' "${b#origin/}"; return; }
  for b in main master trunk; do
    _git rev-parse --verify -q "refs/heads/$b" >/dev/null && { printf '%s\n' "$b"; return; }
  done
  _git rev-parse --abbrev-ref HEAD
}

# _ere_escape TEXT : TEXT with ERE metacharacters escaped.
_ere_escape() { printf '%s' "$1" | sed 's/[][\.*^$+?(){}|/]/\\&/g'; }

# branch_capture EXPIRES_JSON : for until_branch_merged, fills in "into"
# (the default branch) and "into_at" (its commit now), so a branch already
# contained at capture, or merged before, does not count. Other kinds pass
# through unchanged.
branch_capture() {
  local e="$1" into at
  [ "$(printf '%s' "$e" | jq -r '.kind // ""')" = until_branch_merged ] && _has_git || { printf '%s' "$e"; return; }
  into="$(printf '%s' "$e" | jq -r '.into // empty')"
  [ -z "$into" ] && into="$(_default_branch)"
  at="$(_git rev-parse --verify -q "$into^{commit}" || true)"
  printf '%s' "$e" | jq -c --arg i "$into" --arg a "$at" '.into = $i | if $a != "" then .into_at = $a else . end'
}

# cond_met EXPIRES_JSON [CAPTURE_COMMIT] : true | false | unknown.
# CAPTURE_COMMIT (the entry's .commit) keeps history from before the rule
# from counting: a branch already contained in it, or an older commit
# message, does not end the rule.
cond_met() {
  local e="$1" since="${2:-}" kind v root into tip base
  kind="$(printf '%s' "$e" | jq -r '.kind // "manual"')"
  root="$(nsit_root)"
  case "$kind" in
    manual) echo false ;;
    until_date)
      v="$(printf '%s' "$e" | jq -r '.date // empty')"
      [ -z "$v" ] && { echo unknown; return; }
      [ "$(date -u +%Y-%m-%d)" \> "$v" ] || [ "$(date -u +%Y-%m-%d)" = "$v" ] && echo true || echo false ;;
    until_file_exists | until_file_gone)
      v="$(printf '%s' "$e" | jq -r '.path // empty')"
      [ -z "$v" ] && { echo unknown; return; }
      if [ -e "$root/$v" ]; then
        [ "$kind" = until_file_exists ] && echo true || echo false
      else
        [ "$kind" = until_file_gone ] && echo true || echo false
      fi ;;
    until_branch_merged)
      _has_git || { echo unknown; return; }
      v="$(printf '%s' "$e" | jq -r '.branch // empty')"
      [ -z "$v" ] && { echo unknown; return; }
      into="$(printf '%s' "$e" | jq -r '.into // empty')"
      [ -z "$into" ] && into="$(_default_branch)"
      # base: what "into" held when the rule was made (older entries: the
      # capture commit). Anything already in it does not end the rule.
      base="$(printf '%s' "$e" | jq -r '.into_at // empty')"
      [ -z "$base" ] && base="$since"
      [ -n "$base" ] && ! _git rev-parse --verify -q "$base^{commit}" >/dev/null && base=""
      tip="$(_git rev-parse --verify -q "refs/heads/$v^{commit}" || _git rev-parse --verify -q "refs/remotes/origin/$v^{commit}")"
      if [ -n "$tip" ]; then
        [ "$v" = "$into" ] && { echo unknown; return; }
        if [ -n "$base" ] && _git merge-base --is-ancestor "$tip" "$base"; then echo false; return; fi
        _git merge-base --is-ancestor "$tip" "$into" && echo true || echo false
      else
        # The branch is gone (deleted after merging, or never fetched): look
        # for a merge of exactly that name made after the rule.
        [ -z "$base" ] && { echo false; return; }
        [ -n "$(_git log -1 --format=%H -E --grep="^Merge (branch|pull request|remote-tracking branch).*[ '/]$(_ere_escape "$v")('|\$| )" "$base..$into")" ] && echo true || echo false
      fi ;;
    until_commit_matches)
      _has_git || { echo unknown; return; }
      v="$(printf '%s' "$e" | jq -r '.pattern // empty')"
      [ -z "$v" ] && { echo unknown; return; }
      if [ -n "$since" ] && _git rev-parse --verify -q "$since^{commit}" >/dev/null; then
        [ -n "$(_git log -1 --format=%H -E --grep="$v" "$since..HEAD")" ] && echo true || echo false
      else
        [ -n "$(_git log -1 --format=%H -E --grep="$v")" ] && echo true || echo false
      fi ;;
    *) echo unknown ;;
  esac
}

# anchors_missing ANCHORS_JSON : JSON array of the anchors not found.
# A plain string is a path from the root; "sym:<text>" is searched in the
# project's files, leaving out nsit's own files and CLAUDE.md.
anchors_missing() {
  local root a s
  root="$(nsit_root)"
  printf '%s' "${1:-[]}" | jq -r '.[]? | strings' | while IFS= read -r a; do
    case "$a" in
      sym:*)
        s="${a#sym:}"
        if _has_git; then
          _git grep -qF --untracked -e "$s" -- . ':(exclude).claude/nsit' ':(exclude).claude/rules/nsit' ':(exclude)CLAUDE.md' || printf '%s\n' "$a"
        else
          grep -rqF --exclude-dir=.git --exclude-dir=nsit --exclude=CLAUDE.md -e "$s" "$root" 2>/dev/null || printf '%s\n' "$a"
        fi ;;
      *) [ -e "$root/$a" ] || printf '%s\n' "$a" ;;
    esac
  done | jq -R -s -c 'split("\n") | map(select(length > 0))'
}

anchors_ok() { [ "$(anchors_missing "$1")" = "[]" ] && echo true || echo false; }

# check_all : retire met conditions, mark stale / unstale by anchors, then
# re-render. Prints {retired:[{id,text,why}], stale:[{id,text,missing}], unstale:[ids]}.
check_all() {
  local entries e id status met missing retired="[]" stale="[]" unstale="[]"
  # Only entries with something to evaluate: a condition or anchors.
  entries="$(store_list | jq -c '.[] | select(.status == "live" or .status == "stale")
    | select(((.expires.kind // "manual") != "manual") or ((.anchors // []) | length > 0))')"
  local NSIT_BATCH=1
  export NSIT_BATCH
  while IFS= read -r e; do
    [ -n "$e" ] || continue
    id="$(printf '%s' "$e" | jq -r .id)"
    status="$(printf '%s' "$e" | jq -r .status)"
    met="$(cond_met "$(printf '%s' "$e" | jq -c '.expires // {}')" "$(printf '%s' "$e" | jq -r '.commit // empty')")"
    if [ "$met" = true ]; then
      store_set "$id" '.status = "retired"' retire "condition met: $(printf '%s' "$e" | jq -r "$_NSIT_SHOW_JQ"'[ends][0] // .expires.kind')"
      retired="$(printf '%s' "$retired" | jq -c --argjson e "$e" '. + [$e | {id, text, why}]')"
      continue
    fi
    missing="$(anchors_missing "$(printf '%s' "$e" | jq -c '.anchors // []')")"
    if [ "$status" = live ] && [ "$missing" != "[]" ]; then
      store_set "$id" '.status = "stale"' stale "missing: $(printf '%s' "$missing" | jq -r 'join(", ")')"
      stale="$(printf '%s' "$stale" | jq -c --argjson e "$e" --argjson m "$missing" '. + [$e | {id, text, missing: $m}]')"
    elif [ "$status" = stale ] && [ "$missing" = "[]" ]; then
      store_set "$id" '.status = "live"' unstale "anchors found again"
      unstale="$(printf '%s' "$unstale" | jq -c --arg id "$id" '. + [$id]')"
    fi
  done <<EOF2
$entries
EOF2
  NSIT_BATCH=
  store_index >/dev/null
  render_all
  jq -nc --argjson r "$retired" --argjson s "$stale" --argjson u "$unstale" '{retired: $r, stale: $s, unstale: $u}'
}
