// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Darwin
import Foundation

/// Scan depth presets offered in the Cleaner UI. Scheduled unattended scans
/// always stick to background-safe categories regardless of this setting.
enum CleanerScanProfile: String, CaseIterable, Identifiable {
    case quick, developer, deep

    var id: String { rawValue }

    func includes(_ category: CleanerSupport.Category) -> Bool {
        switch self {
        case .quick:
            switch category {
            case .leftovers, .loginItems, .caches, .logs, .developer,
                 .trash, .deviceBackups, .screenshots, .browserCaches, .packageManagers:
                return true
            case .oldInstallers, .largeFiles:
                return false
            }
        case .developer:
            switch category {
            case .developer, .packageManagers, .caches, .logs, .browserCaches, .trash:
                return true
            case .leftovers, .loginItems, .deviceBackups, .screenshots, .oldInstallers, .largeFiles:
                return false
            }
        case .deep:
            return true
        }
    }
}

/// Snapshot of the startup APFS volume: real available space, macOS purgeable
/// space and local Time Machine snapshot count.
struct APFSStorageSummary: Equatable {
    let totalBytes: Int64
    let availableBytes: Int64
    let purgeableBytes: Int64
    let localSnapshotCount: Int
}

/// Deep, strictly scoped cleaners for browsers/Electron sub-caches, package
/// managers (MacPorts, Homebrew, JS/Python/Rust/Go/JVM), old installers and
/// large user files. Pure predicates live here so unit tests pin every rule.
enum CleanerDeepScanners {
    struct Entry: Equatable {
        let url: URL
        let size: Int64
        let detail: String
        let recommended: Bool
    }

    struct PackageManagerTarget: Equatable {
        let label: String
        let path: String
        let isAbsolute: Bool
        let recommended: Bool
    }

    /// Explicit rebuildable cache directory names inside browser and Electron
    /// profiles. Cookies, Local Storage, IndexedDB, Login Data and Bookmarks
    /// are never in this list.
    static let allowedBrowserSubcacheNames: Set<String> = [
        "Cache",
        "Code Cache",
        "GPUCache",
        "GrShaderCache",
        "GraphiteDawnCache",
        "DawnGraphiteCache",
        "DawnWebGPUCache",
        "CachedData",
        "DawnCache",
        "cache2",
    ]

    static func isAllowedBrowserSubcacheName(_ name: String) -> Bool {
        allowedBrowserSubcacheNames.contains(name)
    }

    struct BrowserSupportRoot: Equatable {
        let label: String
        let relativePath: String
        let hasProfiles: Bool
        let bundleIdentifiers: Set<String>
    }

