#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source bot.env
branch=$(git rev-parse --abbrev-ref HEAD)
git pull --rebase --autostash origin "$branch"
bash scripts/commit.sh 0
git push origin "$branch"
