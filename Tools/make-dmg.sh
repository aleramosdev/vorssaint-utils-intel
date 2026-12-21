#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint

# Packages the built app into a styled, distributable DMG
# (dist/Vorssaint-<version>.dmg): a window with the app icon, an arrow and
# the Applications folder for drag-and-drop install. Run ./build.sh first.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Vorssaint Utils Intel"
APP="build/stage/$APP_NAME.app"
VOLUME="$APP_NAME"
STAGING=""
WORK=""
MOUNT=""

cleanup() {
    if [[ -n "$MOUNT" ]]; then
        hdiutil detach "$MOUNT" -quiet 2>/dev/null \
            || hdiutil detach "$MOUNT" -force -quiet 2>/dev/null \
            || true
    fi
    [[ -n "$STAGING" ]] && rm -rf "$STAGING"
    [[ -n "$WORK" ]] && rm -rf "$WORK"
}
trap cleanup EXIT

if [[ ! -d "$APP" ]]; then
    echo "✗ $APP not found — run ./build.sh first" >&2
    exit 1
fi
xattr -cr "$APP"
codesign --verify --deep --strict "$APP"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
OUT="dist/VorssaintUtilsIntel-$VERSION.dmg"

echo "▸ Rendering installer background…"
SDK_COMPAT_FLAGS=()
SDK="$(xcrun --show-sdk-path 2>/dev/null || true)"
if [[ -n "$SDK" && -d "$SDK/usr/lib/swift" ]]; then
    iface="$(find "$SDK/usr/lib/swift/Swift.swiftmodule" -name "*.swiftinterface" 2>/dev/null | head -1 || true)"
    if [[ -n "$iface" ]]; then
        iface_ver="$(grep -m1 "interface-compiler-version" "$iface" 2>/dev/null | sed -E 's/.*interface-compiler-version ([0-9.]+).*/\1/' || true)"
        if [[ -n "$iface_ver" ]]; then
            SDK_COMPAT_FLAGS=(-Xfrontend -interface-compiler-version -Xfrontend "$iface_ver")
        fi
    fi
fi
mkdir -p build/module-cache
swift -module-cache-path build/module-cache "${SDK_COMPAT_FLAGS[@]}" Tools/MakeDMGBackground.swift build/dmg-background.png

echo "▸ Staging DMG contents…"
STAGING="$(mktemp -d)"
ditto --noextattr --noqtn "$APP" "$STAGING/$APP_NAME.app"
xattr -cr "$STAGING/$APP_NAME.app"
codesign --verify --deep --strict "$STAGING/$APP_NAME.app"
if [[ -d "$STAGING/$APP_NAME.app/Contents/PlugIns/VorssaintUtilsIntelFinderNewFile.appex" ]]; then
    codesign --verify --strict "$STAGING/$APP_NAME.app/Contents/PlugIns/VorssaintUtilsIntelFinderNewFile.appex"
fi
if [[ -d "$STAGING/$APP_NAME.app/Contents/PlugIns/VorssaintUtilsIntelWidgets.appex" ]]; then
    codesign --verify --strict "$STAGING/$APP_NAME.app/Contents/PlugIns/VorssaintUtilsIntelWidgets.appex"
fi
ln -s /Applications "$STAGING/Applications"
mkdir "$STAGING/.background"
cp build/dmg-background.png "$STAGING/.background/background.png"

DEVID="$(security find-identity -v -p codesigning 2>/dev/null \
    | grep 'Developer ID Application' \
    | head -1 \
    | sed -E 's/.*"(.*)".*/\1/' || true)"

if [[ -z "$DEVID" ]]; then
    cat > "$STAGING/First Launch (README).txt" <<'EOF'
Vorssaint Utils Intel — Universal 2 Edition (Apple Silicon & Intel)
====================================================
Independent GPL-3.0 community fork based on vorssaint/vorssaint-utils.
Strictly local-first: zero telemetry and zero uploads to upstream servers.

This community build is compiled natively for Apple Silicon (arm64) and Intel (x86_64)
without a paid Apple Developer ID notarization certificate. Because of this, macOS
Gatekeeper may warn on first launch that Apple cannot verify the app.

Option 1 — Allow in macOS Settings (after dragging Vorssaint Utils Intel.app to Applications):
  1. Drag Vorssaint Utils Intel.app into the Applications folder.
  2. Open Vorssaint Utils Intel once (if macOS blocks it, click Done / OK).
  3. Open System Settings -> Privacy & Security -> scroll down -> click "Open Anyway".
  Or run in Terminal:
     xattr -dr com.apple.quarantine "/Applications/Vorssaint Utils Intel.app"

Option 2 — Recommended one-line installer (clears quarantine + stable local signing so
Accessibility, Screen Recording & Fan Control permissions survive future updates):
  curl -fsSL https://raw.githubusercontent.com/aleramosdev/vorssaint-utils-intel/main/Tools/install.sh | zsh -s -- --stable-signing

