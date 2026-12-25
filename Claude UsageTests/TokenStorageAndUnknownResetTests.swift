import XCTest
@testable import Claude_Usage

/// All tokens are dummies; storage is an in-memory vault plus a throwaway defaults suite.
@MainActor
final class CopilotTokenStoreTests: XCTestCase {
    private final class MemoryVault: ProfileCredentialStorage {
        var data: Data?
        var failReads = false
        var failWrites = false
        var dropWrites = false
        var writeCount = 0

        func loadProfileVault() throws -> Data? {
            if failReads { throw KeychainError.loadFailed(status: -25308) }
            return data
        }
        func saveProfileVault(_ data: Data) throws {
            if failWrites { throw KeychainError.saveFailed(status: -25308) }
            writeCount += 1
            if !dropWrites { self.data = data }
        }
    }

    private let key = CopilotTokenStore.legacyDefaultsKey

    private func withStore(_ body: (CopilotTokenStore, UserDefaults, MemoryVault) throws -> Void) throws {
        let suite = "copilot-token-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let vault = MemoryVault()
        try body(CopilotTokenStore(defaults: defaults, vault: vault), defaults, vault)
    }

    func testMovesUnencryptedTokenOnce() throws {
        try withStore { store, defaults, vault in
            defaults.set(" dummy-token\n", forKey: key)
            XCTAssertEqual(store.load(), "dummy-token")
            XCTAssertNil(defaults.object(forKey: key))
            XCTAssertEqual(vault.data, Data("dummy-token".utf8))
            XCTAssertEqual(store.load(), "dummy-token")
            XCTAssertEqual(vault.writeCount, 1)
        }
    }

    func testKeepsUnencryptedTokenUntilKeychainHoldsIt() throws {
        for breakVault: (MemoryVault) -> Void in [{ $0.failWrites = true }, { $0.dropWrites = true }, { $0.failReads = true }] {
            try withStore { store, defaults, vault in
                defaults.set("dummy-token", forKey: key)
                breakVault(vault)
                XCTAssertEqual(store.load(), "dummy-token")
                XCTAssertEqual(defaults.string(forKey: key), "dummy-token")

                vault.failWrites = false; vault.dropWrites = false; vault.failReads = false
                XCTAssertEqual(store.load(), "dummy-token")
                XCTAssertNil(defaults.object(forKey: key))
            }
        }
    }

    func testNewTokenIsNeverWrittenUnencrypted() throws {
        try withStore { store, defaults, vault in
            vault.failWrites = true
            store.save("dummy-token")
            XCTAssertNil(defaults.object(forKey: key))
            vault.failWrites = false
            store.save("dummy-token")
            XCTAssertNil(defaults.object(forKey: key))
            XCTAssertEqual(store.load(), "dummy-token")
        }
    }

    func testClearingRemovesTokenAndCreatesNoEmptyItem() throws {
        try withStore { store, _, vault in
            store.save(nil)
            XCTAssertNil(vault.data)
            store.save("dummy-token")
            store.save(nil)
            XCTAssertNil(store.load())
        }
    }

    /// Real Keychain code, but a one-off item that is deleted again.
    func testRoundTripThroughRealKeychainCode() throws {
        let service = "com.claudeusagetracker.tests.\(UUID())"
        defer {
            SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                           kSecAttrService as String: service,
                           kSecUseDataProtectionKeychain as String: false] as CFDictionary)
        }
        let suite = "copilot-token-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("dummy-token", forKey: key)
        let store = CopilotTokenStore(defaults: defaults, vault: ProfileKeychainVault(service: service))
        XCTAssertEqual(store.load(), "dummy-token")
        XCTAssertNil(defaults.object(forKey: key))
        XCTAssertEqual(store.load(), "dummy-token")
    }
}

