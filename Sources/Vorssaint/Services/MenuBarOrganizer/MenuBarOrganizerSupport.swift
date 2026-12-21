// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Pure state and layout math for the native macOS Menu Bar Icon Organizer.
enum MenuBarOrganizerSupport {
    static let expandedSeparatorLength: CGFloat = 18
    static let collapsedSeparatorLength: CGFloat = 10_000
    static let autoCollapseChoices: [Int] = [0, 5, 10, 15, 30]
    static let collapsedStateDefaultsKey = "menuBarOrganizerCollapsed"

    static func sanitizedAutoCollapseSeconds(_ value: Int) -> Int {
        autoCollapseChoices.contains(value) ? value : 10
    }

    static func separatorLength(isCollapsed: Bool) -> CGFloat {
        isCollapsed ? collapsedSeparatorLength : expandedSeparatorLength
    }

    static func toggleSymbolName(isCollapsed: Bool) -> String {
        isCollapsed ? "chevron.left" : "chevron.right"
    }

    static func shouldScheduleAutoCollapse(isCollapsed: Bool, autoCollapseSeconds: Int) -> Bool {
        !isCollapsed && sanitizedAutoCollapseSeconds(autoCollapseSeconds) > 0
    }

    /// Ensures the expandable separator sits strictly to the left of the toggle
    /// chevron before expanding to `collapsedSeparatorLength`, preventing the
    /// separator from ever hiding the toggle chevron itself.
    static func canSafelyCollapse(separatorMinX: CGFloat?, toggleMinX: CGFloat?) -> Bool {
        guard let separatorMinX, let toggleMinX,
              separatorMinX.isFinite, toggleMinX.isFinite else {
            return false
        }
        return separatorMinX < toggleMinX
    }

    /// True when the pointer currently sits inside any screen's top menu bar strip.
    static func isPointerInMenuBar(pointer: CGPoint,
                                   screens: [(frame: CGRect, visibleFrame: CGRect)]) -> Bool {
        guard pointer.x.isFinite, pointer.y.isFinite else { return false }
        for screen in screens {
            guard pointer.x >= screen.frame.minX,
                  pointer.x <= screen.frame.maxX,
                  pointer.y >= screen.frame.minY,
                  pointer.y <= screen.frame.maxY else {
                continue
            }
            let barHeight = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
            if pointer.y >= screen.frame.maxY - barHeight {
                return true
            }
        }
        return false
    }
}
