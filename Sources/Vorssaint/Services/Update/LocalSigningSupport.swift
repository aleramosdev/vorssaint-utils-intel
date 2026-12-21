// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import Security

/// How the running app bundle is code-signed, which determines whether macOS
/// keeps Accessibility, Screen Recording, Automation and Full Disk Access
/// grants across updates.
enum AppSigningMode: Equatable {
    case developerID(teamID: String)
    case localStable(identity: String)
    case adHoc
    case unknown

    var preservesPermissionsAcrossUpdates: Bool {
        switch self {
        case .developerID, .localStable: return true
        case .adHoc, .unknown: return false
        }
    }
}

/// Inspects code-signing state and builds the POSIX shell helper used to keep
/// a constant local signing identity ("Vorssaint Utils Signing") across
/// community updates without requiring a paid Apple Developer ID.
enum LocalSigningSupport {
    static let localIdentityName = "Vorssaint Utils Intel Signing"
    static let keychainFileName = "vorssaint-utils-intel-signing.keychain-db"
    static let keychainPassword = "vorssaint-utils-intel-signing"

    static func keychainURL(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Keychains", isDirectory: true)
            .appendingPathComponent(keychainFileName, isDirectory: false)
    }

    static func inspectBundle(at bundleURL: URL) -> AppSigningMode {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(bundleURL as CFURL, [], &staticCode) == errSecSuccess,
              let staticCode else {
            return .unknown
        }
        var infoRef: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(staticCode, flags, &infoRef) == errSecSuccess,
              let info = infoRef as? [String: Any] else {
            return .unknown
        }
        return classifySigningInfo(info)
    }

    static func classifySigningInfo(_ info: [String: Any]) -> AppSigningMode {
        if let rawFlags = (info[kSecCodeInfoFlags as String] as? NSNumber)?.uint32Value,
           (rawFlags & SecCodeSignatureFlags.adhoc.rawValue) != 0 {
            return .adHoc
        }
        if let certs = info[kSecCodeInfoCertificates as String] as? [SecCertificate],
           let leaf = certs.first {
            let summary = (SecCertificateCopySubjectSummary(leaf) as String?) ?? ""
            if summary == localIdentityName {
                return .localStable(identity: summary)
            }
            if let teamID = info[kSecCodeInfoTeamIdentifier as String] as? String, !teamID.isEmpty {
                return .developerID(teamID: teamID)
            }
            if summary.hasPrefix("Developer ID Application") {
                return .developerID(teamID: "")
            }
            if !summary.isEmpty {
                return .localStable(identity: summary)
            }
        }
        if let teamID = info[kSecCodeInfoTeamIdentifier as String] as? String, !teamID.isEmpty {
            return .developerID(teamID: teamID)
        }
        return .unknown
    }

