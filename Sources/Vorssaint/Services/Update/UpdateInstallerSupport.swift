// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Pure helpers for the self-update installer: the shell script text, the
/// quoting for its elevated (admin) variant and the parsing of the result
/// marker the script leaves behind. No AppKit, so the unit tests cover the
/// quoting and the script's failure-reporting contract.
enum UpdateInstallerSupport {
    /// Marker the script writes before each fallible step (write-ahead, so
    /// the marker names the failing step even if the script dies mid-way)
    /// and replaces with "ok" once the new bundle is in place.
    static func installFailureCode(fromMarker marker: String) -> String? {
        let trimmed = marker.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("fail") else { return nil }
        return trimmed
    }

    /// The installer: waits for the app to exit, verifies and mounts the DMG,
    /// stages and verifies the new bundle, stabilizes its local signing
    /// identity when installing a community ad-hoc build (so macOS keeps
    /// Accessibility, Screen Recording and Automation grants across updates),
    /// swaps it in and relaunches.
    /// Arguments: $1 app path, $2 dmg path, $3 pid to wait for,
    /// $4 result marker path, $5 uid to relaunch as (used when running as
    /// root, where a plain `open` could launch the app as root), $6 expected
    /// version from the trusted release tag, $7 optional expected SHA-256 hex
    /// digest of the DMG.
    static func installerScript() -> String {
        """
        #!/bin/sh
        APP="$1"; DMG="$2"; PID="$3"; RESULT="$4"; ASUSER="$5"; EXPECTED_VERSION="$6"; EXPECTED_SHA256="$7"
        SCRIPT="$0"
        # Write-ahead markers go to a progress file; only a FINISHED run
        # promotes it to the real marker. The app may relaunch while this
        # script is still mid-install, and a transient step must not be
        # reported as a failure.
        running_as_root() { [ "$(/usr/bin/id -u)" = "0" ]; }
        note() {
            if running_as_root; then
                [ -n "$ASUSER" ] || return 1
                # The marker directory belongs to the user. Drop privileges
                # before opening it so a replaced path cannot make root follow
                # a symlink while the administrator prompt is on screen.
                /usr/bin/sudo -n -u "#$ASUSER" /bin/sh -c \
                    '/bin/echo "$1" > "$2.progress"' marker "$1" "$RESULT" 2>/dev/null
                return
            fi
            /bin/echo "$1" > "$RESULT.progress" 2>/dev/null
        }
        finalize() {
            if running_as_root; then
                [ -n "$ASUSER" ] || return 1
                /usr/bin/sudo -n -u "#$ASUSER" /bin/mv -f \
                    "$RESULT.progress" "$RESULT" 2>/dev/null
                return
            fi
            /bin/mv -f "$RESULT.progress" "$RESULT" 2>/dev/null
        }
        cleanup_script() { case "$SCRIPT" in /*) /bin/rm -f "$SCRIPT";; esac; }
        relaunch() {
            if [ -n "$ASUSER" ] && [ "$(/usr/bin/id -u)" = "0" ]; then
                /bin/launchctl asuser "$ASUSER" /usr/bin/open "$1" && return
            fi
            /usr/bin/open "$1"
        }
        run_as_user() {
            if running_as_root && [ -n "$ASUSER" ]; then
                /usr/bin/sudo -n -u "#$ASUSER" /bin/sh -c "$1" sign-helper "$2"
            else
                /bin/sh -c "$1" sign-helper "$2"
            fi
        }
        stabilize_local_signature() {
            TARGET_BUNDLE="$1"
            if running_as_root && [ -n "$ASUSER" ]; then
                /usr/sbin/chown -R "$ASUSER" "$TARGET_BUNDLE" 2>/dev/null || true
            fi
            SIGN_HELPER='
                BUNDLE="$1"
                IDENTITY="Vorssaint Utils Intel Signing"
                KCPASS="vorssaint-utils-intel-signing"
                KC="$HOME/Library/Keychains/vorssaint-utils-intel-signing.keychain-db"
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
                    {
                        /usr/bin/printf "%s\\0" "$KC"
                        /usr/bin/security list-keychains -d user | /usr/bin/tr -d "\\"" | /usr/bin/sed "s/^[[:space:]]*//" | while IFS= read -r LINE; do
                            [ -n "$LINE" ] && [ "$LINE" != "$KC" ] && /usr/bin/printf "%s\\0" "$LINE"
                        done
                    } | /usr/bin/xargs -0 /usr/bin/security list-keychains -d user -s >/dev/null 2>&1 || true
                    /bin/rm -rf "$WORK"
                    can_sign
                }
                ensure_identity || exit 1
                /usr/bin/xattr -cr "$BUNDLE" 2>/dev/null || true
                for EXT in "$BUNDLE/Contents/PlugIns/"*.appex; do
                    [ -d "$EXT" ] || continue
                    ENT="$EXT/Contents/Resources/Signing.entitlements"
                    if [ -f "$ENT" ]; then
                        /usr/bin/codesign --force --strip-disallowed-xattrs --entitlements "$ENT" --sign "$IDENTITY" "$EXT" >/dev/null 2>&1 || exit 1
                    else
                        /usr/bin/codesign --force --strip-disallowed-xattrs --sign "$IDENTITY" "$EXT" >/dev/null 2>&1 || exit 1
                    fi
                done
                HELPER="$BUNDLE/Contents/Library/LaunchServices/dev.aleramos.vorssaint-utils-intel.fan-control"
                ADAPTER="$BUNDLE/Contents/Frameworks/libVorssaintUtilsIntelNowPlaying.dylib"
                if [ -f "$HELPER" ]; then
                    /usr/bin/codesign --force --strip-disallowed-xattrs --identifier "dev.aleramos.vorssaint-utils-intel.fan-control" --sign "$IDENTITY" "$HELPER" >/dev/null 2>&1 || exit 1
                fi
                if [ -f "$ADAPTER" ]; then
                    /usr/bin/codesign --force --strip-disallowed-xattrs --identifier "dev.aleramos.vorssaint-utils-intel.now-playing" --sign "$IDENTITY" "$ADAPTER" >/dev/null 2>&1 || exit 1
                fi
                /usr/bin/codesign --force --strip-disallowed-xattrs --sign "$IDENTITY" "$BUNDLE" >/dev/null 2>&1 || exit 1
                /usr/bin/codesign --verify --deep --strict "$BUNDLE" >/dev/null 2>&1
            '
            run_as_user "$SIGN_HELPER" "$TARGET_BUNDLE"
        }
        while kill -0 "$PID" 2>/dev/null; do sleep 0.3; done
        if [ -n "$EXPECTED_SHA256" ]; then
            note fail-sha256
            ACTUAL_SHA256="$(/usr/bin/shasum -a 256 "$DMG" 2>/dev/null | /usr/bin/awk '{print $1}')"
            if [ "$ACTUAL_SHA256" != "$EXPECTED_SHA256" ]; then
                /bin/rm -f "$DMG"
                finalize
                relaunch "$APP"
                cleanup_script
                exit 1
            fi
        fi
        note fail-dmg-verify
        DMG_VERIFY_REQ='anchor apple generic and certificate leaf[subject.OU] = "3D485NHW29"'
        DMG_VERIFIED=0
        if /usr/bin/codesign -v --strict -R="$DMG_VERIFY_REQ" "$DMG" 2>/dev/null; then
            DMG_VERIFIED=1
        elif /usr/bin/codesign -v --strict "$DMG" 2>/dev/null \
            || /usr/bin/hdiutil imageinfo "$DMG" >/dev/null 2>&1; then
            DMG_VERIFIED=1
        fi
        if [ "$DMG_VERIFIED" = 0 ]; then
            /bin/rm -f "$DMG"
            finalize
            relaunch "$APP"
            cleanup_script
            exit 1
        fi
        note fail-tempdir
        MNT="$(/usr/bin/mktemp -d)" || { /bin/rm -f "$DMG"; finalize; relaunch "$APP"; cleanup_script; exit 1; }
        note fail-mount
        if ! /usr/bin/hdiutil attach "$DMG" -nobrowse -quiet -mountpoint "$MNT"; then
            /bin/rmdir "$MNT" 2>/dev/null
            /bin/rm -f "$DMG"
            finalize
            relaunch "$APP"
            cleanup_script
            exit 1
        fi
        SRC="$(/usr/bin/find "$MNT" -maxdepth 1 -name '*.app' -print -quit)"
        LAUNCH="$APP"
        if [ -z "$SRC" ]; then
            note fail-no-app-in-dmg
        else
            # Install under the name the DMG ships, in the same folder. A rebrand
            # changes the bundle filename, so this renames it on disk too; a plain
            # update keeps the same name and replaces it in place.
            DIR="$(/usr/bin/dirname "$APP")"
            NAME="$(/usr/bin/basename "$SRC")"
            DEST="$DIR/$NAME"
            # Stage the full copy FIRST; the old app is only removed after the
            # copy completed, so a failure mid-copy never leaves the user with no
            # app at all. The staging name is hidden: Spotlight recognizes the
            # copy as an app bundle whatever its suffix, and when the swap lands
            # while that copy is still being indexed, the installed app keeps
            # showing up in search as "Vorssaint.app.update-new".
            STAGE="$DIR/.$NAME.update-new"
            # A copy an earlier build left behind under the visible name is the
            # same leftover, still indexed; it goes with this one.
            /bin/rm -rf "$STAGE" "$DEST.update-new"
            note fail-copy
            if /usr/bin/ditto "$SRC" "$STAGE"; then
                # Clear ALL xattrs (quarantine + FinderInfo the DMG round-trip
                # adds): FinderInfo breaks strict signature verification.
                /usr/bin/xattr -cr "$STAGE" 2>/dev/null
                note fail-version
                BUNDLE_VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$STAGE/Contents/Info.plist" 2>/dev/null)"
                if [ "$BUNDLE_VERSION" = "$EXPECTED_VERSION" ]; then
                    # When the user disabled Gatekeeper, spctl cannot assess anything
                    # and rejects even a healthy bundle; the codesign identity check
                    # below stays as the gate in that case.
                    GATEKEEPER_OK=0
                    if /usr/sbin/spctl --status 2>/dev/null | /usr/bin/grep -q disabled; then
                        GATEKEEPER_OK=1
                    elif /usr/sbin/spctl -a -t exec "$STAGE" >/dev/null 2>&1; then
                        GATEKEEPER_OK=1
                    fi
                    VERIFY_REQ='identifier "dev.aleramos.vorssaint-utils-intel" and anchor apple generic'
                    note fail-verify
                    APP_VERIFIED=0
                    IS_DEVELOPER_ID=0
                    if /usr/bin/codesign -v --deep --strict -R="$VERIFY_REQ" "$STAGE" 2>/dev/null \
                        && [ "$GATEKEEPER_OK" = 1 ]; then
                        APP_VERIFIED=1
                        IS_DEVELOPER_ID=1
                    elif /usr/bin/codesign -v --deep --strict "$STAGE" 2>/dev/null; then
                        STAGE_ID="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$STAGE/Contents/Info.plist" 2>/dev/null)"
                        if [ "$STAGE_ID" = "dev.aleramos.vorssaint-utils-intel" ]; then
                            APP_VERIFIED=1
                        fi
                    fi
                    if [ "$APP_VERIFIED" = 1 ]; then
                        # Community ad-hoc builds have a new CDHash on every release,
                        # which resets macOS TCC grants. Re-sign inside-out with the
                        # persistent local identity before swapping so permissions
                        # survive updates; fall back cleanly if unavailable.
                        if [ "$IS_DEVELOPER_ID" = 0 ]; then
                            if ! stabilize_local_signature "$STAGE"; then
                                /bin/rm -rf "$STAGE"
                                /usr/bin/ditto "$SRC" "$STAGE" 2>/dev/null
                                /usr/bin/xattr -cr "$STAGE" 2>/dev/null
                            fi
                        fi
                        note fail-swap
                        # The backup name is unique per run: after an elevated
                        # install the old bundle is root-owned, a later user-run
                        # cannot delete that backup, and reusing a fixed name
                        # would make the NEXT swap fail on it. Strays from
                        # earlier runs are swept best-effort (an elevated run
                        # clears even the root-owned ones).
                        BACKUP="$DEST.update-old.$PID"
                        /bin/rm -rf "$DEST".update-old "$DEST".update-old.* 2>/dev/null
                        if { [ ! -d "$DEST" ] || /bin/mv "$DEST" "$BACKUP"; } \
                            && /bin/mv "$STAGE" "$DEST"; then
                            LAUNCH="$DEST"
                            note ok
                            # Installed as root: hand the bundle to the user, or
                            # the next user-path update cannot replace it.
                            if [ "$(/usr/bin/id -u)" = "0" ] && [ -n "$ASUSER" ]; then
                                /usr/sbin/chown -R "$ASUSER" "$DEST" 2>/dev/null
                            fi
                            /bin/rm -rf "$BACKUP"
                            /usr/bin/xattr -cr "$DEST" 2>/dev/null
                            if [ -d "$DEST/Contents/PlugIns/VorssaintUtilsIntelWidgets.appex" ]; then
                                run_as_user '/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f -R "$1" >/dev/null 2>&1 || true' "$DEST"
                                run_as_user '/usr/bin/pluginkit -a "$1" >/dev/null 2>&1 || true' "$DEST/Contents/PlugIns/VorssaintUtilsIntelWidgets.appex"
                                run_as_user '/usr/bin/pkill -9 -f "/Contents/MacOS/VorssaintUtilsIntelWidgets" >/dev/null 2>&1 || true' "$DEST"
                            fi
                            # If the bundle was renamed, remove the old-named one.
                            # This happens only after the new bundle is in place.
                            [ "$DEST" != "$APP" ] && /bin/rm -rf "$APP"
                        else
                            [ -d "$BACKUP" ] && [ ! -d "$DEST" ] && /bin/mv "$BACKUP" "$DEST"
                        fi
                    fi
                fi
            fi
            /bin/rm -rf "$STAGE"
        fi
        /usr/bin/hdiutil detach "$MNT" -quiet 2>/dev/null \
            || /usr/bin/hdiutil detach "$MNT" -force -quiet 2>/dev/null \
            || true
        /bin/rmdir "$MNT" 2>/dev/null
        /bin/rm -f "$DMG"
        finalize
        relaunch "$LAUNCH"
        cleanup_script
        """
    }

