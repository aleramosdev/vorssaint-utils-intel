// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics
import Foundation
import IOKit
import IOKit.graphics

/// CoreGraphics and IOKit engine for live display inspection, HiDPI resolution
/// switching, refresh-rate selection, rotation, primary/mirroring management
/// and optional native EDID/HiDPI override installation with 1-click backup.
enum DisplayModeEngine {
    struct LiveDisplayInfo: Identifiable, Equatable {
        let id: CGDirectDisplayID
        let fingerprint: String
        let vendorID: UInt32
        let productID: UInt32
        let name: String
        let isBuiltIn: Bool
        let isMain: Bool
        let isVirtual: Bool
        let mirrorSourceID: CGDirectDisplayID?
        let originX: Int
        let originY: Int
        let rotation: DisplayStudioSupport.Rotation
        let currentMode: DisplayStudioSupport.ModeDescriptor?
        let modes: [DisplayStudioSupport.ModeDescriptor]
        let sliderStops: [DisplayStudioSupport.ResolutionOption]
        let groupedResolutions: [DisplayStudioSupport.ResolutionOption]
        let allGroupedResolutions: [DisplayStudioSupport.ResolutionOption]
        let nativePixelWidth: Int
        let nativePixelHeight: Int
        let overrideFilePath: String?
        let hasInstalledOverride: Bool
        let hasOverrideBackup: Bool
        let edid: DisplayEDIDSupport.ParsedEDID?
        let activeICCProfileURL: URL?
        let activeICCProfileName: String?

        var isMirrored: Bool { mirrorSourceID != nil }
    }

    // MARK: - Discovery & Enumeration

    static func onlineDisplayIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    static func fingerprint(for id: CGDirectDisplayID) -> String {
        "\(CGDisplayVendorNumber(id)):\(CGDisplayModelNumber(id)):\(CGDisplaySerialNumber(id))"
    }

    static func snapshotAllDisplays(virtualDisplayIDs: Set<CGDirectDisplayID> = []) -> [LiveDisplayInfo] {
        let screenNames = screenNamesByDisplayID()
        let ids = onlineDisplayIDs()
        return ids.compactMap { id in
            snapshot(displayID: id, screenNames: screenNames, isVirtual: virtualDisplayIDs.contains(id))
        }
    }

