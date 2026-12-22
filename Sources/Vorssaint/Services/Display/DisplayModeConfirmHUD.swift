// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import CoreGraphics
import SwiftUI

/// Floating native macOS safety confirmation HUD centered on the exact display
/// whose resolution or HiDPI mode was just changed. Stays visible across all
/// Spaces and fullscreen apps, counts down 15 seconds, and accepts `Esc` to
/// revert immediately or `Return` to keep.
enum DisplayModeConfirmHUD {
    private static var panel: NSPanel?
    private static var host: NSHostingController<DisplayModeConfirmHUDView>?
    private static var localKeyMonitor: Any?
    private static var globalKeyMonitor: Any?

    static func show(_ pending: DisplayStudioService.PendingModeConfirmation,
                     onKeep: @escaping () -> Void,
                     onRevert: @escaping () -> Void) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async {
                show(pending, onKeep: onKeep, onRevert: onRevert)
            }
            return
        }

        let panel = ensurePanel()
        let content = DisplayModeConfirmHUDView(
            pending: pending,
            onKeep: onKeep,
            onRevert: onRevert
        )
        if let existingHost = host {
            existingHost.rootView = content
        } else {
            let hosting = NSHostingController(rootView: content)
            host = hosting
            panel.contentViewController = hosting
        }

        host?.view.layoutSubtreeIfNeeded()
        let size = host?.view.fittingSize ?? NSSize(width: 370, height: 158)
        let screen = targetScreen(for: pending.displayID) ?? NSScreen.main ?? NSScreen.screens.first
        if let frame = screen?.visibleFrame {
            let origin = NSPoint(
                x: frame.midX - size.width / 2,
                y: frame.midY - size.height / 2
            )
            panel.setFrame(NSRect(origin: origin, size: size), display: true)
        }

        installKeyMonitors(onKeep: onKeep, onRevert: onRevert)

        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                panel.animator().alphaValue = 1
            }
        } else {
            panel.orderFrontRegardless()
        }
    }

    static func dismiss() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { dismiss() }
            return
        }
        removeKeyMonitors()
        guard let panel else { return }
        panel.orderOut(nil)
        Self.panel = nil
        Self.host = nil
    }

    private static func targetScreen(for displayID: CGDirectDisplayID) -> NSScreen? {
        let primaryID = CGDisplayPrimaryDisplay(displayID)
        let mirroredID = CGDisplayMirrorsDisplay(displayID)
        return NSScreen.screens.first { screen in
            guard let num = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value else {
                return false
            }
            return num == displayID || num == primaryID || num == mirroredID
        }
    }

    private static func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = OverlayPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [
            .canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications,
            .transient, .ignoresCycle,
        ]
        self.panel = panel
        return panel
    }

    private static func installKeyMonitors(onKeep: @escaping () -> Void,
                                           onRevert: @escaping () -> Void) {
        removeKeyMonitors()
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                onRevert()
                return nil
            }
            if event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter) {
                onKeep()
                return nil
            }
            return event
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                DispatchQueue.main.async { onRevert() }
            }
        }
    }

    private static func removeKeyMonitors() {
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
        if let globalKeyMonitor {
            NSEvent.removeMonitor(globalKeyMonitor)
            self.globalKeyMonitor = nil
        }
    }
}

private struct DisplayModeConfirmHUDView: View {
    let pending: DisplayStudioService.PendingModeConfirmation
    let onKeep: () -> Void
    let onRevert: () -> Void

    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let strings = FeatureStrings.displayStudio(l10n.language)
        let fraction = min(1.0, max(0.0, Double(pending.secondsRemaining) / 15.0))

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.cyan.opacity(0.18))
                        .frame(width: 38, height: 38)
                    Image(systemName: "display")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.cyan)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(pending.appliedMode.resolutionLabel)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        if pending.appliedMode.isHiDPI {
                            Text("HiDPI")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.cyan.opacity(0.2)))
                                .foregroundStyle(.cyan)
                        }
                        Text(pending.appliedMode.refreshLabel)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    Text(String(
                        format: strings.confirmModeBannerFormat,
                        pending.appliedMode.resolutionLabel,
                        pending.displayName,
                        pending.secondsRemaining
                    ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.12))
                    Capsule()
                        .fill(pending.secondsRemaining <= 5 ? Color.orange : Color.accentColor)
                        .frame(width: max(4, geo.size.width * CGFloat(fraction)))
                        .animation(.linear(duration: 0.9), value: pending.secondsRemaining)
                }
            }
            .frame(height: 5)

            HStack(spacing: 8) {
                Button {
                    onRevert()
                } label: {
                    Text("\(strings.revertResolutionButton) (Esc)")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.regular)

                Button {
                    onKeep()
                } label: {
                    Text("\(strings.keepResolutionButton) (↵)")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
        }
        .padding(18)
        .frame(width: 376)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
        )
    }
}
