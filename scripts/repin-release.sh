#!/usr/bin/env bash
# One-time move from `@<sha> # main` pins to release pins, and a manual fallback when Renovate is
# behind: rewrites every ecleangg/.github and ecleangg/.github-private `uses:` pin in the given
# checkouts to the commit of a release tag, with a `# <tag>` comment. Needs gh. Does not commit.
#   scripts/repin-release.sh <.github tag> <.github-private tag> <repo dir>...   e.g. v1.0.0 v1.0.0 ../booky
set -euo pipefail
[ "$#" -ge 3 ] || { sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
public_tag=$1 private_tag=$2; shift 2
sha() { gh api "repos/ecleangg/$1/commits/$2" --jq .sha; }
public_sha=$(sha .github "$public_tag") private_sha=$(sha .github-private "$private_tag")
for dir in "$@"; do
  for sub in .github workflow-templates; do
    [ -d "$dir/$sub" ] || continue
    find "$dir/$sub" -type f \( -name '*.yml' -o -name '*.yaml' \) -print0 |
      xargs -0 perl -pi -e "
        s{(ecleangg/\.github-private/\S+@)[0-9a-f]{40}( # \S+)}{\${1}$private_sha # $private_tag};
        s{(ecleangg/\.github/\S+@)[0-9a-f]{40}( # \S+)}{\${1}$public_sha # $public_tag};"
  done
  echo "$dir: pinned to .github $public_tag ($public_sha), .github-private $private_tag ($private_sha)"
done
