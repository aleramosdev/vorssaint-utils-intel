// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Darwin
import Foundation

/// Scans and safely manages third-party macOS LaunchAgents and LaunchDaemons
/// (`~/Library/LaunchAgents`, `/Library/LaunchAgents`, `/Library/LaunchDaemons`).
/// System Apple agents under `/System/Library` and `com.apple.*` are never modified.
final class StartupItemsService: ObservableObject {
    static let shared = StartupItemsService()

    private let queue = DispatchQueue(label: "dev.aleramos.vorssaint.swissarmy.startup", qos: .userInitiated)

    @Published private(set) var items: [SwissArmySupport.StartupItem] = []
    @Published private(set) var isScanning = false
    @Published private(set) var busyItemID: String?
    @Published private(set) var statusMessage: String?

    private init() {}

    func refresh() {
        guard !isScanning else { return }
        DispatchQueue.main.async { self.isScanning = true }

        queue.async { [weak self] in
            let home = NSHomeDirectory()
            let userDisabled = Self.readLaunchctlDisabledLabels(domain: "gui/\(getuid())")
            let systemDisabled = Self.readLaunchctlDisabledLabels(domain: "system")

            let roots: [(path: String, scope: SwissArmySupport.StartupScope, disabled: Set<String>)] = [
                ((home as NSString).appendingPathComponent("Library/LaunchAgents"), .userAgent, userDisabled),
                ("/Library/LaunchAgents", .globalAgent, userDisabled.union(systemDisabled)),
                ("/Library/LaunchDaemons", .globalDaemon, systemDisabled),
            ]

            var found: [SwissArmySupport.StartupItem] = []
            let fm = FileManager.default

            for entry in roots {
                guard let files = try? fm.contentsOfDirectory(atPath: entry.path) else { continue }
                for name in files where name.hasSuffix(".plist") {
                    let fullPath = (entry.path as NSString).appendingPathComponent(name)
                    guard SwissArmySupport.isManagedStartupPlistPath(fullPath, homeDirectory: home),
                          let data = fm.contents(atPath: fullPath),
                          let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
                          let item = SwissArmySupport.parseLaunchPlist(
                              plist, path: fullPath, scope: entry.scope, disabledOverrides: entry.disabled
                          ) else { continue }
                    found.append(item)
                }
            }

            let sorted = found.sorted {
                if $0.scope.rawValue != $1.scope.rawValue { return $0.scope.rawValue < $1.scope.rawValue }
                return $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending
            }

            DispatchQueue.main.async {
                self?.items = sorted
                self?.isScanning = false
            }
        }
    }

    func setEnabled(_ enable: Bool, item: SwissArmySupport.StartupItem, adminPrompt: String) {
        guard !item.isAppleSystem,
              SwissArmySupport.isSafeLaunchLabel(item.label),
              SwissArmySupport.isManagedStartupPlistPath(item.plistPath),
              busyItemID == nil else {
            return
        }
        DispatchQueue.main.async {
            self.busyItemID = item.id
            self.statusMessage = nil
        }

        let verb = enable ? "enable" : "disable"
        if item.scope == .userAgent {
            let uid = getuid()
            let target = "gui/\(uid)/\(item.label)"
            queue.async { [weak self] in
                _ = BoundedProcessRunner.run("/bin/launchctl", [verb, target], timeout: 4.0, maxOutputBytes: 32 * 1024)
                if enable {
                    _ = BoundedProcessRunner.run("/bin/launchctl", ["bootstrap", "gui/\(uid)", item.plistPath], timeout: 4.0, maxOutputBytes: 32 * 1024)
                } else {
                    _ = BoundedProcessRunner.run("/bin/launchctl", ["bootout", target], timeout: 4.0, maxOutputBytes: 32 * 1024)
                }
                DispatchQueue.main.async {
                    self?.busyItemID = nil
                }
                self?.refresh()
            }
        } else {
            let domain = item.scope == .globalDaemon ? "system" : "gui/\(getuid())"
            let command = "/bin/launchctl \(verb) '\(domain)/\(item.label)'"
            AdminShell.run(command, prompt: adminPrompt) { [weak self] _ in
                DispatchQueue.main.async {
                    self?.busyItemID = nil
                }
                self?.refresh()
            }
        }
    }

    func revealInFinder(_ item: SwissArmySupport.StartupItem) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.plistPath)])
    }

    private static func readLaunchctlDisabledLabels(domain: String) -> Set<String> {
        let res = BoundedProcessRunner.run(
            "/bin/launchctl", ["print-disabled", domain],
            timeout: 2.5, maxOutputBytes: 256 * 1024
        )
        guard res.status == 0 else { return [] }
        let text = String(decoding: res.output, as: UTF8.self)
        var disabled = Set<String>()
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.contains("=> disabled") || line.contains("=> true") else { continue }
            if let firstQuote = line.firstIndex(of: "\""),
               let secondQuote = line[line.index(after: firstQuote)...].firstIndex(of: "\"") {
                let label = String(line[line.index(after: firstQuote)..<secondQuote])
                if !label.isEmpty { disabled.insert(label) }
            }
        }
        return disabled
    }
}
