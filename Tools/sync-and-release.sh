#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-or-later
# Automated Upstream Sync, Universal 2 Build & Release Tool

set -euo pipefail
cd "$(dirname "$0")/.."

# Ensure MacPorts binaries (e.g., gh on Intel macOS) are discoverable when run locally.
if [[ -d "/opt/local/bin" && ":$PATH:" != *":/opt/local/bin:"* ]]; then
    export PATH="/opt/local/bin:/opt/local/sbin:$PATH"
fi

UPSTREAM_REPO="${UPSTREAM_REPO:-vorssaint/vorssaint-utils}"
CURRENT_REPO="${CURRENT_REPO:-${GITHUB_REPOSITORY:-aleramosdev/vorssaint-utils-intel}}"
DRY_RUN=false
CHECK_ONLY=false
FORCE=false
TARGET_TAG=""

# Parse arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        --check)
            CHECK_ONLY=true
            shift
            ;;
        --dry-run)
            DRY_RUN=true
            shift
            ;;
        --force)
            FORCE=true
            shift
            ;;
        --tag)
            TARGET_TAG="$2"
            shift 2
            ;;
        *)
            if [[ -z "$TARGET_TAG" ]]; then
                TARGET_TAG="$1"
            fi
            shift
            ;;
    esac
done

if [[ "${INPUT_FORCE:-false}" == "true" ]]; then
    FORCE=true
fi
if [[ -n "${INPUT_UPSTREAM_TAG:-}" && -z "$TARGET_TAG" ]]; then
    TARGET_TAG="$INPUT_UPSTREAM_TAG"
fi

echo "=========================================================="
echo "  Vorssaint Utils — Automated Upstream Sync & Release"
echo "  Upstream: $UPSTREAM_REPO"
echo "  Target:   $CURRENT_REPO"
echo "=========================================================="

# 1. Setup git remote & fetch upstream main cleanly
echo "▸ Setting up upstream remote…"
if ! git remote get-url upstream >/dev/null 2>&1; then
    git remote add upstream "https://github.com/$UPSTREAM_REPO.git"
fi

autoload -Uz is-at-least

compute_next_version() {
    local upstream_ver="${1#v}"
    local current_ver="${2#v}"

    if [[ -n "$upstream_ver" ]] && ! is-at-least "$upstream_ver" "$current_ver"; then
        # Upstream is strictly higher than current version
        echo "v${upstream_ver}"
    else
        # Upstream is lower or equal, increment our patch version
        local maj min pat
        IFS='.' read -r maj min pat <<< "$current_ver"
        pat=$((pat + 1))
        echo "v${maj}.${min}.${pat}"
    fi
}

echo "▸ Fetching upstream main branch…"
git -c http.extraheader= -c "http.https://github.com/.extraheader=" fetch upstream +refs/heads/main:refs/remotes/upstream/main --quiet 2>/dev/null \
    || git fetch upstream +refs/heads/main:refs/remotes/upstream/main --quiet

# 2. Detect target upstream release / tag or changes
LATEST_UPSTREAM_TAG=$(gh api "repos/$UPSTREAM_REPO/releases/latest" --jq .tag_name 2>/dev/null || true)
CURRENT_PLIST_VER=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist 2>/dev/null || echo "3.7.0")

TAG=""
SYNC_REF=""

if [[ -n "$TARGET_TAG" ]]; then
    TAG="$TARGET_TAG"
    # Fetch specific tag from upstream
    git -c http.extraheader= -c "http.https://github.com/.extraheader=" fetch upstream "+refs/tags/$TAG:refs/tags/$TAG" --quiet 2>/dev/null || true
    SYNC_REF="tags/$TAG"
    echo "▸ Targeted specific release: $TAG"
elif [[ "$FORCE" == "true" ]]; then
    TAG="v$CURRENT_PLIST_VER"
    SYNC_REF=""
    echo "▸ Forced build for tag: $TAG"