    static func snapshot(displayID id: CGDirectDisplayID,
                         screenNames: [CGDirectDisplayID: String]? = nil,
                         isVirtual: Bool = false) -> LiveDisplayInfo? {
        guard CGDisplayIsOnline(id) != 0 else { return nil }
        let names = screenNames ?? screenNamesByDisplayID()
        let vendor = CGDisplayVendorNumber(id)
        let product = CGDisplayModelNumber(id)
        let isBuiltIn = CGDisplayIsBuiltin(id) != 0
        let isMain = CGDisplayIsMain(id) != 0
        let mirrorMaster = CGDisplayMirrorsDisplay(id)
        let mirrorSource: CGDirectDisplayID? = (mirrorMaster != kCGNullDirectDisplay && mirrorMaster != id)
            ? mirrorMaster : nil

        let bounds = CGDisplayBounds(id)
        let angle = Int(CGDisplayRotation(id).rounded()) % 360
        let normalizedAngle = ((angle % 360) + 360) % 360
        let rotation = DisplayStudioSupport.Rotation(rawValue: normalizedAngle) ?? .deg0

        let rawModes = copyAllModes(for: id)
        let descriptors = rawModes.map(describe(mode:))
        let current = CGDisplayCopyDisplayMode(id).map(describe(mode:))
        let sliderStops = DisplayStudioSupport.sliderStops(from: descriptors, currentMode: current)
        let grouped = DisplayStudioSupport.groupedResolutions(from: descriptors, matchingAspectOf: current)
        let allGrouped = DisplayStudioSupport.groupedResolutions(from: descriptors, preferHiDPIOnly: false, matchingAspectOf: nil)

        let nativeWidth = descriptors.map(\.pixelWidth).max() ?? current?.pixelWidth ?? Int(bounds.width)
        let nativeHeight = descriptors.map(\.pixelHeight).max() ?? current?.pixelHeight ?? Int(bounds.height)

        let name = names[id] ?? displayNameFromCoreDisplay(id) ?? (isBuiltIn ? "Built-in Display" : "Display \(id)")
        let spec = DisplayStudioSupport.EDIDOverrideSpec(
            vendorID: vendor,
            productID: product,
            productName: name,
            logicalResolutions: []
        )
        // Enable native EDID / HiDPI overrides for BOTH internal and external physical displays!
        let overridePath = (!isVirtual) ? spec.overrideFilePath : nil
        let installed = overridePath.map { FileManager.default.fileExists(atPath: $0) } ?? false
        let hasBackup = backupFileURL(vendorID: vendor, productID: product)
            .map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        let rawEDID = (!isVirtual) ? readRawEDID(for: id) : nil
        let parsedEDID = rawEDID.flatMap { DisplayEDIDSupport.parse($0) }
        let iccURL = DisplayColorProfileEngine.currentProfileURL(for: id)
        let iccName = DisplayColorProfileEngine.currentProfileName(for: id)

        return LiveDisplayInfo(
            id: id,
            fingerprint: fingerprint(for: id),
            vendorID: vendor,
            productID: product,
            name: name,
            isBuiltIn: isBuiltIn,
            isMain: isMain,
            isVirtual: isVirtual,
            mirrorSourceID: mirrorSource,
            originX: Int(bounds.origin.x.rounded()),
            originY: Int(bounds.origin.y.rounded()),
            rotation: rotation,
            currentMode: current,
            modes: descriptors,
            sliderStops: sliderStops,
            groupedResolutions: grouped,
            allGroupedResolutions: allGrouped,
            nativePixelWidth: nativeWidth,
            nativePixelHeight: nativeHeight,
            overrideFilePath: overridePath,
            hasInstalledOverride: installed,
            hasOverrideBackup: hasBackup,
            edid: parsedEDID,
            activeICCProfileURL: iccURL,
            activeICCProfileName: iccName
        )
    }

