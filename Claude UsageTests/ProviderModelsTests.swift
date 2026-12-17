import XCTest
@testable import Claude_Usage

@MainActor
final class ProviderModelsTests: XCTestCase {

    func testClaudeResetTimes() {
        let session = Date(timeIntervalSince1970: 1_797_499_800)
        let weekly = Date(timeIntervalSince1970: 1_797_728_400)
        XCTAssertEqual(ClaudeAPIService.parseResetTime("2026-12-17T09:30:00+00:00"), session)
        XCTAssertEqual(ClaudeAPIService.parseResetTime("2026-12-20T01:00:00+00:00"), weekly)
        XCTAssertEqual(ClaudeAPIService.parseResetTime("2026-12-17T10:30:00+01:00"), session)
        XCTAssertEqual(ClaudeAPIService.parseResetTime("2026-12-17T09:30:00.125000Z"),
                       session.addingTimeInterval(0.125))
        XCTAssertNil(ClaudeAPIService.parseResetTime("invalid"))
    }

    func testResetEvidenceRequiresCompleteTimestampAndNumericUsage() {
        let valid = "2026-12-17T09:30:00+00:00"
        for value: Any in [NSNull(), 1797499800, "", "unknown", valid + "junk", "2026-12-17T09:30:00",
                           "2026-02-31T12:00:00Z", "2026-12-17T25:00:00Z"] {
            XCTAssertNil(ClaudeAPIService.observedReset(["resets_at": value, "utilization": 10]))
        }
        for value: Any in [NSNull(), false, "unknown", -1, 101] {
            XCTAssertNil(ClaudeAPIService.observedReset(["resets_at": valid, "utilization": value]))
        }
        XCTAssertNil(ClaudeAPIService.observedReset(nil))
        XCTAssertNil(ClaudeAPIService.observedReset(["utilization": 0]))
        XCTAssertNil(ClaudeAPIService.observedReset(["resets_at": valid]))
        for date in [valid, "2026-12-17T09:30:00.000000Z"] {
            XCTAssertEqual(ClaudeAPIService.observedReset(["resets_at": date, "utilization": 0]),
                           Date(timeIntervalSince1970: 1_797_499_800))
        }
    }

    func testClaudeHistoryOnlyRecordsConfirmedResets() throws {
        let suite = "ClaudeResetTests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = UsageHistoryService(defaults: defaults)
        let boundary = Date().addingTimeInterval(-30)
        var old = ClaudeUsage.empty
        old.lastUpdated = boundary.addingTimeInterval(-30)
        old.sessionPercentage = 90
        old.weeklyPercentage = 60
        old.observedSessionReset = boundary
        old.observedWeeklyReset = boundary
        var next = ClaudeUsage.empty
        next.lastUpdated = boundary.addingTimeInterval(15)
        next.observedSessionReset = boundary.addingTimeInterval(Constants.sessionWindow)
        next.observedWeeklyReset = boundary.addingTimeInterval(Constants.weeklyWindow)

        func check(_ before: ClaudeUsage?, _ after: ClaudeUsage, session: Int = 0, weekly: Int = 0,
                   line: UInt = #line) {
            let id = UUID()
            for _ in 0..<2 {
                history.recordClaudeRefresh(for: id, previous: before, current: after)
            }
            let rows = history.loadHistory(for: id).snapshots
            let resets = rows.filter { $0.isPeriodic != true }
            for sample in rows where sample.isPeriodic == true {
                XCTAssertNil(ClaudeHistoryAdapter.historyPoints(from: sample).first?.resetTime, line: line)
            }
            XCTAssertEqual(rows.count, 2, line: line) // one sample or reset per window
            XCTAssertEqual(resets.filter { $0.resetType == .sessionReset }.count, session, line: line)
            XCTAssertEqual(resets.filter { $0.resetType == .weeklyReset }.count, weekly, line: line)
            XCTAssertTrue(resets.allSatisfy { $0.triggeringResetTime == boundary }, line: line)
        }

        check(nil, next)
        check(old, next, session: 1, weekly: 1)
        check(try JSONDecoder().decode(ClaudeUsage.self, from: JSONEncoder().encode(old)), next)
        var changed = next
        changed.observedSessionReset = nil
        check(old, changed, weekly: 1)
        changed.observedWeeklyReset = nil
        check(old, changed)
        check(changed, next)
        changed = next
        changed.lastUpdated = boundary.addingTimeInterval(-1)
        check(old, changed)
        changed.lastUpdated = old.lastUpdated.addingTimeInterval(-1)
        check(old, changed)
        changed = next
        changed.sessionPercentage = 91
        changed.weeklyPercentage = 60
        check(old, changed)
        changed = next
        changed.observedSessionReset = boundary.addingTimeInterval(30)
        changed.observedWeeklyReset = boundary.addingTimeInterval(-10)
        check(old, changed)
        changed.observedSessionReset = boundary.addingTimeInterval(86400)
        changed.observedWeeklyReset = boundary.addingTimeInterval(864000)
        check(old, changed)
    }

    // MARK: - UsageProviderKind Tests

    func testClaudeDisplayName() {
        XCTAssertEqual(UsageProviderKind.claude.displayName, "Claude")
    }

    func testClaudeIconName() {
        XCTAssertEqual(UsageProviderKind.claude.iconName, "brain.head.profile")
    }

