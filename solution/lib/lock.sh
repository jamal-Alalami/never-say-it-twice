# One writer at a time, using mkdir (atomic, and there is no flock on macOS).

# with_lock CMD... : runs CMD while holding <store>/.lock and returns its exit
# code. Waits up to NSIT_LOCK_WAIT tenths of a second (default 20) and returns
# 75 if the lock can't be taken.
with_lock() {
  local store lock tries=0 max="${NSIT_LOCK_WAIT:-20}" rc
  store="$(nsit_store)"
  lock="$store/.lock"
  mkdir -p "$store" || return 75
  until mkdir "$lock" 2>/dev/null; do
    tries=$((tries + 1))
    [ "$tries" -ge "$max" ] && return 75
    sleep 0.1
  done
  "$@"
  rc=$?
  rmdir "$lock" 2>/dev/null
  return "$rc"
}
