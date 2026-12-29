#!/bin/bash
# Tests the commit message check in scripts/ship.sh, through the same command the git hook runs.
set -euo pipefail
cd "$(dirname "$0")/.."

file="$(mktemp)"
trap 'rm -f "$file"' EXIT
failures=0

# expect <accept|refuse> <what it covers> <message>
expect() {
  local result=accept
  printf '%s\n' "$3" >"$file"
  scripts/ship.sh check "$file" 2>/dev/null || result=refuse
  if [ "$result" = "$1" ]; then
    echo "ok: $2"
  else
    echo "FAILED: $2 (expected $1, got $result)" >&2
    failures=$((failures + 1))
  fi
}

trailer="Co-Authored-By: Someone <someone@example.com>"

expect accept "a conventional subject" "feat(song): sing when a pull request is merged"
expect accept "a subject with a body" $'fix: stay quiet in calls\n\nThe microphone check looked at the wrong device.'
expect refuse "a subject without a type" "sing when a pull request is merged"
expect refuse "a subject that ends with a period" "fix: stay quiet in calls."
expect refuse "a subject over 72 characters" "fix: $(printf 'a%.0s' {1..80})"
expect refuse "a subject with accented letters" "fix: silêncio nas chamadas"
expect refuse "a co-author" $'fix: stay quiet in calls\n\n'"$trailer"
expect refuse "an indented co-author" $'fix: stay quiet in calls\n\n  '"$trailer"
expect refuse "tool attribution" $'fix: stay quiet in calls\n\nGenerated with [Claude Code](https://example.com)'

# Subjects that git writes itself are accepted as they are, but their trailers are not.
for subject in "Merge branch 'main' into fix/calls" 'Revert "fix: stay quiet in calls"' \
  "fixup! fix: stay quiet in calls" "squash! fix: stay quiet in calls" "amend! fix: stay quiet in calls"; do
  expect accept "\"${subject%% *}\"" "$subject"
  expect refuse "\"${subject%% *}\" with a co-author" "$subject"$'\n\n'"$trailer"
done

# Git drops comments and the diff of `git commit -v`, so what they say doesn't count.
expect accept "a co-author in a comment" $'fix: stay quiet in calls\n# '"$trailer"
expect accept "a co-author in the diff" \
  $'fix: stay quiet in calls\n# ------------------------ >8 ------------------------\n'"$trailer"

[ "$failures" -eq 0 ] || exit 1
