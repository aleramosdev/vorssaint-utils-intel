// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// Snapshot of an installed application observed inside `/Applications`,
/// `~/Applications` or `/Applications/MacPorts`. Held in memory so direct
/// removals (`Cmd+Opt+Del`, `rm -rf`, Launchpad, `brew`/`port uninstall`)
/// still know the exact bundle identifier and display name after the `.app`
/// disappears from disk.
struct ObservedApplication: Equatable {
    let url: URL
    let bundleID: String
    let displayName: String
    let identity: UninstallerSupport.FileIdentity
}

struct AppInventoryDiff: Equatable {
    let removed: [ObservedApplication]
    let added: [ObservedApplication]
}

/// Tracks installed apps across trusted application roots so removals can be
/// detected even without Full Disk Access and even when the app never entered
/// the Trash.
final class AppInventoryTracker {
    private var snapshot: [String: ObservedApplication] = [:]

    var count: Int { snapshot.count }

    /// Captures the initial baseline without reporting removals.
    func establishBaseline(roots: [URL]) {
        snapshot = Self.scan(roots: roots)
    }

    /// Re-scans the roots and returns apps that disappeared or appeared since
    /// the previous snapshot.
    func refresh(roots: [URL]) -> AppInventoryDiff {
        let current = Self.scan(roots: roots)
        let removed = snapshot
            .filter { current[$0.key] == nil }
            .values
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        let added = current
            .filter { snapshot[$0.key] == nil }
            .values
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        snapshot = current
        return AppInventoryDiff(removed: removed, added: added)
    }

    static func scan(roots: [URL], maxDepth: Int = 2) -> [String: ObservedApplication] {
        let fm = FileManager.default
        var found: [String: ObservedApplication] = [:]

        func visit(_ directory: URL, depth: Int) {
            guard depth > 0 else { return }
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
            guard let entries = try? fm.contentsOfDirectory(at: directory,
                                                            includingPropertiesForKeys: Array(keys),
                                                            options: [.skipsHiddenFiles]) else { return }
            for entry in entries {
                let values = try? entry.resourceValues(forKeys: keys)
                guard values?.isSymbolicLink != true, values?.isDirectory == true else { continue }
                if entry.pathExtension.caseInsensitiveCompare("app") == .orderedSame {
                    if let selection = UninstallerSupport.selection(for: entry) {
                        let app = ObservedApplication(
                            url: selection.url,
                            bundleID: selection.bundleID,
                            displayName: UninstallerSupport.appName(at: selection.url),
                            identity: selection.identity
                        )
                        found[selection.url.path] = app
                    }
                } else {
                    visit(entry, depth: depth - 1)
                }
            }
        }

        for root in roots {
            visit(root, depth: maxDepth)
        }
        return found
    }

