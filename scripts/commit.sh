#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source bot.env
export TZ="$TZ_NAME"
if command -v gdate >/dev/null 2>&1; then DATE=gdate; else DATE=date; fi

git config user.name "$GIT_NAME"
git config user.email "$GIT_EMAIL"

rand_range() { echo $(( RANDOM % ($2 - $1 + 1) + $1 )); }

do_commit() {
  local ts="$1"
  local file="journal/$($DATE -d "$ts" +%Y-%m).md"
  mkdir -p journal
  if [ ! -f "$file" ]; then
    printf '# %s\n\n' "$($DATE -d "$ts" +'%B %Y')" > "$file"
    git add "$file"
  fi
  printf -- '- %s — %s\n' "$($DATE -d "$ts" +%H:%M)" "$(shuf -n1 messages.txt)" >> "$file"
  git add -A
  GIT_AUTHOR_DATE="$ts" GIT_COMMITTER_DATE="$ts" \
    git commit -q -m "$(shuf -n1 messages.txt)"
}

backfill="${1:-0}"

if [ "$backfill" -gt 0 ]; then
  echo "backfilling $backfill days"
  for d in $(seq "$backfill" -1 1); do
    day=$($DATE -d "-$d days" +%Y-%m-%d)
    dow=$($DATE -d "$day" +%u)
    [ $((RANDOM % 100)) -lt 25 ] && continue
    if [ "$dow" -ge 6 ] && [ $((RANDOM % 100)) -lt 70 ]; then continue; fi
    n=$(rand_range 1 4)
    for _ in $(seq 1 "$n"); do
      do_commit "$($DATE -d "$day $(rand_range 9 22):$(rand_range 0 59):$(rand_range 0 59)" +%Y-%m-%dT%H:%M:%S%:z)"
    done
  done
else
  sleep $(( RANDOM % 1800 ))
  if [ $((RANDOM % 100)) -lt 20 ]; then echo "skipping this run"; exit 0; fi
  n=$(rand_range 1 4)
  for _ in $(seq 1 "$n"); do
    do_commit "$($DATE -d "-$(rand_range 60 5400) seconds" +%Y-%m-%dT%H:%M:%S%:z)"
  done
fi
