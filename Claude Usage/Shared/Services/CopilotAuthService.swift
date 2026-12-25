//
//  CopilotAuthService.swift
//  Claude Usage
//
//  Created by Claude Code on 2026-04-01.
//

import Foundation

/// Keeps the GitHub CLI token in the login Keychain. Earlier versions stored it
/// unencrypted in UserDefaults; that copy is moved over once and removed only
/// after the Keychain is confirmed to hold it.
struct CopilotTokenStore {
    static let legacyDefaultsKey = "copilot.cliToken.cache"

    var defaults: UserDefaults = .standard
    var vault: ProfileCredentialStorage = ProfileKeychainVault(service: "com.claudeusagetracker.copilot-cli-token")

    func load() -> String? {
        if let legacy = defaults.string(forKey: Self.legacyDefaultsKey) {
            if let token = Self.normalized(legacy) {
                save(token)
                return token
            }
            defaults.removeObject(forKey: Self.legacyDefaultsKey)
        }
        return storedToken()
    }

    /// `nil` clears the stored token. A failed Keychain write leaves any older
    /// unencrypted copy in place and never creates a new one.
    func save(_ token: String?) {
        let token = token.flatMap(Self.normalized)
        do {
            // Nothing to clear: don't create an empty Keychain item.
            if token != nil || storedToken() != nil {
                try vault.saveProfileVault(Data((token ?? "").utf8))
            }
            guard storedToken() == token else { throw KeychainError.invalidData }
            defaults.removeObject(forKey: Self.legacyDefaultsKey)
        } catch {
            LoggingService.shared.logError("CopilotTokenStore: Keychain update failed: \(error.localizedDescription)")
        }
    }

    private func storedToken() -> String? {
        guard let data = try? vault.loadProfileVault() else { return nil }
        return Self.normalized(String(decoding: data, as: UTF8.self))
    }