    /// Parses `lsbom -f -l -s -p f` output from `/private/var/db/receipts/*.bom`
    /// and returns only safe, third-party non-system leftover paths.
    static func parseSafeBOMPaths(_ output: String, bundleID: String) -> [String] {
        let loweredID = bundleID.lowercased()
        guard !loweredID.isEmpty, !CleanerSupport.isProtectedBundleID(loweredID) else { return [] }
        let allowedPrefixes = [
            "/Library/Application Support/",
            "/Library/Preferences/",
            "/Library/LaunchAgents/",
            "/Library/LaunchDaemons/",
            "/Library/PreferencePanes/",
            "/Library/Audio/Plug-Ins/",
            "/Library/QuickLook/",
            "/Library/Screen Savers/",
            "/Library/PrivilegedHelperTools/",
        ]
        let strictBundleIDPrefixes = [
            "/Library/Preferences/",
            "/Library/LaunchAgents/",
            "/Library/LaunchDaemons/",
            "/Library/PrivilegedHelperTools/",
        ]
        let forbiddenPrefixes = [
            "/System/", "/usr/bin/", "/usr/lib/", "/usr/sbin/", "/bin/", "/sbin/",
            "/Library/Apple/", "/private/var/", "/private/etc/", "/dev/",
        ]
        let allowedTokens = UninstallerSupport.identity(
            primaryBundleID: loweredID, bundleIDs: [loweredID], displayNames: []
        ).nameTokens
        let rawLast = loweredID.split(separator: ".").last.map(String.init) ?? ""
        let validLastToken: String? = (rawLast.count >= 4
            && allowedTokens.contains(UninstallerSupport.normalizedToken(rawLast))) ? rawLast : nil

        var result: [String] = []
        var seen = Set<String>()
        for rawLine in output.split(whereSeparator: \.isNewline) {
            var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("./") { line.removeFirst() }
            if !line.hasPrefix("/") { line = "/" + line }
            guard !line.contains(".."),
                  !forbiddenPrefixes.contains(where: { line.hasPrefix($0) }),
                  allowedPrefixes.contains(where: { line.hasPrefix($0) }) else { continue }
            let components = line.split(separator: "/")
            guard components.count >= 3 else { continue }

            let target: String
            if line.hasPrefix("/Library/Audio/Plug-Ins/") {
                // Never collapse to /Library/Audio/Plug-Ins or /Library/Audio/Plug-Ins/Components.
                guard components.count >= 5 else { continue }
                target = "/" + components.prefix(5).joined(separator: "/")
            } else if line.hasPrefix("/Library/Application Support/") {
                // Only collapse to prefix(3) when that folder is the app's exact bundle ID;
                // never collapse a shared vendor folder.
                if components.count > 3 && components[2].lowercased() == loweredID {
                    target = "/" + components.prefix(3).joined(separator: "/")
                } else {
                    target = line
                }
            } else {
                target = line
            }

            let targetName = URL(fileURLWithPath: target).lastPathComponent
            let nameLower = targetName.lowercased()
            guard !CleanerSupport.isProtectedBundleID(nameLower) else { continue }
            if let candidate = CleanerSupport.bundleIDCandidate(fromEntryName: targetName),
               CleanerSupport.isProtectedBundleID(candidate) {
                continue
            }

            let attributed: Bool
            if strictBundleIDPrefixes.contains(where: { target.hasPrefix($0) }) {
                let baseName = nameLower.hasSuffix(".plist") ? String(nameLower.dropLast(6)) : nameLower
                attributed = baseName == loweredID || baseName.hasPrefix(loweredID + ".")
            } else {
                let normalizedName = UninstallerSupport.normalizedToken(targetName)
                attributed = nameLower == loweredID
                    || nameLower.hasPrefix(loweredID + ".")
                    || nameLower.contains(loweredID)
                    || (validLastToken.map { nameLower.contains($0) } ?? false)
                    || allowedTokens.contains(where: { normalizedName.contains($0) })
            }
            guard attributed, seen.insert(target).inserted else { continue }
            result.append(target)
        }
        return result.sorted()
    }