    /// Idempotent POSIX shell snippet that provisions the local self-signed
    /// code-signing identity (if missing) and re-signs a staged or installed
    /// Vorssaint bundle inside-out so macOS keeps its Designated Requirement
    /// constant across updates.
    static func stabilizeBundleScript() -> String {
        """
        #!/bin/sh
        APP="$1"; PID="$2"
        SCRIPT="$0"
        IDENTITY="\(localIdentityName)"
        KCPASS="\(keychainPassword)"
        KC="$HOME/Library/Keychains/\(keychainFileName)"
        cleanup_script() { case "$SCRIPT" in /*) /bin/rm -f "$SCRIPT";; esac; }
        while [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null; do sleep 0.25; done
        can_sign() {
            /usr/bin/security unlock-keychain -p "$KCPASS" "$KC" 2>/dev/null || true
            PROBE="$(/usr/bin/mktemp)" || return 1
            /bin/cp /bin/echo "$PROBE" 2>/dev/null || { /bin/rm -f "$PROBE"; return 1; }
            /usr/bin/codesign --force --strip-disallowed-xattrs --sign "$IDENTITY" "$PROBE" >/dev/null 2>&1
            RC=$?
            /bin/rm -f "$PROBE"
            return $RC
        }
        ensure_identity() {
            can_sign && return 0
            WORK="$(/usr/bin/mktemp -d)" || return 1
            /usr/bin/openssl req -x509 -newkey rsa:2048 -keyout "$WORK/key.pem" -out "$WORK/cert.pem" \
                -days 3650 -nodes -subj "/CN=$IDENTITY/O=Vorssaint Utils Intel" \
                -addext "keyUsage=critical,digitalSignature" \
                -addext "extendedKeyUsage=critical,codeSigning" \
                -addext "basicConstraints=critical,CA:false" >/dev/null 2>&1 || { /bin/rm -rf "$WORK"; return 1; }
            /usr/bin/openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
                -out "$WORK/id.p12" -passout "pass:$KCPASS" -name "$IDENTITY" \
                -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 >/dev/null 2>&1 || { /bin/rm -rf "$WORK"; return 1; }
            /usr/bin/security delete-keychain "$KC" >/dev/null 2>&1 || true
            /usr/bin/security create-keychain -p "$KCPASS" "$KC" >/dev/null 2>&1 || { /bin/rm -rf "$WORK"; return 1; }
            /usr/bin/security set-keychain-settings "$KC" >/dev/null 2>&1 || true
            /usr/bin/security unlock-keychain -p "$KCPASS" "$KC" >/dev/null 2>&1 || { /bin/rm -rf "$WORK"; return 1; }
            /usr/bin/security import "$WORK/id.p12" -k "$KC" -P "$KCPASS" -T /usr/bin/codesign >/dev/null 2>&1 || { /bin/rm -rf "$WORK"; return 1; }
            /usr/bin/security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KCPASS" "$KC" >/dev/null 2>&1 || true
            NEWLINE="$(/usr/bin/printf '\\nX')"
            OLDIFS="$IFS"; IFS="${NEWLINE%X}"
            set -- "$KC"
            for LINE in $(/usr/bin/security list-keychains -d user | /usr/bin/tr -d '"' | /usr/bin/sed 's/^[[:space:]]*//'); do
                [ -n "$LINE" ] && [ "$LINE" != "$KC" ] && set -- "$@" "$LINE"
            done
            IFS="$OLDIFS"
            /usr/bin/security list-keychains -d user -s "$@" >/dev/null 2>&1 || true
            /bin/rm -rf "$WORK"
            can_sign
        }
        if ensure_identity && [ -d "$APP" ]; then
            /usr/bin/xattr -cr "$APP" 2>/dev/null || true
            for EXT in "$APP/Contents/PlugIns/"*.appex; do
                [ -d "$EXT" ] || continue
                ENT="$EXT/Contents/Resources/Signing.entitlements"
                if [ -f "$ENT" ]; then
                    /usr/bin/codesign --force --strip-disallowed-xattrs --entitlements "$ENT" --sign "$IDENTITY" "$EXT" >/dev/null 2>&1 || true
                else
                    /usr/bin/codesign --force --strip-disallowed-xattrs --sign "$IDENTITY" "$EXT" >/dev/null 2>&1 || true
                fi
            done
            BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Contents/Info.plist" 2>/dev/null)"
            [ -z "$BUNDLE_ID" ] && BUNDLE_ID="dev.aleramos.vorssaint-utils-intel"
            HELPER="$APP/Contents/Library/LaunchServices/$BUNDLE_ID.fan-control"
            ADAPTER="$APP/Contents/Frameworks/libVorssaintUtilsIntelNowPlaying.dylib"
            [ -f "$HELPER" ] && /usr/bin/codesign --force --strip-disallowed-xattrs --identifier "$BUNDLE_ID.fan-control" --sign "$IDENTITY" "$HELPER" >/dev/null 2>&1 || true
            [ -f "$ADAPTER" ] && /usr/bin/codesign --force --strip-disallowed-xattrs --identifier "$BUNDLE_ID.now-playing" --sign "$IDENTITY" "$ADAPTER" >/dev/null 2>&1 || true
            /usr/bin/codesign --force --strip-disallowed-xattrs --sign "$IDENTITY" "$APP" >/dev/null 2>&1 || true
            if [ -d "$APP/Contents/PlugIns/VorssaintUtilsIntelWidgets.appex" ]; then
                /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f -R "$APP" >/dev/null 2>&1 || true
                /usr/bin/pluginkit -a "$APP/Contents/PlugIns/VorssaintUtilsIntelWidgets.appex" >/dev/null 2>&1 || true
                /usr/bin/pkill -9 -f "/Contents/MacOS/VorssaintUtilsIntelWidgets" >/dev/null 2>&1 || true
            fi
        fi
        /usr/bin/open "$APP"
        cleanup_script
        """
    }
}