    /// Single-quotes a string for POSIX sh, closing and reopening the quote
    /// around every embedded single quote (same scheme as
    /// HomebrewSupport.shellQuote, minus its bare-word fast path).
    static func shellSingleQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// The shell command run with admin rights when the app's folder is not
    /// writable by the current user. The whole installer travels inline (no
    /// script file that another process could rewrite before root runs it)
    /// and is started in its own session (`DetachedProcess`) so the prompt
    /// returns immediately and the installer outlives the app it replaces.
    static func elevatedInstallCommand(appPath: String,
                                       dmgPath: String,
                                       pid: Int32,
                                       resultPath: String,
                                       uid: uid_t,
                                       expectedVersion: String,
                                       expectedSHA256: String? = nil) -> String {
        let script = shellSingleQuoted(installerScript())
        let args = [appPath, dmgPath, "\(pid)", resultPath, "\(uid)", expectedVersion, expectedSHA256 ?? ""]
            .map(shellSingleQuoted)
            .joined(separator: " ")
        return DetachedProcess.detachedShellCommand(
            quotedArgv: "/bin/sh -c \(script) vorssaint-installer \(args)")
    }

    /// Whether the next install attempt should go straight through the admin
    /// prompt: a previous run failed at the copy or swap step, which is what
    /// missing write permission looks like from inside the installer. Other
    /// codes (bad mount, failed verification) are not permission problems, so
    /// elevating would just add a password prompt to the same failure.
    static func shouldForceAdminInstall(afterFailureCode code: String?) -> Bool {
        code == "fail-copy" || code == "fail-swap"
    }

