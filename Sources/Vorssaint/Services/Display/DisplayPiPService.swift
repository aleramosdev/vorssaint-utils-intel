// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import AVFoundation
import CoreGraphics
import CoreMedia
import Foundation
import OSLog
import ScreenCaptureKit
import SwiftUI

/// Live Picture-in-Picture & virtual display streaming engine built on
/// ScreenCaptureKit (`SCStream`) + `AVSampleBufferDisplayLayer` for zero-copy
/// GPU presentation. Supports floating over fullscreen spaces, adjustable
/// opacity, horizontal/vertical mirroring, click-through mode, proportional
/// click/scroll forwarding into virtual displays, and safe fullscreen exit.
final class DisplayPiPService: ObservableObject {
    static let shared = DisplayPiPService()

    struct ActiveSession: Identifiable, Equatable {
        let id: UUID
        let displayID: CGDirectDisplayID
        let displayName: String
        let isVirtual: Bool
        var opacity: Double
        var clickThrough: Bool
        var flippedHorizontally: Bool
        var flippedVertically: Bool
        var forwardClicksToVirtual: Bool
        var targetFPS: Int
        var zoomScale: Double
        var fullscreenTargetDisplayID: CGDirectDisplayID?
    }

    @Published private(set) var activeSessions: [ActiveSession] = []
    @Published private(set) var lastError: String?

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "dev.aleramos.vorssaint-utils-intel",
                                    category: "display-pip")

    private var controllers: [UUID: DisplayPiPWindowController] = [:]

    private init() {}

    func openDisplayPiP(displayID: CGDirectDisplayID,
                        displayName: String,
                        isVirtual: Bool,
                        targetFPS: Int = 60,
                        fullscreenOn targetDisplayID: CGDirectDisplayID? = nil) {
        lastError = nil
        if let existing = activeSessions.first(where: {
            $0.displayID == displayID && $0.fullscreenTargetDisplayID == targetDisplayID
        }),
           let controller = controllers[existing.id] {
            controller.window?.orderFrontRegardless()
            return
        }

        let sessionID = UUID()
        let clampedFPS = [30, 60, 120].contains(targetFPS) ? targetFPS : 60
        let session = ActiveSession(
            id: sessionID,
            displayID: displayID,
            displayName: displayName,
            isVirtual: isVirtual,
            opacity: 1.0,
            clickThrough: false,
            flippedHorizontally: false,
            flippedVertically: false,
            forwardClicksToVirtual: isVirtual,
            targetFPS: clampedFPS,
            zoomScale: 1.0,
            fullscreenTargetDisplayID: targetDisplayID
        )
        let controller = DisplayPiPWindowController(
            session: session,
            onClose: { [weak self] closedID in
                self?.removeSession(id: closedID)
            },
            onError: { [weak self] message in
                Self.log.error("Display PiP error: \(message, privacy: .public)")
                self?.lastError = message
            }
        )
        controllers[sessionID] = controller
        activeSessions.append(session)
        controller.start()
    }

    func setFlippedVertically(_ flipped: Bool, for sessionID: UUID) {
        if let idx = activeSessions.firstIndex(where: { $0.id == sessionID }) {
            activeSessions[idx].flippedVertically = flipped
        }
        controllers[sessionID]?.setFlippedVertically(flipped)
    }

    func setZoomScale(_ scale: Double, for sessionID: UUID) {
        let clamped = min(max(scale, 1.0), 3.0)
        if let idx = activeSessions.firstIndex(where: { $0.id == sessionID }) {
            activeSessions[idx].zoomScale = clamped
        }
        controllers[sessionID]?.setZoomScale(clamped)
    }

    func updateOpacity(_ opacity: Double, for sessionID: UUID) {
        let clamped = min(max(opacity, 0.30), 1.0)
        if let idx = activeSessions.firstIndex(where: { $0.id == sessionID }) {
            activeSessions[idx].opacity = clamped
        }
        controllers[sessionID]?.setOpacity(clamped)
    }

    func setClickThrough(_ enabled: Bool, for sessionID: UUID) {
        if let idx = activeSessions.firstIndex(where: { $0.id == sessionID }) {
            activeSessions[idx].clickThrough = enabled
        }
        controllers[sessionID]?.setClickThrough(enabled)
    }

    func setFlippedHorizontally(_ flipped: Bool, for sessionID: UUID) {
        if let idx = activeSessions.firstIndex(where: { $0.id == sessionID }) {
            activeSessions[idx].flippedHorizontally = flipped
        }
        controllers[sessionID]?.setFlippedHorizontally(flipped)
    }

    func setForwardClicks(_ enabled: Bool, for sessionID: UUID) {
        if let idx = activeSessions.firstIndex(where: { $0.id == sessionID }) {
            activeSessions[idx].forwardClicksToVirtual = enabled
        }
        controllers[sessionID]?.setForwardClicks(enabled)
    }

    func closeSession(id: UUID) {
        controllers[id]?.stopAndClose()
        removeSession(id: id)
    }

    func closeStreams(for displayID: CGDirectDisplayID) {
        let matching = activeSessions.filter { $0.displayID == displayID }.map(\.id)
        for id in matching {
            closeSession(id: id)
        }
    }

    func stopAll() {
        for controller in controllers.values {
            controller.stopAndClose()
        }
        controllers.removeAll()
        activeSessions.removeAll()
    }

    private func removeSession(id: UUID) {
        controllers.removeValue(forKey: id)
        activeSessions.removeAll { $0.id == id }
    }
}

