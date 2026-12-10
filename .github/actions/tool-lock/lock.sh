#!/usr/bin/env bash
# acquire|release for actions/tool-lock. A holder process owns the flock (fd 9) for up to 30 minutes;
# killing it releases the lock. Without flock (Windows Git Bash) a mkdir lock stands in.
set -uo pipefail
root="${RUNNER_TOOL_CACHE:-}"
[ -n "$root" ] || { echo "held=false" >> "$GITHUB_OUTPUT"; exit 0; }
name="$(printf '%s' "$LOCK_NAME" | tr -c 'A-Za-z0-9._-' '_')"
dir="$root/.locks"
pidfile="$RUNNER_TEMP/tool-lock-$name.pid"
case "$1" in
  release)
    if [ -f "$pidfile" ]; then
      kill "$(cat "$pidfile")" 2> /dev/null || true
      rm -f "$pidfile"
    fi
    if [ -d "$dir/$name.d" ] && [ -f "$RUNNER_TEMP/tool-lock-$name.mk" ]; then rmdir "$dir/$name.d" 2> /dev/null || true; rm -f "$RUNNER_TEMP/tool-lock-$name.mk"; fi
    ;;
  acquire)
    # shellcheck disable=SC2086 # The marker is a glob.
    if [ -n "${DONE_MARKER:-}" ] && compgen -G "$DONE_MARKER" > /dev/null; then echo "held=false" >> "$GITHUB_OUTPUT"; exit 0; fi
    mkdir -p "$dir" && chmod g+rwx "$dir" 2> /dev/null || true
    ready="$RUNNER_TEMP/tool-lock-$name.ready"
    rm -f "$ready"
    deadline=$((SECONDS + ${WAIT_MIN:-10} * 60))
    if command -v flock > /dev/null; then
      # The holder keeps fd 9 (the lock) across the exec into sleep; setsid detaches it from the step.
      setsid bash -c 'exec 9> "$1"; flock 9 && : > "$2" && exec sleep 1800' _ "$dir/$name.lock" "$ready" > /dev/null 2>&1 &
      echo "$!" > "$pidfile"
      while [ ! -f "$ready" ]; do
        if [ "$SECONDS" -ge "$deadline" ]; then
          kill "$(cat "$pidfile")" 2> /dev/null || true; rm -f "$pidfile"
          echo "::warning::Tool lock $name not free after ${WAIT_MIN:-10} minutes; installing without it."
          echo "held=false" >> "$GITHUB_OUTPUT"; exit 0
        fi
        sleep 0.2
      done
    else
      until mkdir "$dir/$name.d" 2> /dev/null; do
        # A lock directory untouched for 30 minutes is a dead job's.
        if [ -n "$(find "$dir/$name.d" -maxdepth 0 -mmin +30 2> /dev/null)" ]; then rmdir "$dir/$name.d" 2> /dev/null || true; continue; fi
        [ "$SECONDS" -lt "$deadline" ] || { echo "::warning::Tool lock $name not free; installing without it."; echo "held=false" >> "$GITHUB_OUTPUT"; exit 0; }
        sleep 1
      done
      : > "$RUNNER_TEMP/tool-lock-$name.mk"
    fi
    echo "Tool lock $name taken after ${SECONDS}s of this step."
    echo "held=true" >> "$GITHUB_OUTPUT"
    ;;
esac