    static func copyAllModes(for id: CGDirectDisplayID) -> [CGDisplayMode] {
        let options: CFDictionary = [
            kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue as Any,
        ] as CFDictionary
        return (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode]) ?? []
    }

    static func describe(mode: CGDisplayMode) -> DisplayStudioSupport.ModeDescriptor {
        DisplayStudioSupport.ModeDescriptor(
            modeID: mode.ioDisplayModeID,
            width: mode.width,
            height: mode.height,
            pixelWidth: mode.pixelWidth,
            pixelHeight: mode.pixelHeight,
            refreshRate: mode.refreshRate,
            isUsableForDesktop: mode.isUsableForDesktopGUI()
        )
    }

    // MARK: - Mode Switching, Primary, Mirroring & Rotation

    /// Applies the target mode descriptor and returns the previous mode on
    /// success so callers can run a timed auto-revert safety prompt.
    @discardableResult
    static func applyMode(_ descriptor: DisplayStudioSupport.ModeDescriptor,
                          to displayID: CGDirectDisplayID) -> DisplayStudioSupport.ModeDescriptor? {
        let previous = CGDisplayCopyDisplayMode(displayID).map(describe(mode:))
        let allModes = copyAllModes(for: displayID)
        let match = allModes.first(where: { $0.ioDisplayModeID == descriptor.modeID })
            ?? allModes.first(where: {
                $0.width == descriptor.width
                    && $0.height == descriptor.height
                    && ($0.pixelWidth > $0.width) == descriptor.isHiDPI
                    && abs($0.refreshRate - descriptor.refreshRate) < 0.5
            })
            ?? allModes.first(where: {
                $0.width == descriptor.width
                    && $0.height == descriptor.height
                    && ($0.pixelWidth > $0.width) == descriptor.isHiDPI
            })
        guard let match else { return nil }
        return applyCGDisplayMode(match, to: displayID) ? previous : nil
    }

    @discardableResult
    static func applyCGDisplayMode(_ mode: CGDisplayMode, to displayID: CGDirectDisplayID) -> Bool {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        let configureStatus = CGConfigureDisplayWithDisplayMode(config, displayID, mode, nil)
        guard configureStatus == .success else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        return CGCompleteDisplayConfiguration(config, .permanently) == .success
    }

    /// Moves all displays in one atomic configuration so `targetID` becomes the
    /// primary display at origin `(0, 0)`.
    @discardableResult
    static func setPrimaryDisplay(_ targetID: CGDirectDisplayID) -> Bool {
        guard CGDisplayIsOnline(targetID) != 0, CGDisplayIsMain(targetID) == 0 else { return true }
        let targetBounds = CGDisplayBounds(targetID)
        let dx = Int32(-targetBounds.origin.x.rounded())
        let dy = Int32(-targetBounds.origin.y.rounded())
        let ids = onlineDisplayIDs()
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        for id in ids {
            let bounds = CGDisplayBounds(id)
            let newX = (id == targetID) ? 0 : Int32(bounds.origin.x.rounded()) + dx
            let newY = (id == targetID) ? 0 : Int32(bounds.origin.y.rounded()) + dy
            guard CGConfigureDisplayOrigin(config, id, newX, newY) == .success else {
                CGCancelDisplayConfiguration(config)
                return false
            }
        }
        return CGCompleteDisplayConfiguration(config, .permanently) == .success
    }

    /// Sets explicit desktop origin `(x, y)` for multiple displays in one atomic commit.
    @discardableResult
    static func applyOrigins(_ origins: [(id: CGDirectDisplayID, x: Int32, y: Int32)]) -> Bool {
        guard !origins.isEmpty else { return true }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        for item in origins {
            guard CGConfigureDisplayOrigin(config, item.id, item.x, item.y) == .success else {
                CGCancelDisplayConfiguration(config)
                return false
            }
        }
        return CGCompleteDisplayConfiguration(config, .permanently) == .success
    }

    /// Configures `mirrorDisplayID` to mirror `sourceDisplayID`, or passes `nil`
    /// to stop mirroring and restore extended desktop mode.
    @discardableResult
    static func setMirroring(displayID: CGDirectDisplayID,
                             mirrorOf sourceDisplayID: CGDirectDisplayID?) -> Bool {
        guard CGDisplayIsOnline(displayID) != 0 else { return false }
        let targetSource = sourceDisplayID ?? kCGNullDirectDisplay
        if targetSource != kCGNullDirectDisplay, targetSource == displayID { return false }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        let status = CGConfigureDisplayMirrorOfDisplay(config, displayID, targetSource)
        guard status == .success else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        return CGCompleteDisplayConfiguration(config, .permanently) == .success
    }

    /// Atomically disables mirroring on EVERY online display so no display
    /// remains stuck as a hardware/virtual mirror slave.
    @discardableResult
    static func unmirrorAllDisplays() -> Bool {
        let ids = onlineDisplayIDs()
        let mirrored = ids.filter { id in
            let master = CGDisplayMirrorsDisplay(id)
            return master != kCGNullDirectDisplay && master != id
        }
        guard !mirrored.isEmpty else { return true }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        for id in mirrored {
            _ = CGConfigureDisplayMirrorOfDisplay(config, id, kCGNullDirectDisplay)
        }
        return CGCompleteDisplayConfiguration(config, .permanently) == .success
    }

    /// Returns the macOS hardware/factory default desktop mode for `displayID`
    /// (`kDisplayModeDefaultFlag` when advertised, otherwise the best native-aspect
    /// HiDPI or native pixel desktop mode).
    static func nativeDefaultMode(for displayID: CGDirectDisplayID) -> DisplayStudioSupport.ModeDescriptor? {
        let rawModes = copyAllModes(for: displayID)
        let desktopRaw = rawModes.filter { $0.isUsableForDesktopGUI() }
        let defaultFlag = UInt32(kDisplayModeDefaultFlag)
        let flagged = desktopRaw.filter { ($0.ioFlags & defaultFlag) != 0 }
        if let bestFlagged = flagged.max(by: { lhs, rhs in
            let lHiDPI = lhs.pixelWidth > lhs.width
            let rHiDPI = rhs.pixelWidth > rhs.width
            if lHiDPI != rHiDPI { return !lHiDPI && rHiDPI }
            if lhs.refreshRate != rhs.refreshRate { return lhs.refreshRate < rhs.refreshRate }
            return (lhs.pixelWidth * lhs.pixelHeight) < (rhs.pixelWidth * rhs.pixelHeight)
        }) {
            return describe(mode: bestFlagged)
        }

        let descriptors = desktopRaw.map(describe(mode:))
        guard !descriptors.isEmpty else { return nil }
        let maxPxW = descriptors.map(\.pixelWidth).max() ?? 0
        let maxPxH = descriptors.map(\.pixelHeight).max() ?? 0
        // Prefer exact native backing pixel HiDPI mode (e.g. 2560x1440 @ 5120x2880 on 5K iMac)
        let nativeHiDPI = descriptors.filter {
            $0.isHiDPI && $0.pixelWidth == maxPxW && $0.pixelHeight == maxPxH
        }
        if let best = nativeHiDPI.max(by: { $0.refreshRate < $1.refreshRate }) {
            return best
        }
        // Fallback to native 1x resolution with highest refresh rate
        let native1x = descriptors.filter { $0.width == maxPxW && $0.height == maxPxH }
        if let best = native1x.max(by: { $0.refreshRate < $1.refreshRate }) {
            return best
        }
        return descriptors.max { ($0.pixelWidth * $0.pixelHeight) < ($1.pixelWidth * $1.pixelHeight) }
    }

    private typealias ConfigureDisplayRotationFn = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Int32) -> CGError
    private typealias SetDisplayRotationFn = @convention(c) (CGDirectDisplayID, Int32) -> CGError

    private static let skyLightHandle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let coreGraphicsHandle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY)

    private static let configureDisplayRotationFn: ConfigureDisplayRotationFn? = {
        for (handle, name) in [
            (skyLightHandle, "SLSConfigureDisplayRotation"),
            (coreGraphicsHandle, "CGSConfigureDisplayRotation"),
            (skyLightHandle, "CGSConfigureDisplayRotation"),
        ] {
            if let handle, let sym = dlsym(handle, name) {
                return unsafeBitCast(sym, to: ConfigureDisplayRotationFn.self)
            }
        }
        return nil
    }()

    private static let setDisplayRotationFn: SetDisplayRotationFn? = {
        if let skyLightHandle, let sym = dlsym(skyLightHandle, "SLSSetDisplayRotation") {
            return unsafeBitCast(sym, to: SetDisplayRotationFn.self)
        }
        return nil
    }()

    /// Applies display rotation across both Apple Silicon (SkyLight / CoreGraphics
    /// runtime rotation APIs) and Intel/Hackintosh (`IOFramebuffer`
    /// `IOServiceRequestProbe` with `kIOFBSetTransform`).
    @discardableResult
    static func setRotation(_ rotation: DisplayStudioSupport.Rotation,
                            for displayID: CGDirectDisplayID) -> Bool {
        #if arch(x86_64)
        if let framebuffer = framebufferService(for: displayID) {
            defer { IOObjectRelease(framebuffer) }
            if IOServiceRequestProbe(framebuffer, rotation.ioFramebufferTransformOption) == KERN_SUCCESS {
                return true
            }
        }
        return applySkyLightRotation(rotation, for: displayID)
        #else
        if applySkyLightRotation(rotation, for: displayID) {
            return true
        }
        if let framebuffer = framebufferService(for: displayID) {
            defer { IOObjectRelease(framebuffer) }
            return IOServiceRequestProbe(framebuffer, rotation.ioFramebufferTransformOption) == KERN_SUCCESS
        }
        return false
        #endif
    }

    private static func applySkyLightRotation(_ rotation: DisplayStudioSupport.Rotation,
                                              for displayID: CGDirectDisplayID) -> Bool {
        let angle = Int32(rotation.rawValue)
        if let fn = configureDisplayRotationFn {
            var config: CGDisplayConfigRef?
            if CGBeginDisplayConfiguration(&config) == .success, let config {
                if fn(config, displayID, angle) == .success {
                    if CGCompleteDisplayConfiguration(config, .permanently) == .success {
                        return true
                    }
                } else {
                    CGCancelDisplayConfiguration(config)
                }
            }
        }
        if let fn = setDisplayRotationFn {
            return fn(displayID, angle) == .success
        }
        return false
    }

    // MARK: - Soft Disconnect / Reconnect (Dynamic CoreGraphics Bridge)

    private typealias CGSConfigureDisplayEnabledFn = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Bool) -> CGError

    private static let configureDisplayEnabledFn: CGSConfigureDisplayEnabledFn? = {
        guard let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY),
              let sym = dlsym(handle, "CGSConfigureDisplayEnabled") else {
            return nil
        }
        return unsafeBitCast(sym, to: CGSConfigureDisplayEnabledFn.self)
    }()

    static var isSoftDisconnectSupported: Bool {
        configureDisplayEnabledFn != nil
    }

    /// Soft-disconnects or reconnects a display in WindowServer without
    /// unplugging cables. Strictly refuses to disable the last active display.
    @discardableResult
    static func setDisplayEnabled(_ enabled: Bool, displayID: CGDirectDisplayID) -> Bool {
        guard let fn = configureDisplayEnabledFn else { return false }
        if !enabled {
            let otherActive = onlineDisplayIDs().filter { $0 != displayID && CGDisplayIsActive($0) != 0 }
            guard !otherActive.isEmpty else { return false }
        }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        let status = fn(config, displayID, enabled)
        guard status == .success else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        return CGCompleteDisplayConfiguration(config, .permanently) == .success
    }

    // MARK: - Live IOKit / CoreDisplay Raw EDID Reader

    static func readRawEDID(for displayID: CGDirectDisplayID) -> Data? {
        if let create = BrightnessBridge.createInfoDictionary,
           let info = create(displayID)?.takeRetainedValue() as NSDictionary? {
            if let edid = info["IODisplayEDID"] as? Data, edid.count >= 128 {
                return edid
            }
            if let edid = info["IODisplayEDIDOriginal"] as? Data, edid.count >= 128 {
                return edid
            }
        }
        if let fb = framebufferService(for: displayID) {
            defer { IOObjectRelease(fb) }
            if let info = IODisplayCreateInfoDictionary(fb, IOOptionBits(kIODisplayOnlyPreferredName))?.takeRetainedValue() as NSDictionary? {
                if let edid = info["IODisplayEDID"] as? Data, edid.count >= 128 {
                    return edid
                }
                if let edid = info["IODisplayEDIDOriginal"] as? Data, edid.count >= 128 {
                    return edid
                }
            }
        }
        return nil
    }

    // MARK: - Native EDID / HiDPI Override Installer & 1-Click Restore

    private static var backupDirectoryURL: URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let bundleID = Bundle.main.bundleIdentifier ?? "dev.aleramos.vorssaint-utils-intel"
        return appSupport
            .appendingPathComponent(bundleID, isDirectory: true)
            .appendingPathComponent("DisplayOverridesBackup", isDirectory: true)
    }

    private static func backupFileURL(vendorID: UInt32, productID: UInt32) -> URL? {
        guard let dir = backupDirectoryURL,
              vendorID > 0, vendorID <= 0xFFFF,
              productID > 0, productID <= 0xFFFF else { return nil }
        return dir.appendingPathComponent(String(format: "DisplayVendorID-%x_DisplayProductID-%x.plist", vendorID, productID))
    }

    private static func backupMarkerURL(vendorID: UInt32, productID: UInt32) -> URL? {
        guard let dir = backupDirectoryURL,
              vendorID > 0, vendorID <= 0xFFFF,
              productID > 0, productID <= 0xFFFF else { return nil }
        return dir.appendingPathComponent(String(format: "DisplayVendorID-%x_DisplayProductID-%x.created", vendorID, productID))
    }

    /// Installs a native `/Library/Displays/Contents/Resources/Overrides/` HiDPI
    /// plist for a physical display after backing up any pre-existing system
    /// override. Eliminates user-writable staging TOCTOU by writing an inline
    /// base64 payload directly inside the root-owned target directory and only
    /// persists backup/marker metadata after privileged installation succeeds.
    static func installEDIDOverride(spec: DisplayStudioSupport.EDIDOverrideSpec,
                                    prompt: String,
                                    completion: @escaping (Bool) -> Void) {
        guard let targetPath = spec.overrideFilePath,
              DisplayStudioSupport.isSafeOverridePath(targetPath),
              let plistData = DisplayStudioSupport.buildEDIDOverridePlistData(spec: spec),
              let backupDir = backupDirectoryURL,
              let backupFile = backupFileURL(vendorID: spec.vendorID, productID: spec.productID),
              let createdMarker = backupMarkerURL(vendorID: spec.vendorID, productID: spec.productID) else {
            completion(false)
            return
        }

        let fm = FileManager.default
        let alreadyHasBackup = fm.fileExists(atPath: backupFile.path)
        let alreadyHasCreatedMarker = fm.fileExists(atPath: createdMarker.path)
        let targetExistedBefore = fm.fileExists(atPath: targetPath)
        // Snapshot any pre-existing system override before overwriting — never
        // overwrite the original backup with our own previously created override.
        let preExistingData: Data? = (targetExistedBefore && !alreadyHasBackup && !alreadyHasCreatedMarker)
            ? (try? Data(contentsOf: URL(fileURLWithPath: targetPath)))
            : nil

        let targetDir = (targetPath as NSString).deletingLastPathComponent
        let base64Payload = plistData.base64EncodedString()
        let command = "mkdir -p '\(targetDir)' && tmp=$(mktemp '\(targetDir)/.vorssaint-override.XXXXXX') && trap 'rm -f \"$tmp\"' EXIT && printf '%s' '\(base64Payload)' | /usr/bin/base64 -D > \"$tmp\" && /usr/bin/install -o root -g wheel -m 0644 \"$tmp\" '\(targetPath)'"

        AdminShell.run(command, prompt: prompt) { ok in
            if ok {
                try? fm.createDirectory(at: backupDir, withIntermediateDirectories: true)
                if let preExistingData, !fm.fileExists(atPath: backupFile.path), !fm.fileExists(atPath: createdMarker.path) {
                    try? preExistingData.write(to: backupFile, options: .atomic)
                } else if !targetExistedBefore && !fm.fileExists(atPath: backupFile.path) && !fm.fileExists(atPath: createdMarker.path) {
                    try? Data("created-by-vorssaint".utf8).write(to: createdMarker, options: .atomic)
                }
            }
            completion(ok)
        }
    }

    /// Restores the original EDID override file from backup, or removes the
    /// override cleanly if it was created by Vorssaint Utils Intel.
    static func restoreEDIDOverride(vendorID: UInt32,
                                    productID: UInt32,
                                    prompt: String,
                                    completion: @escaping (Bool) -> Void) {
        let spec = DisplayStudioSupport.EDIDOverrideSpec(
            vendorID: vendorID,
            productID: productID,
            productName: "",
            logicalResolutions: []
        )
        guard let targetPath = spec.overrideFilePath,
              DisplayStudioSupport.isSafeOverridePath(targetPath),
              let backupFile = backupFileURL(vendorID: vendorID, productID: productID),
              let createdMarker = backupMarkerURL(vendorID: vendorID, productID: productID) else {
            completion(false)
            return
        }

        let targetDir = (targetPath as NSString).deletingLastPathComponent
        let command: String
        if FileManager.default.fileExists(atPath: backupFile.path),
           let backupData = try? Data(contentsOf: backupFile) {
            let base64Backup = backupData.base64EncodedString()
            command = "mkdir -p '\(targetDir)' && tmp=$(mktemp '\(targetDir)/.vorssaint-restore.XXXXXX') && trap 'rm -f \"$tmp\"' EXIT && printf '%s' '\(base64Backup)' | /usr/bin/base64 -D > \"$tmp\" && /usr/bin/install -o root -g wheel -m 0644 \"$tmp\" '\(targetPath)'"
        } else {
            command = "rm -f '\(targetPath)'"
        }

        AdminShell.run(command, prompt: prompt) { ok in
            if ok {
                try? FileManager.default.removeItem(at: backupFile)
                try? FileManager.default.removeItem(at: createdMarker)
            }
            completion(ok)
        }
    }

    // MARK: - Helpers

    private static func screenNamesByDisplayID() -> [CGDirectDisplayID: String] {
        var names: [CGDirectDisplayID: String] = [:]
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                continue
            }
            names[CGDirectDisplayID(id.uint32Value)] = screen.localizedName
        }
        return names
    }

    private static func displayNameFromCoreDisplay(_ id: CGDirectDisplayID) -> String? {
        guard let create = BrightnessBridge.createInfoDictionary,
              let info = create(id)?.takeRetainedValue() as NSDictionary?,
              let names = info["DisplayProductName"] as? [String: String] else {
            return nil
        }
        return names["en_US"] ?? names.first?.value
    }

    private static func framebufferService(for displayID: CGDirectDisplayID) -> io_service_t? {
        let targetVendor = Int64(CGDisplayVendorNumber(displayID))
        let targetProduct = Int64(CGDisplayModelNumber(displayID))
        let targetSerial = Int64(CGDisplaySerialNumber(displayID))
        let targetLocation: String? = {
            guard let create = BrightnessBridge.createInfoDictionary,
                  let info = create(displayID)?.takeRetainedValue() as NSDictionary? else { return nil }
            return info[kIODisplayLocationKey] as? String
        }()

        var iterator: io_iterator_t = IO_OBJECT_NULL
        guard let matching = IOServiceMatching("IOFramebuffer"),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var fallback: io_service_t?
        var fallbackExactSerial = false
        while true {
            let fb = IOIteratorNext(iterator)
            guard fb != IO_OBJECT_NULL else { break }
            guard let info = IODisplayCreateInfoDictionary(
                fb,
                IOOptionBits(kIODisplayOnlyPreferredName)
            )?.takeRetainedValue() as NSDictionary? else {
                IOObjectRelease(fb)
                continue
            }
            let location = info[kIODisplayLocationKey] as? String
            if let targetLocation, !targetLocation.isEmpty, location == targetLocation {
                if let fallback { IOObjectRelease(fallback) }
                return fb
            }
            let v = (info[kDisplayVendorID] as? NSNumber)?.int64Value ?? 0
            let p = (info[kDisplayProductID] as? NSNumber)?.int64Value ?? 0
            let s = (info[kDisplaySerialNumber] as? NSNumber)?.int64Value ?? 0
            let exactSerial = targetSerial != 0 && s == targetSerial
            if v == targetVendor && p == targetProduct && (exactSerial || targetSerial == 0 || s == 0) {
                if fallback == nil {
                    fallback = fb
                    fallbackExactSerial = exactSerial
                } else if exactSerial && !fallbackExactSerial {
                    if let prev = fallback { IOObjectRelease(prev) }
                    fallback = fb
                    fallbackExactSerial = true
                } else {
                    // Preserve the first match instead of blindly overwriting on
                    // duplicate serial-less Intel monitors.
                    IOObjectRelease(fb)
                }
            } else {
                IOObjectRelease(fb)
            }
        }
        return fallback
    }
}
