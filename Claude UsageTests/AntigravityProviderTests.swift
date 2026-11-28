import XCTest
@testable import Claude_Usage

@MainActor
final class AntigravityProviderTests: XCTestCase {

    /// Shape of `RetrieveUserQuotaSummary` from Antigravity 2.36 (Claude group listed first on purpose).
    private let sampleJSON = """
    {"response":{"groups":[
      {"displayName":"Claude and GPT models","buckets":[
        {"bucketId":"3p-weekly","window":"weekly","remainingFraction":1},
        {"bucketId":"3p-5h","window":"5h","remainingFraction":0.5,"resetTime":"2026-11-28T11:49:39Z"}]},
      {"displayName":"Gemini Models","buckets":[
        {"bucketId":"gemini-weekly","window":"weekly","remainingFraction":0.9573362,"resetTime":"2026-12-05T06:37:33Z"},
        {"bucketId":"gemini-5h","window":"5h","remainingFraction":0.8593447,"resetTime":"2026-11-28T11:37:33Z"}]}
    ]}}
    """

    private func snapshot() throws -> ProviderUsageSnapshot {
        let decoded = try JSONDecoder().decode(AntigravityQuotaResponse.self, from: Data(sampleJSON.utf8))
        return AntigravityUsageProviderFetcher.snapshot(from: try XCTUnwrap(decoded.response))
    }

    func testGeminiGroupDrivesSessionAndWeeklyRows() throws {
        let rows = try snapshot().primaryRows
        XCTAssertEqual(rows.map(\.id), ["antigravity-session", "antigravity-weekly", "antigravity-3p-5h", "antigravity-3p-7d"])
        XCTAssertEqual(rows[0].title, "Gemini · 5-Hour")
        XCTAssertEqual(try XCTUnwrap(rows[0].usedPercentage), 14.07, accuracy: 0.01)
        XCTAssertEqual(rows[0].periodDuration, 5 * 3600)
        XCTAssertEqual(rows[1].title, "Gemini · Weekly")
        XCTAssertEqual(try XCTUnwrap(rows[1].usedPercentage), 4.27, accuracy: 0.01)
        XCTAssertEqual(rows[1].periodDuration, 7 * 24 * 3600)
        XCTAssertNotNil(rows[1].resetTime)
    }

    func testUnusedBucketWithoutResetTimeShowsZero() throws {
        let weekly3p = try XCTUnwrap(snapshot().primaryRows.first { $0.id == "antigravity-3p-7d" })
        XCTAssertEqual(weekly3p.title, "Claude & GPT · Weekly")
        XCTAssertEqual(weekly3p.usedPercentage, 0)
        XCTAssertNil(weekly3p.resetTime)
        XCTAssertFalse(weekly3p.supportsPaceMarkers)
    }

    func testMissingDaemonFileThrows() async {
        let empty = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fetcher = AntigravityUsageProviderFetcher(localService: AntigravityLocalService(daemonDirectories: [empty]))
        do {
            _ = try await fetcher.fetchUsage(for: Profile(name: "AG", providerKind: .antigravity))
            XCTFail("Expected an error without a running Antigravity")
        } catch {}
    }

    func testProviderKindMetadata() {
        XCTAssertEqual(UsageProviderKind.antigravity.displayName, "Antigravity")
        XCTAssertEqual(UsageProviderKind.antigravity.menuBarPrefix, "AG")
        XCTAssertTrue(UsageProviderKind.allCases.contains(.antigravity))
    }
}
