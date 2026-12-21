// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Production scan and cleanup run on a manual queue with temporary
/// libraries and recorded cleanup actions.
enum CleanerScanFlowTests {
    typealias Item = CleanerEligibilityTests.Item
    enum CleanupAction: Equatable {
        case bootout(URL), trash(URL), finderConsent(String), finder([URL]), emptyTrash
    }
    struct FixtureTrash {
        static let `default` = FixtureTrash()
        func trashItem(at url: URL, resultingItemURL _: AutoreleasingUnsafeMutablePointer<NSURL?>?) throws {
            guard Scanner.perform(.trash(url)) else { throw CocoaError(.fileWriteNoPermission) }
        }
    }
    enum AppleScriptRunner {
        static func consentToAutomate(bundleID: String) -> Bool {
            Scanner.perform(.finderConsent(bundleID))
        }
    }
    enum Queue {
        enum QoS { case userInitiated }
        static var pending: [() -> Void] = []
        static var main: Queue.Type { Self.self }
        static func global(qos: QoS) -> Queue.Type { Self.self }
        static func async(execute: @escaping () -> Void) { pending.append(execute) }
        static func drain() {
            while !pending.isEmpty { pending.removeFirst()() }
        }
    }
    class ScannerState {
        typealias DispatchQueue = Queue
        var phase: Phase = .idle
        var items: [Item] = []
        var scanningCategory: CleanerSupport.Category?
        var scanProfile: CleanerScanProfile = .deep
        var scanToken = UUID()
        var scanCancellation: CleanerSupport.ScanCancellation?
        static var scanned: [CleanerSupport.Category] = []
        static var onScan: ((CleanerSupport.Category) -> Void)?
        static var fixtureApps: Set<String>?
        static var fixturePlugins: Set<String>?
        static var appReads = 0
        static var pluginReads = 0
        static var actions: [CleanupAction] = []
        static var onAction: ((CleanupAction) -> Bool)?
        @discardableResult
        static func perform(_ action: CleanupAction) -> Bool {
            actions.append(action)
            return onAction?(action) ?? true
        }
        static func mayRemove(_ item: Item, installedApps: () -> Set<String>, audioPluginIDs: Set<String>) -> Bool {
            CleanerEligibilityTests.canRemove(item, installed: installedApps(), audioPluginIDs: audioPluginIDs)
        }
        static func bootoutUserAgent(_ url: URL) { perform(.bootout(url)) }
        static func trashViaFinder(_ urls: [URL]) { perform(.finder(urls)) }
        static func emptyTrash() -> Bool { perform(.emptyTrash) }
        static func record(_ category: CleanerSupport.Category) -> [Item] {
            guard fixtureApps == nil else { return [] }
            scanned.append(category)
            onScan?(category)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            return [Item(url: url, category: category, detail: "")]
        }
        static func installedBundleIDs() -> Set<String> {
            appReads += 1
            return fixtureApps ?? []
        }
        static func installedAudioPluginBundleIDs() -> Set<String> {
            pluginReads += 1
            if let fixturePlugins { return fixturePlugins }
            return fixtureApps == nil ? [] : CleanerEligibilityTests.installedAudioPluginBundleIDs()
        }
        static func scanLeftovers(installedApps: Set<String>, audioPluginIDs: Set<String>) -> [Item] {
            if fixtureApps != nil {
                return CleanerEligibilityTests.scanLeftovers(installedApps: installedApps, audioPluginIDs: audioPluginIDs)
            }
            return record(.leftovers)
        }
        static func scanOrphanedLaunchPlists(installed: Set<String>) -> [Item] {
            if fixtureApps != nil { return CleanerEligibilityTests.scanOrphanedLaunchPlists(installed: installed) }
            return record(.loginItems)
        }
        static func scanCaches(excluding: Set<String>, audioPluginIDs: Set<String>) -> [Item] {
            if fixtureApps != nil {
                return CleanerEligibilityTests.scanCaches(excluding: excluding, audioPluginIDs: audioPluginIDs)
            }
            return record(.caches)
        }
        static func scanLogs(excluding: Set<String>) -> [Item] {
            if fixtureApps != nil {
                return CleanerEligibilityTests.scanLogs(excluding: excluding)
            }
            return record(.logs)
        }
        static func isMacPortsBusy() -> Bool { false }
        static func scanDeveloperJunk(excluding: Set<String> = [],
                                      cancellation: CleanerSupport.ScanCancellation? = nil) -> [Item] {
            record(.developer)
        }
        static func scanTrash() -> [Item] { record(.trash) }
        static func scanDeviceBackups() -> [Item] { record(.deviceBackups) }
        static func screenshotSearch() -> (folders: [URL], days: Int)? { ([], 30) }
        static func scanScreenshots(in folders: [URL], days: Int) -> [Item] { record(.screenshots) }
        static func scanBrowserCaches(attended: Bool,
                                      cancellation: CleanerSupport.ScanCancellation) -> [Item] {
            record(.browserCaches)
        }
        static func scanPackageManagers(attended: Bool,
                                        excluding: Set<String>,
                                        macPortsBusy: Bool,
                                        cancellation: CleanerSupport.ScanCancellation) -> [Item] {
            record(.packageManagers)
        }
        static func scanOldInstallers(cancellation: CleanerSupport.ScanCancellation) -> [Item] {
            record(.oldInstallers)
        }
        static func scanLargeFiles(cancellation: CleanerSupport.ScanCancellation) -> [Item] { record(.largeFiles) }
    }