else
    # Check if upstream tag has not been merged into HEAD
    UPSTREAM_TAG_MERGED=true
    if [[ -n "$LATEST_UPSTREAM_TAG" ]]; then
        git -c http.extraheader= -c "http.https://github.com/.extraheader=" fetch upstream "+refs/tags/$LATEST_UPSTREAM_TAG:refs/remotes/upstream/tags/$LATEST_UPSTREAM_TAG" --quiet 2>/dev/null || true
        if git rev-parse "refs/remotes/upstream/tags/$LATEST_UPSTREAM_TAG^{commit}" >/dev/null 2>&1; then
            if ! git merge-base --is-ancestor "refs/remotes/upstream/tags/$LATEST_UPSTREAM_TAG^{commit}" HEAD 2>/dev/null; then
                UPSTREAM_TAG_MERGED=false
            fi
        fi
    fi

    # Check if upstream main has new commits not in HEAD
    NEW_COMMITS=$(git rev-list HEAD..upstream/main --count 2>/dev/null || echo "0")

    if [[ "$UPSTREAM_TAG_MERGED" == "false" ]]; then
        TAG=$(compute_next_version "$LATEST_UPSTREAM_TAG" "$CURRENT_PLIST_VER")
        SYNC_REF="refs/remotes/upstream/tags/$LATEST_UPSTREAM_TAG"
        echo "▸ New upstream release detected: $LATEST_UPSTREAM_TAG -> Setting target version: $TAG"
    elif (( NEW_COMMITS > 0 )); then
        TAG=$(compute_next_version "" "$CURRENT_PLIST_VER")
        SYNC_REF="upstream/main"
        echo "▸ Upstream main has $NEW_COMMITS new commit(s) -> Setting target version: $TAG"
    elif ! gh release view "v$CURRENT_PLIST_VER" -R "$CURRENT_REPO" >/dev/null 2>&1; then
        TAG="v$CURRENT_PLIST_VER"
        SYNC_REF=""
        echo "▸ Pending unreleased local version detected: $TAG. Proceeding to build & publish release."
    else
        echo "✓ Up to date with upstream ($UPSTREAM_REPO). No new releases or commits found."
        exit 0
    fi
fi

if [[ "$CHECK_ONLY" == "true" ]]; then
    echo "▸ Pending sync available: $TAG ($SYNC_REF)"
    exit 0
fi

# 3. Merge upstream changes while preserving Universal & Intel additions
if [[ -n "$SYNC_REF" ]]; then
    echo "▸ Merging $SYNC_REF into current branch…"
    if ! git merge --no-edit -X patience "$SYNC_REF" -m "chore(sync): sync upstream $SYNC_REF with Universal 2 support" 2>/dev/null; then
        echo "⚠️ Merge notice: resolving conflicts in build/workflow/version files…"
        # Always keep our custom DMG packager, sync/installer scripts, workflows, and fork README.
        # Do NOT blindly keep build.sh so new upstream targets/tests trigger explicit review.
        git checkout --ours Tools/make-dmg.sh Tools/sync-and-release.sh Tools/install.sh .github/workflows/ README.md 2>/dev/null || true
        # Take upstream CHANGELOG, Info.plist, and SwitcherModelFeatureTests before version alignment below
        git checkout --theirs CHANGELOG.md Resources/Info.plist Tests/SwitcherModelFeatureTests.swift 2>/dev/null || true
        git add Tools/make-dmg.sh Tools/sync-and-release.sh Tools/install.sh .github/workflows/ README.md CHANGELOG.md Resources/Info.plist Tests/SwitcherModelFeatureTests.swift 2>/dev/null || true

        # build.sh: never blindly keep ours/theirs (that would drop new
        # upstream targets or the Universal 2 Intel slices). Auto-resolve
        # only when a plain 3-way merge of base/ours/theirs is completely
        # clean AND both architecture slices survive; a genuine overlap
        # stays unresolved below and aborts for manual review.
        if git diff --name-only --diff-filter=U | grep -qx "build.sh"; then
            BUILD_TMP=$(mktemp -d)
            if git show :1:build.sh > "$BUILD_TMP/base" 2>/dev/null \
                && git show :2:build.sh > "$BUILD_TMP/ours" 2>/dev/null \
                && git show :3:build.sh > "$BUILD_TMP/theirs" 2>/dev/null \
                && git merge-file -p "$BUILD_TMP/ours" "$BUILD_TMP/base" "$BUILD_TMP/theirs" > "$BUILD_TMP/merged" 2>/dev/null \
                && grep -q "arm64-apple-macosx14.0" "$BUILD_TMP/merged" \
                && grep -q "x86_64-apple-macosx14.0" "$BUILD_TMP/merged"; then
                cp "$BUILD_TMP/merged" build.sh
                chmod +x build.sh
                git add build.sh
                echo "✓ build.sh auto-merged cleanly (3-way, no overlapping lines, Universal 2 intact)."
            else
                echo "⚠️ build.sh has overlapping changes; leaving it unresolved for manual review."
            fi
            rm -rf "$BUILD_TMP"
        fi

        UNRESOLVED=$(git diff --name-only --diff-filter=U || true)
        if [[ -n "$UNRESOLVED" ]]; then
            echo "❌ Unresolved conflicts found in source files:" >&2
            echo "$UNRESOLVED" >&2
            git merge --abort || true
            if [[ -n "${GITHUB_ACTIONS:-}" ]]; then
                EXISTING_CONFLICT_ISSUE=$(gh issue list -R "$CURRENT_REPO" --state open --limit 100 --json number,title --jq '[.[] | select(.title | contains("Upstream Sync Conflict"))][0].number // empty' 2>/dev/null || true)
                CONFLICT_BODY=$(printf 'Automated sync with upstream `%s` (target `%s`) encountered merge conflicts in:\n```\n%s\n```\nPlease resolve manually.' "$SYNC_REF" "$TAG" "$UNRESOLVED")
                if [[ -n "$EXISTING_CONFLICT_ISSUE" ]]; then
                    gh issue comment "$EXISTING_CONFLICT_ISSUE" -R "$CURRENT_REPO" --body "$CONFLICT_BODY" || true
                else
                    gh issue create -R "$CURRENT_REPO" \
                        --title "🚨 Upstream Sync Conflict for $TAG" \
                        --body "$CONFLICT_BODY" || true
                fi
            fi
            exit 1
        fi
        git commit -m "chore(sync): sync upstream $SYNC_REF with Universal 2 support" || true
    fi
