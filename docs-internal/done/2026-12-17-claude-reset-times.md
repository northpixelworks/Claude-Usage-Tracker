# Claude reset times on 17 December 2026

Investigation only. Claude Usage 3.3.0 (16). All local times are Europe/Vienna.

The app's cached claude.ai usage response had both five_hour.resets_at and limits[kind=session].resets_at set to 2026-12-17T09:30:00+00:00. Claude Code independently reported 10:30 local. The saved tracker profile had sessionResetTime minus lastUpdated of 17,999.999 seconds. Its weekly fallback showed Monday 21 December 12:59 instead of Sunday 20 December 02:00.

ClaudeAPIService.swift lines 820–848 require fractional seconds. A local Swift check returned nil for both whole-second API dates and accepted the same session timestamp with .123 added. The plain internet date formatter accepted both whole-second dates and rejected .123. The fallback moves five hours ahead at each refresh. MenuBarManager.swift lines 1522–1561 treats minute changes as resets, producing spurious session history entries.

Recommended fix is to accept both formats across reset fields including AutoStartSessionService, and avoid treating missing or invalid dates as real resets. Test both formats, absent dates and repeated refreshes of one window. No application or history changes made.

## Resolution

Installed the Debug build and pushed ed4d7cb to origin/main. All 70 ProviderModelsTests passed. The installed app saved both expected dates on fresh updates at 10:28:43 and 10:29:15 CET. Compared both fields against the cached Claude response. Existing history was left intact. Missing or malformed reset fields still use the previous fallback behavior.

## Local history cleanup

After approval, removed only the 5,748 session and 6,633 weekly records that exceeded the history model's 60-second future tolerance. Preserved all 1,500 valid records including the 10:30 reset. The original Claude history file is backed up under ~/Library/Application Support/Claude Usage/Backups/2026-12-17-before-reset-cleanup/. Other profiles were untouched.

## Preventing false resets

Installed and pushed 42cf41e on main. Reset writes now require two fresh observations, a plausible passed boundary, a future deadline and lower usage. Uncertain transitions are skipped. Periodic samples are explicitly flagged. Full macOS test run passed all 235 tests, including malformed and missing dates, duplicate boundaries, stale data and confirmed resets in isolated storage. Live refreshes at 10:38:47 and 10:39:18 CET agreed on 15:30 and Sunday 02:00. No new reset entries appeared. Temporary build directory removed.
