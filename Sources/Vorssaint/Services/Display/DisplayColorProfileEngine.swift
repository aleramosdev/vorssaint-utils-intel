// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import ColorSync
import CoreGraphics
import Foundation

/// Native macOS ColorSync ICC profile discovery and per-display assignment.
/// Allows switching any internal or external display between sRGB, Display P3,
/// Rec.709, Apple XDR, Adobe RGB or user-calibrated ICC profiles in one click.
enum DisplayColorProfileEngine {
    struct ICCProfileInfo: Identifiable, Equatable, Hashable, Sendable {
        let id: String
        let name: String
        let url: URL
        let isSystemProfile: Bool
    }

    private static let searchRoots: [(path: String, isSystem: Bool)] = [
        ("/System/Library/ColorSync/Profiles", true),
        ("/Library/ColorSync/Profiles", false),
        ("/Library/ColorSync/Profiles/Displays", false),
        ((NSHomeDirectory() as NSString).appendingPathComponent("Library/ColorSync/Profiles"), false),
        ((NSHomeDirectory() as NSString).appendingPathComponent("Library/ColorSync/Profiles/Displays"), false),
    ]

    /// Scans installed RGB display ICC profiles off the main thread and
    /// delivers results on `DispatchQueue.main`.
    static func loadInstalledDisplayProfiles(completion: @escaping ([ICCProfileInfo]) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let profiles = installedDisplayProfiles()
            DispatchQueue.main.async {
                completion(profiles)
            }
        }
    }

    static func installedDisplayProfiles() -> [ICCProfileInfo] {
        let fm = FileManager.default
        var results: [ICCProfileInfo] = []
        var seenPaths = Set<String>()

        for root in searchRoots {
            let rootURL = URL(fileURLWithPath: root.path, isDirectory: true)
            guard let files = try? fm.contentsOfDirectory(
                at: rootURL,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for url in files {
                let ext = url.pathExtension.lowercased()
                guard ext == "icc" || ext == "icm" else { continue }
                let standardized = url.standardizedFileURL.path
                guard seenPaths.insert(standardized).inserted else { continue }

                guard let profile = ColorSyncProfileCreateWithURL(url as CFURL, nil)?.takeRetainedValue() else {
                    continue
                }
                // Filter to RGB / display-compatible color spaces (skip CMYK/printer profiles)
                if let header = ColorSyncProfileCopyHeader(profile)?.takeRetainedValue() as Data?,
                   header.count >= 20 {
                    // Bytes 12..15 = Profile/Device class (`mntr` = Display, `spac` = ColorSpace)
                    // Bytes 16..19 = Data color space (`RGB `)
                    let deviceClass = String(bytes: header[12..<16], encoding: .ascii)
                    let colorSpace = String(bytes: header[16..<20], encoding: .ascii)
                    guard colorSpace == "RGB ", (deviceClass == "mntr" || deviceClass == "spac") else {
                        continue
                    }
                }

                let desc = ColorSyncProfileCopyDescriptionString(profile)?.takeRetainedValue() as String?
                let displayName = (desc?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                    ? desc!.trimmingCharacters(in: .whitespacesAndNewlines)
                    : url.deletingPathExtension().lastPathComponent

                results.append(ICCProfileInfo(
                    id: standardized,
                    name: displayName,
                    url: url.standardizedFileURL,
                    isSystemProfile: root.isSystem
                ))
            }
        }

        return results.sorted { lhs, rhs in
            lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    static func currentProfileURL(for displayID: CGDirectDisplayID) -> URL? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return nil }
        let deviceClass = kColorSyncDisplayDeviceClass.takeUnretainedValue()
        guard let info = ColorSyncDeviceCopyDeviceInfo(deviceClass, uuid)?.takeRetainedValue() as? [String: Any] else {
            return nil
        }

        let customKey = kColorSyncCustomProfiles.takeUnretainedValue() as String
        let factoryKey = kColorSyncFactoryProfiles.takeUnretainedValue() as String
        let urlKey = kColorSyncDeviceProfileURL.takeUnretainedValue() as String
        let defaultIDKey = kColorSyncDeviceDefaultProfileID.takeUnretainedValue() as String

        if let custom = info[customKey] as? [String: Any],
           let raw = custom[defaultIDKey] ?? custom["1"] {
            if let url = raw as? URL { return url.standardizedFileURL }
            if let path = raw as? String, !path.isEmpty { return URL(fileURLWithPath: path).standardizedFileURL }
        }
        if let factory = info[factoryKey] as? [String: Any] {
            let resolvedDefaultID = (factory[defaultIDKey] as? String) ?? "1"
            let entry = (factory[resolvedDefaultID] as? [String: Any])
                ?? (factory[defaultIDKey] as? [String: Any])
                ?? (factory["1"] as? [String: Any])
            if let entry, let raw = entry[urlKey] {
                if let url = raw as? URL { return url.standardizedFileURL }
                if let path = raw as? String, !path.isEmpty { return URL(fileURLWithPath: path).standardizedFileURL }
            }
        }
        return nil
    }

    static func currentProfileName(for displayID: CGDirectDisplayID) -> String? {
        guard let url = currentProfileURL(for: displayID) else { return nil }
        if let profile = ColorSyncProfileCreateWithURL(url as CFURL, nil)?.takeRetainedValue(),
           let desc = ColorSyncProfileCopyDescriptionString(profile)?.takeRetainedValue() as String?,
           !desc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return desc.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return url.deletingPathExtension().lastPathComponent
    }

    @discardableResult
    static func setProfile(_ url: URL, for displayID: CGDirectDisplayID) -> Bool {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return false }
        let deviceClass = kColorSyncDisplayDeviceClass.takeUnretainedValue()
        let profileInfo: NSDictionary = [
            kColorSyncDeviceDefaultProfileID.takeUnretainedValue(): url as CFURL,
        ]
        let ok = ColorSyncDeviceSetCustomProfiles(deviceClass, uuid, profileInfo)
        if ok {
            CGDisplayRestoreColorSyncSettings()
            DisplayGammaCoordinator.shared.handleColorSyncSettingsRestored()
        }
        return ok
    }

    @discardableResult
    static func resetToDefaultProfile(for displayID: CGDirectDisplayID) -> Bool {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return false }
        let deviceClass = kColorSyncDisplayDeviceClass.takeUnretainedValue()
        let clearInfo: NSDictionary = [
            kColorSyncDeviceDefaultProfileID.takeUnretainedValue(): kCFNull as Any,
        ]
        let ok = ColorSyncDeviceSetCustomProfiles(deviceClass, uuid, clearInfo)
        if ok {
            CGDisplayRestoreColorSyncSettings()
            DisplayGammaCoordinator.shared.handleColorSyncSettingsRestored()
        }
        return ok
    }
}