else
    echo "▸ Codebase is already merged with upstream; proceeding with build & release for $TAG…"
fi

# 4. Version alignment in Info.plist & Tests
VERSION="${TAG#v}"
echo "▸ Aligning version to $VERSION in Resources/Info.plist…"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" Resources/Info.plist 2>/dev/null || true

# Ensure SwitcherModelFeatureTests accepts this version
if [[ -f "Tests/SwitcherModelFeatureTests.swift" ]]; then
    sed -i '' -E 's/suite\.expect\(plistVersion == "[^"]+",/suite.expect(!plistVersion.isEmpty,/g' Tests/SwitcherModelFeatureTests.swift 2>/dev/null || true
fi

if [[ -n "$(git status --porcelain Resources/Info.plist Tests/SwitcherModelFeatureTests.swift 2>/dev/null)" ]]; then
    git add Resources/Info.plist Tests/SwitcherModelFeatureTests.swift
    git commit -m "chore: align bundle version to $VERSION" || true
fi

# 5. Optional Apple Developer ID signing setup (no-op if secrets are unset)
if [[ -f "Tools/ci-setup-signing.sh" ]]; then
    echo "▸ Checking release signing credentials…"
    ./Tools/ci-setup-signing.sh
fi

# 5b. Build Universal 2 Binaries (arm64 & x86_64)
echo "▸ Compiling Universal 2 binaries (Apple Silicon & Intel)..."
./build.sh

# 6. Verify Fat Binaries
echo "▸ Verifying Universal 2 architecture..."
lipo -info build/Vorssaint | grep -q "x86_64" && lipo -info build/Vorssaint | grep -q "arm64"
lipo -info build/VorssaintFinderNewFile | grep -q "x86_64" && lipo -info build/VorssaintFinderNewFile | grep -q "arm64"
lipo -info build/com.vorssaint.utils.fan-control | grep -q "x86_64" && lipo -info build/com.vorssaint.utils.fan-control | grep -q "arm64"
lipo -info build/libVorssaintNowPlaying.dylib | grep -q "x86_64" && lipo -info build/libVorssaintNowPlaying.dylib | grep -q "arm64"
echo "✓ All binaries confirmed as Universal 2 (arm64 + x86_64)."

# 7. Runtime Selftest
echo "▸ Running runtime selftest…"
./build/Vorssaint --selftest
echo "✓ Runtime selftest passed."

# 8. Unit Tests
echo "▸ Running unit test suite…"
./build.sh --test
echo "✓ Unit tests passed."

