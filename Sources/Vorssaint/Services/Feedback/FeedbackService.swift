// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

enum FeedbackKind: String, Codable, CaseIterable {
    case bug
    case feature
}

struct FeedbackDiagnostics: Codable, Equatable {
    let appVersion: String
    let appBuild: String
    let macOS: String
    let macModel: String?
    let language: String
    let isBeta: Bool
    let updateChannel: String

    static func current() -> FeedbackDiagnostics {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let isBeta = AppInfo.isBeta
        let channel = AppInfo.isDeveloperBuild ? "developer" : (isBeta ? "beta" : (UpdateService.shared.includeBetaUpdates ? "beta-opt-in" : "stable"))
        return FeedbackDiagnostics(
            appVersion: AppInfo.version,
            appBuild: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0",
            macOS: "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)",
            macModel: modelIdentifier,
            language: L10n.shared.language.rawValue,
            isBeta: isBeta,
            updateChannel: channel
        )
    }

    private static let modelIdentifier: String? = {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }()
}

enum FeedbackError: Error {
    case unavailable
    case rateLimited
    case rejected
    case invalidResponse
}

/// Local-first feedback builder for Vorssaint Utils Intel.
/// Never sends background POST requests to any third-party or upstream server;
/// instead prepares a transparent pre-filled GitHub Issue on Vorssaint Utils Intel's repository
/// (or copies the report to the clipboard) so the user reviews everything before posting.
@MainActor
final class FeedbackService {
    static let shared = FeedbackService()

    nonisolated static let newIssueBaseURL = URL(
        string: "https://github.com/aleramosdev/vorssaint-utils-intel/issues/new"
    )!

    private init() {}

    nonisolated static func formattedReport(kind: FeedbackKind,
                                          message: String,
                                          diagnostics: FeedbackDiagnostics?) -> String {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        var sections: [String] = [trimmed]
        if let diagnostics {
            var lines: [String] = [
                "---",
                "### Environment",
                "- **App:** \(AppInfo.name) \(diagnostics.appVersion) (\(diagnostics.appBuild))",
                "- **macOS:** \(diagnostics.macOS)",
            ]
            if let model = diagnostics.macModel, !model.isEmpty {
                lines.append("- **Mac:** \(model)")
            }
            lines.append("- **Language:** \(diagnostics.language)")
            lines.append("- **Channel:** \(diagnostics.updateChannel)")
            sections.append(lines.joined(separator: "\n"))
        }
        return sections.joined(separator: "\n\n")
    }

    nonisolated static func issueURL(kind: FeedbackKind,
                                     message: String,
                                     diagnostics: FeedbackDiagnostics?) -> URL? {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.utf16.count >= 10, trimmed.utf16.count <= 2_000 else {
            return nil
        }
        let firstLine = trimmed
            .components(separatedBy: .newlines)
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let prefix = kind == .bug ? "[Bug] " : "[Feature] "
        let shortTitle = String(firstLine.prefix(72))
        let body = formattedReport(kind: kind, message: trimmed, diagnostics: diagnostics)
        guard var components = URLComponents(url: newIssueBaseURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.queryItems = [
            URLQueryItem(name: "labels", value: kind == .bug ? "bug" : "enhancement"),
            URLQueryItem(name: "title", value: prefix + shortTitle),
            URLQueryItem(name: "body", value: body),
        ]
        return components.url
    }

    func copyToClipboard(kind: FeedbackKind,
                         message: String,
                         diagnostics: FeedbackDiagnostics?) {
        let report = Self.formattedReport(kind: kind, message: message, diagnostics: diagnostics)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(report, forType: .string)
    }

    func submit(kind: FeedbackKind,
                message: String,
                diagnostics: FeedbackDiagnostics?) async throws {
        guard let url = Self.issueURL(kind: kind, message: message, diagnostics: diagnostics) else {
            throw FeedbackError.rejected
        }
        guard NSWorkspace.shared.open(url) else {
            throw FeedbackError.unavailable
        }
    }
}
