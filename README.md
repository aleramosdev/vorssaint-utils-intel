<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/readme/logo-dark.svg">
    <img src="docs/assets/readme/logo.svg" width="220" alt="Vorssaint Utils Intel logo">
  </picture>
</p>

<h1 align="center">Vorssaint Utils Intel (Universal 2 Edition)</h1>

<p align="center">
  One menu bar icon doing the job of a dozen paid Mac apps.<br>
  <strong>Native Universal 2 (Apple Silicon &amp; Intel x86_64)</strong> · Independent GPL-3.0 fork maintained by <a href="https://github.com/aleramosdev">@aleramosdev</a>.<br>
  Free, open source, local-first — with its own bundle ID (<code>dev.aleramos.vorssaint-utils-intel</code>), own signing identity, and zero uploads to upstream servers.
</p>

<p align="center">
  <a href="#independent-community-fork--trademark-compliance">About Vorssaint Utils Intel</a> ·
  <a href="#install">Install</a> ·
  <a href="#everything-it-does">Features</a> ·
  <a href="docs/PRIVACY.md">Privacy &amp; Network</a> ·
  <a href="CHANGELOG.md">Changelog</a> ·
  <a href="https://github.com/aleramosdev/vorssaint-utils-intel/releases">Releases</a>
</p>

<p align="center">
  <a href="https://github.com/aleramosdev/vorssaint-utils-intel/releases"><img src="https://img.shields.io/github/v/release/aleramosdev/vorssaint-utils-intel?label=release&color=4c8dff" alt="Latest release"></a>
  <a href="https://github.com/aleramosdev/vorssaint-utils-intel/releases"><img src="https://img.shields.io/github/downloads/aleramosdev/vorssaint-utils-intel/total?color=4c8dff" alt="Downloads"></a>
  <a href="https://github.com/aleramosdev/vorssaint-utils-intel/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/aleramosdev/vorssaint-utils-intel/ci.yml?branch=main&label=CI" alt="CI status"></a>
  <a href="#what-you-need"><img src="https://img.shields.io/badge/macOS-14%2B%20Universal%20(Apple%20Silicon%20%26%20Intel)-black" alt="macOS 14 and newer, Apple Silicon & Intel"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0--or--later-blue" alt="License GPL 3.0 or later"></a>
</p>