// MARK: - Escape-Capable PiP Panel Subclass

private final class PiPPanel: NSPanel {
    var isFullscreenStream = false
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool {
        isFullscreenStream || super.canBecomeKey
    }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 53 { // Escape
            onEscape?()
            return true
        }
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if mods == .command, event.charactersIgnoringModifiers?.lowercased() == "w" {
            onEscape?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

// MARK: - PiP Floating Window Controller

private final class DisplayPiPWindowController: NSObject, NSWindowDelegate, SCStreamOutput, SCStreamDelegate {
    private(set) var window: PiPPanel?
    private let sessionID: UUID
    private let displayID: CGDirectDisplayID
    private let displayName: String
    private let isVirtual: Bool
    private let targetFPS: Int
    private let fullscreenTargetDisplayID: CGDirectDisplayID?
    private let onClose: (UUID) -> Void
    private let onError: (String) -> Void

    private let streamQueue = DispatchQueue(label: "dev.aleramos.vorssaint-utils-intel.pip-stream",
                                            qos: .userInteractive)
    private var stream: SCStream?
    private var previewView: PiPPreviewNSView?
    private var localKeyMonitor: Any?
    private var forwardClicks: Bool
    private var isStopped = false

    init(session: DisplayPiPService.ActiveSession,
         onClose: @escaping (UUID) -> Void,
         onError: @escaping (String) -> Void) {
        self.sessionID = session.id
        self.displayID = session.displayID
        self.displayName = session.displayName
        self.isVirtual = session.isVirtual
        self.targetFPS = session.targetFPS
        self.fullscreenTargetDisplayID = session.fullscreenTargetDisplayID
        self.forwardClicks = session.forwardClicksToVirtual
        self.onClose = onClose
        self.onError = onError
        super.init()
    }

    deinit {
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    func start() {
        let bounds = CGDisplayBounds(displayID)
        let sourceAspect = bounds.height > 0 ? bounds.width / bounds.height : (16.0 / 9.0)
        let isFullscreen: Bool
        let panel: PiPPanel

        if let targetID = fullscreenTargetDisplayID,
           let targetScreen = NSScreen.screens.first(where: {
               ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == targetID
           }) {
            isFullscreen = true
            panel = PiPPanel(
                contentRect: targetScreen.frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isFullscreenStream = true
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.isMovableByWindowBackground = false
        } else {
            isFullscreen = false
            let initialWidth: CGFloat = 480
            let initialHeight = max(180, (initialWidth / sourceAspect).rounded())
            let origin = Self.defaultOrigin(width: initialWidth, height: initialHeight)

            panel = PiPPanel(
                contentRect: NSRect(x: origin.x, y: origin.y, width: initialWidth, height: initialHeight),
                styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            panel.title = displayName
            panel.titleVisibility = .visible
            panel.titlebarAppearsTransparent = true
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            // Disable background dragging while interactive click-forwarding is active.
            panel.isMovableByWindowBackground = !(isVirtual && forwardClicks)
            panel.aspectRatio = NSSize(width: max(1, bounds.width), height: max(1, bounds.height))
            panel.minSize = NSSize(width: 240, height: 135)
        }

        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .black
        panel.sharingType = .none // Prevent infinite recursive capture!
        panel.delegate = self
        panel.onEscape = { [weak self] in
            self?.closeFromUserEscape()
        }

        let view = PiPPreviewNSView(
            frame: panel.contentView?.bounds ?? .zero,
            sourceAspect: sourceAspect,
            isFullscreen: isFullscreen
        )
        view.autoresizingMask = [.width, .height]
        view.onNormalizedClick = { [weak self] normX, normY, isRightClick, clickCount in
            self?.forwardVirtualClick(normX: normX, normY: normY, isRightClick: isRightClick, clickCount: clickCount)
        }
        view.onScroll = { [weak self] normX, normY, deltaY, deltaX in
            self?.forwardVirtualScroll(normX: normX, normY: normY, deltaY: deltaY, deltaX: deltaX)
        }
        view.onRequestClose = { [weak self] in
            self?.closeFromUserEscape()
        }
        panel.contentView = view

        if isFullscreen {
            localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, !self.isStopped else { return event }
                if event.keyCode == 53 { // Escape
                    self.closeFromUserEscape()
                    return nil
                }
                let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                if mods == .command, event.charactersIgnoringModifiers?.lowercased() == "w" {
                    self.closeFromUserEscape()
                    return nil
                }
                return event
            }
            panel.makeKeyAndOrderFront(nil)
        } else {
            panel.orderFrontRegardless()
        }

        self.window = panel
        self.previewView = view
        startCaptureStream(targetWidth: Int(bounds.width), targetHeight: Int(bounds.height))
    }

    private func closeFromUserEscape() {
        guard !isStopped else { return }
        stopAndClose()
        onClose(sessionID)
    }

    func setOpacity(_ opacity: Double) {
        window?.alphaValue = CGFloat(opacity)
    }

    func setClickThrough(_ enabled: Bool) {
        window?.ignoresMouseEvents = enabled
    }

    func setFlippedHorizontally(_ flipped: Bool) {
        previewView?.setFlippedHorizontally(flipped)
    }

    func setFlippedVertically(_ flipped: Bool) {
        previewView?.setFlippedVertically(flipped)
    }

    func setZoomScale(_ scale: Double) {
        previewView?.setZoomScale(scale)
    }

    func setForwardClicks(_ enabled: Bool) {
        forwardClicks = enabled
        if fullscreenTargetDisplayID == nil {
            window?.isMovableByWindowBackground = !(isVirtual && enabled)
        }
    }

    func stopAndClose() {
        guard !isStopped else { return }
        isStopped = true
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
        let activeStream = stream
        stream = nil
        if let activeStream {
            try? activeStream.removeStreamOutput(self, type: .screen)
            Task { try? await activeStream.stopCapture() }
        }
        previewView?.flush()
        previewView = nil
        window?.onEscape = nil
        window?.delegate = nil
        window?.orderOut(nil)
        window?.close()
        window = nil
    }

    func windowWillClose(_ notification: Notification) {
        guard !isStopped else { return }
        stopAndClose()
        DispatchQueue.main.async { [onClose, sessionID] in
            onClose(sessionID)
        }
    }

    private func startCaptureStream(targetWidth: Int, targetHeight: Int) {
        Task { [weak self] in
            guard let self else { return }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let scDisplay = content.displays.first(where: { $0.displayID == self.displayID }) else {
                    await MainActor.run {
                        guard !self.isStopped else { return }
                        self.stopAndClose()
                        self.onError("Display unavailable for live PiP stream.")
                        self.onClose(self.sessionID)
                    }
                    return
                }
                let filter = SCContentFilter(display: scDisplay, excludingWindows: [])
                let config = SCStreamConfiguration()
                // Scale width and height with a single uniform factor to preserve
                // exact aspect ratio across 16:10, 21:9, 32:9, 4:3, and 9:16 panels.
                let maxW = Double(fullscreenTargetDisplayID != nil ? 3840 : 1920)
                let maxH = Double(fullscreenTargetDisplayID != nil ? 2160 : 1080)
                let desiredW = Double(max(1, targetWidth)) * 2.0
                let desiredH = Double(max(1, targetHeight)) * 2.0
                let scale = min(1.0, min(maxW / desiredW, maxH / desiredH))
                config.width = max(2, Int((desiredW * scale).rounded()) & ~1)
                config.height = max(2, Int((desiredH * scale).rounded()) & ~1)
                config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(30, targetFPS)))
                config.showsCursor = true
                config.queueDepth = 4
                config.pixelFormat = kCVPixelFormatType_32BGRA

                let capture = SCStream(filter: filter, configuration: config, delegate: self)
                try capture.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.streamQueue)
                try await capture.startCapture()

                await MainActor.run {
                    if self.isStopped {
                        try? capture.removeStreamOutput(self, type: .screen)
                        Task { try? await capture.stopCapture() }
                    } else {
                        self.stream = capture
                    }
                }
            } catch {
                await MainActor.run {
                    guard !self.isStopped else { return }
                    self.stopAndClose()
                    self.onError(error.localizedDescription)
                    self.onClose(self.sessionID)
                }
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid else { return }
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let statusRaw = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: statusRaw),
              status == .complete else { return }
        if let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer) {
            let dims = CMVideoFormatDescriptionGetDimensions(formatDesc)
            if dims.width > 0 && dims.height > 0 {
                let aspect = CGFloat(dims.width) / CGFloat(dims.height)
                previewView?.updateSourceAspect(aspect)
            }
        }
        previewView?.enqueue(sampleBuffer)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isStopped else { return }
            self.stopAndClose()
            self.onError(error.localizedDescription)
            self.onClose(self.sessionID)
        }
    }

    // MARK: - Interactive Virtual Display Click & Scroll Forwarding

    private func forwardVirtualClick(normX: CGFloat, normY: CGFloat, isRightClick: Bool, clickCount: Int) {
        guard isVirtual, forwardClicks else { return }
        let bounds = CGDisplayBounds(displayID)
        let targetPoint = CGPoint(
            x: bounds.minX + bounds.width * normX,
            y: bounds.minY + bounds.height * normY
        )
        let downType: CGEventType = isRightClick ? .rightMouseDown : .leftMouseDown
        let upType: CGEventType = isRightClick ? .rightMouseUp : .leftMouseUp
        let button: CGMouseButton = isRightClick ? .right : .left
        let clicks = Int64(max(1, clickCount))

        guard let down = CGEvent(mouseEventSource: nil, mouseType: downType,
                                 mouseCursorPosition: targetPoint, mouseButton: button),
              let up = CGEvent(mouseEventSource: nil, mouseType: upType,
                               mouseCursorPosition: targetPoint, mouseButton: button) else { return }
        down.setIntegerValueField(.mouseEventClickState, value: clicks)
        up.setIntegerValueField(.mouseEventClickState, value: clicks)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private func forwardVirtualScroll(normX: CGFloat, normY: CGFloat, deltaY: Int32, deltaX: Int32) {
        guard isVirtual, forwardClicks else { return }
        let bounds = CGDisplayBounds(displayID)
        let targetPoint = CGPoint(
            x: bounds.minX + bounds.width * normX,
            y: bounds.minY + bounds.height * normY
        )
        let originalLocation = CGEvent(source: nil)?.location
        CGWarpMouseCursorPosition(targetPoint)
        if let scroll = CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                                wheelCount: 2, wheel1: deltaY, wheel2: deltaX, wheel3: 0) {
            scroll.post(tap: .cghidEventTap)
        }
        if let originalLocation {
            CGWarpMouseCursorPosition(originalLocation)
        }
    }

    private static func defaultOrigin(width: CGFloat, height: CGFloat) -> CGPoint {
        guard let frame = NSScreen.main?.visibleFrame else {
            return CGPoint(x: 120, y: 120)
        }
        return CGPoint(x: frame.maxX - width - 28, y: frame.minY + 28)
    }
}