    private static func normalized(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Service for managing GitHub Copilot authentication.
/// Supports GitHub OAuth device flow for personal usage tracking.
@MainActor
class CopilotAuthService {
    /// Hosted unit tests get no store, so they never touch the real login.
    static let shared = CopilotAuthService(
        tokenStore: NSClassFromString("XCTestCase") == nil ? CopilotTokenStore() : nil
    )

    private let tokenStore: CopilotTokenStore?
    private var cachedCLIToken: String?
    private var tokenRefreshTask: Task<String?, Never>?

    private init(tokenStore: CopilotTokenStore?) {
        self.tokenStore = tokenStore
        guard let tokenStore else { return }
        cachedCLIToken = tokenStore.load()

        Task {
            _ = await refreshCLITokenIfNeeded()
        }
    }

    var hasCLIToken: Bool {
        cachedCLIToken?.isEmpty == false
    }

    // MARK: - GitHub OAuth Device Flow

    /// GitHub OAuth client ID for device flow
    /// This should be configured with a registered GitHub OAuth app
    private let clientId = ""  // To be configured with actual OAuth app

    /// Starts the GitHub device flow authentication
    func startDeviceFlow() async throws -> GitHubDeviceFlowResponse {
        guard !clientId.isEmpty else {
            throw AppError(
                code: .configurationError,
                message: "GitHub OAuth client ID not configured",
                isRecoverable: false
            )
        }

        var request = URLRequest(url: URL(string: "https://github.com/login/device/code")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: String] = [
            "client_id": clientId,
            "scope": "copilot"
        ]
        request.httpBody = try JSONEncoder().encode(body)

        let (data, _) = try await URLSession.shared.data(for: request)
        return try JSONDecoder().decode(GitHubDeviceFlowResponse.self, from: data)
    }

    /// Polls for device flow token completion
    func pollForToken(deviceCode: String, interval: Int) async throws -> GitHubTokenResponse {
        guard !clientId.isEmpty else {
            throw AppError(
                code: .configurationError,
                message: "GitHub OAuth client ID not configured",
                isRecoverable: false
            )
        }

        var request = URLRequest(url: URL(string: "https://github.com/login/oauth/access_token")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: String] = [
            "client_id": clientId,
            "device_code": deviceCode,
            "grant_type": "urn:ietf:params:oauth:grant-type:device_code"
        ]
        request.httpBody = try JSONEncoder().encode(body)

        let (data, _) = try await URLSession.shared.data(for: request)
        return try JSONDecoder().decode(GitHubTokenResponse.self, from: data)
    }

    /// Validates an existing GitHub token
    func validateToken(_ token: String) async -> Bool {
        var request = URLRequest(url: URL(string: "https://api.github.com/user")!)
        request.setValue("Bearer \(token.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            if let httpResponse = response as? HTTPURLResponse {
                return httpResponse.statusCode == 200
            }
        } catch {
            LoggingService.shared.logError("CopilotAuthService: Token validation failed: \(error.localizedDescription)")
        }
        return false
    }

    /// Reads the cached GitHub CLI token if available.
    /// This is intentionally non-blocking so SwiftUI/UI code can call it safely.
    func readCLIToken() -> String? {
        cachedCLIToken
    }

    /// Refreshes the cached GitHub CLI token off the main thread.
    func refreshCLITokenIfNeeded(force: Bool = false) async -> String? {
        if !force, let cachedCLIToken, !cachedCLIToken.isEmpty {
            return cachedCLIToken
        }

        if let tokenRefreshTask {
            return await tokenRefreshTask.value
        }

        let task = Task.detached(priority: .utility) {
            Self.loadCLITokenFromCLI()
        }
        tokenRefreshTask = task

        let token = await task.value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        tokenRefreshTask = nil
        cachedCLIToken = token?.isEmpty == false ? token : nil

        tokenStore?.save(cachedCLIToken)

        return cachedCLIToken
    }

    nonisolated private static func loadCLITokenFromCLI() -> String? {
        if let ghExecutablePath = resolveGitHubCLIPath(),
           let token = runGitHubCLI(executablePath: ghExecutablePath) {
            return token
        }

        if let token = runGitHubCLIViaShell() {
            return token
        }

        if let token = loadCLITokenFromHostsFile() {
            return token
        }

        logLookupIssue("CopilotAuthService: Unable to resolve GitHub CLI auth token")
        return nil
    }

    nonisolated private static func resolveGitHubCLIPath() -> String? {
        let environmentPaths = (ProcessInfo.processInfo.environment["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init)

        let candidatePaths = environmentPaths + [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin"
        ]

        let fileManager = FileManager.default
        for directory in candidatePaths {
            let executablePath = (directory as NSString).appendingPathComponent("gh")
            if fileManager.isExecutableFile(atPath: executablePath) {
                return executablePath
            }
        }

        return nil
    }

    nonisolated private static func runGitHubCLI(executablePath: String) -> String? {
        let process = Process()
        let stdout = Pipe()
        let stderr = Pipe()

        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = ["auth", "token", "--hostname", "github.com"]
        process.standardOutput = stdout
        process.standardError = stderr
        process.environment = commandEnvironment()

        do {
            try process.run()
            process.waitUntilExit()

            guard process.terminationStatus == 0 else {
                let errorData = stderr.fileHandleForReading.readDataToEndOfFile()
                let errorOutput = String(data: errorData, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown error"
                logLookupIssue("CopilotAuthService: GitHub CLI token command failed: \(errorOutput)")
                return nil
            }

            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            let token = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)

            return token?.isEmpty == false ? token : nil
        } catch {
            logLookupIssue("CopilotAuthService: Failed to read GitHub CLI token: \(error.localizedDescription)")
            return nil
        }
    }

    nonisolated private static func runGitHubCLIViaShell() -> String? {
        let process = Process()
        let stdout = Pipe()

        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = [
            "-lc",
            "export PATH='\(standardPATH())'; export HOME='\(NSHomeDirectory())'; gh auth token --hostname github.com"
        ]
        process.standardOutput = stdout
        process.standardError = Pipe()
        process.environment = commandEnvironment()

        do {
            try process.run()
            process.waitUntilExit()

            guard process.terminationStatus == 0 else {
                return nil
            }

            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            let token = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)

            return token?.isEmpty == false ? token : nil
        } catch {
            return nil
        }
    }

    nonisolated private static func loadCLITokenFromHostsFile() -> String? {
        let hostsURL = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".config/gh/hosts.yml")

        guard
            let contents = try? String(contentsOf: hostsURL, encoding: .utf8),
            let line = contents
                .split(whereSeparator: \.isNewline)
                .first(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("oauth_token:") })
        else {
            return nil
        }

        let token = line
            .split(separator: ":", maxSplits: 1)
            .dropFirst()
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return token?.isEmpty == false ? token : nil
    }

    nonisolated private static func commandEnvironment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["HOME"] = NSHomeDirectory()
        environment["PATH"] = standardPATH()
        environment["LANG"] = environment["LANG"] ?? "en_US.UTF-8"
        return environment
    }

    nonisolated private static func standardPATH() -> String {
        "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    }

    nonisolated private static func logLookupIssue(_ message: String) {
        Task { @MainActor in
            LoggingService.shared.logError(message)
        }
    }
}

// MARK: - GitHub Auth Models

struct GitHubDeviceFlowResponse: Codable {
    let deviceCode: String
    let userCode: String
    let verificationUri: String
    let expiresIn: Int
    let interval: Int

    enum CodingKeys: String, CodingKey {
        case deviceCode = "device_code"
        case userCode = "user_code"
        case verificationUri = "verification_uri"
        case expiresIn = "expires_in"
        case interval
    }
}

struct GitHubTokenResponse: Codable {
    let accessToken: String?
    let tokenType: String?
    let scope: String?
    let error: String?
    let errorDescription: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
        case scope
        case error
        case errorDescription = "error_description"
    }

    var isComplete: Bool {
        accessToken != nil
    }

    var isPending: Bool {
        error == "authorization_pending"
    }
}
