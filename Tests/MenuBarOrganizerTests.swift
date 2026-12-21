// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum MenuBarOrganizerTests {
    static func run(_ suite: TestSuite) {
        suite.expect(MenuBarOrganizerSupport.sanitizedAutoCollapseSeconds(0) == 0
                     && MenuBarOrganizerSupport.sanitizedAutoCollapseSeconds(15) == 15
                     && MenuBarOrganizerSupport.sanitizedAutoCollapseSeconds(999) == 10,
                     "auto-collapse interval sanitizes to allowed presets")

        suite.expect(MenuBarOrganizerSupport.separatorLength(isCollapsed: true) == 10_000
                     && MenuBarOrganizerSupport.separatorLength(isCollapsed: false) == 18,
                     "collapsed separator expands to push left icons off-screen cleanly")

        suite.expect(MenuBarOrganizerSupport.toggleSymbolName(isCollapsed: true) == "chevron.left"
                     && MenuBarOrganizerSupport.toggleSymbolName(isCollapsed: false) == "chevron.right",
                     "toggle icon points toward the hidden or expanded direction")

        suite.expect(MenuBarOrganizerSupport.shouldScheduleAutoCollapse(isCollapsed: false, autoCollapseSeconds: 10)
                     && !MenuBarOrganizerSupport.shouldScheduleAutoCollapse(isCollapsed: true, autoCollapseSeconds: 10)
                     && !MenuBarOrganizerSupport.shouldScheduleAutoCollapse(isCollapsed: false, autoCollapseSeconds: 0),
                     "auto-collapse timer schedules only while expanded with a positive interval")

        // Safety invariant: separator must lie strictly left of toggle before expanding to 10_000
        suite.expect(MenuBarOrganizerSupport.canSafelyCollapse(separatorMinX: 1120, toggleMinX: 1150),
                     "collapse allowed when separator sits to the left of toggle chevron")
        suite.expect(!MenuBarOrganizerSupport.canSafelyCollapse(separatorMinX: 1180, toggleMinX: 1150)
                     && !MenuBarOrganizerSupport.canSafelyCollapse(separatorMinX: 1150, toggleMinX: 1150)
                     && !MenuBarOrganizerSupport.canSafelyCollapse(separatorMinX: nil, toggleMinX: 1150)
                     && !MenuBarOrganizerSupport.canSafelyCollapse(separatorMinX: .nan, toggleMinX: 1150),
                     "collapse refused when separator is right of toggle, equal, nil, or non-finite")

        // Auto-collapse pointer-in-menu-bar deferral check
        let screens: [(frame: CGRect, visibleFrame: CGRect)] = [
            (
                frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                visibleFrame: CGRect(x: 0, y: 40, width: 1440, height: 835)
            ),
            (
                frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
                visibleFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1080) // auto-hidden menu bar
            ),
        ]
        suite.expect(MenuBarOrganizerSupport.isPointerInMenuBar(pointer: CGPoint(x: 1200, y: 890), screens: screens),
                     "pointer inside primary menu bar strip is detected")
        suite.expect(!MenuBarOrganizerSupport.isPointerInMenuBar(pointer: CGPoint(x: 1200, y: 500), screens: screens),
                     "pointer in desktop area is not in menu bar")
        suite.expect(MenuBarOrganizerSupport.isPointerInMenuBar(pointer: CGPoint(x: 2000, y: 1070), screens: screens),
                     "pointer inside auto-hidden secondary menu bar top 24pt band is detected")
        suite.expect(!MenuBarOrganizerSupport.isPointerInMenuBar(pointer: CGPoint(x: CGFloat.nan, y: 890), screens: screens),
                     "non-finite pointer coordinate returns false safely")
        suite.expect(!MenuBarOrganizerSupport.collapsedStateDefaultsKey.isEmpty,
                     "collapsed state persistence key is defined")

        for lang in AppLanguage.allCases {
            let s = FeatureStrings.menuBarOrganizer(lang)
            suite.expect(!s.cardTitle.isEmpty && !s.enableToggle.isEmpty && !s.usageHint.isEmpty,
                         "MenuBarOrganizerStrings populated for \(lang.rawValue)")
        }
    }
}
