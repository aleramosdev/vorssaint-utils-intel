// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

/// Native macOS Menu Bar Icon Organizer using two persistent `NSStatusItem`s:
/// a toggle chevron and an expandable separator placed immediately to its left.
/// Command-dragging any third-party app icon to the left of the separator lets
/// users collapse or reveal those icons with a single click or auto-hide timer.
@MainActor
final class MenuBarOrganizerService: ObservableObject {
    static let shared = MenuBarOrganizerService()

    @Published private(set) var isActive = false
    @Published private(set) var isCollapsed = false

    private var toggleItem: NSStatusItem?
    private var separatorItem: NSStatusItem?
    private var autoCollapseTimer: Timer?
    private var deferredRestoreWork: DispatchWorkItem?
    private var screenObserver: NSObjectProtocol?

    private static let toggleAutosaveName = "VorssaintUtilsIntel.MenuBarOrganizer.Toggle"
    private static let separatorAutosaveName = "VorssaintUtilsIntel.MenuBarOrganizer.Separator"
    private static let pointerDeferInterval: TimeInterval = 2.0

    private init() {}

    func syncWithPreferences() {
        let enabled = UserDefaults.standard.bool(forKey: DefaultsKey.menuBarOrganizerEnabled)
        if enabled {
            start()
        } else {
            stop()
        }
    }

    func start() {
        guard toggleItem == nil else {
            rescheduleAutoCollapseIfNeeded()
            return
        }

        let strings = FeatureStrings.menuBarOrganizer(L10n.shared.language)

        // Create toggle item first, then separator so macOS places separator immediately to its left.
        let toggle = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        toggle.autosaveName = Self.toggleAutosaveName
        if let button = toggle.button {
            button.target = self
            button.action = #selector(handleToggleClick)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = strings.toggleNowButton
            button.setAccessibilityLabel(strings.toggleNowButton)
        }

        let separator = NSStatusBar.system.statusItem(withLength: MenuBarOrganizerSupport.expandedSeparatorLength)
        separator.autosaveName = Self.separatorAutosaveName
        if let sepButton = separator.button {
            sepButton.title = "·"
            sepButton.isEnabled = false
            sepButton.toolTip = strings.cardTitle
            sepButton.setAccessibilityLabel(strings.cardTitle)
        }

        toggleItem = toggle
        separatorItem = separator
        isActive = true
        installScreenObserver()

        let persistedCollapsed = UserDefaults.standard.bool(forKey: MenuBarOrganizerSupport.collapsedStateDefaultsKey)
        applyCollapsedState(false, persist: false)
        if persistedCollapsed {
            let work = DispatchWorkItem { [weak self] in
                Task { @MainActor in
                    guard let self, self.isActive else { return }
                    self.deferredRestoreWork = nil
                    self.applyCollapsedState(true, persist: true)
                }
            }
            deferredRestoreWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
        }
    }

    func stop() {
        deferredRestoreWork?.cancel()
        deferredRestoreWork = nil
        autoCollapseTimer?.invalidate()
        autoCollapseTimer = nil
        removeScreenObserver()
        if let sep = separatorItem {
            NSStatusBar.system.removeStatusItem(sep)
            separatorItem = nil
        }
        if let toggle = toggleItem {
            NSStatusBar.system.removeStatusItem(toggle)
            toggleItem = nil
        }
        isCollapsed = false
        isActive = false
    }

    func toggle() {
        guard isActive else { return }
        applyCollapsedState(!isCollapsed, persist: true)
    }

    func setCollapsed(_ collapsed: Bool) {
        guard isActive else { return }
        applyCollapsedState(collapsed, persist: true)
    }

    @objc private func handleToggleClick() {
        toggle()
    }

    private func canSafelyCollapseNow() -> Bool {
        let sepX = separatorItem?.button?.window?.frame.minX
        let toggleX = toggleItem?.button?.window?.frame.minX
        return MenuBarOrganizerSupport.canSafelyCollapse(separatorMinX: sepX, toggleMinX: toggleX)
    }

    private func applyCollapsedState(_ collapsed: Bool, persist: Bool) {
        let effectiveCollapsed: Bool
        if collapsed {
            effectiveCollapsed = canSafelyCollapseNow()
        } else {
            effectiveCollapsed = false
        }

        isCollapsed = effectiveCollapsed
        separatorItem?.length = MenuBarOrganizerSupport.separatorLength(isCollapsed: effectiveCollapsed)
        let strings = FeatureStrings.menuBarOrganizer(L10n.shared.language)
        if let sepButton = separatorItem?.button {
            sepButton.title = effectiveCollapsed ? "" : "·"
            sepButton.toolTip = strings.cardTitle
            sepButton.setAccessibilityLabel(strings.cardTitle)
        }
        if let button = toggleItem?.button {
            let symbol = MenuBarOrganizerSupport.toggleSymbolName(isCollapsed: effectiveCollapsed)
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: strings.toggleNowButton)
            button.image?.isTemplate = true
            button.toolTip = strings.toggleNowButton
            button.setAccessibilityLabel(strings.toggleNowButton)
        }
        if persist {
            UserDefaults.standard.set(effectiveCollapsed, forKey: MenuBarOrganizerSupport.collapsedStateDefaultsKey)
        }
        rescheduleAutoCollapseIfNeeded()
    }

    private func rescheduleAutoCollapseIfNeeded() {
        autoCollapseTimer?.invalidate()
        autoCollapseTimer = nil
        let seconds = MenuBarOrganizerSupport.sanitizedAutoCollapseSeconds(
            UserDefaults.standard.integer(forKey: DefaultsKey.menuBarOrganizerAutoCollapseSeconds)
        )
        guard MenuBarOrganizerSupport.shouldScheduleAutoCollapse(
            isCollapsed: isCollapsed,
            autoCollapseSeconds: seconds
        ) else { return }

        scheduleAutoCollapseTimer(interval: TimeInterval(seconds))
    }

    private func scheduleAutoCollapseTimer(interval: TimeInterval) {
        autoCollapseTimer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.handleAutoCollapseFired()
            }
        }
        // Schedule in `.default` mode so collapsing does not fire while a menu
        // is open or the user is dragging status items in the menu bar.
        RunLoop.main.add(timer, forMode: .default)
        autoCollapseTimer = timer
    }

    private func handleAutoCollapseFired() {
        autoCollapseTimer = nil
        guard isActive, !isCollapsed else { return }
        let screens = NSScreen.screens.map { (frame: $0.frame, visibleFrame: $0.visibleFrame) }
        if MenuBarOrganizerSupport.isPointerInMenuBar(pointer: NSEvent.mouseLocation, screens: screens) {
            scheduleAutoCollapseTimer(interval: Self.pointerDeferInterval)
            return
        }
        applyCollapsedState(true, persist: true)
    }

    private func installScreenObserver() {
        guard screenObserver == nil else { return }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleScreenParametersChanged()
            }
        }
    }

    private func removeScreenObserver() {
        if let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
            screenObserver = nil
        }
    }

    private func handleScreenParametersChanged() {
        guard isActive else { return }
        if isCollapsed {
            if !canSafelyCollapseNow() {
                applyCollapsedState(false, persist: false)
            } else {
                separatorItem?.length = MenuBarOrganizerSupport.separatorLength(isCollapsed: true)
            }
        }
    }
}