    func testClaudeAccentColor() {
        XCTAssertNotNil(UsageProviderKind.claude.accentColor)
    }

    func testCodexDisplayName() {
        XCTAssertEqual(UsageProviderKind.codex.displayName, "Codex")
    }

    func testCodexIconName() {
        XCTAssertEqual(UsageProviderKind.codex.iconName, "terminal.fill")
    }

    func testCopilotDisplayName() {
        XCTAssertEqual(UsageProviderKind.copilot.displayName, "GitHub Copilot")
    }

    func testCopilotIconName() {
        XCTAssertEqual(UsageProviderKind.copilot.iconName, "airplane")
    }

    func testCaseIterableReturnsAllCases() {
        let allCases = UsageProviderKind.allCases
        XCTAssertEqual(allCases.count, 4)
        XCTAssertTrue(allCases.contains(.claude))
        XCTAssertTrue(allCases.contains(.codex))
        XCTAssertTrue(allCases.contains(.copilot))
        XCTAssertTrue(allCases.contains(.antigravity))
    }

    func testIdentifiable() {
        XCTAssertEqual(UsageProviderKind.claude.id, "claude")
        XCTAssertEqual(UsageProviderKind.codex.id, "codex")
        XCTAssertEqual(UsageProviderKind.copilot.id, "copilot")
    }

    func testCodableRoundTrip() throws {
        for kind in UsageProviderKind.allCases {
            let data = try JSONEncoder().encode(kind)
            let decoded = try JSONDecoder().decode(UsageProviderKind.self, from: data)
            XCTAssertEqual(kind, decoded)
        }
    }

    // MARK: - Profile Provider Tests

    func testDefaultProviderKindIsClaude() {
        let profile = Profile(name: "Test")
        XCTAssertEqual(profile.providerKind, .claude)
    }

    func testProfileWithCodexProvider() {
        let profile = Profile(name: "Codex Profile", providerKind: .codex)
        XCTAssertEqual(profile.providerKind, .codex)
        XCTAssertEqual(profile.name, "Codex Profile")
    }

    func testProfileWithCopilotProvider() {
        let creds = ProviderCredentials(
            copilot: CopilotProviderCredentials(githubToken: "ghp_test123")
        )
        let profile = Profile(
            name: "Copilot Profile",
            providerKind: .copilot,
            providerCredentials: creds
        )
        XCTAssertEqual(profile.providerKind, .copilot)
        XCTAssertNotNil(profile.copilotCredentials)
    }

    func testHasUsageCredentialsClaude_withSessionKey() {
        let profile = Profile(
            name: "Claude",
            providerKind: .claude,
            claudeSessionKey: "sk-test",
            organizationId: "org-123"
        )
        XCTAssertTrue(profile.hasUsageCredentials)
    }

    func testHasUsageCredentialsClaude_withoutCredentials() {
        let profile = Profile(name: "Claude", providerKind: .claude)
        XCTAssertFalse(profile.hasUsageCredentials)
    }

    func testHasUsageCredentialsCopilot_withToken() {
        let creds = ProviderCredentials(
            copilot: CopilotProviderCredentials(githubToken: "ghp_token")
        )
        let profile = Profile(
            name: "Copilot",
            providerKind: .copilot,
            providerCredentials: creds
        )
        XCTAssertTrue(profile.hasUsageCredentials)
    }

    func testHasUsageCredentialsCopilot_withoutToken() {
        // Profile with no stored copilot credentials should report none from the profile itself.
        // Note: Profile.hasUsageCredentials also checks CopilotAuthService.shared.hasCLIToken
        // (system singleton), making it environment-dependent. We test the profile-level contract
        // here: no stored credentials means copilotCredentials is nil.
        let profile = Profile(name: "Copilot", providerKind: .copilot)
        XCTAssertNil(profile.copilotCredentials?.githubToken)
        XCTAssertNil(profile.providerCredentials?.copilot)
    }

    // MARK: - ProviderUsageSnapshot Tests

    func testSnapshotCreationWithRows() {
        let rows = [
            makeMetricRow(id: "session", title: "Session", usedPercentage: 45.0),
            makeMetricRow(id: "weekly", title: "Weekly", usedPercentage: 30.0)
        ]
        let fetchDate = Date()
        let snapshot = ProviderUsageSnapshot(
            provider: .claude,
            title: "Claude",
            primaryRows: rows,
            fetchedAt: fetchDate
        )

        XCTAssertEqual(snapshot.provider, .claude)
        XCTAssertEqual(snapshot.title, "Claude")
        XCTAssertNil(snapshot.subtitle)
        XCTAssertEqual(snapshot.primaryRows.count, 2)
        XCTAssertTrue(snapshot.secondaryCards.isEmpty)
        XCTAssertEqual(snapshot.fetchedAt, fetchDate)
    }

    func testEmptySnapshot() {
        let snapshot = ProviderUsageSnapshot.empty(for: .codex)

        XCTAssertEqual(snapshot.provider, .codex)
        XCTAssertEqual(snapshot.title, "Codex")
        XCTAssertNil(snapshot.subtitle)
        XCTAssertTrue(snapshot.primaryRows.isEmpty)
        XCTAssertTrue(snapshot.secondaryCards.isEmpty)
    }

