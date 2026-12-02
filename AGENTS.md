# Claude-Usage-Tracker Agent Instructions

<!-- BEGIN:cross-agent-agent-rules -->
## Cross-Agent Compatibility

This repository is used by multiple coding agents. `AGENTS.md` is the single instruction file; keep durable project instructions here.

### Key Paths
- `Claude Usage/App/` — entrypoint (`ClaudeUsageTrackerApp.swift`) and lifecycle (`AppDelegate.swift`).
- `Claude Usage/MenuBar/MenuBarManager.swift` — central coordinator; owns the live refresh flow (`refreshProfiles`).
- `Claude Usage/MenuBar/MenuBarIconRenderer.swift` — menu bar icon drawing; `NotchHUD/` beside it is the notch UI.
- `Claude Usage/Shared/Services/Providers/` — Claude, Codex, Copilot and Antigravity usage fetchers.
- `Claude Usage/Shared/Services/ProfileManager.swift`, `ProfileKeychainVault.swift` — profiles and stored credentials.
- `Claude Usage/Shared/Storage/` — `DataStore`, `ProfileStore`, `SharedDataStore`.
- `Claude Usage/Views/Settings/` — settings screens and design tokens.
- `Claude UsageTests/` — XCTest suite.

### Reference Docs
Read only when the task needs it:
- [ARCHITECTURE.md](ARCHITECTURE.md) — structural or multi-module changes, data flow, credential storage.
- [README.md](README.md) — user-facing features or setup; [CONTRIBUTING.md](CONTRIBUTING.md) — contribution process.
- [SECURITY.md](SECURITY.md) — security policy or vulnerability reporting.
- [RELEASING.md](RELEASING.md) — releases; [.github/CI-README.md](.github/CI-README.md) — CI changes.
- [docs-internal/WORKFLOW.md](docs-internal/WORKFLOW.md) — fork remotes and upstream syncs.
- [docs-internal/CUSTOM-CHANGES.md](docs-internal/CUSTOM-CHANGES.md) — before changing or merging code that differs from upstream.
- `docs-internal/done/` — finished task notes; search by topic, do not read in full.

### Stack
| | |
|---|---|
| Language | Swift 5.x |
| UI | SwiftUI + AppKit |
| Build | Xcode (`Claude Usage.xcodeproj`) |
| Tests | XCTest (`Claude UsageTests/`) |
| CI | GitHub Actions (`.github/workflows/`) |

### Build / Dev / Test
```bash
# Build & run
open "Claude Usage.xcodeproj"   # then Cmd+B / Cmd+R in Xcode

# CLI build (release)
./scripts/build-and-install.sh

# Validate localizations
./scripts/validate_localizations.sh

# Tests
# Run via Xcode (Cmd+U) or: xcodebuild test -scheme "Claude Usage" -destination 'platform=macOS'
```

### Critical Gotchas
- **Reinstall:** always `rm -rf` old `.app` before `cp -R` — stale binary causes crashes.
- **Keychain truncation:** CLI credentials >2 KB may be truncated; app falls back to `~/.claude/.credentials.json`.
- **Headless / Remote Desktop:** status bar init may fail; `AppDelegate` auto-retries after 3 s.
- **`statusLevel` deprecated:** use `UsageStatusCalculator.calculateStatus()`, not `ClaudeUsage.statusLevel`.
- **Fork tracking:** all deviations from upstream documented in `docs-internal/CUSTOM-CHANGES.md`.

### Common Commands
- Xcode project: inspect schemes with `xcodebuild -list -project Claude Usage.xcodeproj` before building.

### Working Rules
- Keep changes small, reviewable, and tied to the requested behavior.
- Prefer existing architecture, naming, and helper patterns over new abstractions.
- Validate data at system boundaries instead of relying on guessed shapes.
- Update docs when behavior, commands, architecture, or setup changes.
- Run the narrowest relevant verification first, then broader checks when risk warrants it.
- If a command cannot run, record the blocker and the residual risk in the handoff.
<!-- END:cross-agent-agent-rules -->
