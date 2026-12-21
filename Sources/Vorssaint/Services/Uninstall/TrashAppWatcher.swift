// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreServices

/// Offers to review an app moved from an Applications folder to the local Trash
/// or removed directly from `/Applications` / `~/Applications` (Terminal,
/// Launchpad, Cmd+Opt+Del, Homebrew/MacPorts). Works even without Full Disk
/// Access by watching application roots with an in-memory inventory snapshot
/// and an anti-updater debounce.
final class TrashAppWatcher {
    static let shared = TrashAppWatcher()

    private let home = FileManager.default.homeDirectoryForCurrentUser
    private let queue = DispatchQueue(label: "com.vorssaint.trash-app-watcher", qos: .utility)
    private var stream: FSEventStreamRef?
    private var watchingTrash = false
    private var renames = UninstallerSupport.TrashRenames()
    private var slidingRenames = SlidingTrashRenames()
    private let inventory = AppInventoryTracker()
    private var pendingRefreshWork: DispatchWorkItem?
    private var pendingDirectRemovals: [String: DispatchWorkItem] = [:]
    private var recentTrashHandled: [String: TimeInterval] = [:]

    private static let refreshCoalesceInterval: TimeInterval = 0.3
    private static let directRemovalDebounce: TimeInterval = 6.0

    private init() {}

    private var applicationRoots: [URL] {
        [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            home.appendingPathComponent("Applications", isDirectory: true),
        ]
    }

    private func isApplicationRootPath(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let trashPath = UninstallerSupport.trashURL(home: home).standardizedFileURL.path
        guard path != trashPath, !path.hasPrefix(trashPath + "/") else { return false }
        for root in applicationRoots {
            let rootPath = root.standardizedFileURL.path
            guard path.hasPrefix(rootPath + "/") else { continue }
            let relative = path.dropFirst(rootPath.count + 1)
            let depth = relative.split(separator: "/").count
            if depth >= 1 && depth <= 2 {
                return true
            }
        }
        return false
    }