    /// Browser and Electron application roots relative to `~/Library/Application Support`.
    /// Spotify and Vorssaint are explicitly excluded by design.
    static let electronAndBrowserSupportRoots: [BrowserSupportRoot] = [
        BrowserSupportRoot(label: "Google Chrome", relativePath: "Google/Chrome", hasProfiles: true,
                           bundleIdentifiers: ["com.google.chrome", "com.google.chrome.beta", "com.google.chrome.canary"]),
        BrowserSupportRoot(label: "Brave", relativePath: "BraveSoftware/Brave-Browser", hasProfiles: true,
                           bundleIdentifiers: ["com.brave.browser", "com.brave.browser.beta", "com.brave.browser.nightly"]),
        BrowserSupportRoot(label: "Arc", relativePath: "Arc/User Data", hasProfiles: true,
                           bundleIdentifiers: ["company.thebrowser.browser"]),
        BrowserSupportRoot(label: "Microsoft Edge", relativePath: "Microsoft Edge", hasProfiles: true,
                           bundleIdentifiers: ["com.microsoft.edgemac", "com.microsoft.edgemac.beta",
                                               "com.microsoft.edgemac.dev", "com.microsoft.edgemac.canary"]),
        BrowserSupportRoot(label: "Vivaldi", relativePath: "Vivaldi", hasProfiles: true,
                           bundleIdentifiers: ["com.vivaldi.vivaldi"]),
        BrowserSupportRoot(label: "Opera", relativePath: "com.operasoftware.Opera", hasProfiles: false,
                           bundleIdentifiers: ["com.operasoftware.opera"]),
        BrowserSupportRoot(label: "VS Code", relativePath: "Code", hasProfiles: false,
                           bundleIdentifiers: ["com.microsoft.vscode"]),
        BrowserSupportRoot(label: "Cursor", relativePath: "Cursor", hasProfiles: false,
                           bundleIdentifiers: ["com.todesktop.230313mzl4w4u92"]),
        BrowserSupportRoot(label: "Antigravity", relativePath: "Antigravity", hasProfiles: false,
                           bundleIdentifiers: ["com.google.antigravity"]),
        BrowserSupportRoot(label: "Discord", relativePath: "discord", hasProfiles: false,
                           bundleIdentifiers: ["com.hnc.discord"]),
        BrowserSupportRoot(label: "Slack", relativePath: "Slack", hasProfiles: false,
                           bundleIdentifiers: ["com.tinyspeck.slackmacgap"]),
        BrowserSupportRoot(label: "Notion", relativePath: "Notion", hasProfiles: false,
                           bundleIdentifiers: ["notion.id"]),
        BrowserSupportRoot(label: "WhatsApp", relativePath: "WhatsApp", hasProfiles: false,
                           bundleIdentifiers: ["net.whatsapp.whatsapp", "desktop.whatsapp"]),
    ]

    static let firefoxBundleIdentifiers: Set<String> = [
        "org.mozilla.firefox",
        "org.mozilla.firefoxdeveloperedition",
        "org.mozilla.nightly",
    ]