    static func scanFixture(installedApps: Set<String>, attended: Bool = false) -> [Item] {
        Scanner.fixtureApps = installedApps
        defer { Scanner.fixtureApps = nil }
        let cleaner = Scanner()
        cleaner.scan(attended: attended)
        Queue.drain()
        return cleaner.items
    }

    static func cleanFixture(_ item: Item, installedApps: Set<String>) -> (Phase, [CleanupAction]) {
        let result = cleanFixture([item], installedApps: installedApps)
        return (result.phase, result.actions)
    }

    private static func cleanFixture(_ items: [Item], installedApps: Set<String> = [],
                                     onAction: ((CleanupAction) -> Bool)? = nil)
        -> (phase: Phase, actions: [CleanupAction], appReads: Int, pluginReads: Int) {
        Scanner.fixtureApps = installedApps
        Scanner.appReads = 0
        Scanner.pluginReads = 0
        Scanner.onAction = onAction
        defer {
            Scanner.fixtureApps = nil
            Scanner.fixturePlugins = nil
            Scanner.actions = []
            Scanner.onAction = nil
        }
        let cleaner = Scanner()
        cleaner.items = items
        cleaner.cleanSelected(escalate: true)
        Queue.drain()
        return (cleaner.phase, Scanner.actions, Scanner.appReads, Scanner.pluginReads)
    }

