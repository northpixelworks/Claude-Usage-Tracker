# Copilot token, unknown reset times and safe install on 25 December 2026

Status: done. Merged into main and pushed as ca90449 and 4f01429, and installed on the MacBook on 25 December.

## Token storage

`CopilotAuthService` kept the GitHub CLI token in UserDefaults (`copilot.cliToken.cache`). `CopilotTokenStore` now keeps it in the login Keychain, service `com.claudeusagetracker.copilot-cli-token`. It uses `ProfileKeychainVault`, not `KeychainService`: the latter adds a `SecAccessControl`, which per the note in `ProfileKeychainVault.swift` needs entitlements that the unsigned fork builds lack.

The old copy is removed only after the Keychain returns the same token; otherwise the move is retried at the next launch. macOS may ask for Keychain access to this second item after a rebuild. Hosted unit tests get no store, so they don't read the real login.

## Unknown reset times

`ClaudeUsage` still stores a date for compatibility, plus `sessionResetKnown` / `weeklyResetKnown`. Display, pace, notifications and the statusline cache read `knownSessionResetTime` / `knownWeeklyResetTime`. Saved data without the flags counts as known if it contains a date, so a placeholder saved by an old build can show until the next refresh. History already required two live observed resets (42cf41e); a test now covers missing dates.

With an unknown weekly reset, `WeeklyHighWaterMarks` compares with the window still running and stores nothing, so a guessed Monday no longer replaces the real window.

## Install script

Checked with `INSTALL_DIR` pointing to a temporary folder and `NO_LAUNCH=1`: a failed build and a build without an app both exit 1 and keep the old app; a real build installs an identical binary. These checks did not touch /Applications.

## Validation

Full macOS test run: 247 passed, 0 failed, 0 skipped (12 new). Tokens in the tests are dummies; one test uses a one-off Keychain item and deletes it.

## Install result on the MacBook

All local times are Europe/Vienna. `scripts/build-and-install.sh` replaced 3.3.0 (16) from 8 December, which predated ed4d7cb, with 4f01429. The installed binary matched the one just built.

- **Reset times:** four samples from 23:27 to 23:29 all showed the 5-hour reset at Saturday 26 December 00:20 and the weekly reset at Sunday 27 December 02:00, both marked as known. The weekly time matches the Mac Studio.
- **Token move:** after the first launch the Keychain item existed and `copilot.cliToken.cache` was gone from the preferences. The token was not read or printed.

## Local history cleanup

After approval, removed 48,605 false reset entries (25,720 session, 22,885 weekly) from three local history files with the app closed. False means not marked periodic and claiming a reset more than 60 seconds after it was recorded, the same tolerance the history model uses to hide such entries. All 3,979 other entries were compared with the backup and kept unchanged.

About 100 seconds after the restart, no history file contained a false entry. The app had added one weekly sample and dropped the oldest one, its normal 500-entry limit.

Backups: `~/Library/Application Support/Claude Usage/Backups/2026-12-25-before-reset-cleanup/`.

## Other Macs

The Mac Studio and the Mac mini were asked by mailbox note to install 4f01429 and check the same points.
