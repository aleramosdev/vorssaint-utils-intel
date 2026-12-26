// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Native macOS interactive Screen Ruler & Pixel Measurement overlay.
/// Click and drag on screen to measure W x H and diagonal distance in both points
/// and physical pixels; hold Shift to snap to 0/45/90 degrees; press C to copy;
/// press Esc or right-click to dismiss.
@MainActor
final class ScreenRulerService: ObservableObject {
    static let shared = ScreenRulerService()

    @Published private(set) var isActive = false
    private var panel: ScreenRulerPanel?

    private init() {}

    func toggle() {
        if isActive { dismiss() } else { show() }
    }

    func show() {
        dismiss()
        let mouseLocation = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen = targetScreen else { return }

        let overlay = ScreenRulerPanel(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        overlay.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
        overlay.isOpaque = false
        overlay.backgroundColor = .clear
        overlay.hasShadow = false
        overlay.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        overlay.acceptsMouseMovedEvents = true
        overlay.ignoresMouseEvents = false

        let canvas = ScreenRulerCanvasView(frame: NSRect(origin: .zero, size: screen.frame.size),
                                           scaleFactor: Double(screen.backingScaleFactor)) { [weak self] in
            self?.dismiss()
        }
        overlay.contentView = canvas
        overlay.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        overlay.makeFirstResponder(canvas)
        NSCursor.crosshair.push()

        panel = overlay
        isActive = true
    }

    func dismiss() {
        guard panel != nil else { return }
        NSCursor.pop()
        panel?.orderOut(nil)
        panel = nil
        isActive = false
    }
}

private final class ScreenRulerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private final class ScreenRulerCanvasView: NSView {
    private let scaleFactor: Double
    private let onDismiss: () -> Void

    private var startPoint: CGPoint?
    private var currentPoint: CGPoint?
    private var pointerPoint: CGPoint?
    private var isDragging = false
    private var copiedFlash = false

    init(frame: NSRect, scaleFactor: Double, onDismiss: @escaping () -> Void) {
        self.scaleFactor = scaleFactor
        self.onDismiss = onDismiss
        super.init(frame: frame)
        let area = NSTrackingArea(rect: bounds,
                                  options: [.activeAlways, .mouseMoved, .inVisibleRect],
                                  owner: self,
                                  userInfo: nil)
        addTrackingArea(area)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }

    override func mouseMoved(with event: NSEvent) {
        pointerPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        startPoint = pt
        currentPoint = pt
        pointerPoint = pt
        isDragging = true
        copiedFlash = false
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let raw = convert(event.locationInWindow, from: nil)
        pointerPoint = raw
        if let start = startPoint {
            let snap = event.modifierFlags.contains(.shift)
            currentPoint = SwissArmySupport.snappedPoint(from: start, to: raw, snapAxes: snap)
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        isDragging = false
        needsDisplay = true
    }

    override func rightMouseDown(with event: NSEvent) {
        onDismiss()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            onDismiss()
            return
        }
        if event.charactersIgnoringModifiers?.lowercased() == "c",
           let start = startPoint, let end = currentPoint {
            let m = SwissArmySupport.measure(from: start, to: end, scaleFactor: scaleFactor)
            let summary = String(format: "%.0f × %.0f pt (%.0f × %.0f px) • d=%.1f pt",
                                 m.dxPt, m.dyPt, m.dxPx, m.dyPx, m.distancePt)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(summary, forType: .string)
            copiedFlash = true
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.06).setFill()
        dirtyRect.fill()

        // Crosshair guides at pointer
        if let ptr = pointerPoint {
            let guide = NSBezierPath()
            guide.move(to: NSPoint(x: 0, y: ptr.y))
            guide.line(to: NSPoint(x: bounds.width, y: ptr.y))
            guide.move(to: NSPoint(x: ptr.x, y: 0))
            guide.line(to: NSPoint(x: ptr.x, y: bounds.height))
            NSColor.systemCyan.withAlphaComponent(0.42).setStroke()
            guide.lineWidth = 0.75
            guide.setLineDash([4, 4], count: 2, phase: 0)
            guide.stroke()
        }

        // Active measurement box + diagonal vector + floating pill HUD
        if let start = startPoint, let end = currentPoint {
            let rect = NSRect(
                x: min(start.x, end.x),
                y: min(start.y, end.y),
                width: abs(end.x - start.x),
                height: abs(end.y - start.y)
            )
            NSColor.systemPink.withAlphaComponent(0.12).setFill()
            NSBezierPath(rect: rect).fill()

            NSColor.systemPink.withAlphaComponent(0.85).setStroke()
            let box = NSBezierPath(rect: rect)
            box.lineWidth = 1.25
            box.stroke()

            let vector = NSBezierPath()
            vector.move(to: start)
            vector.line(to: end)
            NSColor.systemCyan.setStroke()
            vector.lineWidth = 1.75
            vector.stroke()

            let m = SwissArmySupport.measure(from: start, to: end, scaleFactor: scaleFactor)
            let label = String(
                format: "%.0f × %.0f pt  (%.0f × %.0f px)  •  d=%.1f pt  •  %.0f°%@",
                m.dxPt, m.dyPt, m.dxPx, m.dyPx, m.distancePt, m.angleDegrees,
                copiedFlash ? "  ✓ Copied" : "  [C Copy • Shift Snap • Esc]"
            )
            drawHUD(text: label, near: end)
        } else {
            drawHUD(text: "Screen Ruler — Drag to measure • Shift: Snap • C: Copy • Esc: Close",
                    near: pointerPoint ?? NSPoint(x: bounds.midX, y: bounds.midY))
        }
    }

    private func drawHUD(text: String, near anchor: CGPoint) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        let padX: CGFloat = 10
        let padY: CGFloat = 6
        let boxW = size.width + padX * 2
        let boxH = size.height + padY * 2
        var x = anchor.x + 14
        var y = anchor.y + 14
        if x + boxW > bounds.maxX - 12 { x = anchor.x - boxW - 14 }
        if y + boxH > bounds.maxY - 12 { y = anchor.y - boxH - 14 }
        x = max(12, x)
        y = max(12, y)

        let bgRect = NSRect(x: x, y: y, width: boxW, height: boxH)
        let pill = NSBezierPath(roundedRect: bgRect, xRadius: 8, yRadius: 8)
        NSColor.black.withAlphaComponent(0.82).setFill()
        pill.fill()
        NSColor.white.withAlphaComponent(0.22).setStroke()
        pill.lineWidth = 0.75
        pill.stroke()

        (text as NSString).draw(at: NSPoint(x: x + padX, y: y + padY), withAttributes: attrs)
    }
}
