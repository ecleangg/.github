#!/usr/bin/env bash
# Picks the backend for local-cache/restore and /save: the runner's disk when CI_LOCAL_CACHE
# names a writable directory (the ecleangg self-hosted runners set it), actions/cache otherwise.
set -euo pipefail
local=false
if [ "$INPUT_BACKEND" != remote ] && [ -n "${CI_LOCAL_CACHE:-}" ] && [ -d "$CI_LOCAL_CACHE" ] && [ -w "$CI_LOCAL_CACHE" ]; then
  local=true
fi
[ "$INPUT_BACKEND" != local ] || [ "$local" = true ] || { echo "::error::backend local, but CI_LOCAL_CACHE is not a writable directory"; exit 1; }
echo "local=$local" >> "$GITHUB_OUTPUT"
# actions/cache resolves relative paths against the workspace, not working-directory, and refuses a path with a
# `.` segment ("Relative pathing '.' and '..' is not allowed": the save then does nothing). rust-ci passes
# "<workspace>/." as the working directory, so drop trailing `/.` and `/` before joining.
wd="$INPUT_WORKING_DIRECTORY"
while [ "${wd%/.}" != "$wd" ] || { [ "${wd%/}" != "$wd" ] && [ "$wd" != / ]; }; do
  wd="${wd%/.}"
  [ "$wd" = / ] || wd="${wd%/}"
done
{
  echo "paths<<ECLEAN_PATHS_EOF"
  while IFS= read -r p; do
    p="${p#"${p%%[![:space:]]*}"}"
    [ -n "$p" ] || continue
    while [ "${p#./}" != "$p" ]; do p="${p#./}"; done
    printf '%s/%s\n' "${wd%/}" "$p"
  done <<< "$INPUT_PATH"
  echo "ECLEAN_PATHS_EOF"
} >> "$GITHUB_OUTPUT"