    func testSnapshotWithSubtitleAndCards() {
        let card = ProviderSupplementaryCard(
            id: "status",
            kind: .providerStatus(connected: true, statusText: "Connected")
        )
        let snapshot = ProviderUsageSnapshot(
            provider: .copilot,
            title: "Copilot",
            subtitle: "Personal Plan",
            secondaryCards: [card]
        )

        XCTAssertEqual(snapshot.subtitle, "Personal Plan")
        XCTAssertEqual(snapshot.secondaryCards.count, 1)
    }

    // MARK: - ProviderMetricRow Tests

    func testMetricRowDefaults() {
        let row = ProviderMetricRow(id: "test", title: "Test Metric")

        XCTAssertEqual(row.id, "test")
        XCTAssertEqual(row.title, "Test Metric")
        XCTAssertNil(row.tag)
        XCTAssertNil(row.subtitle)
        XCTAssertNil(row.usedPercentage)
        XCTAssertNil(row.remainingPercentage)
        XCTAssertNil(row.resetTime)
        XCTAssertNil(row.periodDuration)
        XCTAssertFalse(row.supportsPaceMarkers)
        XCTAssertEqual(row.accentStyle, .primary)
    }

    func testMetricRowWithAllProperties() {
        let resetTime = Date().addingTimeInterval(3600)
        let row = ProviderMetricRow(
            id: "session",
            title: "Session Usage",
            tag: "weekly",
            subtitle: "5-hour window",
            usedPercentage: 65.0,
            remainingPercentage: 35.0,
            resetTime: resetTime,
            periodDuration: 18000,
            supportsPaceMarkers: true,
            accentStyle: .warning
        )

        XCTAssertEqual(row.id, "session")
        XCTAssertEqual(row.title, "Session Usage")
        XCTAssertEqual(row.tag, "weekly")
        XCTAssertEqual(row.subtitle, "5-hour window")
        XCTAssertEqual(row.usedPercentage, 65.0)
        XCTAssertEqual(row.remainingPercentage, 35.0)
        XCTAssertEqual(row.resetTime, resetTime)
        XCTAssertEqual(row.periodDuration, 18000)
        XCTAssertTrue(row.supportsPaceMarkers)
        XCTAssertEqual(row.accentStyle, .warning)
    }

    // MARK: - MetricAccentStyle Tests

    func testMetricAccentStyleValues() {
        XCTAssertEqual(MetricAccentStyle.primary.rawValue, "primary")
        XCTAssertEqual(MetricAccentStyle.secondary.rawValue, "secondary")
        XCTAssertEqual(MetricAccentStyle.warning.rawValue, "warning")
        XCTAssertEqual(MetricAccentStyle.info.rawValue, "info")
    }

    func testMetricAccentStyleCodable() throws {
        for style in [MetricAccentStyle.primary, .secondary, .warning, .info] {
            let data = try JSONEncoder().encode(style)
            let decoded = try JSONDecoder().decode(MetricAccentStyle.self, from: data)
            XCTAssertEqual(style, decoded)
        }
    }

    // MARK: - ClaudeUsageSnapshotAdapter Tests

    func testWeeklyUnavailableWhenZeroAfterEarlierUsageThisWeek() {
        let limits: [[String: Any]] = [["kind": "weekly_all", "percent": 0, "is_active": false]]
        XCTAssertTrue(ClaudeAPIService.isWeeklyDataUnavailable(limits: limits, legacyWeeklyPercentage: 0, earlierPercentThisWeek: 11))
    }

    func testFreshWeekZeroIsShownAsZero() {
        // After a weekly reset Anthropic reports 0 with is_active:false: real data, not a gap.
        let limits: [[String: Any]] = [["kind": "weekly_all", "percent": 0, "is_active": false]]
        XCTAssertFalse(ClaudeAPIService.isWeeklyDataUnavailable(limits: limits, legacyWeeklyPercentage: 0, earlierPercentThisWeek: 0))
    }

    func testWeeklyNotHiddenWhenLimitsPercentIsNonZero() {
        let limits: [[String: Any]] = [["kind": "weekly_all", "percent": 37, "is_active": false]]
        XCTAssertFalse(ClaudeAPIService.isWeeklyDataUnavailable(limits: limits, legacyWeeklyPercentage: 0, earlierPercentThisWeek: 40))
    }

    func testWeeklyNotHiddenWhenLegacyPercentIsNonZero() {
        let limits: [[String: Any]] = [["kind": "weekly_all", "percent": 0, "is_active": false]]
        XCTAssertFalse(ClaudeAPIService.isWeeklyDataUnavailable(limits: limits, legacyWeeklyPercentage: 12, earlierPercentThisWeek: 40))
    }

    func testWeeklyNotHiddenWhenLimitActiveOrMissing() {
        let active: [[String: Any]] = [["kind": "weekly_all", "percent": 0, "is_active": true]]
        XCTAssertFalse(ClaudeAPIService.isWeeklyDataUnavailable(limits: active, legacyWeeklyPercentage: 0, earlierPercentThisWeek: 40))
        XCTAssertFalse(ClaudeAPIService.isWeeklyDataUnavailable(limits: nil, legacyWeeklyPercentage: 0, earlierPercentThisWeek: 40))
    }