--- Português ---
Esta edição comunitária Universal 2 (Apple Silicon e Intel) do Vorssaint Utils Intel não possui certificado
pago de notarização Apple Developer ID; por isso o macOS pode exibir o aviso de "não verificado
pela Apple" na primeira abertura.

Opção 1: Arraste Vorssaint Utils Intel.app para Aplicativos, tente abrir uma vez e vá em
Ajustes do Sistema -> Privacidade e Segurança -> "Abrir Mesmo Assim"
(ou execute no Terminal: xattr -dr com.apple.quarantine "/Applications/Vorssaint Utils Intel.app").

Opção 2 (recomendada — preserva permissões entre atualizações e ativa Fan Control):
  curl -fsSL https://raw.githubusercontent.com/aleramosdev/vorssaint-utils-intel/main/Tools/install.sh | zsh -s -- --stable-signing
EOF
fi

echo "▸ Creating writable image…"
WORK="$(mktemp -d)"
RW="$WORK/rw.dmg"
# Clear any stale mount left by a previous attempt on the same runner.
hdiutil detach "/Volumes/$VOLUME" -force 2>/dev/null || true
# hdiutil can fail transiently on CI runners; retry a few times. No -quiet, so a
# real error is visible in the build log rather than swallowed.
created=0
for attempt in 1 2 3; do
    if hdiutil create -volname "$VOLUME" -srcfolder "$STAGING" -fs HFS+ -format UDRW -ov "$RW"; then
        created=1
        break
    fi
    echo "  hdiutil create failed (attempt $attempt of 3), retrying…" >&2
    rm -f "$RW"
    sleep 3
done
if [[ $created -ne 1 ]]; then
    echo "✗ Could not create the disk image after 3 attempts" >&2
    exit 1
fi
ATTACH_OUTPUT="$(hdiutil attach "$RW" -nobrowse)"
MOUNT="$(printf '%s\n' "$ATTACH_OUTPUT" | awk '/\/Volumes\// {print substr($0, index($0, "/Volumes/")); exit}')"
if [[ -z "$MOUNT" || ! -d "$MOUNT" ]]; then
    echo "✗ Could not find mounted volume in hdiutil output" >&2
    printf '%s\n' "$ATTACH_OUTPUT" >&2
    exit 1
fi

echo "▸ Arranging window (icons, arrow, background)…"
# Finder automation lays out the window; best-effort so a headless hiccup never
# fails the release (the DMG is still valid, just unstyled that once).
osascript <<APPLESCRIPT &
tell application "Finder"
    tell disk "$VOLUME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 120, 800, 520}
        set theOptions to the icon view options of container window
        set arrangement of theOptions to not arranged
        set icon size of theOptions to 128
        set text size of theOptions to 13
        set background picture of theOptions to file ".background:background.png"
        set position of item "$APP_NAME.app" of container window to {150, 200}
        set position of item "Applications" of container window to {450, 200}
        update without registering applications
        delay 1
        close
    end tell
end tell
APPLESCRIPT
STYLE_PID=$!
STYLE_STATUS=0
STYLE_TIMED_OUT=0
for _ in {1..25}; do
    if ! kill -0 "$STYLE_PID" 2>/dev/null; then
        wait "$STYLE_PID" || STYLE_STATUS=$?
        break
    fi
    sleep 1
done
if kill -0 "$STYLE_PID" 2>/dev/null; then
    STYLE_TIMED_OUT=1
    kill "$STYLE_PID" 2>/dev/null || true
    sleep 1
    kill -9 "$STYLE_PID" 2>/dev/null || true
    wait "$STYLE_PID" 2>/dev/null || true
fi
if (( STYLE_TIMED_OUT )); then
    echo "  (window styling timed out; continuing with a valid unstyled DMG)"
elif (( STYLE_STATUS != 0 )); then
    echo "  (window styling skipped)"
fi

sync
hdiutil detach "$MOUNT" -quiet \
    || hdiutil detach "$MOUNT" -force -quiet
MOUNT=""

echo "▸ Compressing…"
mkdir -p dist
rm -f "$OUT"
hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$OUT" -quiet
xattr -cr "$OUT" 2>/dev/null || true
if [[ -n "$DEVID" ]]; then
    echo "▸ Signing DMG with Developer ID: $DEVID"
    codesign --force --timestamp --sign "$DEVID" "$OUT"
    codesign --verify --strict "$OUT"
else
    echo "  community DMG left without ad-hoc container signature (prevents macOS Gatekeeper mount block)"
fi
(cd dist && shasum -a 256 "$(basename "$OUT")" > "$(basename "$OUT").sha256")

echo "✓ DMG ready: $OUT"
echo "✓ SHA-256 ready: ${OUT}.sha256"