    /// Reads `/private/var/db/receipts/<bundleID>*.bom` using a bounded `lsbom`
    /// call (never mutating anything) to uncover installer-placed leftovers.
    static func receiptLeftoverURLs(for bundleID: String,
                                    otherInstalledBundleIDs: Set<String> = [],
                                    receiptsDir: URL = URL(fileURLWithPath: "/private/var/db/receipts", isDirectory: true)) -> [URL] {
        let fm = FileManager.default
        let loweredID = bundleID.lowercased()
        let otherLowered = Set(otherInstalledBundleIDs.map { $0.lowercased() }.filter { $0 != loweredID })
        guard let entries = try? fm.contentsOfDirectory(atPath: receiptsDir.path) else { return [] }
        let boms = entries.filter { name in
            let low = name.lowercased()
            guard low.hasSuffix(".bom") && (low == loweredID + ".bom" || low.hasPrefix(loweredID + ".")) else {
                return false
            }
            let receiptID = String(low.dropLast(4))
            if receiptID != loweredID,
               otherLowered.contains(where: { receiptID == $0 || receiptID.hasPrefix($0 + ".") }) {
                return false
            }
            return true
        }.sorted { lhs, rhs in
            let lExact = lhs.lowercased() == loweredID + ".bom"
            let rExact = rhs.lowercased() == loweredID + ".bom"
            if lExact != rExact { return lExact }
            return lhs.localizedStandardCompare(rhs) == .orderedAscending
        }
        guard !boms.isEmpty else { return [] }
        var urls: [URL] = []
        var seen = Set<String>()
        for bom in boms.prefix(4) {
            let plistURL = receiptsDir.appendingPathComponent(String(bom.dropLast(4)) + ".plist")
            if let dict = NSDictionary(contentsOf: plistURL) as? [String: Any],
               let installPrefix = dict["InstallPrefixPath"] as? String {
                let trimmed = installPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty && trimmed != "/" {
                    continue
                }
            }
            let bomPath = receiptsDir.appendingPathComponent(bom).path
            let res = BoundedProcessRunner.run("/usr/bin/lsbom", ["-f", "-l", "-s", "-p", "f", bomPath],
                                               timeout: 2, maxOutputBytes: 512 * 1024)
            guard res.status == 0, !res.output.isEmpty else { continue }
            let text = String(decoding: res.output, as: UTF8.self)
            for path in parseSafeBOMPaths(text, bundleID: bundleID) {
                let url = URL(fileURLWithPath: path).standardizedFileURL
                guard seen.insert(url.path).inserted,
                      !UninstallerSupport.isSymbolicLink(url),
                      fm.fileExists(atPath: url.path) else { continue }
                urls.append(url)
            }
        }
        return urls
    }

    /// Unloads an active user LaunchAgent right before trashing its plist so
    /// uninstalled helpers stop running immediately instead of lingering as ghosts.
    static func bootoutUserLaunchAgentIfNeeded(at url: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let fm = FileManager.default
        guard !UninstallerSupport.isSymbolicLink(url) else { return }
        let canonicalURL = url.resolvingSymlinksInPath().standardizedFileURL
        let agentsDir = home.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            .resolvingSymlinksInPath().standardizedFileURL
        guard canonicalURL.pathExtension.lowercased() == "plist",
              CleanerSupport.isDirectChild(canonicalURL, of: agentsDir),
              UninstallerSupport.removalPathIsSafe(canonicalURL, within: agentsDir),
              fm.isWritableFile(atPath: canonicalURL.path),
              !CleanerSupport.isProtectedBundleID(canonicalURL.deletingPathExtension().lastPathComponent) else { return }
        guard let plist = NSDictionary(contentsOf: canonicalURL) as? [String: Any] else { return }
        if let label = plist["Label"] as? String, CleanerSupport.isProtectedBundleID(label) {
            return
        }
        _ = BoundedProcessRunner.run("/bin/launchctl", ["bootout", "gui/\(getuid())", canonicalURL.path],
                                     timeout: 2, maxOutputBytes: 4096)
    }
}

/// Time-windowed inode rename matcher resilient to `.DS_Store` or Spotlight
/// events landing between the two halves of a Finder move to Trash.
struct SlidingTrashRenames {
    private struct PendingSource {
        let url: URL
        let inode: UInt64
        let observedAt: TimeInterval
    }

    private var pendingByInode: [UInt64: PendingSource] = [:]
    private let maxAge: TimeInterval = 3.0

    mutating func accept(_ url: URL, inode: UInt64, now: TimeInterval, home: URL) -> UninstallerSupport.TrashMove? {
        pendingByInode = pendingByInode.filter { now - $0.value.observedAt <= maxAge }
        guard inode != 0, url.pathExtension.lowercased() == "app" else { return nil }
        if UninstallerSupport.applicationIsInTrustedInstallRoot(url, home: home) {
            pendingByInode[inode] = PendingSource(url: url, inode: inode, observedAt: now)
            return nil
        }
        if UninstallerSupport.isInTrash(url, home: home),
           let source = pendingByInode.removeValue(forKey: inode) {
            return UninstallerSupport.TrashMove(from: source.url, to: url, inode: inode, home: home)
        }
        return nil
    }
}
