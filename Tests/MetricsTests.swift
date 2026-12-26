// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

// The runner lists every independently selectable suite. A filtered run says
// exactly which suites ran; an unknown or empty selection is an error.
@main
struct MetricsTests {
    static func main() {
        let suite = TestSuite()
        if Array(CommandLine.arguments.dropFirst()) == ["--finder-run-loop-test"] {
            FinderNewFileTests.checkMainRunLoopWakeup(suite)
            suite.finish()
        }
        let groups: [(String, () -> Void)] = [
            ("harness", {
                TestHarnessTests.run(suite)
                PreferenceNamespaceTests.run(suite)
            }),
            ("metrics", {
                MetricsFeatureTests.run(suite)
                DiskCapacityTests.run(suite)
                MenuBarBatteryWarningTests.run(suite)
                ProcessNameContract.run(suite)
                SystemMonitorCPUTests.run(suite)
                SystemMonitorPlanTests.run(suite)
                SystemSectionBreakdownTests.run(suite)
                PeripheralAndDiscoveryRegressionTests.run(suite)
            }),
            ("clipboard", {
                ClipboardFeatureTests.run(suite)
                PastePlainTests.run(suite)
                ThumbnailCacheTests.run(suite)
            }),
            ("pointer-input", {
                PointerOnDisplayContract.run(suite)
                PointerInputFeatureTests.run(suite)
                EventTapLifetimeTests.run(suite)
                EventTapInstallationTests.run(suite)
                MouseNavigationTapTransitionContract.MouseNavigationService.transitionChecks(suite)
                MouseSpacesGestureTapTests.run(suite)
                SmoothScrollRoutingTests.run(suite)
                KeyboardDebounceTapTests.run(suite)
                PointerDisplayLookupContract.run(suite)
                SuperKeyTapContract.run(suite)
                PointerScreenContract.run(suite)
            }),
            ("scroll-modifier", {
                ScrollHorizontalModifierTests.run(suite)
                ScrollZoomFocusTests.run(suite)
                DragSelectionWheelTests.run(suite)
            }),
            ("scroll-speed", { ScrollSpeedTests.run(suite) }),
            ("linear-scroll", { LinearScrollTapTests.run(suite) }),
            ("preferences", { PreferencesFeatureTests.run(suite) }),
            ("app-management", {
                AppManagementFeatureTests.run(suite)
                DiskImageHomebrewTests.run(suite)
                MacPortsFeatureTests.run(suite)
                AppUsageMeasurementTests.run(suite)
            }),
            ("window-layout", { WindowLayoutFeatureTests.run(suite) }),
            ("media", { MediaFeatureTests.run(suite) }),
            ("media-layout", { MediaWorkspaceLayoutTests.run(suite) }),
            ("mixer", {
                MixerRenderContinuityTests.run(suite)
                MixerNativeDragTests.run(suite)
                MixerOutputAdjustmentContract.run(suite)
                MixerHeadphonesDisconnectContract.run(suite)
                MixerLevelCompensationContract.run(suite)
                MixerTapConfigurationTests.run(suite)
                MixerGainRampContract.run(suite)
                SoundOutputSwitchContract.run(suite)
                MixerUniversalRoutingContract.run(suite)
                AirPlayRingBufferContract.run(suite)
                AirPlayRouteContract.run(suite)
                AirPlayMixLimiterContract.run(suite)
                AirPlayStreamRegistryContract.run(suite)
                AirPlayFeedDriverContract.run(suite)
                AirPlayRateChangeContract.run(suite)
                AirPlayPrivateAPIContract.run(suite)
                AirPlayAvailabilityContract.run(suite)
                AirPlayConcurrentLanesContract.run(suite)
                AirPlayBacklogContract.run(suite)
                AirPlayIdleContract.run(suite)
                MixerInputVolumeContract.run(suite)
                MixerPercentKeyTests.run(suite)
                MixerFeatureTests.run(suite)
            }),
            ("audio-priority", { AudioPriorityTests.run(suite) }),
            ("shelf", { ShelfFeatureTests.run(suite) }),
            ("overlays", { OverlayPanelTests.run(suite) }),
            ("updates", {
                UpdateFeatureTests.run(suite)
                LaunchAtLoginSettingsTests.run(suite)
                PostUpdateStatusItemRecoveryTests.run(suite)
                UpdateAdminInstallContract.run(suite)
                UpdateHighlightsTests.run(suite)
                UpdateIntroFlowTests.run(suite)
                ReleaseDigestTests.run(suite)
            }),
            ("repository", { RepositoryFeatureTests.run(suite) }),
            ("screenshots", {
                ScreenshotClipboardTests.run(suite)
                ScreenshotAutoCopyTests.run(suite)
                ScreenshotCanvasSupportTests.run(suite)
                ScreenshotImageLayerTests.run(suite)
                ScreenshotImageImportTests.run(suite)
                ScreenshotImageFileTests.run(suite)
                ScreenshotCanvasModelTests.run(suite)
                ScreenTextCompletionTests.run(suite)
                ScreenshotOCRControlTests.run(suite)
                ScreenshotPreviewHoverTests.run(suite)
                ScreenshotWatermarkTests.run(suite)
                ScreenshotFeatureTests.run(suite)
                RecentCapturePanelTests.run(suite)
                ScreenshotSpotlightEditingTests.run(suite)
                ScreenshotShareCompletionTests.run(suite)
                ScreenshotAutoShelfTests.run(suite)
                ScreenshotScrollingCaptureTests.run(suite)
                ScreenshotAttachedCaptureTests.run(suite)
                ScreenCaptureToolPickerTests.run(suite)
            }),
            ("recorder", {
                RecorderGIFWriterTests.run(suite)
                RecorderFastGIFWriterTests.run(suite)
                RecorderFeatureTests.run(suite)
                RecorderZoomAimingTests.run(suite)
                RecorderExportSpeedTests.run(suite)
                RecorderExportControlsTests.run(suite)
                RecorderExportRenderingTests.run(suite)
                RecorderFastGIFExportTests.run(suite)
            }),
            ("command-bar", {
                CommandBarFeatureTests.run(suite)
                CommandBarSelectionTests.run(suite)
            }),
            ("transient-paste", { TransientPasteTests.run(suite) }),
            ("notch-music", { NotchMusicExtrasTests.run(suite) }),
            ("notch", {
                NotchTests.run(suite)
                NotchCompactTests.run(suite)
                NotchCapsuleTests.run(suite)
                PlainTextLineMoverTests.run(suite)
                NotchVolumeKeyTests.run(suite)
                NotchSettingsTabRowTests.run(suite)
                NotchPresentationProbeArgumentTests.run(suite)
            }),
            ("switcher-model", { SwitcherModelFeatureTests.run(suite) }),
            ("notch-level", { NotchSliderEditingTests.run(suite) }),
            ("agents", { NotchAgentTests.run(suite) }),
            ("features", {
                FeatureCatalogTests.run(suite)
                MenuPanelSectionGateContract.run(suite)
                StartupGatingTests.run(suite)
            }),
            ("shortcut-clearing", { ShortcutClearingTests.run(suite) }),
            ("utilities", {
                UtilitiesFeatureTests.run(suite)
                TextSnippetExpansionTests.run(suite)
                QuickTogglesAlertTests.run(suite)
                QuickTogglesQuitAllTests.run(suite)
                QuitAppsRuntimeTests.run(suite)
                PortManagerRefreshTests.run(suite)
            }),
            ("settings", {
                SettingsFeatureTests.run(suite)
                SettingsSearchCoverageTests.run(suite)
                RadialFilePickerTests.run(suite)
                SettingsWindowTests.run { suite.expect($0, $1) }
                NotchSettingsChoiceTests.run(suite)
                MonitorTokenTests.run(suite)
            }),
            ("feature-hub-layout", { FeatureHubLayoutTests.run(suite) }),
            ("display-restoration", {
                DisplayRestorationTests.run(suite)
                BrightnessStepTests.run(suite)
                BrightnessKeyRoutingTests.run(suite)
            }),
            ("display-studio", {
                DisplayStudioTests.run(suite)
            }),
            ("key-remapper", {
                KeyRemapperTests.run(suite)
            }),
            ("magic-mouse-pro", {
                MagicMouseProTests.run(suite)
            }),
            ("performance-studio", {
                PerformanceStudioTests.run(suite)
            }),
            ("system-inspector", {
                SystemInspectorTests.run(suite)
            }),
            ("swiss-army", {
                SwissArmyTests.run(suite)
            }),
            ("tactile-audio", {
                TactileAudioTests.run(suite)
            }),
            ("battery-charge-limit", {
                BatteryChargeLimitTests.run(suite)
            }),
            ("thermal-disk-health", {
                ThermalAndDiskHealthTests.run(suite)
            }),
            ("menubar-organizer", {
                MenuBarOrganizerTests.run(suite)
            }),
            ("workspace-profiles", {
                WorkspaceProfileTests.run(suite)
            }),
            ("speaker-volume", {
                DisplaySpeakerVolumeTests.run(suite)
                MonitorVolumeKeySettingsTests.run(suite)
            }),
            ("software-dimming", { SoftwareDimmingRouteTests.run { suite.expect($0, $1) } }),
            ("capture", {
                ScreenshotSelectionRefreshContract.run(suite)
                ScreenshotCountdownTests.run(suite)
            }),
            ("keyboard", {
                KeyboardFeatureTests.run(suite)
                AssistiveKeyboardTests.run(suite)
                ScreenshotToolShortcutTests.run(suite)
            }),
            ("storage", {
                RecentCaptureStoreTests.run(suite)
                RecorderPresetImageStoreTests.run(suite)
                StorageFeatureTests.run(suite)
                ScratchpadStoreContractTests.run(suite)
            }),
            ("quit-protection", {
                QuitProtectionHUD.progressChecks(suite)
                QuitProtectionRoutingContract.QuitProtectionService.routingChecks(suite)
                QuitProtectionRoutingContract.QuitProtectionService.tapRecoveryChecks(suite)
            }),
            ("scratchpad", { ScratchpadMarkTests.run { suite.expect($0, $1) } }),
            ("recording", {
                RecorderPreparationTests.run(suite)
                RecorderSampleTimingTests.run(suite)
                RecorderWriterTests.run(suite)
                RecorderExportChipTests.run { suite.expect($0, $1) }
            }),
            ("network", {
                NetworkFeatureTests.run(suite)
                SpeedTestTests.run(suite)
                NetworkAddressTests.run { suite.expect($0, $1) }
            }),
            ("app-updates", {
                AppUpdateHandoffTests.run(suite)
                AppUpdatesContract.run(suite)
                AppUpdateRulesContract.run(suite)
            }),
            ("localization", {
                LocalizationTests.run(suite)
                LocalizationFeatureContractTests.run(suite)
            }),
            ("cleaner", {
                CleanerEligibilityTests.run(suite)
                CleanerLastRunContract.run(suite)
                CleanerScanFlowTests.run(suite)
                CleanerLayoutTests.run(suite)
            }),
            ("homebrew-filter", { PanelHomebrewFilterPickerTests.run(suite) }),
            ("uninstaller", {
                HomebrewOwnershipTests.run(suite)
                HomebrewOperationLogRetentionTests.run(suite)
                UninstallerFlowTests.run(suite)
                UninstallerTrashTests.run(suite)
                UninstallerBulkSelectionTests.run(suite)
                MixedStateCheckboxTests.run(suite)
                UninstallerCommandBarCleanupTests.run(suite)
                SelfUninstallContract.run(suite)
            }),
            ("force-quit", { ProcessForceQuitTests.run(suite) }),
            ("launcher", { QuickLauncherContract.run(suite) }),
            ("dock-autohide", {
                DockPreviewPositionTests.run(suite)
                DockPreviewScrollTests.run(suite)
                DockAutohideHoldTests.run(suite)
                DockPreviewFrameRestorationTests.run(suite)
            }),
            ("spaces-order", { SpacesOrderTests.run(suite) }),
            ("switcher", {
                SwitcherHoverSelectionTests.run(suite)
                SwitcherAllWindowsTests.run(suite)
                AXWindowResolverTests.run(suite)
                SwitcherSearchLayoutTests.run(suite)
                SwitcherScrollContract.run(suite)
                SwitcherActivationTests.run(suite)
                AXHiddenSpaceLookupTests.run(suite)
                SwitcherWindowCloseTests.run(suite)
                WindowServerCaptureContract.run(suite)
            }),
            ("keep-awake", {
                KeepAwakeCatalogContract.run(suite)
                MenuPanelToggleLabelContract.run(suite)
                KeepAwakeLidSleepTests.run { suite.expect($0, $1) }
                KeepAwakeTimerHandoffTests.run { suite.expect($0, $1) }
            }),
            ("wallpaper", {
                WallpaperContract.run(suite)
                WallpaperThumbnailTests.run(suite)
            }),
            ("emoji", { CommandBarEmojiContract.run(suite) }),
        ]
        var selected = Set<String>()
        var listOnly = false
        for argument in CommandLine.arguments.dropFirst() {
            if argument == "--list" {
                listOnly = true
                continue
            }
            guard argument.hasPrefix("--suite="),
                  groups.contains(where: { $0.0 == String(argument.dropFirst(8)) }) else {
                fputs("Unknown test selection: \(argument)\n", stderr)
                exit(2)
            }
            selected.insert(String(argument.dropFirst(8)))
        }
        if listOnly {
            groups.forEach { print($0.0) }
            exit(0)
        }
        // Focused notch subsets already run within notch. Do not repeat their
        // stateful native controls and adapter fixtures in an unfiltered pass.
        for (name, body) in groups where (selected.isEmpty && !["notch-music", "notch-level"].contains(name)) || selected.contains(name) {
            suite.run(name, body)
        }
        suite.finish()
    }
}