private final class PiPPreviewNSView: NSView {
    private let displayLayer = AVSampleBufferDisplayLayer()
    private let aspectLock = NSLock()
    private var sourceAspect: CGFloat
    private let isFullscreen: Bool
    private var flippedH = false
    private var flippedV = false
    private var zoomScale: CGFloat = 1.0
    private var exitButton: NSButton?
    private var hideExitButtonWork: DispatchWorkItem?
    private var trackingArea: NSTrackingArea?

    var onNormalizedClick: ((CGFloat, CGFloat, Bool, Int) -> Void)?
    var onScroll: ((CGFloat, CGFloat, Int32, Int32) -> Void)?
    var onRequestClose: (() -> Void)?

    init(frame frameRect: NSRect, sourceAspect: CGFloat, isFullscreen: Bool) {
        self.sourceAspect = max(0.1, sourceAspect)
        self.isFullscreen = isFullscreen
        super.init(frame: frameRect)
        wantsLayer = true
        displayLayer.videoGravity = .resizeAspect
        displayLayer.frame = bounds
        displayLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        layer?.addSublayer(displayLayer)

        if isFullscreen {
            setupExitFullscreenButton()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupExitFullscreenButton() {
        let button = NSButton(title: "Exit Fullscreen (Esc)", target: self, action: #selector(handleExitButtonClicked))
        button.bezelStyle = .rounded
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
        button.layer?.cornerRadius = 8
        button.layer?.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
        button.layer?.borderWidth = 1
        button.contentTintColor = .white
        let attrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: NSColor.white,
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
        ]
        button.attributedTitle = NSAttributedString(string: "  ✕  Exit Fullscreen (Esc)  ", attributes: attrs)
        button.sizeToFit()
        button.alphaValue = 0
        addSubview(button)
        self.exitButton = button
        positionExitButton()
    }

    @objc private func handleExitButtonClicked() {
        onRequestClose?()
    }

    private func positionExitButton() {
        guard let button = exitButton else { return }
        button.sizeToFit()
        let size = NSSize(width: button.frame.width + 8, height: max(28, button.frame.height + 6))
        button.frame = NSRect(
            x: bounds.maxX - size.width - 20,
            y: bounds.maxY - size.height - 20,
            width: size.width,
            height: size.height
        )
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        guard isFullscreen else { return }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    private func showExitButtonTemporarily() {
        guard let button = exitButton else { return }
        hideExitButtonWork?.cancel()
        if button.alphaValue < 0.99 {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                button.animator().alphaValue = 1.0
            }
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self, let btn = self.exitButton else { return }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.25
                btn.animator().alphaValue = 0.0
            }
        }
        hideExitButtonWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }

    override func mouseEntered(with event: NSEvent) {
        if isFullscreen { showExitButtonTemporarily() }
        super.mouseEntered(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        if isFullscreen { showExitButtonTemporarily() }
        super.mouseMoved(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        if isFullscreen, let button = exitButton {
            hideExitButtonWork?.cancel()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.2
                button.animator().alphaValue = 0.0
            }
        }
        super.mouseExited(with: event)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        displayLayer.frame = bounds
        CATransaction.commit()
        positionExitButton()
    }

    func updateSourceAspect(_ aspect: CGFloat) {
        guard aspect > 0.1, aspect.isFinite else { return }
        aspectLock.withLock { sourceAspect = aspect }
    }

    func setFlippedHorizontally(_ flipped: Bool) {
        flippedH = flipped
        applyLayerTransform()
    }

    func setFlippedVertically(_ flipped: Bool) {
        flippedV = flipped
        applyLayerTransform()
    }

    func setZoomScale(_ scale: Double) {
        zoomScale = CGFloat(min(max(scale, 1.0), 3.0))
        applyLayerTransform()
    }

    private func applyLayerTransform() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let sx: CGFloat = (flippedH ? -1 : 1) * zoomScale
        let sy: CGFloat = (flippedV ? -1 : 1) * zoomScale
        displayLayer.setAffineTransform(CGAffineTransform(scaleX: sx, y: sy))
        CATransaction.commit()
    }

    func enqueue(_ sampleBuffer: CMSampleBuffer) {
        let renderer = displayLayer.sampleBufferRenderer
        if renderer.status == .failed {
            renderer.flush()
        }
        if renderer.isReadyForMoreMediaData {
            renderer.enqueue(sampleBuffer)
        }
    }

    func flush() {
        displayLayer.sampleBufferRenderer.flush()
    }

    /// Maps a point in view coordinates into normalized `(0...1, 0...1)` top-left
    /// display coordinates, accounting for titlebar inset, `.resizeAspect`
    /// letterbox/pillarbox bounds, horizontal/vertical flip, and zoom scale.
    private func normalizedDisplayPoint(for locationInWindow: NSPoint) -> (CGFloat, CGFloat)? {
        let loc = convert(locationInWindow, from: nil)
        guard bounds.width > 0, bounds.height > 0 else { return nil }

        // Keep clicks in the transparent titlebar strip for window dragging & controls.
        if !isFullscreen, let window, window.styleMask.contains(.titled) {
            if loc.y > window.contentLayoutRect.maxY {
                return nil
            }
        }

        // Invert affine flip + zoom transform centered on displayLayer's anchor (midX, midY).
        let cx = bounds.midX
        let cy = bounds.midY
        let invZoom = 1.0 / max(zoomScale, 1.0)
        let ux = cx + (loc.x - cx) * invZoom * (flippedH ? -1 : 1)
        let uy = cy + (loc.y - cy) * invZoom * (flippedV ? -1 : 1)

        // Compute the exact fitted video rectangle under `.resizeAspect`.
        let aspect = aspectLock.withLock { sourceAspect }
        let containerAspect = bounds.width / bounds.height
        let videoRect: CGRect
        if containerAspect > aspect {
            let videoW = bounds.height * aspect
            videoRect = CGRect(x: bounds.minX + (bounds.width - videoW) * 0.5,
                               y: bounds.minY,
                               width: videoW,
                               height: bounds.height)
        } else {
            let videoH = bounds.width / aspect
            videoRect = CGRect(x: bounds.minX,
                               y: bounds.minY + (bounds.height - videoH) * 0.5,
                               width: bounds.width,
                               height: videoH)
        }

        guard videoRect.width > 0, videoRect.height > 0,
              videoRect.contains(CGPoint(x: ux, y: uy)) else {
            return nil
        }

        let nx = min(max((ux - videoRect.minX) / videoRect.width, 0), 1)
        // CoreGraphics Y runs top-down while NSView Y runs bottom-up
        let ny = min(max(1.0 - ((uy - videoRect.minY) / videoRect.height), 0), 1)
        return (nx, ny)
    }

    override func mouseDown(with event: NSEvent) {
        if let (nx, ny) = normalizedDisplayPoint(for: event.locationInWindow) {
            onNormalizedClick?(nx, ny, false, event.clickCount)
        }
        super.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        if let (nx, ny) = normalizedDisplayPoint(for: event.locationInWindow) {
            onNormalizedClick?(nx, ny, true, event.clickCount)
        }
        super.rightMouseDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        guard let (nx, ny) = normalizedDisplayPoint(for: event.locationInWindow) else { return }
        let deltaY = Int32(event.scrollingDeltaY.rounded())
        let deltaX = Int32(event.scrollingDeltaX.rounded())
        if deltaY != 0 || deltaX != 0 {
            onScroll?(nx, ny, deltaY, deltaX)
        }
    }
}