    func testHighWaterMarkFlagsDropOnlyWithinSameWeek() {
        let defaults = UserDefaults(suiteName: "WeeklyHWMTests-\(UUID().uuidString)")!
        let marks = ClaudeAPIService.WeeklyHighWaterMarks(defaults: defaults)
        let limits: [[String: Any]] = [["kind": "weekly_all", "percent": 0, "is_active": false]]
        let week1 = Date(timeIntervalSince1970: 1_800_000_000)
        let week2 = week1.addingTimeInterval(7 * 86400)
        XCTAssertFalse(marks.evaluate(accountKey: "a", weeklyResetTime: week1, weeklyPercentage: 0, limits: limits))
        XCTAssertFalse(marks.evaluate(accountKey: "a", weeklyResetTime: week1, weeklyPercentage: 11, limits: limits))
        XCTAssertTrue(marks.evaluate(accountKey: "a", weeklyResetTime: week1.addingTimeInterval(0.4), weeklyPercentage: 0, limits: limits))
        XCTAssertFalse(marks.evaluate(accountKey: "b", weeklyResetTime: week1, weeklyPercentage: 0, limits: limits))
        XCTAssertFalse(marks.evaluate(accountKey: "a", weeklyResetTime: week2, weeklyPercentage: 0, limits: limits))
    }

    func testHighWaterMarkSurvivesRestart() {
        let suite = "WeeklyHWMTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let limits: [[String: Any]] = [["kind": "weekly_all", "percent": 0, "is_active": false]]
        let reset = Date().addingTimeInterval(3 * 86400)
        XCTAssertFalse(ClaudeAPIService.WeeklyHighWaterMarks(defaults: defaults)
            .evaluate(accountKey: "a", weeklyResetTime: reset, weeklyPercentage: 40, limits: limits))
        // New instance = app restart: the gap is still recognised.
        XCTAssertTrue(ClaudeAPIService.WeeklyHighWaterMarks(defaults: defaults)
            .evaluate(accountKey: "a", weeklyResetTime: reset, weeklyPercentage: 0, limits: limits))
    }

    func testExpiredHighWaterMarkIsDroppedOnLoad() {
        let suite = "WeeklyHWMTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let limits: [[String: Any]] = [["kind": "weekly_all", "percent": 0, "is_active": false]]
        let oldReset = Date().addingTimeInterval(-3 * 86400)
        _ = ClaudeAPIService.WeeklyHighWaterMarks(defaults: defaults)
            .evaluate(accountKey: "a", weeklyResetTime: oldReset, weeklyPercentage: 40, limits: limits)
        XCTAssertFalse(ClaudeAPIService.WeeklyHighWaterMarks(defaults: defaults)
            .evaluate(accountKey: "a", weeklyResetTime: oldReset, weeklyPercentage: 0, limits: limits))
    }

    func testAdapterMarksWeeklyRowUnavailable() {
        var usage = ClaudeUsage.empty
        usage.weeklyDataUnavailable = true
        let snapshot = ClaudeUsageSnapshotAdapter.snapshot(from: usage, apiUsage: nil)
        let weekly = snapshot.primaryRows.first { $0.id == "claude-weekly" }
        XCTAssertEqual(weekly?.isUnavailable, true)
        XCTAssertEqual(weekly?.supportsPaceMarkers, false)
        XCTAssertNotNil(weekly?.subtitle)
        XCTAssertEqual(snapshot.primaryRows.first { $0.id == "claude-session" }?.isUnavailable, false)
    }