    func syncWithPreferences() {
        precondition(Thread.isMainThread)
        let wanted = AppFeature.uninstaller.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.uninstallerWatchesTrash)
        let includeTrash = Permissions.shared.fullDiskAccess
        queue.async { [weak self] in
            guard let self else { return }
            if wanted {
                if self.stream != nil && self.watchingTrash != includeTrash { self.stopOnQueue() }
                self.startOnQueue(includeTrash: includeTrash)
            } else {
                self.stopOnQueue()
            }
        }
    }

    private func startOnQueue(includeTrash: Bool) {
        guard stream == nil else { return }
        watchingTrash = includeTrash
        inventory.establishBaseline(roots: applicationRoots)
        var roots = applicationRoots.map(\.path)
        if includeTrash {
            roots.append(UninstallerSupport.trashURL(home: home).path)
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents
            | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagUseExtendedData)
        let callback: FSEventStreamCallback = { stream, _, count, paths, flags, ids in
            let watcher = TrashAppWatcher.shared
            guard stream == watcher.stream,
                  let records = unsafeBitCast(paths, to: NSArray.self) as? [[String: Any]],
                  records.count == count else { return }
            let lost = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs
                | kFSEventStreamEventFlagUserDropped | kFSEventStreamEventFlagKernelDropped
                | kFSEventStreamEventFlagEventIdsWrapped)
            if (0..<count).contains(where: { flags[$0] & lost != 0 }) {
                watcher.renames = UninstallerSupport.TrashRenames()
                watcher.slidingRenames = SlidingTrashRenames()
                watcher.scheduleInventoryDiff()
                return
            }
            let now = ProcessInfo.processInfo.systemUptime
            let rename = FSEventStreamEventFlags(kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemIsDir)
            let removed = FSEventStreamEventFlags(kFSEventStreamEventFlagItemRemoved | kFSEventStreamEventFlagItemIsDir)
            var sawAppRootMutation = false
            for index in 0..<count {
                guard let path = records[index]["path"] as? String else { continue }
                let url = URL(fileURLWithPath: path, isDirectory: true)
                let inAppRoot = watcher.isApplicationRootPath(url)
                if inAppRoot && url.pathExtension.caseInsensitiveCompare("app") == .orderedSame {
                    sawAppRootMutation = true
                }
                if flags[index] & rename == rename,
                   let inode = records[index]["fileID"] as? NSNumber {
                    let strictMove = watcher.renames.accept(url, inode: inode.uint64Value,
                                                            eventID: ids[index], home: watcher.home)
                    let slidingMove = watcher.slidingRenames.accept(url, inode: inode.uint64Value,
                                                                    now: now, home: watcher.home)
                    if let move = strictMove ?? slidingMove {
                        watcher.recentTrashHandled[move.selection.bundleID] = now
                        watcher.pendingDirectRemovals.removeValue(forKey: move.selection.bundleID)?.cancel()
                        DispatchQueue.main.async {
                            watcher.offerOrNotify(move)
                        }
                    }
                } else if flags[index] & removed == removed && inAppRoot {
                    sawAppRootMutation = true
                }
            }
            if sawAppRootMutation {
                watcher.scheduleInventoryDiff()
            }
        }
        guard let created = FSEventStreamCreate(nil, callback, nil, roots as CFArray,
                                                FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                                                0.15, flags) else { return }
        FSEventStreamSetDispatchQueue(created, queue)
        guard FSEventStreamStart(created) else {
            FSEventStreamInvalidate(created)
            FSEventStreamRelease(created)
            return
        }
        stream = created
    }

    private func stopOnQueue() {
        pendingRefreshWork?.cancel()
        pendingRefreshWork = nil
        for item in pendingDirectRemovals.values { item.cancel() }
        pendingDirectRemovals.removeAll()
        recentTrashHandled.removeAll()
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
        watchingTrash = false
        renames = UninstallerSupport.TrashRenames()
        slidingRenames = SlidingTrashRenames()
    }

    private func offer(_ move: UninstallerSupport.TrashMove) {
        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder",
              AppUninstaller.shared.canOfferTrashCleanup(of: move) else { return }
        appDelegate()?.openUninstaller(for: move.selection.url, trashMove: move)
    }

    private func offerOrNotify(_ move: UninstallerSupport.TrashMove) {
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" {
            offer(move)
            return
        }
        guard AppUninstaller.shared.canOfferTrashCleanup(of: move) else { return }
        let name = UninstallerSupport.appName(at: move.selection.url)
        postRemovalNotification(appName: name)
    }

    private func scheduleInventoryDiff() {
        pendingRefreshWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingRefreshWork = nil
            self.performInventoryDiff()
        }
        pendingRefreshWork = work
        queue.asyncAfter(deadline: .now() + Self.refreshCoalesceInterval, execute: work)
    }

    private func performInventoryDiff() {
        let diff = inventory.refresh(roots: applicationRoots)
        let now = ProcessInfo.processInfo.systemUptime
        recentTrashHandled = recentTrashHandled.filter { now - $0.value < 15 }
        // Reappeared apps cancel pending removal timers (normal self-update swap).
        for added in diff.added {
            pendingDirectRemovals.removeValue(forKey: added.bundleID)?.cancel()
        }
        for removed in diff.removed {
            guard recentTrashHandled[removed.bundleID] == nil else { continue }
            pendingDirectRemovals[removed.bundleID]?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pendingDirectRemovals.removeValue(forKey: removed.bundleID)
                guard self.recentTrashHandled[removed.bundleID] == nil,
                      UninstallerSupport.isConfirmedAbsent(at: removed.url) else { return }
                DispatchQueue.main.async {
                    self.verifyDirectRemovalOnMain(removed)
                }
            }
            pendingDirectRemovals[removed.bundleID] = work
            // Debounce 6.0s so in-place app updaters (Sparkle, Electron, Chrome)
            // never trigger a false uninstall alert while swapping bundles.
            queue.asyncAfter(deadline: .now() + Self.directRemovalDebounce, execute: work)
        }
    }

    private func verifyDirectRemovalOnMain(_ app: ObservedApplication) {
        guard HomebrewManager.shared.operation == nil,
              !MacPortsManager.shared.isBusy,
              !MacPortsManager.shared.isLoadingOutdated,
              UninstallerSupport.isConfirmedAbsent(at: app.url),
              NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty else {
            return
        }
        let registered = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: app.bundleID)
        let stillInstalled = registered.contains { url in
            !UninstallerSupport.isInTrash(url, home: home)
                && !UninstallerSupport.isConfirmedAbsent(at: url)
                && UninstallerSupport.bundleIdentifier(of: url)?.caseInsensitiveCompare(app.bundleID) == .orderedSame
        }
        guard !stillInstalled else { return }
        postRemovalNotification(appName: app.displayName)
    }

    private func postRemovalNotification(appName: String) {
        let strings = FeatureStrings.uninstallerWatcher(L10n.shared.language)
        Notifier.post(title: String(format: strings.removedTitleFormat, appName),
                      body: strings.removedBodySimple)
    }
}
