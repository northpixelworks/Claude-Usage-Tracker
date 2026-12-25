# Copilot token, unknown reset times and safe install on 25 December 2026

Branch `fix/token-keychain-unknown-resets-safe-install`, based on main 0410d8d. Not pushed, merged or installed until Mario approves.

## Token storage

`CopilotAuthService` kept the GitHub CLI token in UserDefaults (`copilot.cliToken.cache`). `CopilotTokenStore` now keeps it in the login Keychain, service `com.claudeusagetracker.copilot-cli-token`. It uses `ProfileKeychainVault`, not `KeychainService`: the latter adds a `SecAccessControl`, which per the note in `ProfileKeychainVault.swift` needs entitlements that the unsigned fork builds lack.

The old copy is removed only after the Keychain returns the same token; otherwise the move is retried at the next launch. macOS may ask for Keychain access to this second item after a rebuild. Hosted unit tests get no store, so they don't read the real login.

## Unknown reset times

`ClaudeUsage` still stores a date for compatibility, plus `sessionResetKnown` / `weeklyResetKnown`. Display, pace, notifications and the statusline cache read `knownSessionResetTime` / `knownWeeklyResetTime`. Saved data without the flags counts as known if it contains a date, so a placeholder saved by an old build can show until the next refresh. History already required two live observed resets (42cf41e); a test now covers missing dates.

With an unknown weekly reset, `WeeklyHighWaterMarks` compares with the window still running and stores nothing, so a guessed Monday no longer replaces the real window.

## Install script

Checked with `INSTALL_DIR` pointing to a temporary folder and `NO_LAUNCH=1`: a failed build and a build without an app both exit 1 and keep the old app; a real build installs an identical binary. /Applications was not touched.

## Validation

Full macOS test run: 247 passed, 0 failed, 0 skipped (12 new). Tokens in the tests are dummies; one test uses a one-off Keychain item and deletes it.
