// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import Security
import CryptoKit

enum FanControlIdentifiers {
    static let teamID = "3D485NHW29"

    #if VORSSAINT_DEVELOPMENT
    static let appBundleID = "dev.aleramos.vorssaint-utils-intel.dev"
    #else
    static let appBundleID = "dev.aleramos.vorssaint-utils-intel"
    #endif

    static let helperID = "\(appBundleID).fan-control"
    static let plistName = "\(helperID).plist"

    struct SigningIdentity: Equatable {
        let appleTeamID: String?
        let leafCertificateSHA1: String?
    }

    static var appCodeRequirement: String {
        codeRequirement(forIdentifier: appBundleID, identity: currentSigningIdentity())
    }

    static var helperCodeRequirement: String {
        codeRequirement(forIdentifier: helperID, identity: currentSigningIdentity())
    }

    /// Derives the XPC peer code-signing requirement from the running binary's
    /// own signing identity:
    /// - Apple Developer ID builds match their verified Apple Team ID;
    /// - Locally signed builds (`--stable-signing` / dev) match their exact
    ///   leaf certificate SHA-1 so the app and helper authenticate each other;
    /// - Unsigned/ad-hoc builds fail closed instead of accepting arbitrary peers.
    static func codeRequirement(forIdentifier identifier: String,
                                identity: SigningIdentity?,
                                isDevelopment: Bool = defaultIsDevelopment) -> String {
        if isDevelopment {
            let hash = identity?.leafCertificateSHA1 ?? "0000000000000000000000000000000000000000"
            return "identifier \"\(identifier)\" and certificate leaf = H\"\(hash)\""
        }
        if let team = identity?.appleTeamID, !team.isEmpty {
            return "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\" and identifier \"\(identifier)\""
        }
        if let hash = identity?.leafCertificateSHA1, !hash.isEmpty {
            return "identifier \"\(identifier)\" and certificate leaf = H\"\(hash)\""
        }
        return "anchor apple generic and certificate leaf[subject.OU] = \"\(teamID)\" and identifier \"\(identifier)\""
    }

    private static var defaultIsDevelopment: Bool {
        #if VORSSAINT_DEVELOPMENT
        return true
        #else
        return false
        #endif
    }

    private static func currentSigningIdentity() -> SigningIdentity? {
        var dynamicCode: SecCode?
        guard SecCodeCopySelf([], &dynamicCode) == errSecSuccess,
              let selfCode = dynamicCode else {
            return nil
        }

        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(selfCode, [], &staticCode) == errSecSuccess,
              let staticSelfCode = staticCode else {
            return nil
        }

        var signingInfo: CFDictionary?
        guard SecCodeCopySigningInformation(staticSelfCode, SecCSFlags(rawValue: kSecCSSigningInformation), &signingInfo) == errSecSuccess,
              let info = signingInfo as? [String: Any] else {
            return nil
        }

        let leafSHA1: String?
        if let certificates = info[kSecCodeInfoCertificates as String] as? [SecCertificate],
           let leaf = certificates.first {
            let data = SecCertificateCopyData(leaf) as Data
            let digest = Insecure.SHA1.hash(data: data)
            leafSHA1 = digest.map { String(format: "%02x", $0) }.joined()
        } else {
            leafSHA1 = nil
        }

        var verifiedAppleTeam: String?
        if let rawTeam = info[kSecCodeInfoTeamIdentifier as String] as? String,
           !rawTeam.isEmpty {
            var requirement: SecRequirement?
            let reqString = "anchor apple generic and certificate leaf[subject.OU] = \"\(rawTeam)\""
            if SecRequirementCreateWithString(reqString as CFString, [], &requirement) == errSecSuccess,
               let requirement,
               SecStaticCodeCheckValidity(staticSelfCode, [], requirement) == errSecSuccess {
                verifiedAppleTeam = rawTeam
            }
        }

        return SigningIdentity(appleTeamID: verifiedAppleTeam, leafCertificateSHA1: leafSHA1)
    }
}

@objc protocol FanControlXPCProtocol {
    func status(withReply reply: @escaping (Data) -> Void)
    func startMaximumCooling(withReply reply: @escaping (Data) -> Void)
    func applyConfiguration(_ configuration: Data, withReply reply: @escaping (Data) -> Void)
    func heartbeat(withReply reply: @escaping (Data) -> Void)
    func restoreAutomatic(withReply reply: @escaping (Data) -> Void)
    func restoreOwnedControl(withReply reply: @escaping (Data) -> Void)
    func prepareForUnregister(withReply reply: @escaping (Data) -> Void)
    func batteryChargeStatus(withReply reply: @escaping (Data) -> Void)
    func applyBatteryChargeLimit(_ limitPercent: Int, inhibitCharging: Bool, withReply reply: @escaping (Data) -> Void)
    func restoreBatteryChargeLimit(withReply reply: @escaping (Data) -> Void)
    func purgeMemory(withReply reply: @escaping (Bool) -> Void)
}

enum FanControlIPC {
    static func encode(_ response: FanControlResponse) -> Data {
        // Every value in this closed response model is JSON encodable. Keeping
        // one deterministic fallback avoids ever violating the XPC reply shape.
        (try? JSONEncoder().encode(response))
            ?? Data(#"{"succeeded":false,"snapshot":{"fans":[],"isCooling":false},"error":"controlFailed"}"#.utf8)
    }

    static func decode(_ data: Data) -> FanControlResponse? {
        try? JSONDecoder().decode(FanControlResponse.self, from: data)
    }

    static func encode(_ configuration: FanControlConfiguration) -> Data? {
        try? JSONEncoder().encode(configuration)
    }

    static func decodeConfiguration(_ data: Data) -> FanControlConfiguration? {
        guard let configuration = try? JSONDecoder().decode(FanControlConfiguration.self,
                                                              from: data),
              FanControlPolicy.validConfiguration(configuration) else { return nil }
        return configuration
    }
}