@MainActor
final class UnknownResetTests: XCTestCase {
    private func parse(_ json: String) throws -> ClaudeUsage {
        let suite = "unknown-reset-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        return try ClaudeAPIService().parseUsageResponse(
            Data(json.utf8), accountKey: "test",
            highWaterMarks: ClaudeAPIService.WeeklyHighWaterMarks(defaults: defaults))
    }

    func testMissingOrUnreadableResetsAreUnknownEverywhere() throws {
        for json in [
            #"{"five_hour":{"utilization":40,"resets_at":null},"seven_day":{"utilization":95,"resets_at":"not a date"}}"#,
            #"{"five_hour":{"utilization":40},"seven_day":{"utilization":95}}"#
        ] {
            let usage = try parse(json)
            XCTAssertNil(usage.knownSessionResetTime)
            XCTAssertNil(usage.knownWeeklyResetTime)
            XCTAssertNil(usage.observedSessionReset)
            XCTAssertNil(usage.observedWeeklyReset)
            XCTAssertEqual(usage.sessionPercentage, 40)

            // Popover rows: no time means no time line, pace colour or pace hint.
            let rows = ClaudeUsageSnapshotAdapter.snapshot(from: usage, apiUsage: nil).primaryRows
            XCTAssertEqual(rows.count, 2)
            for row in rows {
                XCTAssertNil(row.resetTime)
                XCTAssertNil(UsageStatusCalculator.elapsedFraction(
                    resetTime: row.resetTime, duration: try XCTUnwrap(row.periodDuration), showRemaining: false))
            }
        }
    }

    func testReportedResetsAreKnown() throws {
        let usage = try parse(#"{"five_hour":{"utilization":3,"resets_at":"2026-12-17T09:30:00+00:00"},"seven_day":{"utilization":1,"resets_at":"2026-12-20T01:00:00.123+00:00"}}"#)
        XCTAssertEqual(usage.knownSessionResetTime, Date(timeIntervalSince1970: 1_797_499_800))
        XCTAssertNotNil(usage.knownWeeklyResetTime)
    }

    func testRateLimitHeadersWithoutResetAreUnknown() throws {
        func usage(_ headers: [String: String]) throws -> ClaudeUsage {
            let response = try XCTUnwrap(HTTPURLResponse(
                url: URL(string: "https://example.invalid")!, statusCode: 200, httpVersion: nil, headerFields: headers))
            return ClaudeAPIService().parseUsageFromRateLimitHeaders(response)
        }
        let missing = try usage(["anthropic-ratelimit-unified-5h-utilization": "0.4"])
        XCTAssertNil(missing.knownSessionResetTime)
        XCTAssertNil(missing.knownWeeklyResetTime)
        let present = try usage(["anthropic-ratelimit-unified-5h-reset": "2000000000",
                                 "anthropic-ratelimit-unified-7d-reset": "2000000000"])
        XCTAssertNotNil(present.knownSessionResetTime)
        XCTAssertNotNil(present.knownWeeklyResetTime)
    }

    func testUnknownResetWritesNoResetToHistory() throws {
        let suite = "unknown-reset-history-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = UsageHistoryService(defaults: defaults)
        let id = UUID()
        var previous: ClaudeUsage?
        for percent in [80, 40, 0] {
            let usage = try parse("{\"five_hour\":{\"utilization\":\(percent)},\"seven_day\":{\"utilization\":\(percent)}}")
            history.recordClaudeRefresh(for: id, previous: previous, current: usage)
            previous = usage
        }
        let snapshots = history.loadHistory(for: id).snapshots
        XCTAssertFalse(snapshots.isEmpty)
        XCTAssertTrue(snapshots.allSatisfy { $0.isPeriodic == true })
    }

    func testSavedUsageFromOlderVersionsStillLoads() throws {
        var usage = ClaudeUsage.empty
        usage.sessionPercentage = 42
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(usage)) as? [String: Any])
        old["sessionResetKnown"] = nil
        old["weeklyResetKnown"] = nil
        func decode() throws -> ClaudeUsage {
            try JSONDecoder().decode(ClaudeUsage.self, from: JSONSerialization.data(withJSONObject: old))
        }
        XCTAssertEqual(try decode().sessionPercentage, 42)
        XCTAssertNotNil(try decode().knownSessionResetTime)
        XCTAssertNotNil(try decode().knownWeeklyResetTime)

        old["sessionResetTime"] = nil
        old["weeklyResetTime"] = nil
        XCTAssertNil(try decode().knownSessionResetTime)
        XCTAssertNil(try decode().knownWeeklyResetTime)
        XCTAssertEqual(try decode().effectiveSessionPercentage, 42)
    }

    func testUnknownFlagsSurviveSaving() throws {
        let usage = try JSONDecoder().decode(ClaudeUsage.self, from: JSONEncoder().encode(ClaudeUsage.empty))
        XCTAssertNil(usage.knownSessionResetTime)
        XCTAssertNil(usage.knownWeeklyResetTime)
    }

    func testUnknownWeeklyResetKeepsTheRealWindowsHighWaterMark() throws {
        let suite = "unknown-reset-marks-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let marks = ClaudeAPIService.WeeklyHighWaterMarks(defaults: defaults)
        let limits: [[String: Any]] = [["kind": "weekly_all", "is_active": false, "percent": 0]]
        let reset = Date().addingTimeInterval(86400)
        XCTAssertFalse(marks.evaluate(accountKey: "a", weeklyResetTime: reset, weeklyPercentage: 40, limits: limits))
        XCTAssertTrue(marks.evaluate(accountKey: "a", weeklyResetTime: nil, weeklyPercentage: 0, limits: limits))
        XCTAssertFalse(marks.evaluate(accountKey: "a", weeklyResetTime: nil, weeklyPercentage: 5, limits: limits))
        XCTAssertTrue(marks.evaluate(accountKey: "a", weeklyResetTime: reset, weeklyPercentage: 0, limits: limits))
    }
}