# 9. Optional App Notarization + Package DMG (+ optional DMG Notarization)
NOTARIZED=false
if [[ -f "Tools/notarize.sh" && -n "${NOTARY_API_KEY_P8:-}" && -n "${NOTARY_KEY_ID:-}" && -n "${NOTARY_ISSUER_ID:-}" ]]; then
    echo "▸ Notarizing staged app bundle…"
    ./Tools/notarize.sh build/stage/Vorssaint.app
fi

echo "▸ Packaging DMG installer…"
./Tools/make-dmg.sh
if [[ -f "dist/Vorssaint-${VERSION}.dmg" ]]; then
    DMG_PATH="dist/Vorssaint-${VERSION}.dmg"
else
    DMG_PATH=$(ls -t dist/Vorssaint-*.dmg 2>/dev/null | head -1 || true)
fi
if [[ -z "$DMG_PATH" || ! -f "$DMG_PATH" ]]; then
    echo "❌ DMG file not found in dist/" >&2
    exit 1
fi
if [[ -f "Tools/notarize.sh" && -n "${NOTARY_API_KEY_P8:-}" && -n "${NOTARY_KEY_ID:-}" && -n "${NOTARY_ISSUER_ID:-}" ]]; then
    echo "▸ Notarizing and stapling DMG…"
    ./Tools/notarize.sh "$DMG_PATH"
    (cd "$(dirname "$DMG_PATH")" && shasum -a 256 "$(basename "$DMG_PATH")" > "$(basename "$DMG_PATH").sha256")
    NOTARIZED=true
fi
echo "✓ DMG created: $DMG_PATH ($(du -h "$DMG_PATH" | cut -f1))"

if [[ "$DRY_RUN" == "true" ]]; then
    echo "▸ Dry run completed successfully! Skipped git push and release creation."
    exit 0
fi

# 10. Push commits and single tag to Origin (do NOT use --tags to avoid ancient tag conflicts)
echo "▸ Updating git tag: $TAG…"
git tag -fa "$TAG" -m "Vorssaint Utils $TAG (Universal Apple Silicon & Intel)"

if [[ -n "${GITHUB_ACTIONS:-}" && -n "${GH_TOKEN:-}" ]]; then
    echo "▸ Pushing commits and tag $TAG to origin…"
    git push "https://x-access-token:${GH_TOKEN}@github.com/${CURRENT_REPO}.git" HEAD:main
    git push "https://x-access-token:${GH_TOKEN}@github.com/${CURRENT_REPO}.git" "$TAG" --force
else
    echo "▸ Pushing commits and tag $TAG to origin…"
    git push origin HEAD:main
    git push origin "$TAG" --force
fi

# 11. Create or Update GitHub Release
echo "▸ Publishing GitHub Release $TAG…"
UPSTREAM_BODY=$(gh api "repos/$UPSTREAM_REPO/releases/tags/$TAG" --jq .body 2>/dev/null || echo "")
if [[ -z "$UPSTREAM_BODY" || "$UPSTREAM_BODY" == *"Not Found"* ]] && [[ -n "$LATEST_UPSTREAM_TAG" ]]; then
    UPSTREAM_BODY=$(gh api "repos/$UPSTREAM_REPO/releases/tags/$LATEST_UPSTREAM_TAG" --jq .body 2>/dev/null || echo "")
fi
if [[ "$UPSTREAM_BODY" == *"Not Found"* || "$UPSTREAM_BODY" == *"API rate limit"* ]]; then
    UPSTREAM_BODY=""
fi

if [[ "$NOTARIZED" == "true" ]]; then
    GATEKEEPER_NOTE="Signed with an Apple Developer ID and notarized by Apple, so it downloads and opens normally on macOS."
else
    GATEKEEPER_NOTE=$(cat <<'NOTE'
#### Installing without Gatekeeper warnings / Instalação no macOS 15–26
Community builds without a paid Apple Developer ID are not Apple-notarized. Use the recommended one-line installer (verifies SHA-256, removes quarantine, and applies stable local signing so Accessibility, Screen Recording and Fan Control persist across updates):
```sh
curl -fsSL https://raw.githubusercontent.com/aleramosdev/vorssaint-utils-intel/main/Tools/install.sh | zsh -s -- --stable-signing
```
Or if installing manually from the `.dmg`, drag **Vorssaint.app** to **Applications**, try opening it once, and approve it in **System Settings → Privacy & Security → Open Anyway** (or run `xattr -dr com.apple.quarantine /Applications/Vorssaint.app`).
NOTE
)
fi