    private static func checkCleanupInventories(_ suite: TestSuite) throws {
        let fm = FileManager.default
        let sandbox = fm.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("vorssaint-inventory-\(UUID().uuidString)", isDirectory: true)
        let home = sandbox.appendingPathComponent("user", isDirectory: true)
        CleanerEligibilityTests.fixtureRoot = home
        defer {
            CleanerEligibilityTests.fixtureRoot = nil
            try? fm.removeItem(at: sandbox)
        }
        let agents = home.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        let preferences = home.appendingPathComponent("Library/Preferences", isDirectory: true)
        try fm.createDirectory(at: agents, withIntermediateDirectories: true)
        try fm.createDirectory(at: preferences, withIntermediateDirectories: true)
        let missing = home.appendingPathComponent("missing").path
        let orphanLabel = "org.orphan.helper"
        let labels = ["app.editor.helper", "audio.synth.helper", orphanLabel]
        for label in labels {
            try PropertyListSerialization.data(fromPropertyList: ["Label": label, "Program": missing],
                                               format: .xml, options: 0)
                .write(to: agents.appendingPathComponent(label + ".plist"))
            try Data([1]).write(to: preferences.appendingPathComponent(label + ".plist"))
        }
        let found = scanFixture(installedApps: [])
        let items = found.filter { $0.category == .loginItems }
        guard Set(items.map(\.detail)) == Set(labels),
              let orphan = items.first(where: { $0.detail == orphanLabel }) else {
            suite.expect(false, "all three unowned agents must be selectable before cleanup")
            return
        }
        let ordinary = cleanFixture(items)
        let directMoves = items.map { CleanupAction.trash($0.url) }
        let total = items.reduce(Int64(0)) { $0 + $1.size }
        suite.expect(ordinary.actions == directMoves && ordinary.phase == .done(freed: total, failed: 0)
                     && ordinary.appReads == 1 && ordinary.pluginReads == 1,
                     "the direct Trash pass shares each inventory across all selected login items")

        func installOwners() {
            Scanner.fixtureApps = ["app.editor"]
            Scanner.fixturePlugins = ["audio.synth"]
        }
        let trash = Item(url: home.appendingPathComponent(".Trash"), category: .trash, size: 64,
                         detail: "", recommended: true)
        let afterEmpty = cleanFixture([trash] + items) { action in
            if action == .emptyTrash { installOwners() }
            return true
        }
        suite.expect(afterEmpty.actions == [.emptyTrash, .trash(orphan.url)]
                     && afterEmpty.phase == .done(freed: trash.size + orphan.size, failed: 2),
                     "owners installed while the Trash is being emptied protect their agents from the first move")

        let refusedAgents = cleanFixture(items) { _ in false }
        suite.expect(refusedAgents.actions == directMoves && refusedAgents.phase == .done(freed: 0, failed: items.count),
                     "failed login item moves count as failures without asking Finder for consent")

        var leftovers = found.filter { $0.category == .leftovers }
        guard Set(leftovers.map(\.detail)) == Set(labels),
              let unownedPreference = leftovers.first(where: { $0.detail == orphanLabel }) else {
            suite.expect(false, "all three unowned preferences must be available for review")
            return
        }
        for index in leftovers.indices { leftovers[index].include = true }
        let mixed = [orphan] + leftovers
        let consent = CleanupAction.finderConsent("com.apple.finder")
        let afterConsent = cleanFixture(mixed) { action in
            if case .trash = action { return false }
            if action == consent { installOwners() }
            return true
        }
        let mixedMoves = mixed.map { CleanupAction.trash($0.url) }
        suite.expect(afterConsent.actions == mixedMoves + [consent, .finder([unownedPreference.url])]
                     && afterConsent.phase == .done(freed: 0, failed: mixed.count)
                     && afterConsent.appReads == 2 && afterConsent.pluginReads == 2,
                     "Finder receives only the still-unowned preference after consent, leaving the login item in place")
    }

