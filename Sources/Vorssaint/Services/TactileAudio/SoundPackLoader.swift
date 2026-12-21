// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import AVFoundation
import Foundation
import OSLog

/// Loads bundled studio-recorded switch/typewriter/mouse soundbanks from
/// `Contents/Resources/TactileAudio/Packs/`, imports & decodes custom local
/// soundpacks (`pack.json` or community `config.json` + `.wav`/`.mp3`/`.m4a`/`.aiff`/`.caf`),
/// and optionally fetches an opt-in HTTPS community pack catalog.
enum SoundPackLoader {
    struct InstalledCustomPack: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let author: String
        let description: String
        let folderURL: URL
        let manifest: TactileAudioSupport.SoundPackManifest
    }

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "dev.aleramos.vorssaint-utils-intel",
                                    category: "tactile-soundpacks")
    private static let maxCatalogBytes = 2 * 1024 * 1024         // 2 MB
    private static let maxPackDownloadBytes: Int64 = 50 * 1024 * 1024 // 50 MB
    private static let maxZipEntries = 500
    private static let maxZipUncompressedBytes: UInt64 = 150 * 1024 * 1024 // 150 MB

    static var bundledPacksRootURL: URL? {
        if let resourceURL = Bundle.main.resourceURL {
            let bundled = resourceURL.appendingPathComponent("TactileAudio/Packs", isDirectory: true)
            if FileManager.default.fileExists(atPath: bundled.path) {
                return bundled
            }
        }
        // Development / test runner fallback relative to repository root.
        let devFallback = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/TactileAudio/Packs", isDirectory: true)
        if FileManager.default.fileExists(atPath: devFallback.path) {
            return devFallback
        }
        return nil
    }

    static var soundPacksRootURL: URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let bundleID = Bundle.main.bundleIdentifier ?? "dev.aleramos.vorssaint-utils-intel"
        return appSupport
            .appendingPathComponent(bundleID, isDirectory: true)
            .appendingPathComponent("SoundPacks", isDirectory: true)
    }

    @discardableResult
    static func ensureSoundPacksFolder() -> URL? {
        guard let root = soundPacksRootURL else { return nil }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    static func revealSoundPacksFolder() {
        guard let root = ensureSoundPacksFolder() else { return }
        NSWorkspace.shared.activateFileViewerSelecting([root])
    }

    // MARK: - Bundled Studio-Recorded Switch & Typewriter Banks

    /// Decodes a real studio-recorded built-in switch pack from the app bundle,
    /// trimming leading MP3 encoder silence (< 2 ms latency), normalizing peak
    /// loudness, mapping real physical rows R0..R4 and attaching real recorded
    /// mouse microswitch clicks.
    static func loadBundledBank(for profile: TactileAudioSupport.BuiltInProfile) -> TactileAudioSupport.SampleBank? {
        guard let root = bundledPacksRootURL else { return nil }
        let packFolder = root.appendingPathComponent(profile.bundledFolderName, isDirectory: true)
        guard FileManager.default.fileExists(atPath: packFolder.path) else { return nil }

        func loadAudio(_ relative: String, peak: Float = 0.86) -> [Float]? {
            let url = packFolder.appendingPathComponent(relative)
            guard FileManager.default.fileExists(atPath: url.path),
                  let raw = decodeAudioToMono48kHz(url: url) else {
                return nil
            }
            let trimmed = TactileAudioSupport.trimLeadingSilence(raw)
            return TactileAudioSupport.normalizePeak(trimmed, targetPeak: peak)
        }

        var groupBuffers: [TactileAudioSupport.KeyGroup: [TactileAudioSupport.KeyPhase: [[Float]]]] = [:]
        var rowDownBuffers: [Int: [Float]] = [:]

        if profile == .vintageTypewriter {
            let keystroke = loadAudio("keystroke.mp3", peak: 0.86)
            let keydown = loadAudio("keydown.mp3", peak: 0.84)
            let keyup = loadAudio("keyup.mp3", peak: 0.54)
            let derase = loadAudio("derase.mp3", peak: 0.86)
            let newline = loadAudio("newline.mp3", peak: 0.86)
            let ding = loadAudio("ding.mp3", peak: 0.88)

            let alphaDowns = [keystroke, keydown].compactMap { $0 }
            guard !alphaDowns.isEmpty else { return nil }

            groupBuffers[.alpha] = [
                .down: alphaDowns,
                .up: [keyup ?? alphaDowns[0]],
            ]
            groupBuffers[.space] = [
                .down: [keydown ?? alphaDowns[0]],
                .up: [keyup ?? alphaDowns[0]],
            ]
            groupBuffers[.modifier] = [
                .down: [keydown ?? alphaDowns[0]],
                .up: [keyup ?? alphaDowns[0]],
            ]
            groupBuffers[.backspace] = [
                .down: [derase ?? alphaDowns[0]],
                .up: [keyup ?? alphaDowns[0]],
            ]
            let enterDown: [Float]
            if let newline, let ding {
                enterDown = TactileAudioSupport.layerSamples(newline, overlay: ding, overlayDelayFrames: 1600, overlayGain: 0.72)
            } else {
                enterDown = ding ?? newline ?? alphaDowns[0]
            }
            groupBuffers[.enter] = [
                .down: [enterDown],
                .up: [keyup ?? alphaDowns[0]],
            ]
        } else {
            // Standard 5-row real mechanical/vintage switch recordings
            var rowList: [[Float]] = []
            for r in 0...4 {
                if let sample = loadAudio("press/GENERIC_R\(r).mp3", peak: 0.86) {
                    rowDownBuffers[r] = sample
                    rowList.append(sample)
                }
            }
            guard !rowList.isEmpty else { return nil }

            let genericUp = loadAudio("release/GENERIC.mp3", peak: 0.56)
            let spaceDown = loadAudio("press/SPACE.mp3", peak: 0.90) ?? rowDownBuffers[4] ?? rowList[0]
            let spaceUp = loadAudio("release/SPACE.mp3", peak: 0.58) ?? genericUp ?? spaceDown
            let enterDown = loadAudio("press/ENTER.mp3", peak: 0.90) ?? rowDownBuffers[2] ?? rowList[0]
            let enterUp = loadAudio("release/ENTER.mp3", peak: 0.58) ?? genericUp ?? enterDown
            let backDown = loadAudio("press/BACKSPACE.mp3", peak: 0.88) ?? rowDownBuffers[0] ?? rowList[0]
            let backUp = loadAudio("release/BACKSPACE.mp3", peak: 0.56) ?? genericUp ?? backDown
            let modDown = rowDownBuffers[4] ?? rowDownBuffers[3] ?? rowList[0]
            let modUp = genericUp ?? modDown

            groupBuffers[.alpha] = [.down: rowList, .up: [genericUp ?? rowList[0]]]
            groupBuffers[.space] = [.down: [spaceDown], .up: [spaceUp]]
            groupBuffers[.enter] = [.down: [enterDown], .up: [enterUp]]
            groupBuffers[.backspace] = [.down: [backDown], .up: [backUp]]
            groupBuffers[.modifier] = [.down: [modDown], .up: [modUp]]
        }

        // Attach real CC0 mouse microswitch recordings if present
        attachBundledMouseSamples(into: &groupBuffers, root: root)

        return TactileAudioSupport.SampleBank(
            id: profile.rawValue,
            displayName: profile.displayName,
            isCustomPack: false,
            defaultGain: 1.0,
            groupBuffers: groupBuffers,
            keyOverrides: [:],
            rowDownBuffers: rowDownBuffers
        )
    }

    private static func attachBundledMouseSamples(
        into groupBuffers: inout [TactileAudioSupport.KeyGroup: [TactileAudioSupport.KeyPhase: [[Float]]]],
        root: URL
    ) {
        let mouseDir = root.appendingPathComponent("_mouse", isDirectory: true)
        func loadMouse(_ filename: String, peak: Float) -> [Float]? {
            let url = mouseDir.appendingPathComponent(filename)
            guard let raw = decodeAudioToMono48kHz(url: url) else { return nil }
            return TactileAudioSupport.normalizePeak(
                TactileAudioSupport.trimLeadingSilence(raw, threshold: 0.003, preRollFrames: 24),
                targetPeak: peak
            )
        }
        guard let leftDown = loadMouse("2.wav", peak: 0.82),
              let leftUp = loadMouse("1.wav", peak: 0.54) else {
            return
        }
        let rightDown = loadMouse("4.wav", peak: 0.80) ?? leftDown
        let rightUp = loadMouse("3.wav", peak: 0.52) ?? leftUp
        groupBuffers[.mouseLeft] = [.down: [leftDown], .up: [leftUp]]
        groupBuffers[.mouseRight] = [.down: [rightDown], .up: [rightUp]]
        groupBuffers[.mouseMiddle] = [.down: [rightDown], .up: [leftUp]]
    }

    // MARK: - Custom User SoundPacks

    static func discoverInstalledPacks() -> [InstalledCustomPack] {
        guard let root = soundPacksRootURL,
              let contents = try? FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
              ) else {
            return []
        }

        var packs: [InstalledCustomPack] = []
        for url in contents {
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            guard let manifest = loadManifest(in: url) else { continue }
            packs.append(InstalledCustomPack(
                id: "custom:\(manifest.id)",
                name: manifest.name,
                author: manifest.author ?? "",
                description: manifest.description ?? "",
                folderURL: url,
                manifest: manifest
            ))
        }
        return packs.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func loadManifest(in folder: URL,
                                     fallbackFolderName: String? = nil) -> TactileAudioSupport.SoundPackManifest? {
        loadManifestWithFile(in: folder, fallbackFolderName: fallbackFolderName)?.manifest
    }

    private static func loadManifestWithFile(
        in folder: URL,
        fallbackFolderName: String? = nil
    ) -> (manifest: TactileAudioSupport.SoundPackManifest, filename: String)? {
        let fm = FileManager.default
        let resolvedFolder = folder.resolvingSymlinksInPath().path
        let fallbackName = fallbackFolderName ?? folder.lastPathComponent

        let packJSON = folder.appendingPathComponent("pack.json")
        if isRegularNonSymlink(packJSON, insideResolvedRoot: resolvedFolder),
           fm.fileExists(atPath: packJSON.path),
           let data = try? Data(contentsOf: packJSON),
           let manifest = TactileAudioSupport.parseSoundPackManifest(from: data) {
            return (manifest, "pack.json")
        }
        let configJSON = folder.appendingPathComponent("config.json")
        if isRegularNonSymlink(configJSON, insideResolvedRoot: resolvedFolder),
           fm.fileExists(atPath: configJSON.path),
           let data = try? Data(contentsOf: configJSON),
           let manifest = TactileAudioSupport.parseOpenMultiFileConfigJSON(
               from: data,
               fallbackFolderName: fallbackName
           ) {
            return (manifest, "config.json")
        }
        return nil
    }

    private static func isRegularNonSymlink(_ url: URL, insideResolvedRoot resolvedRoot: String) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true,
              values.isSymbolicLink == false else {
            return false
        }
        let resolved = url.resolvingSymlinksInPath().path
        return resolved.hasPrefix(resolvedRoot + "/")
    }

    private static func containsAnySymbolicLink(inside root: URL) -> Bool {
        let fm = FileManager.default
        if let rootVals = try? root.resourceValues(forKeys: [.isSymbolicLinkKey]),
           rootVals.isSymbolicLink == true {
            return true
        }
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: []
        ) else {
            return true
        }
        for case let itemURL as URL in enumerator {
            if let values = try? itemURL.resourceValues(forKeys: [.isSymbolicLinkKey]),
               values.isSymbolicLink == true {
                return true
            }
        }
        return false
    }

    private static func referencedAudioPaths(in manifest: TactileAudioSupport.SoundPackManifest) -> [String] {
        var unique = Set<String>()
        var ordered: [String] = []
        func appendPaths(_ list: [String]?) {
            guard let list else { return }
            for raw in list {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if TactileAudioSupport.isSafeRelativeAudioPath(trimmed), unique.insert(trimmed).inserted {
                    ordered.append(trimmed)
                }
            }
        }
        for (_, groupFiles) in manifest.groups {
            appendPaths(groupFiles.down)
            appendPaths(groupFiles.up)
        }
        if let keySounds = manifest.keySounds {
            for (_, files) in keySounds {
                appendPaths(files.down)
                appendPaths(files.up)
            }
        }
        return ordered
    }

    static func loadBank(for pack: InstalledCustomPack) -> TactileAudioSupport.SampleBank? {
        var groupBuffers: [TactileAudioSupport.KeyGroup: [TactileAudioSupport.KeyPhase: [[Float]]]] = [:]
        var keyOverrides: [UInt16: [TactileAudioSupport.KeyPhase: [[Float]]]] = [:]
        var audioCache: [String: [Float]] = [:]
        let resolvedPackRoot = pack.folderURL.resolvingSymlinksInPath().path

        func decodeRelative(_ relativePath: String, peak: Float) -> [Float]? {
            guard TactileAudioSupport.isSafeRelativeAudioPath(relativePath) else { return nil }
            let cacheKey = "\(relativePath)|\(peak)"
            if let cached = audioCache[cacheKey] { return cached }
            let fileURL = pack.folderURL.appendingPathComponent(relativePath)
            guard isRegularNonSymlink(fileURL, insideResolvedRoot: resolvedPackRoot) else {
                return nil
            }
            let resolvedFile = fileURL.resolvingSymlinksInPath()
            guard let raw = decodeAudioToMono48kHz(url: resolvedFile) else {
                return nil
            }
            let conditioned = TactileAudioSupport.normalizePeak(
                TactileAudioSupport.trimLeadingSilence(raw),
                targetPeak: peak
            )
            audioCache[cacheKey] = conditioned
            return conditioned
        }

        for (rawGroup, files) in pack.manifest.groups {
            guard let group = TactileAudioSupport.KeyGroup(rawValue: rawGroup) else { continue }
            var phaseMap: [TactileAudioSupport.KeyPhase: [[Float]]] = [:]
            if let downPaths = files.down {
                let decoded = downPaths.compactMap { decodeRelative($0, peak: 0.86) }
                if !decoded.isEmpty { phaseMap[.down] = decoded }
            }
            if let upPaths = files.up {
                let decoded = upPaths.compactMap { decodeRelative($0, peak: 0.56) }
                if !decoded.isEmpty { phaseMap[.up] = decoded }
            }
            if !phaseMap.isEmpty {
                groupBuffers[group] = phaseMap
            }
        }

        if let keySounds = pack.manifest.keySounds {
            for (rawCode, files) in keySounds {
                guard let code = UInt16(rawCode) else { continue }
                var phaseMap: [TactileAudioSupport.KeyPhase: [[Float]]] = [:]
                if let downPaths = files.down {
                    let decoded = downPaths.compactMap { decodeRelative($0, peak: 0.86) }
                    if !decoded.isEmpty { phaseMap[.down] = decoded }
                }
                if let upPaths = files.up {
                    let decoded = upPaths.compactMap { decodeRelative($0, peak: 0.56) }
                    if !decoded.isEmpty { phaseMap[.up] = decoded }
                }
                if !phaseMap.isEmpty {
                    keyOverrides[code] = phaseMap
                }
            }
        }

        guard !groupBuffers.isEmpty || !keyOverrides.isEmpty else { return nil }
        if groupBuffers[.mouseLeft] == nil, let root = bundledPacksRootURL {
            attachBundledMouseSamples(into: &groupBuffers, root: root)
        }
        return TactileAudioSupport.SampleBank(
            id: pack.id,
            displayName: pack.name,
            isCustomPack: true,
            defaultGain: TactileAudioSupport.clampedFinite(pack.manifest.defaultGain ?? 1.0, min: 0.1, max: 2.0, fallback: 1.0),
            groupBuffers: groupBuffers,
            keyOverrides: keyOverrides
        )
    }

    static func importPack(from sourceURL: URL) -> InstalledCustomPack? {
        guard let root = ensureSoundPacksFolder() else { return nil }
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: sourceURL.path, isDirectory: &isDir) else { return nil }

        let tempStage = root.appendingPathComponent(".import-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempStage) }

        let fallbackFolderName = sourceURL.deletingPathExtension().lastPathComponent
        let packSourceFolder: URL
        if isDir.boolValue {
            guard !containsAnySymbolicLink(inside: sourceURL) else {
                log.error("Rejected soundpack folder containing symbolic links")
                return nil
            }
            packSourceFolder = sourceURL
        } else if sourceURL.pathExtension.lowercased() == "zip" {
            // Inspect archive entries BEFORE extraction (zip-slip, symlink, entry count & bomb guard).
            let inspect = BoundedProcessRunner.run(
                "/usr/bin/unzip",
                ["-Zl", sourceURL.path],
                timeout: 15,
                maxOutputBytes: 4 * 1024 * 1024
            )
            guard inspect.status == 0,
                  !inspect.timedOut,
                  let listing = String(data: inspect.output, encoding: .utf8),
                  TactileAudioSupport.validateZipListing(
                      listing,
                      maxEntries: maxZipEntries,
                      maxUncompressedBytes: maxZipUncompressedBytes
                  ) else {
                log.error("Rejected unsafe or malformed soundpack zip archive")
                return nil
            }

            do {
                try fm.createDirectory(at: tempStage, withIntermediateDirectories: true)
            } catch {
                return nil
            }
            let unzip = BoundedProcessRunner.run(
                "/usr/bin/ditto",
                ["-x", "-k", sourceURL.path, tempStage.path],
                timeout: 20,
                maxOutputBytes: 64 * 1024
            )
            guard unzip.status == 0, !unzip.timedOut else {
                return nil
            }
            // Reject any symbolic links produced by extraction before reading anything.
            guard !containsAnySymbolicLink(inside: tempStage) else {
                log.error("Rejected extracted soundpack containing symbolic links")
                return nil
            }
            guard let found = findPackFolder(inside: tempStage) else {
                return nil
            }
            packSourceFolder = found
        } else {
            return nil
        }

        guard let loaded = loadManifestWithFile(in: packSourceFolder, fallbackFolderName: fallbackFolderName) else {
            return nil
        }
        let manifest = loaded.manifest
        guard TactileAudioSupport.isValidSoundPackID(manifest.id) else { return nil }

        let resolvedSourceRoot = packSourceFolder.resolvingSymlinksInPath().path
        let audioPaths = referencedAudioPaths(in: manifest)
        guard !audioPaths.isEmpty else { return nil }

        let destination = root.appendingPathComponent(manifest.id, isDirectory: true)
        guard destination.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/") else {
            return nil
        }

        // Copy ONLY the validated manifest and explicitly referenced regular audio files
        // into an isolated staging directory before swapping into place.
        let stagingDest = root.appendingPathComponent(".stage-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: stagingDest) }

        do {
            try fm.createDirectory(at: stagingDest, withIntermediateDirectories: true)
            let manifestSrc = packSourceFolder.appendingPathComponent(loaded.filename)
            let manifestDst = stagingDest.appendingPathComponent(loaded.filename)
            guard isRegularNonSymlink(manifestSrc, insideResolvedRoot: resolvedSourceRoot) else {
                return nil
            }
            try fm.copyItem(at: manifestSrc, to: manifestDst)

            let stagingRootPath = stagingDest.standardizedFileURL.path + "/"
            var copiedAudioCount = 0
            for relativePath in audioPaths {
                let src = packSourceFolder.appendingPathComponent(relativePath)
                guard isRegularNonSymlink(src, insideResolvedRoot: resolvedSourceRoot) else {
                    continue
                }
                let dst = stagingDest.appendingPathComponent(relativePath).standardizedFileURL
                guard dst.path.hasPrefix(stagingRootPath) else {
                    return nil
                }
                let parent = dst.deletingLastPathComponent()
                if !fm.fileExists(atPath: parent.path) {
                    try fm.createDirectory(at: parent, withIntermediateDirectories: true)
                }
                try fm.copyItem(at: src, to: dst)
                copiedAudioCount += 1
            }

            guard copiedAudioCount > 0 else {
                log.error("Soundpack \(manifest.id, privacy: .public) contained no valid audio files")
                return nil
            }

            if fm.fileExists(atPath: destination.path) {
                try fm.removeItem(at: destination)
            }
            try fm.moveItem(at: stagingDest, to: destination)

            return InstalledCustomPack(
                id: "custom:\(manifest.id)",
                name: manifest.name,
                author: manifest.author ?? "",
                description: manifest.description ?? "",
                folderURL: destination,
                manifest: manifest
            )
        } catch {
            log.error("Failed to install custom soundpack \(manifest.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    static func deleteInstalledPack(_ pack: InstalledCustomPack) -> Bool {
        guard let root = soundPacksRootURL else { return false }
        let target = pack.folderURL.standardizedFileURL
        guard target.path.hasPrefix(root.standardizedFileURL.path + "/") else { return false }
        do {
            try FileManager.default.removeItem(at: target)
            return true
        } catch {
            return false
        }
    }

    // MARK: - Optional On-Demand Community Catalog (Opt-In HTTPS Only, Bounded, SSRF-Safe)

    private static func makeEphemeralConfiguration(timeout: TimeInterval) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout * 2
        return config
    }

    private final class BoundedCatalogSessionDelegate: NSObject, URLSessionDataDelegate {
        private let maxBytes: Int
        private let completion: ([TactileAudioSupport.CommunityCatalogEntry], Bool) -> Void
        private var buffer = Data()
        private var redirectCount = 0
        private var statusCode = 0
        private var finished = false

        init(maxBytes: Int, completion: @escaping ([TactileAudioSupport.CommunityCatalogEntry], Bool) -> Void) {
            self.maxBytes = maxBytes
            self.completion = completion
        }

        private func finish(entries: [TactileAudioSupport.CommunityCatalogEntry], ok: Bool, session: URLSession) {
            guard !finished else { return }
            finished = true
            session.finishTasksAndInvalidate()
            DispatchQueue.main.async {
                self.completion(entries, ok)
            }
        }

        func urlSession(_ session: URLSession,
                        task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            redirectCount += 1
            guard redirectCount <= 5,
                  let nextURL = request.url,
                  TactileAudioSupport.isSafeRemoteHTTPSURL(nextURL) else {
                task.cancel()
                completionHandler(nil)
                return
            }
            completionHandler(request)
        }

        func urlSession(_ session: URLSession,
                        dataTask: URLSessionDataTask,
                        didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            guard let http = response as? HTTPURLResponse else {
                completionHandler(.cancel)
                return
            }
            statusCode = http.statusCode
            guard statusCode == 200 else {
                completionHandler(.cancel)
                return
            }
            if http.expectedContentLength > Int64(maxBytes) {
                completionHandler(.cancel)
                return
            }
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            if buffer.count + data.count > maxBytes {
                dataTask.cancel()
                return
            }
            buffer.append(data)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            guard error == nil, statusCode == 200 else {
                finish(entries: [], ok: false, session: session)
                return
            }
            let entries = TactileAudioSupport.parseCommunityCatalog(from: buffer)
            finish(entries: entries, ok: true, session: session)
        }
    }

    private final class BoundedPackDownloadDelegate: NSObject, URLSessionDownloadDelegate {
        private let maxBytes: Int64
        private let completion: (InstalledCustomPack?) -> Void
        private var redirectCount = 0
        private var finished = false

        init(maxBytes: Int64, completion: @escaping (InstalledCustomPack?) -> Void) {
            self.maxBytes = maxBytes
            self.completion = completion
        }

        private func finish(_ pack: InstalledCustomPack?, session: URLSession) {
            guard !finished else { return }
            finished = true
            session.finishTasksAndInvalidate()
            DispatchQueue.main.async {
                self.completion(pack)
            }
        }

        func urlSession(_ session: URLSession,
                        task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            redirectCount += 1
            guard redirectCount <= 5,
                  let nextURL = request.url,
                  TactileAudioSupport.isSafeRemoteHTTPSURL(nextURL) else {
                task.cancel()
                completionHandler(nil)
                return
            }
            completionHandler(request)
        }

        func urlSession(_ session: URLSession,
                        downloadTask: URLSessionDownloadTask,
                        didWriteData bytesWritten: Int64,
                        totalBytesWritten: Int64,
                        totalBytesExpectedToWrite: Int64) {
            if totalBytesWritten > maxBytes
                || (totalBytesExpectedToWrite > 0 && totalBytesExpectedToWrite > maxBytes) {
                downloadTask.cancel()
            }
        }

        func urlSession(_ session: URLSession,
                        downloadTask: URLSessionDownloadTask,
                        didFinishDownloadingTo location: URL) {
            guard let http = downloadTask.response as? HTTPURLResponse,
                  http.statusCode == 200 else {
                finish(nil, session: session)
                return
            }
            if let fileSize = (try? FileManager.default.attributesOfItem(atPath: location.path)[.size] as? NSNumber)?.int64Value,
               fileSize > maxBytes {
                finish(nil, session: session)
                return
            }
            let zipCopy = FileManager.default.temporaryDirectory
                .appendingPathComponent("tactile-pack-\(UUID().uuidString).zip")
            defer { try? FileManager.default.removeItem(at: zipCopy) }
            do {
                try FileManager.default.copyItem(at: location, to: zipCopy)
                let installed = SoundPackLoader.importPack(from: zipCopy)
                finish(installed, session: session)
            } catch {
                finish(nil, session: session)
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if error != nil {
                finish(nil, session: session)
            }
        }
    }

    static func fetchCommunityCatalog(urlString: String,
                                      completion: @escaping ([TactileAudioSupport.CommunityCatalogEntry], Bool) -> Void) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              TactileAudioSupport.isSafeRemoteHTTPSURL(url) else {
            DispatchQueue.main.async { completion([], false) }
            return
        }
        let delegate = BoundedCatalogSessionDelegate(maxBytes: maxCatalogBytes, completion: completion)
        let session = URLSession(configuration: makeEphemeralConfiguration(timeout: 15),
                                 delegate: delegate,
                                 delegateQueue: nil)
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        session.dataTask(with: request).resume()
    }

    static func downloadAndInstallCommunityPack(_ entry: TactileAudioSupport.CommunityCatalogEntry,
                                                completion: @escaping (InstalledCustomPack?) -> Void) {
        guard let url = URL(string: entry.downloadURL),
              TactileAudioSupport.isSafeRemoteHTTPSURL(url) else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        let delegate = BoundedPackDownloadDelegate(maxBytes: maxPackDownloadBytes, completion: completion)
        let session = URLSession(configuration: makeEphemeralConfiguration(timeout: 30),
                                 delegate: delegate,
                                 delegateQueue: nil)
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        session.downloadTask(with: request).resume()
    }

    // MARK: - Native AVAudioFile -> 48 kHz Float32 Mono Decoder

    private static func decodeAudioToMono48kHz(url: URL) -> [Float]? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: TactileAudioSupport.sampleRate,
            channels: 1,
            interleaved: false
        ) else { return nil }

        let sourceFormat = file.processingFormat
        let maxSourceFrames = AVAudioFrameCount(min(Double(file.length), sourceFormat.sampleRate * 2.0))
        guard maxSourceFrames > 0,
              let inputBuffer = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: maxSourceFrames) else {
            return nil
        }
        do {
            try file.read(into: inputBuffer, frameCount: maxSourceFrames)
        } catch {
            return nil
        }

        if sourceFormat.sampleRate == targetFormat.sampleRate && sourceFormat.channelCount == 1,
           let channel = inputBuffer.floatChannelData?[0] {
            return Array(UnsafeBufferPointer(start: channel, count: Int(inputBuffer.frameLength)))
        }

        guard let converter = AVAudioConverter(from: sourceFormat, to: targetFormat) else { return nil }
        let ratio = targetFormat.sampleRate / max(1, sourceFormat.sampleRate)
        let maxOutFrames = Int(ceil(Double(inputBuffer.frameLength) * ratio)) + 1024
        let chunkCapacity: AVAudioFrameCount = 4096
        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: chunkCapacity) else {
            return nil
        }

        var samples: [Float] = []
        samples.reserveCapacity(maxOutFrames)
        var consumed = false
        var convError: NSError?

        while samples.count < maxOutFrames {
            outputBuffer.frameLength = 0
            let status = converter.convert(to: outputBuffer, error: &convError) { _, outStatus in
                if consumed {
                    outStatus.pointee = .endOfStream
                    return nil
                }
                consumed = true
                outStatus.pointee = .haveData
                return inputBuffer
            }
            if convError != nil || status == .error {
                return nil
            }
            if outputBuffer.frameLength > 0, let channel = outputBuffer.floatChannelData?[0] {
                let take = min(Int(outputBuffer.frameLength), maxOutFrames - samples.count)
                samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: take))
            }
            if status == .endOfStream || (status == .inputRanDry && outputBuffer.frameLength == 0) {
                break
            }
        }
        return samples.isEmpty ? nil : samples
    }

    private static func findPackFolder(inside dir: URL) -> URL? {
        let fm = FileManager.default
        if fm.fileExists(atPath: dir.appendingPathComponent("pack.json").path)
            || fm.fileExists(atPath: dir.appendingPathComponent("config.json").path) {
            return dir
        }
        guard let children = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }
        for child in children {
            if fm.fileExists(atPath: child.appendingPathComponent("pack.json").path)
                || fm.fileExists(atPath: child.appendingPathComponent("config.json").path) {
                return child
            }
        }
        return nil
    }
}
