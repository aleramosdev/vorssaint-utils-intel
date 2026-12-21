// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Optional floating click-through Liquid Glass HUD displaying pressed keys or
/// shortcuts for recordings and presentations. Automatically hides whenever
/// macOS Secure Event Input is active (password fields).
final class KeystrokeHUDController {
    static let shared = KeystrokeHUDController()

    private struct Badge: Identifiable, Equatable {
        let id = UUID()
        let text: String
    }

    private final class HUDModel: ObservableObject {
        @Published var badges: [Badge] = []
    }

    private let model = HUDModel()
    private let visibilityLock = NSLock()
    private var _isVisible = false
    private var panel: NSPanel?
    private var hostingView: NSHostingView<KeystrokeHUDView>?
    private var hideWork: DispatchWorkItem?
    private var generation: UInt64 = 0

    var isVisible: Bool {
        visibilityLock.withLock { _isVisible }
    }

    private init() {}

    func showBadge(_ text: String, position: TactileAudioSupport.HUDPosition) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.generation &+= 1
            let currentGen = self.generation
            self.ensurePanel()
            self.model.badges.append(Badge(text: text))
            if self.model.badges.count > 5 {
                self.model.badges.removeFirst(self.model.badges.count - 5)
            }
            self.layoutAndPositionPanel(position)
            self.panel?.alphaValue = 1
            self.panel?.orderFrontRegardless()
            self.setVisible(true)

            self.hideWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.generation == currentGen else { return }
                let fadeGen = self.generation
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.22
                    self.panel?.animator().alphaValue = 0
                } completionHandler: { [weak self] in
                    DispatchQueue.main.async {
                        guard let self, self.generation == fadeGen else { return }
                        self.model.badges.removeAll()
                        self.panel?.orderOut(nil)
                        self.setVisible(false)
                    }
                }
            }
            self.hideWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
        }
    }

    func hideImmediately() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.generation &+= 1
            self.hideWork?.cancel()
            self.hideWork = nil
            self.model.badges.removeAll()
            self.panel?.orderOut(nil)
            self.setVisible(false)
        }
    }

    private func setVisible(_ value: Bool) {
        visibilityLock.withLock { _isVisible = value }
    }

    private func ensurePanel() {
        guard panel == nil else { return }
        let view = KeystrokeHUDView(model: model)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 120, height: 54)

        let p = NSPanel(
            contentRect: host.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.hidesOnDeactivate = false
        p.contentView = host
        hostingView = host
        panel = p
    }

    private func layoutAndPositionPanel(_ position: TactileAudioSupport.HUDPosition) {
        guard let panel, let host = hostingView else { return }
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen else { return }

        let frame = screen.visibleFrame
        let margin: CGFloat = 28
        let maxWidth = max(200, frame.width - margin * 2)

        host.layoutSubtreeIfNeeded()
        let fitting = host.fittingSize
        let size = NSSize(
            width: min(max(fitting.width, 64), maxWidth),
            height: max(fitting.height, 48)
        )
        host.frame = NSRect(origin: .zero, size: size)

        let origin: CGPoint
        switch position {
        case .bottomCenter:
            origin = CGPoint(x: frame.midX - size.width / 2, y: frame.minY + margin)
        case .bottomLeft:
            origin = CGPoint(x: frame.minX + margin, y: frame.minY + margin)
        case .bottomRight:
            origin = CGPoint(x: frame.maxX - size.width - margin, y: frame.minY + margin)
        case .topLeft:
            origin = CGPoint(x: frame.minX + margin, y: frame.maxY - size.height - margin)
        case .topRight:
            origin = CGPoint(x: frame.maxX - size.width - margin, y: frame.maxY - size.height - margin)
        }
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    private struct KeystrokeHUDView: View {
        @ObservedObject var model: HUDModel

        var body: some View {
            HStack(spacing: 8) {
                ForEach(model.badges) { badge in
                    Text(badge.text)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.16), lineWidth: 1)
                        }
                        .shadow(color: .black.opacity(0.22), radius: 8, y: 4)
                }
            }
            .fixedSize()
            .padding(8)
        }
    }
}