> [!NOTE]
> ### Independent Community Fork &amp; Trademark Compliance
> **Vorssaint Utils Intel** (`dev.aleramos.vorssaint-utils-intel`) is an independent, GPL-3.0-or-later community fork based on the open-source codebase of [vorssaint/vorssaint-utils](https://github.com/vorssaint/vorssaint-utils).
> It is **not affiliated with, endorsed by, or officially distributed by Vorssaint**. To fully respect upstream's [TRADEMARKS.md](TRADEMARKS.md) and coexist cleanly alongside the official app:
> - **Distinct identity & coexistence:** own app bundle (`Vorssaint Utils Intel`), own bundle identifier (`dev.aleramos.vorssaint-utils-intel`), own extensions (`VorssaintUtilsIntelWidgets.appex`, `VorssaintUtilsIntelFinderNewFile.appex`), own signing identity (`Vorssaint Utils Intel Signing`), and own update feed (`aleramosdev/vorssaint-utils-intel`).
> - **Zero upstream servers:** all references to `screenshots.vorssaint.com` have been removed. Temporary cloud link sharing is disabled by default (strictly local native macOS Share / Copy / Save unless you configure your own self-hosted HTTPS server), and **Send Feedback** opens a transparent pre-filled GitHub Issue on this repository instead of posting to any remote backend.
> - **Full transparent network list:** see [docs/PRIVACY.md](docs/PRIVACY.md) for every optional on-demand network request (GitHub release checks, Cloudflare SpeedTest when clicked, LRCLib lyrics when enabled, etc.).
>
> **Key Enhancements in Vorssaint Utils Intel (v4.0+):**
> - **Universal 2 Binaries &amp; Checksums:** `Vorssaint Utils Intel`, `VorssaintUtilsIntelWidgets.appex`, `VorssaintUtilsIntelFinderNewFile.appex`, `dev.aleramos.vorssaint-utils-intel.fan-control`, and `libVorssaintUtilsIntelNowPlaying.dylib` compiled natively for `arm64` + `x86_64`, distributed with `.dmg.sha256` checksums.
> - **Native macOS Desktop Widgets + Personalization:** Batteries (Mac, Magic accessories, AirPods/Beats L/R/Case, BLE peripherals, Gamepads, and optional iPhone/iPad USB &amp; Wi-Fi via user-installed `libimobiledevice`), System Monitor (CPU/RAM/Temp/Disk), and AI Usage (Today / 7d / 30d), with native right-click **Edit Widget…** (`AppIntentConfiguration`) and **Settings → Desktop Widgets**.
> - **Expanded AI Agents Hub:** Google Antigravity, Gemini CLI, Cline / Roo Code, Ollama &amp; LM Studio alongside Claude Code, Codex, OpenCode, GitHub Copilot, and Cursor — all read locally.
> - **Intel SMC Sensors, Fan Control &amp; Hardware Reliability:** Intel CPU Core/Die temperatures (`TC0C`–`TCFC`, `TC0D`–`TC3D`, `TC0P`), CPU Package &amp; System Power (`PCPC`, `PCPG`, `PCPT`, `PCPR`), Intel/AMD GPU sensors (`TCGC`, `TG*`), dynamic XPC signing, and Intel Lock Screen Dynamic Island fix.
> - **Intel MacPorts Support, Deep System Cleaner, App Trash Watcher &amp; Permission-Safe Installer:** Native MacPorts (`/opt/local/bin/port`) manager, developer cache deep cleaner, background app-uninstall leftover detector, and `Tools/install.sh --stable-signing` so macOS TCC grants persist across updates.
>
> Full copyright credit for the original upstream design and source code goes to the [vorssaint/vorssaint-utils](https://github.com/vorssaint/vorssaint-utils) authors under GPL-3.0-or-later.

<p align="center">
  <img src="docs/assets/readme/panel-mixer.png" width="196" alt="Volume mixer with per app sliders, one app boosted past 100 percent">
  <img src="docs/assets/readme/panel-system.png" width="196" alt="System tab with temperatures, usage graphs and memory pressure">
  <img src="docs/assets/readme/panel-controls.png" width="196" alt="Window controls with the app switcher and Dock features">
  <img src="docs/assets/readme/panel-utilities.png" width="196" alt="Utilities with cleaner, Homebrew, media tools and clipboard">
</p>

Per app volume, a real system monitor, a better app switcher, window snapping, Dock previews, clipboard history, text snippets, a file shelf, an uninstaller. The utilities Mac users usually buy one by one, together behind a single menu bar icon, with no account, no telemetry and no subscription.

## Install only what you use

Choose individual features or start with a preset. Uninstalled features stop loading and disappear from the interface; reinstalling restores their settings. Setup asks only for the permissions your choices need.

<p align="center">
  <img src="docs/assets/readme/features-hub.png" width="720" alt="The Features hub in Settings, installing and uninstalling whole features">
</p>

Reorder or hide panel sections, choose a compact layout, and export settings to another Mac or [keep them in your dotfiles](docs/TROUBLESHOOTING.md#keeping-settings-in-your-dotfiles). The app supports more than a dozen languages.

## Everything it does

### Sound

- **Volume mixer.** Set volume per app, boost quiet audio past 100%, and pin or reorder favorites. No audio driver required.
- **Per app output.** Play music through speakers while a call uses your headset.
- **Output switcher.** Switch audio outputs with a shortcut and lower the volume when headphones disconnect.
- **Microphone tools.** Choose a preferred input and adjust its level on supported devices. One shortcut turns on Mic Mute, which tries to engage every available mute switch and set each adjustable input volume to zero. The menu bar indicator shows when Mic Mute is on. A warning appears if a microphone’s controls cannot confirm mute. Siri and some apps may still hear you even when those controls report mute.
- **Music app blocker.** Prevent unwanted Music launches after detected playback-button presses. Requires Accessibility.

### Know what your Mac is doing

- **System monitor.** CPU, GPU, memory, temperatures, battery health and power use, with history graphs and a view of energy-hungry apps.
- **Fan Control (beta).** Set manual fan speeds or temperature curves and monitor live RPM.
- **Menu bar readouts.** Put your chosen readings, usage bars, battery time or fan speed directly in the menu bar.
- **Network.** See live traffic, session totals and your local IP address, or run a speed test.
- **Alerts.** Get notified about sustained CPU load, high temperatures, memory pressure, low disk space or low battery.

### Windows and the Dock

- **App switcher.** Switch between apps and windows with live previews, search and display filters. A simpler mode works without screen capture.
- **Window layout.** Snap windows into layouts, move them between displays and restore earlier positions using shortcuts, screen edges or modifier-drag gestures.
- **Dock Preview.** Hover over Dock icons to preview windows across desktops. Switch, close, move or snap them from the preview.
- **Dock clicks.** Click an active app's Dock icon to minimize, hide or cycle through its windows.
- **Maximize windows.** Use the green button to fill the screen without creating another Space.
- **Fixed Space order.** Keep Spaces in the order you set instead of rearranging them by recent use. Turning it off restores your previous setting.
- **Quit on close.** Quit selected apps when their last window closes.
- **Quit and close protection.** Prevent accidental ⌘Q or ⌘W with a hold, double press or extra modifier, per app.

<p align="center">
  <img src="docs/assets/readme/quit-protection-hold.png" width="300" alt="The hold-to-confirm prompt showing progress below the Command-Q quit shortcut hint">
</p>

<p align="center">
  <img src="docs/assets/readme/window-switcher.gif" width="540" alt="The window switcher showing live thumbnails of open windows">
</p>

### Keyboard and mouse

- **Text snippets.** Expand short triggers into text with clipboard, date and time variables, or insert snippets from a searchable menu.
- **Smooth scrolling.** Give your mouse wheel a fluid glide with adjustable speed and response.
- **Pointer acceleration.** Disable mouse acceleration and restore your previous setting when turned off.
- **Linear scrolling.** Make every mouse wheel notch scroll the same number of lines, however fast the wheel spins.
- **Focus follows mouse.** Bring the window under the pointer forward after an adjustable pause.
- **Scroll direction.** Invert vertical and horizontal mouse scrolling independently of the trackpad.
- **Scroll sideways while holding a key.** Turn vertical wheel movement into horizontal scrolling while holding a chosen key.
- **Side buttons.** Use mouse Back and Forward buttons in Finder, browsers and compatible apps.
- **Mouse button shortcuts.** Assign keys to extra buttons and side wheels, or use button-drag gestures for Spaces and Mission Control.
- **Middle click.** Turn a three-finger trackpad press into a middle click.
- **Apps to leave alone.** Exclude chosen apps from mouse enhancements.
- **Extra click filter.** Ignore accidental rapid clicks from worn mouse buttons without delaying normal clicks.
- **Key debounce.** Filter repeated letters caused by a worn keyboard.
- **Super key.** Use Caps Lock or a right-side modifier as a shortcut combination, with a separate tap action and app exclusions.
- **Keyboard shortcuts.** Manage feature shortcuts in one place, including optional takeover of supported macOS shortcuts while a feature is active.

### Clipboard, files and links

- **Clipboard history.** Search local text, image and file history, pin favorites, preview entries and paste with shortcuts.
- **Auto clear clipboard.** Clear the system clipboard after a delay, sleep or lock, while keeping saved history.
- **Paste as plain text.** Paste without formatting while preserving the original clipboard content.
- **Shelf.** Park files, text and links near your cursor while dragging, then drop or share them later.
- **Finder shortcuts.** Move files with ⌘X and ⌘V, rename with F2, or paste copied images as PNG files.
- **Clean URL.** Remove tracking parameters from links, manually or automatically.
- **Disk image installer.** Install an app from a mounted disk image and eject it, with optional download cleanup. Place an empty `.vorssaint-no-install` file in a build folder to skip prompts for images in that folder and its subfolders. Removing the file restores prompts. Hidden mounts and images in system temporary folders are always skipped. Other visible mounts can prompt, including scripted mounts in unmarked folders. For an untagged image outside Downloads, moving it to Trash requires selecting that option for the current install.

### Everyday tools

- **Dynamic Island.** Keep music, notifications, calendars, timers, downloads and everyday controls around the camera cutout, or a simulated one on other Macs. Customize sections and shortcuts, with optional lyrics, a live equalizer, camera preview and file tools.
- **AI agents.** Follow Claude, Codex, OpenCode, GitHub Copilot and Cursor in the Dynamic Island: plan limits and when they reset where available, tokens, API value, models, projects and live work, with a notice when a long task finishes. Codex's banked resets can be used from there too, and each extra Codex account (`CODEX_HOME`) can have a limits card of its own. Copilot uses local CLI/app session logs; its token totals update when shutdown metrics arrive, and aggregate API-value estimates use base rates. Cursor follows local agent transcripts under `~/.cursor/projects/*/agent-transcripts/` for live work and finish notices. Replies that include token counts, a message ID and a timestamp also contribute to usage history. Cursor plan credits are not read from the network.
- **Command Bar.** Search apps, windows, files, clipboard history, snippets and app menu commands from one field. Calculate, convert units, find emoji or run saved scripts.
- **Quick panel.** Open a floating palette of favorite tools with ⌃⌘V.
- **Quick toggles.** Switch appearance, hide desktop icons, eject disks, empty the Trash, lock the screen and more.
- **Quit apps.** See every open app in one list and quit them one by one, all at once or all but the one in front.
- **Radial menu.** Open a customizable wheel of apps, files, shortcuts and tools around the pointer, with profiles and submenus.
- **Scratchpad.** Keep autosaved notes in tabs, with Markdown preview and export, in a floating window or Dynamic Island.
- **Cleaning Mode.** Lock keyboard input while cleaning, with a black screen or a small visible indicator.

### Capture and create

- **Screen capture.** Switch between screenshots, recording, text recognition, QR scanning and color picking in one selector with a pixel magnifier.
- **Screenshot.** Capture an area, window, screen or scrolling page. Annotate, crop, redact, add backgrounds and watermarks, pin captures, send them through the Share menu or share an expiring link.
- **Screen recording.** Record with separate system-audio and microphone tracks. Trim, cut, add automatic zooms, blur private details and export video or GIFs, or share an expiring link.
- **Camera preview.** Check your camera in a floating mirror or Dynamic Island before a call.
- **Copy text from screen.** Recognize text offline from any screen area. A separate shortcut copies the contents of a QR code. If the code contains a web link, you can open it from the confirmation.
- **Color picker.** Copy a screen color as HEX, RGB, HSL or SwiftUI code.
- **Media tools.** Compress and edit videos, batch-convert images, add watermarks, make GIFs and extract text, all locally.

### App management

- **App updates.** Check store apps, package-managed apps and supported developer feeds in one list. Install managed updates together or open an app's own updater.
- **Cleaner.** Remove caches, logs and app leftovers, manually or on a schedule.
- **Messaging downloads.** Review, organize or move messaging downloads to the Trash using retention rules.
- **Uninstaller.** Remove apps and review their related caches, preferences and helpers before moving them to the Trash.
- **Homebrew manager.** Search, install and remove formulae and casks without opening a terminal.
- **Port manager.** Find processes listening on network ports and stop them with Kill Process when installed.

### Energy and display

- **Keep awake.** Keep your Mac working on a timer, with the lid closed, or while selected apps, power or external displays are present.
- **Displays.** Control individual displays and brightness, with hardware control where supported, half or quarter steps for the brightness keys, optional extra dimming below a monitor's minimum, software dimming as a fallback, and the volume and mute of a monitor's built-in speakers. Give external monitors with distinct serial numbers a custom name in Energy settings to tell their sliders apart.
- **Extra brightness.** Use a MacBook Pro XDR display's HDR headroom to go beyond its normal maximum brightness.
- **Bluetooth on sleep.** Disconnect Bluetooth during sleep and restore it on wake only if Vorssaint turned it off.

## Install

### Recommended: One-line CLI installer with stable local signing (preserves macOS permissions & Fan Control across updates)

```sh
curl -fsSL https://raw.githubusercontent.com/aleramosdev/vorssaint-utils-intel/main/Tools/install.sh | zsh -s -- --stable-signing
```

### Manual DMG install

Grab the Universal DMG from the [Releases Page](https://github.com/aleramosdev/vorssaint-utils-intel/releases):

1. Download `VorssaintUtilsIntel-<version>.dmg` (and optionally verify with `shasum -a 256 -c VorssaintUtilsIntel-<version>.dmg.sha256`).
2. Open the disk image and drag **Vorssaint Utils Intel** into your **Applications** folder.
3. Launch Vorssaint Utils Intel. If macOS Gatekeeper displays *"Apple could not verify Vorssaint Utils Intel"* (community builds without a paid Apple Developer ID are not Apple-notarized), open **System Settings → Privacy & Security → Open Anyway**, or clear the download quarantine attribute with:
   ```sh
   xattr -dr com.apple.quarantine /Applications/Vorssaint Utils Intel.app
   ```
4. All future updates are checked and installed automatically directly through this repository's releases.

> [!TIP]
> **For maintainers with an Apple Developer Program account:** configure the GitHub Actions secrets `SIGNING_CERT_P12`, `SIGNING_CERT_PASSWORD`, `NOTARY_API_KEY_P8`, `NOTARY_KEY_ID`, and `NOTARY_ISSUER_ID` to automatically sign and Apple-notarize every Universal 2 release DMG.

## What you need

- A Mac with **Apple Silicon (`arm64`)** or **Intel (`x86_64`)**
- macOS 14 Sonoma, macOS 15 Sequoia, or macOS 26 Tahoe / newer

### Build it yourself

```sh
git clone https://github.com/aleramosdev/vorssaint-utils-intel.git
cd vorssaint-utils-intel
./build.sh                  # builds Universal 2 (Apple Silicon & Intel)
./build.sh --dev --install  # or build, install and launch developer variant
```

Xcode Command Line Tools are the only requirement. The [contributing guide](CONTRIBUTING.md) covers the layout and conventions. Official builds come only from the maintainer: the GPL covers the source, while the Vorssaint name, icon and look are covered by [TRADEMARKS.md](TRADEMARKS.md), so forks need their own identity.

## When something misbehaves

See [troubleshooting](docs/TROUBLESHOOTING.md) for launch problems, permissions and missing previews, or [support](SUPPORT.md) for help.

## Documentation

- [Privacy](docs/PRIVACY.md), what does and does not leave your Mac
- [Permissions](docs/PERMISSIONS.md), every macOS permission in plain words
- [Troubleshooting](docs/TROUBLESHOOTING.md), the common fixes
- [Contributing](CONTRIBUTING.md), build, layout and conventions
- [Support](SUPPORT.md), where to get help
- [Security](SECURITY.md), how to report a vulnerability

## Community

Vorssaint went from first commit to the front of GitHub trending in three days, top of the Swift charts, and issues and pull requests have shaped every release since. Bug reports, feature ideas and translations are all welcome, starting from the [contributing guide](CONTRIBUTING.md).

Vorssaint is free and open source. If the app has been useful to you and you’d like to support my work, you can [buy me a coffee](https://buymeacoffee.com/vorssaint). Contributions are entirely optional. Everyone gets the same features and updates, and contributing doesn’t come with perks or priority support.

## Acknowledgements

- App icon designed by [@divisionseven](https://github.com/divisionseven)

## License & Attribution

[GPL 3.0 or later](LICENSE). Original upstream source code © 2026 [Vorssaint](https://github.com/vorssaint/vorssaint-utils); Universal 2 & Vorssaint Utils Intel fork additions © 2026 [@aleramosdev](https://github.com/aleramosdev) and contributors. Vorssaint Utils Intel uses its own name, icon, bundle identifier (`dev.aleramos.vorssaint-utils-intel`), signing identity, and update feed in full compliance with upstream's [TRADEMARKS.md](TRADEMARKS.md).

<p align="center">
  <sub>Vorssaint Utils Intel Universal Edition maintained by <a href="https://github.com/aleramosdev">@aleramosdev</a> · Based on <a href="https://github.com/vorssaint/vorssaint-utils">vorssaint/vorssaint-utils</a> (GPL-3.0)</sub>
</p>
