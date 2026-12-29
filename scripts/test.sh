#!/usr/bin/env bash
set -euo pipefail
src="$(cd "$(dirname "$0")/.." && pwd)"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# 1. Backfill + unrelated file isolation + chronological order
mkdir -p "$tmp/r1/scripts" "$tmp/r1/journal"
cp "$src/bot.env" "$src/messages.txt" "$tmp/r1/"
cp "$src/scripts/commit.sh" "$tmp/r1/scripts/commit.sh"
echo "TOP_SECRET=do_not_commit" > "$tmp/r1/secret.txt"
cd "$tmp/r1"
git init -q -b main
git config core.autocrlf false
git config user.name "Test"
git config user.email "test@example.com"
touch journal/.gitkeep
git add journal/.gitkeep bot.env messages.txt scripts/commit.sh
git commit -q -m "init"

bash scripts/commit.sh 14

if git ls-files --error-unmatch secret.txt >/dev/null 2>&1; then
  echo "FAIL: secret.txt was committed"
  exit 1
fi

bad=$(git log --name-only --pretty=format: "HEAD~$(($(git rev-list --count HEAD) - 1))..HEAD" | grep -v '^$' | grep -v '^journal/.*\.md$' || true)
if [ -n "$bad" ]; then
  echo "FAIL: unexpected files committed: $bad"
  exit 1
fi

prev=0
while read -r ct; do
  [ "$ct" -lt "$prev" ] && { echo "FAIL: timestamp went backward: $prev -> $ct"; exit 1; }
  prev="$ct"
done < <(git log --reverse --format=%ct -- journal/*.md)
echo "BACKFILL_OK commits=$(( $(git rev-list --count HEAD) - 1 ))"

# 2. Manual dispatch skips sleep and stays <= now
t0=$(date +%s)
GITHUB_EVENT_NAME=workflow_dispatch bash scripts/commit.sh 0
dt=$(( $(date +%s) - t0 ))
[ "$dt" -ge 15 ] && { echo "FAIL: manual dispatch slept ${dt}s"; exit 1; }
now_s=$(date +%s)
last=$(git log -1 --format=%ct -- journal/ || true)
[ -n "$last" ] && [ "$last" -gt "$now_s" ] && { echo "FAIL: commit stamped in the future ($last > $now_s)"; exit 1; }
echo "LIVE_DISPATCH_OK elapsed=${dt}s"

# 3. Empty journal/ history (non-journal commit only)
mkdir -p "$tmp/r2/scripts"
cp "$src/bot.env" "$src/messages.txt" "$tmp/r2/"
cp "$src/scripts/commit.sh" "$tmp/r2/scripts/commit.sh"
cd "$tmp/r2"
git init -q -b main
git config core.autocrlf false
git config user.name "Test"
git config user.email "test@example.com"
git add bot.env messages.txt scripts/commit.sh
git commit -q -m "non-journal init"
GITHUB_EVENT_NAME=workflow_dispatch bash scripts/commit.sh 0
[ "$(git rev-list --count HEAD)" -lt 2 ] && { echo "FAIL: expected forced commit on empty journal history"; exit 1; }
echo "EMPTY_JOURNAL_OK"
