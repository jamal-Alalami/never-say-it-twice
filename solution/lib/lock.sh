# One writer at a time, using mkdir (atomic, and there is no flock on macOS).

# _lock_age DIR : seconds since DIR was last changed (0 if unknown).
_lock_age() {
  local m
  m="$(stat -f %m "$1" 2>/dev/null || stat -c %Y "$1" 2>/dev/null)" || { echo 0; return; }
  echo $(($(date +%s) - m))
}

# with_lock CMD... : runs CMD while holding <store>/.lock and returns its exit
# code. Waits up to NSIT_LOCK_WAIT tenths of a second (default 20) and returns
# 75 if the lock can't be taken. A lock older than NSIT_LOCK_STALE seconds
# (default 10, far longer than any nsit write) was left by a killed process
# and is broken.
with_lock() {
  local store lock tries=0 max="${NSIT_LOCK_WAIT:-20}" rc
  store="$(nsit_store)"
  lock="$store/.lock"
  mkdir -p "$store" || return 75
  until mkdir "$lock" 2>/dev/null; do
    if [ -d "$lock" ] && [ "$(_lock_age "$lock")" -gt "${NSIT_LOCK_STALE:-10}" ]; then
      rmdir "$lock" 2>/dev/null
      continue
    fi
    tries=$((tries + 1))
    [ "$tries" -ge "$max" ] && return 75
    sleep 0.1
  done
  trap 'rmdir "$lock" 2>/dev/null; exit 130' INT TERM HUP
  "$@"
  rc=$?
  rmdir "$lock" 2>/dev/null
  trap - INT TERM HUP
  return "$rc"
}