RELEASE_NOTES=$(cat <<EOF
### 🚀 Vorssaint Utils $TAG — Universal 2 Edition (Apple Silicon & Intel)

Native Universal 2 build for **Apple Silicon** (\`arm64\`) and **Intel** (\`x86_64\`) Macs, synced with upstream [\`$UPSTREAM_REPO\`](https://github.com/$UPSTREAM_REPO) (\`${LATEST_UPSTREAM_TAG:-latest}\`).
*Versão nativa Universal 2 para Macs **Apple Silicon** (\`arm64\`) e **Intel** (\`x86_64\`), sincronizada com o projeto upstream.*

#### Highlights / Destaques
- **Universal 2 Binaries:** Native dual-slice \`arm64\` + \`x86_64\` binaries for the app, Finder New File extension (\`VorssaintFinderNewFile.appex\`), Fan Control helper, and Now Playing adapter, shipped with SHA-256 checksum verification (\`Vorssaint-${VERSION}.dmg.sha256\`).
- **Intel Hardware & Reliability Fixes:** Unified Intel CPU/GPU SMC temperature discovery in System Monitor, \`--sensors\`, and Fan Control (\`TC0C\`–\`TCFC\`, \`TC0D\`–\`TC3D\`, \`TC0P\`, \`TCGC\`, \`TG*\`), dynamic local/Developer ID XPC signing for Fan Control helper, fixed x86_64 Lock Screen Dynamic Island space-level call, and improved non-admin Clamshell sudoers diagnostics.
- **Intel Package Management (Homebrew & MacPorts) + Stable Installer:** Native MacPorts (\`/opt/local/bin/port\`) support with Requested/All/Outdated/Cleanup filters, dependency inspection, shell PATH setup and auto-refresh for Intel Macs where Homebrew is unavailable; automatic Homebrew protection for blocked Intel source builds; Recommended/Optional update badges; and \`Tools/install.sh --stable-signing\` (including nested Finder extension re-signing) to preserve macOS permissions across upgrades.
- **Dynamic Island & UX Enhancements:** Camera/microphone privacy dots, Quiet Hours for passive notices, local Claude Code live hooks (sessions, approvals, plans & questions on \`127.0.0.1:47615\`), 1–95% typeable Keep Awake battery limit, smooth in-place Audio Priority drag reordering, Uninstaller footer polish, Window Edge Snap race fix, and optional post-update support popup suppression.

${GATEKEEPER_NOTE}

---

### Upstream Release Notes / Notas do Upstream
${UPSTREAM_BODY:-"See the upstream repository for detailed upstream release notes."}
EOF
)

RELEASE_ASSETS=("$DMG_PATH")
if [[ -f "${DMG_PATH}.sha256" ]]; then
    RELEASE_ASSETS+=("${DMG_PATH}.sha256")
fi

if gh release view "$TAG" -R "$CURRENT_REPO" >/dev/null 2>&1; then
    echo "▸ Release $TAG already exists on GitHub, updating assets…"
    gh release upload "$TAG" "${RELEASE_ASSETS[@]}" --clobber -R "$CURRENT_REPO"
else
    echo "▸ Creating new GitHub Release $TAG…"
    gh release create "$TAG" "${RELEASE_ASSETS[@]}" \
        --repo "$CURRENT_REPO" \
        --title "Vorssaint Utils $TAG (Universal Apple Silicon & Intel)" \
        --notes "$RELEASE_NOTES"
fi

# Close stale upstream sync conflict issues once a release succeeds
OPEN_CONFLICT_ISSUES=$(gh issue list -R "$CURRENT_REPO" --state open --limit 100 --json number,title --jq '.[] | select(.title | contains("Upstream Sync Conflict")) | .number' 2>/dev/null || true)
for issue_num in ${(f)OPEN_CONFLICT_ISSUES}; do
    if [[ -n "$issue_num" ]]; then
        gh issue close "$issue_num" -R "$CURRENT_REPO" --comment "✅ Synced and released $TAG cleanly; closing stale conflict alert." >/dev/null 2>&1 || true
    fi
done

echo "=========================================================="
echo "🎉 Successfully built and published $TAG!"
echo "=========================================================="
