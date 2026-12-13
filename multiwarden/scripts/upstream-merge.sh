#!/usr/bin/env bash
# Multiwarden: merges upstream's changes between two upstream commits into the checked-out branch.
#
#   multiwarden/scripts/upstream-merge.sh <last-synced-upstream-commit> <new-upstream-commit>
#
# Multiwarden's history starts from a snapshot of upstream, so upstream's commits are not
# ancestors of ours. Instead of applying a patch (which `git apply` drops entirely when a single
# file cannot be applied), this runs a real 3-way merge with `git merge-tree`:
#   base   = upstream at <last>, without the paths in multiwarden/upstream-removed-paths
#   theirs = upstream at <new>,  without those paths
#   ours   = HEAD
# Every upstream change lands; files that both sides changed get conflict markers.
# The result is staged (not committed). Conflicted paths are written to the file named by
# $CONFLICTS_FILE (default /tmp/conflicts.txt), one per line.
# Exit code: 0 clean, 1 conflicts, anything else an error.
set -euo pipefail

last="$1"
new="$2"
conflicts_file="${CONFLICTS_FILE:-/tmp/conflicts.txt}"
root="$(git rev-parse --show-toplevel)"
cd "$root"

if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  echo "upstream-merge: the working tree has uncommitted changes" >&2
  exit 2
fi

patterns=()
while read -r path; do
  patterns+=("$path")
done < <(grep -v '^#' multiwarden/upstream-removed-paths | grep -v '^[[:space:]]*$')

# A commit with upstream's tree at $1, minus the removed paths.
filtered_commit() {
  local index tree
  index="$(mktemp)"
  rm -f "$index"
  GIT_INDEX_FILE="$index" git read-tree "$1"
  if [ "${#patterns[@]}" -gt 0 ]; then
    GIT_INDEX_FILE="$index" git rm -r -q -f --cached --ignore-unmatch -- "${patterns[@]}" > /dev/null
  fi
  tree="$(GIT_INDEX_FILE="$index" git write-tree)"
  rm -f "$index"
  git -c user.name=multiwarden -c user.email=multiwarden@localhost \
    commit-tree "$tree" -m "upstream $1 (filtered)"
}

base="$(filtered_commit "$last")"
theirs="$(filtered_commit "$new")"

set +e
git merge-tree --write-tree --name-only --no-messages --merge-base="$base" HEAD "$theirs" \
  > /tmp/merge-tree.out
status=$?
set -e
if [ "$status" -gt 1 ]; then
  echo "upstream-merge: git merge-tree failed" >&2
  cat /tmp/merge-tree.out >&2
  exit "$status"
fi

tree="$(head -n 1 /tmp/merge-tree.out)"
tail -n +2 /tmp/merge-tree.out | sed '/^$/d' | sort -u > "$conflicts_file"

# Bring the merged tree (conflict markers included) into the index and the working tree.
git read-tree -m -u HEAD "$tree"

if [ "$status" -eq 1 ]; then
  echo "upstream-merge: $(wc -l < "$conflicts_file") file(s) with conflicts:"
  sed 's/^/  /' "$conflicts_file"
  exit 1
fi
echo "upstream-merge: merged cleanly"
