# journal

Personal working log. One file per month, appended by a scheduled job.

Commit timestamps are jittered and some runs are skipped so the history
reads like a person's rather than a cron timer's.

## Layout

- `journal/YYYY-MM.md` — the log
- `scripts/commit.sh` — appends and commits
- `.github/workflows/` — journal, star, watchdog
- `star_bot/` — queue-driven starring, small batches

## Running it

Scheduled. Manual run: *Actions → journal → Run workflow*, set
`backfill_days` to fill past days (52-week ceiling).

## Config

`bot.env` holds name, commit email, and timezone. The email must be
verified on the account or nothing lands on the contribution graph.

## If it breaks

An issue gets opened by the watchdog after 3 quiet days, or by the
journal job on failure. Usual causes: expired PAT, branch protection,
Actions disabled.
