# Claude weekly N/A diagnosis

Date: 2026-11-08
Status: historical diagnosis; the fresh-week zero fix shipped in `30eca2e` on 2026-11-08. The Mac mini was updated and reinstalled from `a6dfd17` on 2026-11-09.

## Finding

The installed tracker showed N/A because its latest successful Claude refresh had `weeklyPercentage = 0` and `weeklyDataUnavailable = true`. The old rule interpreted a zero percentage plus `weekly_all.is_active: false` as missing data.

The cached refresh was timestamped 2026-11-08 11:25:44 Europe/Vienna, so this is not stale data or a failed refresh. The installed app is version 3.3.0, build 16, and includes the Nov 2 implementation (`e7aaf48`).

## Fix shipped in `30eca2e`

The initial diagnosis led to a fix based on a per-account, in-memory weekly high-water mark. An inactive `weekly_all` limit with 0% is shown as a real 0% when no higher value has been seen during that weekly window. If a later refresh drops to 0% after the same account already showed usage in that window, the value is marked unavailable because weekly usage should not decrease before reset.

The high-water mark is in memory only. After an app restart, the tracker may show 0% until it has observed usage in that week. The implementation does not retain the raw successful response.

## Evidence

- `Claude Usage/Shared/Services/ClaudeAPIService.swift`: tracks a per-account weekly high-water mark in memory, so a fresh 0% is valid while a drop to 0 after prior usage is treated as unavailable.
- `Claude Usage/Shared/Services/Providers/ClaudeUsageSnapshotAdapter.swift`: the flag marks the all-model weekly row unavailable.
- `Claude Usage/MenuBar/MenuBarIconRenderer.swift`: an unavailable weekly value renders as `n/a`.
- Local app cache: active Claude profile reports `weeklyPercentage = 0`, `weeklyDataUnavailable = true`, with a fresh timestamp.
- `git log`: `e7aaf48` added the original zero/inactive interpretation on 2026-11-02; `30eca2e` replaced it with the high-water-mark behavior described above.

## Validation and rollout

- `xcodebuild -quiet -project "Claude Usage.xcodeproj" -scheme "Claude Usage" -configuration Debug build CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO` succeeded. Xcode emitted a CoreDevice/CoreSimulator version warning, but the macOS build completed successfully.
- Updated the existing `ProviderModelsTests` expectations; tests were not run.
- Built app: `~/Library/Developer/Xcode/DerivedData/Claude_Usage-fefliihdarbzkwdymafnsqfvgswn/Build/Products/Debug/Claude Usage.app`.
- **Pre-install snapshot (2026-11-08):** `/Applications/Claude Usage.app` was build 16, with no app process running; replacing the bundle was pending approval.
- **Install (2026-11-09):** fast-forwarded `main` from `30eca2e` to `a6dfd17` (`feat: red/green pace colors with Orange Warning toggle`) and ran `scripts/build-and-install.sh`. The build succeeded. Xcode printed CoreDevice/CoreSimulator version warnings, but they did not prevent the macOS build.
- The installed executable is `/Applications/Claude Usage.app/Contents/MacOS/Claude Usage`, build 16, modified at 20:41 CET; the running process was verified at that path.
- **Orange Warning:** the saved multi-profile setting is absent, so the app uses its model default, `false` (off). The settings window itself could not be inspected through the computer-use interface, which timed out on this menu-bar app.
