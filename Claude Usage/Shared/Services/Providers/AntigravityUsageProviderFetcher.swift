//
//  AntigravityUsageProviderFetcher.swift
//  Claude Usage
//
//  Created by Claude Code on 2026-11-28.
//

import Foundation
import SwiftUI

/// Finds the local Antigravity language server. Antigravity (app and `agy` CLI)
/// writes `~/.gemini/<app>/daemon/hub_<port>.json` with its ports and a local
/// CSRF token; the token only works against 127.0.0.1.
struct AntigravityLocalService {
    struct Endpoint: Equatable {
        let httpPort: Int
        let csrfToken: String
    }

    static let shared = AntigravityLocalService()

    let daemonDirectories: [URL]

    init(daemonDirectories: [URL]? = nil) {
        if let daemonDirectories {
            self.daemonDirectories = daemonDirectories
        } else {
            let gemini = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini")
            self.daemonDirectories = [
                gemini.appendingPathComponent("antigravity/daemon"),
                gemini.appendingPathComponent("antigravity-cli/daemon")
            ]
        }
    }

    /// True if Antigravity has been used on this Mac (app or CLI).
    var isInstalled: Bool {
        daemonDirectories.contains { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Daemon files from running language servers, newest first.
    func endpoints() -> [Endpoint] {
        let fm = FileManager.default
        var found: [(Date, Endpoint)] = []
        for dir in daemonDirectories {
            guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { continue }
            for file in files where file.lastPathComponent.hasPrefix("hub_") && file.pathExtension == "json" {
                guard let data = try? Data(contentsOf: file),
                      let info = try? JSONDecoder().decode(DaemonInfo.self, from: data),
                      let port = info.httpPort, let token = info.csrfToken, !token.isEmpty else { continue }
                // Skip files left behind by a language server that has exited.
                if let pid = info.pid, kill(pid_t(pid), 0) != 0, errno == ESRCH { continue }
                let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                found.append((modified, Endpoint(httpPort: port, csrfToken: token)))
            }
        }
        return found.sorted { $0.0 > $1.0 }.map(\.1)
    }

    private struct DaemonInfo: Decodable {
        let pid: Int?
        let httpPort: Int?
        let csrfToken: String?
    }
}

/// Fetches Antigravity's 5-hour and weekly limits from the local language server
/// (`RetrieveUserQuotaSummary`, the data behind Antigravity's own quota panel).
@MainActor
class AntigravityUsageProviderFetcher: UsageProviderFetcher {
    let providerKind: UsageProviderKind = .antigravity

    private let localService: AntigravityLocalService
    private let session: URLSession

    init(localService: AntigravityLocalService = .shared, session: URLSession = .shared) {
        self.localService = localService
        self.session = session
    }

    func fetchUsage(for profile: Profile) async throws -> ProviderUsageSnapshot {
        let endpoints = localService.endpoints()
        guard !endpoints.isEmpty else {
            // Not a login problem: Antigravity is simply closed. Using
            // .apiUnauthorized here wrongly showed "credentials expired".
            throw AppError(code: .apiServiceUnavailable, message: "Antigravity is not running. Open Antigravity (or agy) to read its usage.")
        }

        var lastError: Error?
        for endpoint in endpoints {
            do {
                let summary = try await fetchQuotaSummary(endpoint: endpoint)
                return Self.snapshot(from: summary)
            } catch {
                lastError = error
            }
        }
        LoggingService.shared.logError("Antigravity usage fetch failed: \(lastError?.localizedDescription ?? "unknown")")
        throw lastError ?? URLError(.cannotConnectToHost)
    }

    private func fetchQuotaSummary(endpoint: AntigravityLocalService.Endpoint) async throws -> AntigravityQuotaSummary {
        let url = URL(string: "http://127.0.0.1:\(endpoint.httpPort)/exa.language_server_pb.LanguageServerService/RetrieveUserQuotaSummary")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
        request.setValue(endpoint.csrfToken, forHTTPHeaderField: "X-Codeium-Csrf-Token")
        request.httpBody = Data(#"{"metadata":{"ideName":"antigravity","extensionName":"antigravity","locale":"en"}}"#.utf8)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let decoded = try JSONDecoder().decode(AntigravityQuotaResponse.self, from: data)
        guard let summary = decoded.response, !summary.groups.isEmpty else {
            throw AppError(code: .apiUnauthorized, message: "Antigravity returned no quota data. Sign in to Antigravity.")
        }
        return summary
    }

    /// Converts the quota summary into rows. The Gemini group comes first so the
    /// menu bar shows its 5-hour ("session") and weekly limits; other groups follow
    /// as extra rows in the popover.
    nonisolated static func snapshot(from summary: AntigravityQuotaSummary, fetchedAt: Date = Date()) -> ProviderUsageSnapshot {
        let groups = summary.groups.sorted { lhs, rhs in
            lhs.isGemini && !rhs.isGemini
        }

        var rows: [ProviderMetricRow] = []
        for (index, group) in groups.enumerated() {
            let isMain = index == 0
            let label = group.shortName
            let ordered = group.buckets.sorted { $0.isFiveHour && !$1.isFiveHour }
            for bucket in ordered where bucket.isFiveHour || bucket.isWeekly {
                let used = max(0, min(100, (1 - (bucket.remainingFraction ?? 1)) * 100))
                let period: TimeInterval = bucket.isWeekly ? 7 * 24 * 3600 : 5 * 3600
                // Main group ids match the menu bar's "session"/"week" lookup;
                // other groups use ids that never match it.
                let id: String
                if isMain {
                    id = bucket.isWeekly ? "antigravity-weekly" : "antigravity-session"
                } else {
                    id = "antigravity-\(group.slug)-" + (bucket.isWeekly ? "7d" : "5h")
                }
                rows.append(ProviderMetricRow(
                    id: id,
                    title: bucket.isWeekly ? "\(label) · Weekly" : "\(label) · 5-Hour",
                    tag: bucket.isWeekly ? "Weekly" : nil,
                    subtitle: bucket.isWeekly ? "7-day window" : "5-hour window",
                    usedPercentage: used,
                    resetTime: bucket.resetDate,
                    periodDuration: period,
                    supportsPaceMarkers: bucket.resetDate != nil,
                    accentStyle: isMain ? .primary : .secondary
                ))
            }
        }

        return ProviderUsageSnapshot(
            provider: .antigravity,
            title: "Antigravity",
            subtitle: "Connected",
            primaryRows: rows,
            secondaryCards: [
                ProviderSupplementaryCard(
                    id: "antigravity-status",
                    kind: .providerStatus(connected: true, statusText: "Connected via local Antigravity")
                )
            ],
            fetchedAt: fetchedAt
        )
    }
}

// MARK: - Response models

struct AntigravityQuotaResponse: Decodable {
    let response: AntigravityQuotaSummary?
}

struct AntigravityQuotaSummary: Decodable {
    let groups: [AntigravityQuotaGroup]

    init(groups: [AntigravityQuotaGroup]) { self.groups = groups }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        groups = (try? c.decode([AntigravityQuotaGroup].self, forKey: .groups)) ?? []
    }

    enum CodingKeys: String, CodingKey { case groups }
}

struct AntigravityQuotaGroup: Decodable {
    let displayName: String
    let buckets: [AntigravityQuotaBucket]

    init(displayName: String, buckets: [AntigravityQuotaBucket]) {
        self.displayName = displayName
        self.buckets = buckets
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        displayName = (try? c.decode(String.self, forKey: .displayName)) ?? "Models"
        buckets = (try? c.decode([AntigravityQuotaBucket].self, forKey: .buckets)) ?? []
    }

    enum CodingKeys: String, CodingKey { case displayName, buckets }

    var isGemini: Bool {
        displayName.localizedCaseInsensitiveContains("gemini")
            || buckets.contains { ($0.bucketId ?? "").hasPrefix("gemini") }
    }

    /// "Gemini Models" → "Gemini", "Claude and GPT models" → "Claude & GPT"
    var shortName: String {
        var name = displayName
        for suffix in [" models", " Models"] where name.hasSuffix(suffix) {
            name = String(name.dropLast(suffix.count))
        }
        return name.replacingOccurrences(of: " and ", with: " & ")
    }

    var slug: String {
        let id = buckets.first?.bucketId ?? displayName
        return id.split(separator: "-").first.map(String.init)?.lowercased() ?? "other"
    }
}

struct AntigravityQuotaBucket: Decodable {
    let bucketId: String?
    let window: String?
    let remainingFraction: Double?
    let resetTime: String?

    init(bucketId: String?, window: String?, remainingFraction: Double?, resetTime: String?) {
        self.bucketId = bucketId
        self.window = window
        self.remainingFraction = remainingFraction
        self.resetTime = resetTime
    }

    var isWeekly: Bool { window?.lowercased() == "weekly" || (bucketId ?? "").hasSuffix("weekly") }
    var isFiveHour: Bool { window?.lowercased() == "5h" || (bucketId ?? "").hasSuffix("5h") }

    var resetDate: Date? {
        guard let resetTime else { return nil }
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return ISO8601DateFormatter().date(from: resetTime) ?? withFraction.date(from: resetTime)
    }
}