    func testWeeklyDataUnavailableDecodesFromOldDataAsFalse() throws {
        var usage = ClaudeUsage.empty
        usage.weeklyDataUnavailable = true
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(usage)) as! [String: Any]
        XCTAssertEqual(try JSONDecoder().decode(ClaudeUsage.self, from: JSONSerialization.data(withJSONObject: json)).weeklyDataUnavailable, true)
        json.removeValue(forKey: "weeklyDataUnavailable")
        XCTAssertEqual(try JSONDecoder().decode(ClaudeUsage.self, from: JSONSerialization.data(withJSONObject: json)).weeklyDataUnavailable, false)
    }


    func testAdapterCreatesClaudeSnapshot() {
        let usage = makeClaudeUsage(sessionPercentage: 50.0, weeklyPercentage: 30.0)

        let snapshot = ClaudeUsageSnapshotAdapter.snapshot(from: usage, apiUsage: nil)

        XCTAssertEqual(snapshot.provider, .claude)
        XCTAssertEqual(snapshot.title, "Claude")
    }

    func testAdapterCreatesSessionAndWeeklyRows() {
        let usage = makeClaudeUsage(sessionPercentage: 45.0, weeklyPercentage: 25.0)

        let snapshot = ClaudeUsageSnapshotAdapter.snapshot(from: usage, apiUsage: nil)

        XCTAssertGreaterThanOrEqual(snapshot.primaryRows.count, 2)

        let sessionRow = snapshot.primaryRows.first { $0.id == "claude-session" }
        XCTAssertNotNil(sessionRow)
        XCTAssertEqual(sessionRow?.usedPercentage, 45.0)

        let weeklyRow = snapshot.primaryRows.first { $0.id == "claude-weekly" }
        XCTAssertNotNil(weeklyRow)
        XCTAssertEqual(weeklyRow?.usedPercentage, 25.0)
    }

    func testAdapterSessionRowSupportsPaceMarkers() {
        let usage = makeClaudeUsage(sessionPercentage: 10.0, weeklyPercentage: 5.0)

        let snapshot = ClaudeUsageSnapshotAdapter.snapshot(from: usage, apiUsage: nil)

        let sessionRow = snapshot.primaryRows.first { $0.id == "claude-session" }
        XCTAssertTrue(sessionRow?.supportsPaceMarkers == true)
    }

    func testAdapterWeeklyRowSupportsPaceMarkers() {
        let usage = makeClaudeUsage(sessionPercentage: 10.0, weeklyPercentage: 5.0)

        let snapshot = ClaudeUsageSnapshotAdapter.snapshot(from: usage, apiUsage: nil)

        let weeklyRow = snapshot.primaryRows.first { $0.id == "claude-weekly" }
        XCTAssertTrue(weeklyRow?.supportsPaceMarkers == true)
    }

    func testAdapterNilApiUsageCreatesNoCards() {
        let usage = makeClaudeUsage(sessionPercentage: 20.0, weeklyPercentage: 10.0)

        let snapshot = ClaudeUsageSnapshotAdapter.snapshot(from: usage, apiUsage: nil)

        XCTAssertTrue(snapshot.secondaryCards.isEmpty)
        XCTAssertNil(snapshot.apiUsage)
    }

    func testSnapshotAPIUsageStaysWithItsProfile() {
        let usage = makeClaudeUsage(sessionPercentage: 20, weeklyPercentage: 10)
        let firstAPI = makeAPIUsage(currentSpendCents: 500, prepaidCreditsCents: 10000)
        let secondAPI = makeAPIUsage(currentSpendCents: 2500, prepaidCreditsCents: 30000)
        let first = ClaudeUsageSnapshotAdapter.snapshot(from: usage, apiUsage: firstAPI)
        let second = ClaudeUsageSnapshotAdapter.snapshot(from: usage, apiUsage: secondAPI)
        XCTAssertEqual(first.apiUsage, firstAPI)
        XCTAssertEqual(second.apiUsage, secondAPI)
        XCTAssertNil(ProviderUsageSnapshot.empty(for: .codex).apiUsage)
    }

    func testAdapterWithApiUsageCreatesCard() {
        let usage = makeClaudeUsage(sessionPercentage: 20.0, weeklyPercentage: 10.0)
        let apiUsage = makeAPIUsage(currentSpendCents: 500, prepaidCreditsCents: 10000)

        let snapshot = ClaudeUsageSnapshotAdapter.snapshot(from: usage, apiUsage: apiUsage)

        let apiCard = snapshot.secondaryCards.first { $0.id == "claude-api-usage" }
        XCTAssertNotNil(apiCard)
        XCTAssertEqual(snapshot.apiUsage, apiUsage)
    }

    func testAdapterWithApiCostCreatesAdditionalCard() {
        let usage = makeClaudeUsage(sessionPercentage: 20.0, weeklyPercentage: 10.0)
        let apiUsage = makeAPIUsage(
            currentSpendCents: 500,
            prepaidCreditsCents: 10000,
            apiTokenCostCents: 123.45
        )

        let snapshot = ClaudeUsageSnapshotAdapter.snapshot(from: usage, apiUsage: apiUsage)

        let costCard = snapshot.secondaryCards.first { $0.id == "claude-api-cost" }
        XCTAssertNotNil(costCard)
    }

    func testAdapterOpusRowIncludedWhenUsed() {
        let usage = makeClaudeUsage(
            sessionPercentage: 20.0,
            weeklyPercentage: 10.0,
            opusWeeklyTokensUsed: 5000,
            opusWeeklyPercentage: 15.0
        )

        let snapshot = ClaudeUsageSnapshotAdapter.snapshot(from: usage, apiUsage: nil)

        let opusRow = snapshot.primaryRows.first { $0.id == "claude-opus-weekly" }
        XCTAssertNotNil(opusRow)
        XCTAssertEqual(opusRow?.usedPercentage, 15.0)
        XCTAssertEqual(opusRow?.accentStyle, .secondary)
    }

    func testAdapterOpusRowOmittedWhenZero() {
        let usage = makeClaudeUsage(sessionPercentage: 20.0, weeklyPercentage: 10.0)

        let snapshot = ClaudeUsageSnapshotAdapter.snapshot(from: usage, apiUsage: nil)

        let opusRow = snapshot.primaryRows.first { $0.id == "claude-opus-weekly" }
        XCTAssertNil(opusRow)
    }

    func testAdapterSonnetRowIncludedWhenUsed() {
        let usage = makeClaudeUsage(
            sessionPercentage: 20.0,
            weeklyPercentage: 10.0,
            sonnetWeeklyTokensUsed: 3000,
            sonnetWeeklyPercentage: 8.0
        )

        let snapshot = ClaudeUsageSnapshotAdapter.snapshot(from: usage, apiUsage: nil)

        let sonnetRow = snapshot.primaryRows.first { $0.id == "claude-sonnet-weekly" }
        XCTAssertNotNil(sonnetRow)
        XCTAssertEqual(sonnetRow?.usedPercentage, 8.0)
    }

    // MARK: - ProviderHistory Tests

    func testHistoryPointCreation() {
        let timestamp = Date()
        let point = ProviderHistoryPoint(
            provider: .claude,
            series: .session,
            timestamp: timestamp,
            value: 42.5,
            unit: .percentage
        )

        XCTAssertEqual(point.provider, .claude)
        XCTAssertEqual(point.series, .session)
        XCTAssertEqual(point.timestamp, timestamp)
        XCTAssertEqual(point.value, 42.5)
        XCTAssertEqual(point.unit, .percentage)
        XCTAssertNil(point.resetTime)
        XCTAssertTrue(point.metadata.isEmpty)
    }

    func testHistoryDataFilterByProvider() {
        let points = [
            ProviderHistoryPoint(provider: .claude, series: .session, timestamp: Date(), value: 10),
            ProviderHistoryPoint(provider: .codex, series: .monthly, timestamp: Date(), value: 20),
            ProviderHistoryPoint(provider: .claude, series: .weekly, timestamp: Date(), value: 30)
        ]
        let data = ProviderHistoryData(points: points)

        let claudePoints = data.points(for: .claude)
        XCTAssertEqual(claudePoints.count, 2)

        let codexPoints = data.points(for: .codex)
        XCTAssertEqual(codexPoints.count, 1)
    }

    func testHistoryDataFilterBySeries() {
        let points = [
            ProviderHistoryPoint(provider: .claude, series: .session, timestamp: Date(), value: 10),
            ProviderHistoryPoint(provider: .claude, series: .weekly, timestamp: Date(), value: 20),
            ProviderHistoryPoint(provider: .codex, series: .session, timestamp: Date(), value: 30)
        ]
        let data = ProviderHistoryData(points: points)

        let sessionPoints = data.points(for: .session)
        XCTAssertEqual(sessionPoints.count, 2)

        let weeklyPoints = data.points(for: .weekly)
        XCTAssertEqual(weeklyPoints.count, 1)
    }

    func testHistoryDataFilterByProviderAndSeries() {
        let points = [
            ProviderHistoryPoint(provider: .claude, series: .session, timestamp: Date(), value: 10),
            ProviderHistoryPoint(provider: .claude, series: .weekly, timestamp: Date(), value: 20),
            ProviderHistoryPoint(provider: .codex, series: .session, timestamp: Date(), value: 30)
        ]
        let data = ProviderHistoryData(points: points)

        let filtered = data.points(for: .claude, series: .session)
        XCTAssertEqual(filtered.count, 1)
        XCTAssertEqual(filtered.first?.value, 10)
    }

    func testHistoryDataSeriesGrouping() {
        let points = [
            ProviderHistoryPoint(provider: .claude, series: .session, timestamp: Date(), value: 10),
            ProviderHistoryPoint(provider: .claude, series: .session, timestamp: Date(), value: 20),
            ProviderHistoryPoint(provider: .claude, series: .weekly, timestamp: Date(), value: 30)
        ]
        let data = ProviderHistoryData(points: points)

        let series = data.series(for: .claude)
        XCTAssertEqual(series.count, 2)

        let sessionSeries = series.first { $0.kind == .session }
        XCTAssertNotNil(sessionSeries)
        XCTAssertEqual(sessionSeries?.points.count, 2)
        XCTAssertEqual(sessionSeries?.provider, .claude)
        XCTAssertEqual(sessionSeries?.displayName, ProviderHistorySeriesKind.session.displayName)
    }

    func testEmptyHistoryData() {
        let data = ProviderHistoryData()

        XCTAssertTrue(data.isEmpty)
        XCTAssertEqual(data.count, 0)
        XCTAssertTrue(data.points(for: .claude).isEmpty)
        XCTAssertTrue(data.series(for: .claude).isEmpty)
    }

    func testHistoryDataAddPoint() {
        var data = ProviderHistoryData()
        let point = ProviderHistoryPoint(
            provider: .claude,
            series: .session,
            timestamp: Date(),
            value: 55.0
        )

        data.addPoint(point)

        XCTAssertEqual(data.count, 1)
        XCTAssertFalse(data.isEmpty)
    }

    // MARK: - HistoryValueUnit Tests

    func testHistoryValueUnitRawValues() {
        XCTAssertEqual(HistoryValueUnit.percentage.rawValue, "percentage")
        XCTAssertEqual(HistoryValueUnit.tokens.rawValue, "tokens")
        XCTAssertEqual(HistoryValueUnit.requests.rawValue, "requests")
        XCTAssertEqual(HistoryValueUnit.cents.rawValue, "cents")
        XCTAssertEqual(HistoryValueUnit.dollars.rawValue, "dollars")
        XCTAssertEqual(HistoryValueUnit.count.rawValue, "count")
    }

    // MARK: - ProviderHistorySeriesKind Tests

    func testHistorySeriesKindCases() {
        let allCases = ProviderHistorySeriesKind.allCases
        XCTAssertTrue(allCases.contains(.session))
        XCTAssertTrue(allCases.contains(.weekly))
        XCTAssertTrue(allCases.contains(.monthly))
        XCTAssertTrue(allCases.contains(.billing))
        XCTAssertTrue(allCases.contains(.premiumRequests))
        XCTAssertTrue(allCases.contains(.chatRequests))
        XCTAssertTrue(allCases.contains(.experimental))
    }

    func testHistorySeriesKindDisplayNames() {
        XCTAssertFalse(ProviderHistorySeriesKind.session.displayName.isEmpty)
        XCTAssertFalse(ProviderHistorySeriesKind.weekly.displayName.isEmpty)
        XCTAssertFalse(ProviderHistorySeriesKind.billing.displayName.isEmpty)
    }

    // MARK: - ClaudeHistoryAdapter Tests

    func testSessionResetConvertsToSessionSeries() {
        let resetTime = Date()
        let snapshot = UsageSnapshot(
            resetType: .sessionReset,
            sessionTokensUsed: 5000,
            sessionPercentage: 45.0,
            triggeringResetTime: resetTime
        )

        let points = ClaudeHistoryAdapter.historyPoints(from: snapshot)

        XCTAssertEqual(points.count, 1)
        XCTAssertEqual(points.first?.provider, .claude)
        XCTAssertEqual(points.first?.series, .session)
        XCTAssertEqual(points.first?.value, 45.0)
        XCTAssertEqual(points.first?.unit, .percentage)
        XCTAssertEqual(points.first?.resetTime, resetTime)
    }

    func testWeeklyResetConvertsToWeeklySeries() {
        let resetTime = Date()
        let snapshot = UsageSnapshot(
            resetType: .weeklyReset,
            weeklyTokensUsed: 50000,
            weeklyPercentage: 60.0,
            triggeringResetTime: resetTime
        )

        let points = ClaudeHistoryAdapter.historyPoints(from: snapshot)

        XCTAssertEqual(points.count, 1)
        XCTAssertEqual(points.first?.provider, .claude)
        XCTAssertEqual(points.first?.series, .weekly)
        XCTAssertEqual(points.first?.value, 60.0)
        XCTAssertEqual(points.first?.unit, .percentage)
    }

    func testBillingCycleResetConvertsToBillingSeries() {
        let resetTime = Date()
        let snapshot = UsageSnapshot(
            resetType: .billingCycle,
            apiSpendCents: 2500,
            apiCurrency: "USD",
            triggeringResetTime: resetTime
        )

        let points = ClaudeHistoryAdapter.historyPoints(from: snapshot)

        XCTAssertEqual(points.count, 1)
        XCTAssertEqual(points.first?.provider, .claude)
        XCTAssertEqual(points.first?.series, .billing)
        XCTAssertEqual(points.first?.value, 2500.0)
        XCTAssertEqual(points.first?.unit, .cents)
        XCTAssertEqual(points.first?.metadata["currency"], "USD")
    }

    func testSessionResetWithNoDataReturnsEmpty() {
        let snapshot = UsageSnapshot(
            resetType: .sessionReset,
            triggeringResetTime: Date()
        )

        let points = ClaudeHistoryAdapter.historyPoints(from: snapshot)

        XCTAssertTrue(points.isEmpty)
    }

    func testWeeklyResetWithNoDataReturnsEmpty() {
        let snapshot = UsageSnapshot(
            resetType: .weeklyReset,
            triggeringResetTime: Date()
        )

        let points = ClaudeHistoryAdapter.historyPoints(from: snapshot)

        XCTAssertTrue(points.isEmpty)
    }

    // MARK: - ProviderCredentials Tests

    func testProviderCredentialsCodableRoundTrip() throws {
        let creds = ProviderCredentials(
            claude: ClaudeProviderCredentials(
                sessionKey: "sk-test-key",
                organizationId: "org-123"
            ),
            codex: CodexProviderCredentials(authSource: .apiKey, apiKey: "codex-key"),
            copilot: CopilotProviderCredentials(githubToken: "ghp_token123")
        )

        let data = try JSONEncoder().encode(creds)
        let decoded = try JSONDecoder().decode(ProviderCredentials.self, from: data)

        XCTAssertEqual(creds, decoded)
    }

    func testClaudeCredentialsStoreRetrieve() {
        let claudeCreds = ClaudeProviderCredentials(
            sessionKey: "sk-session",
            organizationId: "org-abc",
            cliCredentialsJSON: "{\"token\": \"test\"}"
        )
        let creds = ProviderCredentials(claude: claudeCreds)

        XCTAssertNotNil(creds.claude)
        XCTAssertEqual(creds.claude?.sessionKey, "sk-session")
        XCTAssertEqual(creds.claude?.organizationId, "org-abc")
        XCTAssertEqual(creds.claude?.cliCredentialsJSON, "{\"token\": \"test\"}")
        XCTAssertNil(creds.codex)
        XCTAssertNil(creds.copilot)
    }

    func testClaudeCredentialsComputedProperties() {
        let withClaudeAI = ClaudeProviderCredentials(
            sessionKey: "sk-key",
            organizationId: "org-id"
        )
        XCTAssertTrue(withClaudeAI.hasClaudeAI)
        XCTAssertFalse(withClaudeAI.hasAPIConsole)

        let withAPI = ClaudeProviderCredentials(
            apiSessionKey: "api-key",
            apiOrganizationId: "api-org"
        )
        XCTAssertFalse(withAPI.hasClaudeAI)
        XCTAssertTrue(withAPI.hasAPIConsole)

        let withCLI = ClaudeProviderCredentials(
            cliCredentialsJSON: "{}",
            hasCliAccount: true
        )
        XCTAssertTrue(withCLI.hasCLI)
    }

    func testCodexCredentialsWithAuthJson() {
        let codexCreds = CodexProviderCredentials(authSource: .authJson)
        let creds = ProviderCredentials(codex: codexCreds)

        XCTAssertNotNil(creds.codex)
        XCTAssertEqual(creds.codex?.authSource, .authJson)
        XCTAssertNil(creds.codex?.apiKey)
    }

    func testCodexCredentialsWithApiKey() {
        let codexCreds = CodexProviderCredentials(
            authSource: .apiKey,
            apiKey: "sk-codex-key-123"
        )
        let creds = ProviderCredentials(codex: codexCreds)

        XCTAssertNotNil(creds.codex)
        XCTAssertEqual(creds.codex?.authSource, .apiKey)
        XCTAssertEqual(creds.codex?.apiKey, "sk-codex-key-123")
    }

    func testCopilotCredentialsStoreRetrieve() {
        let copilotCreds = CopilotProviderCredentials(
            githubToken: "ghp_abc123",
            mode: .orgReporting,
            organizationLogin: "my-org"
        )
        let creds = ProviderCredentials(copilot: copilotCreds)

        XCTAssertNotNil(creds.copilot)
        XCTAssertEqual(creds.copilot?.githubToken, "ghp_abc123")
        XCTAssertEqual(creds.copilot?.mode, .orgReporting)
        XCTAssertEqual(creds.copilot?.organizationLogin, "my-org")
    }

    func testCopilotCredentialsDefaultMode() {
        let copilotCreds = CopilotProviderCredentials(githubToken: "ghp_xyz")

        XCTAssertEqual(copilotCreds.mode, .personalExperimental)
        XCTAssertNil(copilotCreds.enterpriseSlug)
        XCTAssertNil(copilotCreds.organizationLogin)
    }

    func testCopilotProviderModeDisplayNames() {
        XCTAssertEqual(CopilotProviderMode.personalExperimental.displayName, "Personal (Experimental)")
        XCTAssertEqual(CopilotProviderMode.orgReporting.displayName, "Organization Reporting")
    }

    func testProviderCredentialsHasAny() {
        let empty = ProviderCredentials()
        XCTAssertFalse(empty.hasAny)

        let withClaude = ProviderCredentials(
            claude: ClaudeProviderCredentials(sessionKey: "sk")
        )
        XCTAssertTrue(withClaude.hasAny)

        let withCodex = ProviderCredentials(
            codex: CodexProviderCredentials()
        )
        XCTAssertTrue(withCodex.hasAny)

        let withCopilot = ProviderCredentials(
            copilot: CopilotProviderCredentials()
        )
        XCTAssertTrue(withCopilot.hasAny)
    }

    // MARK: - Helpers

    private func makeClaudeUsage(
        sessionPercentage: Double,
        weeklyPercentage: Double,
        opusWeeklyTokensUsed: Int = 0,
        opusWeeklyPercentage: Double = 0,
        sonnetWeeklyTokensUsed: Int = 0,
        sonnetWeeklyPercentage: Double = 0
    ) -> ClaudeUsage {
        ClaudeUsage(
            sessionTokensUsed: Int(sessionPercentage * 1000),
            sessionLimit: 100_000,
            sessionPercentage: sessionPercentage,
            sessionResetTime: Date().addingTimeInterval(3600),
            weeklyTokensUsed: Int(weeklyPercentage * 10_000),
            weeklyLimit: 1_000_000,
            weeklyPercentage: weeklyPercentage,
            weeklyResetTime: Date().addingTimeInterval(86400),
            opusWeeklyTokensUsed: opusWeeklyTokensUsed,
            opusWeeklyPercentage: opusWeeklyPercentage,
            sonnetWeeklyTokensUsed: sonnetWeeklyTokensUsed,
            sonnetWeeklyPercentage: sonnetWeeklyPercentage,
            sonnetWeeklyResetTime: nil,
            designWeeklyTokensUsed: 0,
            designWeeklyPercentage: 0,
            designWeeklyResetTime: nil,
            fableWeeklyTokensUsed: 0,
            fableWeeklyPercentage: 0,
            fableWeeklyResetTime: nil,
            costUsed: nil,
            costLimit: nil,
            costCurrency: nil,
            overageBalance: nil,
            overageBalanceCurrency: nil,
            lastUpdated: Date(),
            userTimezone: .current
        )
    }

    private func makeAPIUsage(
        currentSpendCents: Int,
        prepaidCreditsCents: Int,
        apiTokenCostCents: Double? = nil
    ) -> APIUsage {
        APIUsage(
            currentSpendCents: currentSpendCents,
            resetsAt: Date().addingTimeInterval(86400 * 30),
            prepaidCreditsCents: prepaidCreditsCents,
            currency: "USD",
            apiTokenCostCents: apiTokenCostCents,
            apiCostByModel: nil,
            costBySource: nil,
            dailyCostCents: nil
        )
    }

    private func makeMetricRow(
        id: String,
        title: String,
        usedPercentage: Double? = nil
    ) -> ProviderMetricRow {
        ProviderMetricRow(
            id: id,
            title: title,
            usedPercentage: usedPercentage
        )
    }
}