    private static func checkDeepCleanerSafetyAndNoOverlap(_ suite: TestSuite) throws {
        let fm = FileManager.default
        let sandbox = fm.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("vorssaint-deep-safety-\(UUID().uuidString)", isDirectory: true)
        let home = sandbox.appendingPathComponent("user", isDirectory: true)
        CleanerEligibilityTests.fixtureRoot = home
        defer {
            CleanerEligibilityTests.fixtureRoot = nil
            try? fm.removeItem(at: sandbox)
        }

        // 1. Browser cache root allowlist in JunkCleaner.mayRemove()
        let chromeGPU = home.appendingPathComponent("Library/Application Support/Google/Chrome/Default/GPUCache", isDirectory: true)
        let chromeCookies = home.appendingPathComponent("Library/Application Support/Google/Chrome/Default/Cookies", isDirectory: true)
        let randomAppGPU = home.appendingPathComponent("Library/Application Support/RandomApp/GPUCache", isDirectory: true)
        let vscodeDir = home.appendingPathComponent("Library/Application Support/Code", isDirectory: true)
        let vscodeFileCache = vscodeDir.appendingPathComponent("GPUCache")
        let firefoxCache2 = home.appendingPathComponent("Library/Caches/Firefox/Profiles/abc.default/cache2", isDirectory: true)
        let symlinkedAppRoot = home.appendingPathComponent("Library/Application Support/Slack", isDirectory: true)
        let externalTarget = sandbox.appendingPathComponent("external-slack", isDirectory: true)
        try fm.createDirectory(at: chromeGPU, withIntermediateDirectories: true)
        try fm.createDirectory(at: chromeCookies, withIntermediateDirectories: true)
        try fm.createDirectory(at: randomAppGPU, withIntermediateDirectories: true)
        try fm.createDirectory(at: vscodeDir, withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: vscodeFileCache)
        try fm.createDirectory(at: firefoxCache2, withIntermediateDirectories: true)
        try fm.createDirectory(at: externalTarget.appendingPathComponent("GPUCache", isDirectory: true),
                               withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: symlinkedAppRoot, withDestinationURL: externalTarget)

        suite.expect(CleanerEligibilityTests.canRemove(Item(url: chromeGPU, category: .browserCaches, detail: "Chrome")),
                     "mayRemove accepts a real Chrome Default/GPUCache directory")
        suite.expect(CleanerEligibilityTests.canRemove(Item(url: firefoxCache2, category: .browserCaches, detail: "Firefox")),
                     "mayRemove accepts a real Firefox profile cache2 directory")
        suite.expect(!CleanerEligibilityTests.canRemove(Item(url: randomAppGPU, category: .browserCaches, detail: "Random")),
                     "mayRemove rejects GPUCache inside an arbitrary unapproved Application Support folder")
        suite.expect(!CleanerEligibilityTests.canRemove(Item(url: chromeCookies, category: .browserCaches, detail: "Cookies")),
                     "mayRemove rejects Cookies inside a Chrome profile")
        suite.expect(!CleanerEligibilityTests.canRemove(Item(url: vscodeFileCache, category: .browserCaches, detail: "File")),
                     "mayRemove rejects a regular file masquerading as a browser subcache directory")
        suite.expect(!CleanerEligibilityTests.canRemove(
            Item(url: symlinkedAppRoot.appendingPathComponent("GPUCache"), category: .browserCaches, detail: "Symlink")),
                     "mayRemove rejects browser caches traversed through a symlinked ancestor")

        // 2. Old installers must be regular files (not directories named *.dmg)
        let downloads = home.appendingPathComponent("Downloads", isDirectory: true)
        try fm.createDirectory(at: downloads, withIntermediateDirectories: true)
        let realDMG = downloads.appendingPathComponent("OldApp.dmg")
        let fakeDMGDir = downloads.appendingPathComponent("Folder.dmg", isDirectory: true)
        try Data(repeating: 1, count: 4096).write(to: realDMG)
        try fm.createDirectory(at: fakeDMGDir, withIntermediateDirectories: true)
        suite.expect(CleanerEligibilityTests.canRemove(Item(url: realDMG, category: .oldInstallers, detail: "Old")),
                     "mayRemove admits a regular .dmg file in Downloads")
        suite.expect(!CleanerEligibilityTests.canRemove(Item(url: fakeDMGDir, category: .oldInstallers, detail: "Dir")),
                     "mayRemove rejects a directory named .dmg in Downloads")

        // 3. Zero overlap across developer, browserCaches, packageManagers, and generic caches
        let caches = home.appendingPathComponent("Library/Caches", isDirectory: true)
        let specializedDirs = [
            "org.swift.swiftpm",
            "CocoaPods",
            "Homebrew",
            "pnpm",
            "Yarn",
            "com.vendor.regular",
        ]
        for name in specializedDirs {
            let dir = caches.appendingPathComponent(name, isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(repeating: 9, count: 4096).write(to: dir.appendingPathComponent("blob"))
        }
        try Data(repeating: 9, count: 4096).write(to: firefoxCache2.appendingPathComponent("entry"))

        var claimed = Set<String>()
        let devURLs = CleanerPolicy.developerJunkPaths
            .map { URL(fileURLWithPath: home.path + $0).standardizedFileURL }
            .filter { fm.fileExists(atPath: $0.path) }
        claimed.formUnion(devURLs.map(\.path))
        let browserEntries = CleanerDeepScanners.scanBrowserCaches(home: home.path, attended: true, runningBundleIDs: []) { _ in 4096 }
        claimed.formUnion(CleanerDeepScanners.claimedCachePaths(from: browserEntries.map(\.url), home: home.path))
        let pkgEntries = CleanerDeepScanners.scanPackageManagers(home: home.path, excluding: claimed, attended: true, includeSystemTargets: false) { _ in 4096 }
        claimed.formUnion(pkgEntries.map { $0.url.standardizedFileURL.path })
        let genericCaches = CleanerEligibilityTests.scanCaches(excluding: claimed, audioPluginIDs: [])

        let devPaths = Set(devURLs.map(\.path))
        let browserPaths = Set(browserEntries.map { $0.url.standardizedFileURL.path })
        let pkgPaths = Set(pkgEntries.map { $0.url.standardizedFileURL.path })
        let cachePaths = Set(genericCaches.map { $0.url.standardizedFileURL.path })

        suite.expect(devPaths.isDisjoint(with: cachePaths)
                     && browserPaths.isDisjoint(with: cachePaths)
                     && pkgPaths.isDisjoint(with: cachePaths)
                     && devPaths.isDisjoint(with: pkgPaths),
                     "developer, browserCaches, packageManagers and generic caches have zero overlapping paths")
        suite.expect(genericCaches.map(\.detail) == ["com.vendor.regular"],
                     "generic caches skip org.swift.swiftpm, CocoaPods, Homebrew, pnpm, Yarn and Firefox once claimed")
        suite.expect(pkgEntries.map(\.detail).sorted() == ["Homebrew", "Yarn", "pnpm"],
                     "package managers claim Homebrew, pnpm and Yarn under ~/Library/Caches")
    }

    static func run(_ suite: TestSuite) {
        let cleaner = Scanner.shared
        let expectedOrder: [CleanerSupport.Category] = [
            .leftovers, .loginItems, .developer, .browserCaches, .packageManagers,
            .caches, .logs, .trash, .deviceBackups, .screenshots, .oldInstallers, .largeFiles,
        ]
        defer {
            Queue.pending = []
            Scanner.onScan = nil
            Scanner.scanned = []
            cleaner.reset()
        }

        cleaner.scan(attended: true)
        Queue.drain()
        suite.expect(Scanner.scanned == expectedOrder && cleaner.phase == .results && cleaner.items.count == expectedOrder.count,
                     "an uninterrupted scan visits every category in specialized-first order and delivers its results")

        cleaner.reset()
        Scanner.scanned = []
        cleaner.scan(attended: true)
        cleaner.reset()
        Queue.drain()
        suite.expect(Scanner.scanned.isEmpty && cleaner.phase == .idle,
                     "canceling before the scan starts skips every category")

        Scanner.scanned = []
        Scanner.onScan = { if $0 == .caches { cleaner.reset() } }
        cleaner.scan(attended: true)
        Queue.drain()
        Scanner.onScan = nil
        suite.expect(Scanner.scanned == [.leftovers, .loginItems, .developer, .browserCaches, .packageManagers, .caches]
                     && cleaner.phase == .idle && cleaner.items.isEmpty,
                     "canceling mid-scan stops at the next category and delivers nothing")

        Scanner.scanned = []
        cleaner.scan(attended: true)
        cleaner.reset()
        cleaner.scan(attended: true)
        Queue.drain()
        suite.expect(Scanner.scanned == expectedOrder && cleaner.phase == .results && cleaner.items.count == expectedOrder.count,
                     "a scan started right after a cancel runs alone, without the canceled one")

        cleaner.reset()
        Scanner.scanned = []
        cleaner.scan(attended: false)
        Queue.drain()
        suite.expect(Scanner.scanned == expectedOrder.filter { $0 != .screenshots && $0 != .oldInstallers && $0 != .largeFiles }
                     && cleaner.phase == .results,
                     "an unattended scan never reads personal folders for screenshots, old installers or large files")

        do {
            try checkCleanupInventories(suite)
            try checkDeepCleanerSafetyAndNoOverlap(suite)
        } catch {
            suite.expect(false, "cleanup inventory fixture failed: \(error)")
        }
    }
}
