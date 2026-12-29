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

# Weighted session size: light, normal, busy, and occasional burst days.
pick_count() {
  local dow="$1"
  local roll=$(( RANDOM % 100 ))
  if [ "$dow" -ge 6 ]; then
    # Weekends skew lighter.
    if   [ "$roll" -lt 45 ]; then rand_range 1 2
    elif [ "$roll" -lt 80 ]; then rand_range 3 4
    else                          rand_range 5 7
    fi
  else
    # Weekdays: heavier average with natural variance up to burst days.
    if   [ "$roll" -lt 25 ]; then rand_range 1 2
    elif [ "$roll" -lt 65 ]; then rand_range 3 5
    elif [ "$roll" -lt 88 ]; then rand_range 6 8
    else                          rand_range 9 12
    fi
  fi
}

days_since_last_commit() {
  local last now_s
  last=$(git log -1 --format=%ct -- journal/ 2>/dev/null || true)
  if [ -z "$last" ]; then
    echo 999
    return
  fi
  now_s=$($DATE +%s)
  echo $(( (now_s - last) / 86400 ))
}

commits_today() {
  local today_start
  today_start=$($DATE -d "$($DATE +%Y-%m-%d) 00:00:00" +%Y-%m-%dT%H:%M:%S%:z)
  git log --since="$today_start" --format=%H -- journal/ 2>/dev/null | wc -l | tr -d ' '
}

do_commit() {
  local ts="$1"
  local file="journal/$($DATE -d "$ts" +%Y-%m).md"
  local msg
  msg="$(shuf -n1 messages.txt)"
  mkdir -p journal
  if [ ! -f "$file" ]; then
    printf '# %s\n\n' "$($DATE -d "$ts" +'%B %Y')" > "$file"
  fi
  printf -- '- %s — %s\n' "$($DATE -d "$ts" +%H:%M)" "$msg" >> "$file"
  git add "$file"
  GIT_AUTHOR_DATE="$ts" GIT_COMMITTER_DATE="$ts" \
    git commit -q -m "$msg"
}

commit_session() {
  local end_s="$1"
  local n="$2"
  local min_s="${3:-0}"
  local -a epochs=()
  local cur="$end_s"
  local i remaining max_gap min_gap gap

  [ "$cur" -lt "$min_s" ] && cur="$min_s"

  # Walk backward within [min_s, end_s] with realistic gaps, then emit oldest -> newest.
  for (( i = 0; i < n; i++ )); do
    epochs+=("$cur")
    if [ "$i" -lt $(( n - 1 )) ]; then
      if [ "$cur" -le "$min_s" ]; then
        gap=0
      else
        remaining=$(( n - 1 - i ))
        max_gap=$(( (cur - min_s) / remaining ))
        [ "$max_gap" -gt 1200 ] && max_gap=1200
        min_gap=180
        [ "$max_gap" -lt "$min_gap" ] && min_gap="$max_gap"
        gap=$(rand_range "$min_gap" "$max_gap")
      fi
      cur=$(( cur - gap ))
      [ "$cur" -lt "$min_s" ] && cur="$min_s"
    fi
  done

  for (( i = n - 1; i >= 0; i-- )); do
    do_commit "$($DATE -d "@${epochs[i]}" +%Y-%m-%dT%H:%M:%S%:z)"
  done
}

backfill="${1:-0}"

if [ "$backfill" -gt 0 ]; then
  echo "backfilling $backfill days"
  for d in $(seq "$backfill" -1 1); do
    day=$($DATE -d "-$d days" +%Y-%m-%d)
    dow=$($DATE -d "$day" +%u)

    if [ "$dow" -ge 6 ]; then
      [ $(( RANDOM % 100 )) -lt 45 ] && continue
    else
      [ $(( RANDOM % 100 )) -lt 15 ] && continue
    fi

    # 1 session most days, occasionally 2 (morning + evening) on weekdays.
    sessions=1
    if [ "$dow" -lt 6 ] && [ $(( RANDOM % 100 )) -lt 35 ]; then
      sessions=2
    fi

    day_start=$($DATE -d "$day 00:00:00" +%s)
    prev_end_s="$day_start"
    for s in $(seq 1 "$sessions"); do
      n=$(pick_count "$dow")
      if [ "$s" -eq 1 ] && [ "$sessions" -eq 2 ]; then
        end_ts="$day $(rand_range 10 12):$(rand_range 0 59):$(rand_range 0 59)"
        min_s="$day_start"
      elif [ "$sessions" -eq 2 ]; then
        end_ts="$day $(rand_range 15 22):$(rand_range 0 59):$(rand_range 0 59)"
        min_s=$(( prev_end_s + 1800 ))
      else
        end_ts="$day $(rand_range 10 22):$(rand_range 0 59):$(rand_range 0 59)"
        min_s="$day_start"
      fi
      end_s=$($DATE -d "$end_ts" +%s)
      commit_session "$end_s" "$n" "$min_s"
      prev_end_s="$end_s"
    done
  done
else
  # Small random drift on scheduled runs; skip the wait on manual workflow_dispatch.
  if [ "${GITHUB_EVENT_NAME:-schedule}" = "schedule" ]; then
    sleep $(( RANDOM % 900 ))
  fi

  dow=$($DATE +%u)
  quiet_days=$(days_since_last_commit)
  today_count=$(commits_today)
  skip=0

  # Guard against watchdog false alarms (watchdog opens an issue at >= 3 quiet days).
  if [ "$quiet_days" -ge 2 ]; then
    echo "quiet for ${quiet_days}d, forcing active session"
  elif [ "$dow" -ge 6 ]; then
    # Weekends: ~55% skip per run (~30% completely blank weekend days).
    [ $(( RANDOM % 100 )) -lt 55 ] && skip=1
  elif [ "$today_count" -ge 8 ]; then
    # Already had a heavy session today; usually stop for the day.
    [ $(( RANDOM % 100 )) -lt 70 ] && skip=1
  elif [ "$today_count" -ge 1 ]; then
    # Second session on a normal weekday.
    [ $(( RANDOM % 100 )) -lt 25 ] && skip=1
  else
    # First session on a weekday: occasional rest day.
    [ $(( RANDOM % 100 )) -lt 18 ] && skip=1
  fi

  if [ "$skip" -eq 1 ]; then
    echo "skipping this run (dow=$dow, today=$today_count, quiet=${quiet_days}d)"
    exit 0
  fi

  n=$(pick_count "$dow")
  # Cap second session on already-active days so daily totals stay believable.
  if [ "$today_count" -ge 4 ] && [ "$n" -gt 5 ]; then
    n=$(rand_range 1 5)
  fi

  now_s=$($DATE +%s)
  today_start_s=$($DATE -d "$($DATE +%Y-%m-%d) 00:00:00" +%s)
  last_s=$(git log -1 --format=%ct -- journal/ 2>/dev/null || true)
  min_s="$today_start_s"
  if [ -n "$last_s" ] && [ "$last_s" -ge "$today_start_s" ]; then
    min_s=$(( last_s + 60 ))
  fi
  end_s=$(( now_s - $(rand_range 60 1200) ))
  [ "$end_s" -lt "$min_s" ] && end_s="$now_s"
  echo "committing $n entries (dow=$dow, today=$today_count, quiet=${quiet_days}d)"
  commit_session "$end_s" "$n" "$min_s"
fi