private enum PeripheralAndDiscoveryRegressionTests {
    static func run(_ suite: TestSuite) {
        // Word-boundary UPS classification: must match real UPS names without false-matching
        // unrelated words containing "ups" ("groups", "setups", "cups", "popups").
        for upsName in ["APC Back-UPS 600", "Smart-UPS 1500", "Eaton UPS", "CyberPower CP1500"] {
            suite.expect(PeripheralBatterySupport.kind(product: upsName,
                                                       primaryUsagePage: nil,
                                                       primaryUsage: nil,
                                                       usagePairs: []) == .ups,
                         "UPS word-boundary classifier recognizes \(upsName)")
        }
        for nonUPSName in ["My Groups Accessory", "Desk Setups Hub", "Coffee Cups Warmer", "Popups Blocker"] {
            suite.expect(PeripheralBatterySupport.kind(product: nonUPSName,
                                                       primaryUsagePage: nil,
                                                       primaryUsage: nil,
                                                       usagePairs: []) == .device,
                         "UPS word-boundary classifier does not misclassify \(nonUPSName)")
        }

        // Apple Continuity proximity packet header validation (bytes[1] >= 0x19 && bytes[2] == 0x01)
        let shortLengthPacket = Data([0x4C, 0x00, 0x07, 0x10, 0x01, 0x0E, 0x20, 0x00, 0x98, 0x57, 0x00])
        suite.expect(PeripheralBatterySupport.parseAppleProximityPacket(shortLengthPacket) == nil,
                     "Apple Continuity decoder rejects proximity packet with length byte < 0x19")
        let wrongSubtypePacket = Data([0x4C, 0x00, 0x07, 0x19, 0x02, 0x0E, 0x20, 0x00, 0x98, 0x57, 0x00])
        suite.expect(PeripheralBatterySupport.parseAppleProximityPacket(wrongSubtypePacket) == nil,
                     "Apple Continuity decoder rejects proximity packet with subtype byte != 0x01")
        let validPacket = Data([0x4C, 0x00, 0x07, 0x19, 0x01, 0x0E, 0x20, 0x00, 0x98, 0x57, 0x00])
        suite.expect(PeripheralBatterySupport.parseAppleProximityPacket(validPacket)?.lowestPercent == 70,
                     "Apple Continuity decoder accepts valid proximity packet with length >= 0x19 and subtype 0x01")

        // PeripheralBatterySampler.uniqueDevices merges isCharging and non-empty components
        let hidAirPods = PeripheralBatteryDevice(
            id: "SerialNumber:AP1",
            name: "AirPods Pro",
            percent: 82,
            kind: .audio,
            isCharging: true,
            components: []
        )
        let btAirPods = PeripheralBatteryDevice(
            id: "Bluetooth:AA:BB:CC:DD:EE:FF",
            name: "AirPods Pro",
            percent: 80,
            kind: .audio,
            isCharging: false,
            components: [
                BatteryComponentReading(label: "L", percent: 80, isCharging: true),
                BatteryComponentReading(label: "R", percent: 85, isCharging: false),
            ]
        )
        let merged = PeripheralBatterySampler.uniqueDevices(from: [hidAirPods, btAirPods])
        suite.expect(merged.count == 1
                     && merged[0].isCharging == true
                     && merged[0].components.count == 2
                     && merged[0].components[0].isCharging == true,
                     "uniqueDevices merges isCharging and non-empty components across duplicate sources")

        // iOS UDID validation: reject leading/trailing hyphens and >64 chars
        let udidInput = """
        -00008110001234567890 (USB)
        00008110001234567890- (USB)
        \(String(repeating: "a", count: 65)) (USB)
        00008110-0012345678901234 (Network)
        00008110-0012345678901234 (USB)
        """
        let parsedUDIDs = IOSDeviceBatterySampler.parseDeviceIDs(udidInput)
        suite.expect(parsedUDIDs == [IOSDeviceBatterySampler.DiscoveredUDID(udid: "00008110-0012345678901234", isNetwork: false)],
                     "parseDeviceIDs rejects leading/trailing hyphens and >64-char UDIDs while preferring USB")

        // Bonjour Wi-Fi device count parser
        let bonjourOutput = """
        Timestamp     A/R    Flags  if Domain               Service Type         Instance Name
        12:00:00.000  Add        2   4 local.               _apple-mobdev2._tcp. aa:bb:cc:dd:ee:ff@fe80::1
        12:00:00.100  Add        2   4 local.               _apple-mobdev2._tcp. aa:bb:cc:dd:ee:ff@fe80::1
        12:00:00.200  Add        2   4 local.               _apple-mobdev2._tcp. 11:22:33:44:55:66@fe80::2
        """
        suite.expect(IOSDeviceBatterySampler.parseBonjourWiFiDeviceCount(bonjourOutput) == 2,
                     "Bonjour Wi-Fi parser counts unique _apple-mobdev2._tcp instances")
    }
}