    static func runningApplicationBundleIDs() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() })
    }

    /// Strict allowlist guard verifying `url` is a real, non-symlink subcache
    /// directory inside one of `electronAndBrowserSupportRoots` (direct child,
    /// or `Default`/`Profile *` child when `hasProfiles == true`) under
    /// `~/Library/Application Support`, or `cache2` inside a direct child of
    /// `~/Library/Caches/Firefox/Profiles`.
    static func isAllowedBrowserCachePath(_ url: URL, home: String) -> Bool {
        let fm = FileManager.default
        let candidate = url.standardizedFileURL
        guard !UninstallerSupport.isSymbolicLink(candidate) else { return false }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: candidate.path, isDirectory: &isDir), isDir.boolValue else {
            return false
        }
        let name = candidate.lastPathComponent
        guard isAllowedBrowserSubcacheName(name) else { return false }

        let homeCandidates: [URL] = {
            let raw = URL(fileURLWithPath: home, isDirectory: true).standardizedFileURL
            let resolved = raw.resolvingSymlinksInPath().standardizedFileURL
            return raw.path == resolved.path ? [raw] : [resolved, raw]
        }()

        for homeURL in homeCandidates {
            let libraryURL = homeURL.appendingPathComponent("Library", isDirectory: true).standardizedFileURL
            guard !UninstallerSupport.isSymbolicLink(libraryURL) else { continue }
            if name == "cache2" {
                let cachesURL = libraryURL.appendingPathComponent("Caches", isDirectory: true).standardizedFileURL
                let firefoxProfiles = cachesURL.appendingPathComponent("Firefox/Profiles", isDirectory: true).standardizedFileURL
                guard UninstallerSupport.removalPathIsSafe(firefoxProfiles, within: libraryURL),
                      UninstallerSupport.removalPathIsSafe(candidate, within: firefoxProfiles) else { continue }
                let profileDir = candidate.deletingLastPathComponent().standardizedFileURL
                if CleanerSupport.isDirectChild(profileDir, of: firefoxProfiles),
                   !profileDir.lastPathComponent.hasPrefix(".") {
                    return true
                }
                continue
            }

            let supportRoot = libraryURL.appendingPathComponent("Application Support", isDirectory: true).standardizedFileURL
            guard UninstallerSupport.removalPathIsSafe(supportRoot, within: libraryURL),
                  UninstallerSupport.removalPathIsSafe(candidate, within: supportRoot) else { continue }
            for spec in electronAndBrowserSupportRoots {
                let appRoot = supportRoot.appendingPathComponent(spec.relativePath, isDirectory: true).standardizedFileURL
                if CleanerSupport.isDirectChild(candidate, of: appRoot) {
                    return true
                }
                if spec.hasProfiles {
                    let parent = candidate.deletingLastPathComponent().standardizedFileURL
                    let profileName = parent.lastPathComponent
                    if CleanerSupport.isDirectChild(parent, of: appRoot),
                       profileName == "Default" || profileName.hasPrefix("Profile ") {
                        return true
                    }
                }
            }
        }
        return false
    }

    static let packageManagerTargets: [PackageManagerTarget] = [
        PackageManagerTarget(label: "MacPorts distfiles", path: "/opt/local/var/macports/distfiles", isAbsolute: true, recommended: true),
        PackageManagerTarget(label: "MacPorts build", path: "/opt/local/var/macports/build", isAbsolute: true, recommended: true),
        PackageManagerTarget(label: "MacPorts logs", path: "/opt/local/var/macports/logs", isAbsolute: true, recommended: true),
        PackageManagerTarget(label: "Homebrew", path: "/Library/Caches/Homebrew", isAbsolute: false, recommended: true),
        PackageManagerTarget(label: "npm", path: "/.npm/_cacache", isAbsolute: false, recommended: true),
        PackageManagerTarget(label: "pnpm", path: "/Library/Caches/pnpm", isAbsolute: false, recommended: true),
        PackageManagerTarget(label: "Yarn", path: "/Library/Caches/Yarn", isAbsolute: false, recommended: true),
        PackageManagerTarget(label: "Bun", path: "/.bun/install/cache", isAbsolute: false, recommended: true),
        PackageManagerTarget(label: "pip", path: "/.cache/pip", isAbsolute: false, recommended: true),
        PackageManagerTarget(label: "uv", path: "/.cache/uv", isAbsolute: false, recommended: true),
        PackageManagerTarget(label: "Cargo", path: "/.cargo/registry/cache", isAbsolute: false, recommended: true),
        PackageManagerTarget(label: "Go modules", path: "/go/pkg/mod/cache/download", isAbsolute: false, recommended: true),
        PackageManagerTarget(label: "Gradle", path: "/.gradle/caches/modules-2", isAbsolute: false, recommended: true),
    ]

    static func resolvedPackageManagerURL(_ target: PackageManagerTarget, home: String) -> URL {
        if target.isAbsolute {
            return URL(fileURLWithPath: target.path).standardizedFileURL
        }
        let resolvedHome = URL(fileURLWithPath: home, isDirectory: true)
            .resolvingSymlinksInPath().standardizedFileURL.path
        return URL(fileURLWithPath: resolvedHome + target.path).standardizedFileURL
    }

    static func isAllowedPackageManagerPath(_ url: URL, home: String) -> Bool {
        guard !UninstallerSupport.isSymbolicLink(url) else { return false }
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        return packageManagerTargets.contains { target in
            let root = resolvedPackageManagerURL(target, home: home).path
            return path == root || path.hasPrefix(root + "/")
        }
    }

    /// Returns the paths (and direct `~/Library/Caches/<name>` ancestors) that
    /// specialized scanners claimed so generic cache scanning never double-counts them.
    static func claimedCachePaths(from urls: [URL], home: String = NSHomeDirectory()) -> Set<String> {
        var claimed = Set<String>()
        let rawCaches = URL(fileURLWithPath: home + "/Library/Caches", isDirectory: true).standardizedFileURL.path
        let resolvedCaches = URL(fileURLWithPath: home, isDirectory: true)
            .resolvingSymlinksInPath().appendingPathComponent("Library/Caches", isDirectory: true)
            .standardizedFileURL.path
        let cacheRoots = rawCaches == resolvedCaches ? [rawCaches] : [rawCaches, resolvedCaches]
        for url in urls {
            let std = url.standardizedFileURL.path
            let resolved = url.resolvingSymlinksInPath().standardizedFileURL.path
            claimed.insert(std)
            claimed.insert(resolved)
            for candidate in [std, resolved] {
                for root in cacheRoots where candidate.hasPrefix(root + "/") {
                    let relative = candidate.dropFirst(root.count + 1)
                    if let first = relative.split(separator: "/").first {
                        claimed.insert(root + "/" + first)
                    }
                }
            }
        }
        return claimed
    }

    static func isOldInstallerCandidate(name: String,
                                        created: Date,
                                        modified: Date?,
                                        lastUsed: Date? = nil,
                                        now: Date,
                                        minAgeDays: Int = CleanerPolicy.oldInstallerAgeDays) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        guard CleanerPolicy.oldInstallerExtensions.contains(ext) else { return false }
        let latest = [created, modified, lastUsed].compactMap { $0 }.max() ?? created
        return now.timeIntervalSince(latest) >= TimeInterval(max(1, minAgeDays)) * 86_400
    }

    static func isOldInstallerPath(_ url: URL, home: String) -> Bool {
        let downloads = URL(fileURLWithPath: home + "/Downloads", isDirectory: true)
            .resolvingSymlinksInPath().standardizedFileURL
        guard CleanerSupport.isDirectChild(url, of: downloads) else { return false }
        return CleanerPolicy.oldInstallerExtensions.contains(url.pathExtension.lowercased())
    }

    static func isLargeFileCandidate(size: Int64,
                                     isRegularFile: Bool,
                                     isSymbolicLink: Bool,
                                     threshold: Int64 = CleanerPolicy.largeFileThresholdBytes) -> Bool {
        isRegularFile && !isSymbolicLink && size >= threshold
    }

    static func isLargeFilePath(_ url: URL, home: String) -> Bool {
        let path = url.standardizedFileURL.path
        let allowedRoots = ["Downloads", "Desktop", "Documents", "Movies"].map {
            URL(fileURLWithPath: home + "/" + $0, isDirectory: true)
                .resolvingSymlinksInPath().standardizedFileURL.path + "/"
        }
        return allowedRoots.contains { path.hasPrefix($0) }
    }

    static func parseLocalSnapshotCount(_ output: String) -> Int {
        output
            .split(whereSeparator: \.isNewline)
            .filter { $0.contains("com.apple.TimeMachine.") }
            .count
    }

    static func parseMountedDiskImagePaths(_ plistData: Data) -> Set<String> {
        guard let root = (try? PropertyListSerialization.propertyList(from: plistData, format: nil)) as? [String: Any],
              let images = root["images"] as? [[String: Any]] else { return [] }
        var mounted = Set<String>()
        for image in images {
            guard let rawPath = image["image-path"] as? String, !rawPath.isEmpty else { continue }
            let url = URL(fileURLWithPath: rawPath)
            mounted.insert(url.standardizedFileURL.path)
            mounted.insert(url.resolvingSymlinksInPath().standardizedFileURL.path)
        }
        return mounted
    }

    private static func mountedDiskImagePaths() -> Set<String> {
        let res = BoundedProcessRunner.run("/usr/bin/hdiutil", ["info", "-plist"],
                                           timeout: 2, maxOutputBytes: 512 * 1024)
        guard res.status == 0, !res.output.isEmpty else { return [] }
        return parseMountedDiskImagePaths(res.output)
    }

    private static func lastUsedDate(of url: URL, fallbackAccessDate: Date?) -> Date? {
        let xattrDate: Date? = url.withUnsafeFileSystemRepresentation { path -> Date? in
            guard let path else { return nil }
            let attr = CleanerSupport.lastUsedDateAttribute
            let length = getxattr(path, attr, nil, 0, 0, XATTR_NOFOLLOW)
            guard length > 0, length <= 4096 else { return nil }
            var data = Data(count: length)
            let read = data.withUnsafeMutableBytes {
                getxattr(path, attr, $0.baseAddress, length, 0, XATTR_NOFOLLOW)
            }
            guard read == length else { return nil }
            return CleanerSupport.lastUsedDate(fromAttribute: data)
        }
        return xattrDate ?? fallbackAccessDate
    }

    private static func isRootOwned(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return false }
        return info.st_uid == 0
    }

    static func scanBrowserCaches(home: String = NSHomeDirectory(),
                                  attended: Bool = true,
                                  runningBundleIDs: Set<String> = runningApplicationBundleIDs(),
                                  cancellation: CleanerSupport.ScanCancellation? = nil,
                                  directorySize: (URL) -> Int64) -> [Entry] {
        let fm = FileManager.default
        let resolvedHome = URL(fileURLWithPath: home, isDirectory: true)
            .resolvingSymlinksInPath().standardizedFileURL
        let libraryURL = resolvedHome.appendingPathComponent("Library", isDirectory: true)
        guard !UninstallerSupport.isSymbolicLink(libraryURL) else { return [] }
        let supportRoot = libraryURL.appendingPathComponent("Application Support", isDirectory: true)
        var results: [Entry] = []

        func collectSubcaches(in directory: URL, label: String, recommended: Bool) {
            for cacheName in allowedBrowserSubcacheNames.sorted() where cacheName != "cache2" {
                if cancellation?.isCancelled == true { return }
                let candidate = directory.appendingPathComponent(cacheName, isDirectory: true)
                var isDir: ObjCBool = false
                guard UninstallerSupport.removalPathIsSafe(candidate, within: supportRoot),
                      fm.fileExists(atPath: candidate.path, isDirectory: &isDir),
                      isDir.boolValue else { continue }
                let size = directorySize(candidate)
                if cancellation?.isCancelled == true { return }
                guard size > 0 else { continue }
                results.append(Entry(url: candidate, size: size,
                                     detail: "\(label) · \(cacheName)",
                                     recommended: recommended))
            }
        }

        if UninstallerSupport.removalPathIsSafe(supportRoot, within: libraryURL) {
            for spec in electronAndBrowserSupportRoots {
                if cancellation?.isCancelled == true { return [] }
                let isRunning = !spec.bundleIdentifiers.isDisjoint(with: runningBundleIDs)
                if isRunning && !attended { continue }
                let recommended = !isRunning && CleanerPolicy.precheckBrowserCaches
                let root = supportRoot.appendingPathComponent(spec.relativePath, isDirectory: true)
                var rootIsDir: ObjCBool = false
                guard UninstallerSupport.removalPathIsSafe(root, within: supportRoot),
                      fm.fileExists(atPath: root.path, isDirectory: &rootIsDir),
                      rootIsDir.boolValue else { continue }
                collectSubcaches(in: root, label: spec.label, recommended: recommended)
                if spec.hasProfiles, let children = try? fm.contentsOfDirectory(at: root,
                                                                               includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                                                                               options: [.skipsHiddenFiles]) {
                    for child in children {
                        if cancellation?.isCancelled == true { return [] }
                        let name = child.lastPathComponent
                        guard name == "Default" || name.hasPrefix("Profile ") else { continue }
                        let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                        let safeChild = root.appendingPathComponent(name, isDirectory: true)
                        guard values?.isDirectory == true, values?.isSymbolicLink != true,
                              UninstallerSupport.removalPathIsSafe(safeChild, within: supportRoot) else { continue }
                        collectSubcaches(in: safeChild, label: "\(spec.label) (\(name))", recommended: recommended)
                    }
                }
            }
        }

        // Firefox cache2 under ~/Library/Caches/Firefox/Profiles/*
        if cancellation?.isCancelled == true { return [] }
        let firefoxRunning = !firefoxBundleIdentifiers.isDisjoint(with: runningBundleIDs)
        if !(firefoxRunning && !attended) {
            let firefoxRecommended = !firefoxRunning && CleanerPolicy.precheckBrowserCaches
            let firefoxProfiles = libraryURL.appendingPathComponent("Caches/Firefox/Profiles", isDirectory: true)
            if UninstallerSupport.removalPathIsSafe(firefoxProfiles, within: libraryURL),
               let profiles = try? fm.contentsOfDirectory(at: firefoxProfiles,
                                                          includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                                                          options: [.skipsHiddenFiles]) {
                for profile in profiles {
                    if cancellation?.isCancelled == true { return [] }
                    let values = try? profile.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                    guard values?.isDirectory == true, values?.isSymbolicLink != true else { continue }
                    let safeProfile = firefoxProfiles.appendingPathComponent(profile.lastPathComponent, isDirectory: true)
                    let cache2 = safeProfile.appendingPathComponent("cache2", isDirectory: true)
                    var isDir: ObjCBool = false
                    guard UninstallerSupport.removalPathIsSafe(cache2, within: firefoxProfiles),
                          fm.fileExists(atPath: cache2.path, isDirectory: &isDir),
                          isDir.boolValue else { continue }
                    let size = directorySize(cache2)
                    if cancellation?.isCancelled == true { return [] }
                    guard size > 0 else { continue }
                    results.append(Entry(url: cache2, size: size,
                                         detail: "Firefox · cache2",
                                         recommended: firefoxRecommended))
                }
            }
        }
        return results.sorted { $0.size > $1.size }
    }

    static func scanPackageManagers(home: String = NSHomeDirectory(),
                                    excluding claimed: Set<String> = [],
                                    attended: Bool = true,
                                    macPortsBusy: Bool = false,
                                    includeSystemTargets: Bool = true,
                                    cancellation: CleanerSupport.ScanCancellation? = nil,
                                    directorySize: (URL) -> Int64) -> [Entry] {
        let fm = FileManager.default
        var results: [Entry] = []
        for target in packageManagerTargets {
            if cancellation?.isCancelled == true { return [] }
            if target.isAbsolute && !includeSystemTargets { continue }
            let url = resolvedPackageManagerURL(target, home: home)
            var isDir: ObjCBool = false
            guard !claimed.contains(url.path),
                  !UninstallerSupport.isSymbolicLink(url),
                  url.resolvingSymlinksInPath().standardizedFileURL.path == url.path,
                  fm.fileExists(atPath: url.path, isDirectory: &isDir),
                  isDir.boolValue else { continue }
            var recommended = target.recommended && CleanerPolicy.precheckPackageManagers
            if target.isAbsolute && target.path.hasPrefix("/opt/local/var/macports/") {
                let rootOwned = isRootOwned(url)
                let writable = fm.isWritableFile(atPath: url.path)
                if !attended && (rootOwned || !writable) {
                    continue
                }
                if macPortsBusy || !writable || rootOwned {
                    recommended = false
                }
            }
            let size = directorySize(url)
            if cancellation?.isCancelled == true { return [] }
            guard size > 0 else { continue }
            results.append(Entry(url: url, size: size,
                                 detail: target.label,
                                 recommended: recommended))
        }
        return results.sorted { $0.size > $1.size }
    }

    static func scanOldInstallers(home: String = NSHomeDirectory(),
                                  now: Date = Date(),
                                  mountedImagePaths: Set<String>? = nil,
                                  cancellation: CleanerSupport.ScanCancellation? = nil,
                                  fileSize: (URL) -> Int64) -> [Entry] {
        let fm = FileManager.default
        let downloads = URL(fileURLWithPath: home + "/Downloads", isDirectory: true)
            .resolvingSymlinksInPath().standardizedFileURL
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .creationDateKey,
                                         .contentModificationDateKey, .contentAccessDateKey]
        guard let entries = try? fm.contentsOfDirectory(at: downloads,
                                                        includingPropertiesForKeys: Array(keys),
                                                        options: [.skipsHiddenFiles]) else { return [] }
        var mountedCache: Set<String>? = mountedImagePaths
        var results: [Entry] = []
        for url in entries {
            if cancellation?.isCancelled == true { return [] }
            guard let values = try? url.resourceValues(forKeys: keys),
                  values.isRegularFile == true, values.isSymbolicLink != true,
                  let created = values.creationDate else { continue }
            let lastUsed = lastUsedDate(of: url, fallbackAccessDate: values.contentAccessDate)
            guard isOldInstallerCandidate(name: url.lastPathComponent, created: created,
                                          modified: values.contentModificationDate,
                                          lastUsed: lastUsed, now: now) else { continue }
            let ext = url.pathExtension.lowercased()
            if ext == "dmg" || ext == "iso" {
                let mounted = mountedCache ?? {
                    let loaded = mountedDiskImagePaths()
                    mountedCache = loaded
                    return loaded
                }()
                let resolvedPath = url.resolvingSymlinksInPath().standardizedFileURL.path
                if mounted.contains(url.standardizedFileURL.path) || mounted.contains(resolvedPath) {
                    continue
                }
            }
            let size = fileSize(url)
            guard size > 0 else { continue }
            let formatted = DateFormatter.localizedString(from: created, dateStyle: .medium, timeStyle: .none)
            results.append(Entry(url: url, size: size, detail: formatted,
                                 recommended: CleanerPolicy.precheckOldInstallers))
        }
        return results.sorted { $0.size > $1.size }
    }

    static func scanLargeFiles(home: String = NSHomeDirectory(),
                               cancellation: CleanerSupport.ScanCancellation? = nil,
                               fileSize: ((URL) -> Int64)? = nil) -> [Entry] {
        let fm = FileManager.default
        let roots = ["Downloads", "Desktop", "Documents", "Movies"]
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .isPackageKey,
                                         .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        var results: [Entry] = []
        for folder in roots {
            if cancellation?.isCancelled == true { return [] }
            let rootURL = URL(fileURLWithPath: home + "/" + folder, isDirectory: true)
                .resolvingSymlinksInPath().standardizedFileURL
            guard let enumerator = fm.enumerator(at: rootURL,
                                                 includingPropertiesForKeys: Array(keys),
                                                 options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in enumerator {
                if cancellation?.isCancelled == true { return [] }
                guard let values = try? url.resourceValues(forKeys: keys) else { continue }
                if values.isPackage == true { enumerator.skipDescendants(); continue }
                guard values.isRegularFile == true, values.isSymbolicLink != true else { continue }
                let size: Int64
                if let prefetched = values.totalFileAllocatedSize ?? values.fileAllocatedSize {
                    size = Int64(prefetched)
                } else if let fileSize {
                    size = fileSize(url)
                } else {
                    size = 0
                }
                guard isLargeFileCandidate(size: size,
                                           isRegularFile: true,
                                           isSymbolicLink: false) else { continue }
                results.append(Entry(url: url, size: size,
                                     detail: folder,
                                     recommended: CleanerPolicy.precheckLargeFiles))
            }
        }
        return Array(results.sorted { $0.size > $1.size }.prefix(40))
    }

    static func readAPFSStorageSummary() -> APFSStorageSummary? {
        let root = URL(fileURLWithPath: "/", isDirectory: true)
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
        ]
        guard let values = try? root.resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity.map(Int64.init), total > 0 else { return nil }
        let rawAvailable = values.volumeAvailableCapacity.map(Int64.init) ?? 0
        let importantAvailable = values.volumeAvailableCapacityForImportantUsage ?? rawAvailable
        let purgeable = max(0, importantAvailable - rawAvailable)
        let snapResult = BoundedProcessRunner.run("/usr/bin/tmutil", ["listlocalsnapshots", "/"],
                                                  timeout: 2, maxOutputBytes: 64 * 1024)
        let snapshotCount = snapResult.status == 0
            ? parseLocalSnapshotCount(String(decoding: snapResult.output, as: UTF8.self))
            : 0
        return APFSStorageSummary(totalBytes: total,
                                  availableBytes: max(rawAvailable, importantAvailable),
                                  purgeableBytes: purgeable,
                                  localSnapshotCount: snapshotCount)
    }
}