    /// Whether a new download fraction crossed into the next whole percent,
    /// so the published state changes ~100 times per download instead of on
    /// every URLSession callback. The first known fraction always counts.
    static func progressStepAdvanced(from current: Double?, to fraction: Double) -> Bool {
        guard let current else { return true }
        return Int(fraction * 100) > Int(current * 100)
    }

    /// Absolute ceiling for an update download. Releases are DMGs of roughly
    /// ten megabytes, so this is far above any real asset and only exists to
    /// stop a response that never ends.
    static let downloadCeilingBytes: Int64 = 200 * 1024 * 1024

    /// How many bytes the download may write before it is abandoned. The
    /// release lists the asset's exact size, so that is the bound whenever it
    /// looks sane; an absent or absurd size falls back to the ceiling.
    static func downloadByteLimit(expectedBytes: Int64?,
                                  ceiling: Int64 = downloadCeilingBytes) -> Int64 {
        guard let expectedBytes, expectedBytes > 0, expectedBytes <= ceiling else {
            return ceiling
        }
        return expectedBytes
    }

    /// Whether a finished download may be handed to the installer. The
    /// signature check still decides what gets installed; this only refuses
    /// bodies that cannot be the asset before they are handed to the installer
    /// and mounted.
    static func downloadIsUsable(status: Int,
                                 receivedBytes: Int64,
                                 expectedBytes: Int64?,
                                 ceiling: Int64 = downloadCeilingBytes) -> Bool {
        guard status == 200, receivedBytes > 0, receivedBytes <= ceiling else { return false }
        guard let expectedBytes, expectedBytes > 0 else { return true }
        return receivedBytes == expectedBytes
    }

    /// True when the app cannot be updated in place at all: running from the
    /// randomized read-only mount Gatekeeper uses for translocated apps, or
    /// from any other read-only volume (the mounted DMG). External writable
    /// volumes are fine, so this asks the file system instead of guessing
    /// from the path.
    static func runsFromImmutableLocation(appPath: String,
                                          volumeIsReadOnly: (String) -> Bool) -> Bool {
        appPath.contains("/AppTranslocation/") || volumeIsReadOnly(appPath)
    }
}
