// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import Foundation

final class MacPortsManager: ObservableObject {
    static let shared = MacPortsManager()

    @Published private(set) var portPath: String?
    @Published private(set) var installed: [MacPortsPackage] = []
    @Published private(set) var outdatedByName: [String: MacPortsUpdate] = [:]
    @Published private(set) var searchResults: [MacPortsPackage] = []
    @Published private(set) var selectedPackage: MacPortsPackage?
    @Published private(set) var isLoadingInstalled = false
    @Published private(set) var isLoadingOutdated = false
    @Published private(set) var isSearching = false
    @Published private(set) var isLoadingDetails = false
    @Published private(set) var isShellConfigured = true
    @Published private(set) var didOpenShellConfig = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var lastTerminalCommand: String?

    private let workQueue = DispatchQueue(label: "com.vorssaint.macports", qos: .userInitiated)
    private let searchProcessLock = NSLock()
    private var activeSearchProcess: Process?
    private var searchGeneration = 0
    private var detailsGeneration = 0
    private var outdatedGeneration = 0
    private var awaitingTerminalRefresh = false
    private var activationObserver: NSObjectProtocol?

    var isBusy: Bool {
        isLoadingInstalled || isSearching || isLoadingDetails
    }

    var requestedCount: Int {
        installed.filter(\.isRequested).count
    }

    var outdatedCount: Int {
        outdatedByName.count
    }

    var inactiveCount: Int {
        installed.filter { !$0.isActive || $0.hasInactiveVersions }.count
    }

    var leavesCount: Int {
        installed.filter(\.isLeaf).count
    }

    var cleanupCount: Int {
        installed.filter(\.needsCleanup).count
    }

    private init() {
        portPath = Self.detectPortPath()
        refreshShellConfigurationStatus()
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.awaitingTerminalRefresh else { return }
            self.awaitingTerminalRefresh = false
            self.refreshInstalled()
            self.refreshShellConfigurationStatus()
        }
    }

    deinit {
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
        }
    }

    static func detectPortPath() -> String? {
        MacPortsCommandBuilder.candidatePaths.first {
            FileManager.default.isExecutableFile(atPath: $0)
        }
    }

    func refreshShellConfigurationStatus() {
        guard portPath != nil else {
            isShellConfigured = true
            return
        }
        let profiles = HomebrewCommandBuilder.shellProfilePathsToCheck()
        let configured = profiles.contains { path in
            guard let content = try? String(contentsOfFile: path, encoding: .utf8) else { return false }
            return MacPortsCommandBuilder.isShellProfileConfigured(contents: content)
        }
        isShellConfigured = configured
        if configured { didOpenShellConfig = false }
    }

    func openShellConfiguration() {
        guard let path = portPath ?? Self.detectPortPath() else { return }
        let cmd = MacPortsCommandBuilder.shellConfigCommand(portPath: path)
        openRawCommandInTerminal(cmd, displayCommand: cmd)
        didOpenShellConfig = true
    }

    func refreshInstalled() {
        guard let path = Self.detectPortPath() else {
            portPath = nil
            installed = []
            outdatedByName = [:]
            searchResults = []
            selectedPackage = nil
            isLoadingInstalled = false
            isLoadingOutdated = false
            isShellConfigured = true
            errorMessage = nil
            return
        }
        portPath = path
        refreshShellConfigurationStatus()
        isLoadingInstalled = true
        errorMessage = nil

        let installedCmd = MacPortsCommandBuilder.installed(portPath: path)
        let requestedCmd = MacPortsCommandBuilder.requested(portPath: path)
        let leavesCmd = MacPortsCommandBuilder.leaves(portPath: path)

        workQueue.async { [weak self] in
            let installedResult = BoundedProcessRunner.run(installedCmd.executable,
                                                           installedCmd.arguments,
                                                           timeout: 30,
                                                           maxOutputBytes: 8 * 1024 * 1024)
            let installedText = String(decoding: installedResult.output, as: UTF8.self)
            guard installedResult.status == 0 else {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isLoadingInstalled = false
                    self.errorMessage = installedText.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                return
            }

            let requestedResult = BoundedProcessRunner.run(requestedCmd.executable,
                                                           requestedCmd.arguments,
                                                           timeout: 20,
                                                           maxOutputBytes: 4 * 1024 * 1024)
            let leavesResult = BoundedProcessRunner.run(leavesCmd.executable,
                                                        leavesCmd.arguments,
                                                        timeout: 20,
                                                        maxOutputBytes: 4 * 1024 * 1024)

            let requestedNames = requestedResult.status == 0
                ? MacPortsParser.parsePortList(String(decoding: requestedResult.output, as: UTF8.self))
                : []
            let leafNames = leavesResult.status == 0
                ? MacPortsParser.parsePortList(String(decoding: leavesResult.output, as: UTF8.self))
                : []

            let enriched = MacPortsParser.parseInstalled(installedText).map { pkg -> MacPortsPackage in
                var copy = pkg
                copy.isRequested = requestedNames.contains(pkg.name)
                copy.isLeaf = leafNames.contains(pkg.name)
                return copy
            }

            DispatchQueue.main.async {
                guard let self else { return }
                self.isLoadingInstalled = false
                self.installed = enriched.map(self.applyingOutdated)
                if let selected = self.selectedPackage,
                   let match = self.installed.first(where: { $0.name == selected.name }) {
                    var merged = match
                    merged.desc = selected.desc ?? merged.desc
                    merged.homepage = selected.homepage ?? merged.homepage
                    merged.categories = selected.categories ?? merged.categories
                    merged.license = selected.license ?? merged.license
                    merged.availableVariants = selected.availableVariants.isEmpty ? merged.availableVariants : selected.availableVariants
                    merged.libraryDependencies = selected.libraryDependencies.isEmpty ? merged.libraryDependencies : selected.libraryDependencies
                    merged.runtimeDependencies = selected.runtimeDependencies.isEmpty ? merged.runtimeDependencies : selected.runtimeDependencies
                    self.selectedPackage = merged
                }
                self.refreshOutdated(portPath: path)
            }
        }
    }

    private func refreshOutdated(portPath: String) {
        outdatedGeneration += 1
        let generation = outdatedGeneration
        isLoadingOutdated = true
        let command = MacPortsCommandBuilder.outdated(portPath: portPath)
        run(command, timeout: 30) { [weak self] status, output in
            DispatchQueue.main.async {
                guard let self, generation == self.outdatedGeneration else { return }
                self.isLoadingOutdated = false
                guard status == 0 else { return }
                self.outdatedByName = MacPortsParser.parseOutdated(output)
                self.installed = self.installed.map(self.applyingOutdated)
                self.searchResults = self.searchResults.map(self.applyingOutdated)
                if let selected = self.selectedPackage {
                    self.selectedPackage = self.applyingOutdated(selected)
                }
            }
        }
    }

    func search(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        cancelSearch()
        guard !trimmed.isEmpty else {
            searchResults = []
            return
        }
        guard let path = portPath ?? Self.detectPortPath() else {
            portPath = nil
            searchResults = []
            return
        }
        portPath = path
        searchGeneration += 1
        let generation = searchGeneration
        isSearching = true
        errorMessage = nil
        let command = MacPortsCommandBuilder.search(portPath: path, query: trimmed)

        workQueue.async { [weak self] in
            guard let self else { return }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: command.executable)
            process.arguments = command.arguments
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe

            self.searchProcessLock.lock()
            self.activeSearchProcess = process
            self.searchProcessLock.unlock()

            var outputData = Data()
            var status: Int32 = -1
            do {
                try process.run()
                outputData = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                status = process.terminationStatus
            } catch {
                status = -1
            }

            self.searchProcessLock.lock()
            if self.activeSearchProcess === process {
                self.activeSearchProcess = nil
            }
            self.searchProcessLock.unlock()

            let output = String(decoding: outputData, as: UTF8.self)
            DispatchQueue.main.async {
                guard generation == self.searchGeneration else { return }
                self.isSearching = false
                if status == 0 {
                    let parsed = MacPortsParser.parseSearch(output, query: trimmed, installed: self.installed)
                    self.searchResults = parsed.map(self.applyingOutdated)
                } else {
                    self.searchResults = []
                    let message = output.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !message.isEmpty && !message.localizedCaseInsensitiveContains("No match for") {
                        self.errorMessage = message
                    }
                }
            }
        }
    }

    func cancelSearch() {
        searchGeneration += 1
        searchProcessLock.lock()
        let proc = activeSearchProcess
        activeSearchProcess = nil
        searchProcessLock.unlock()
        if let proc, proc.isRunning {
            proc.terminate()
        }
        isSearching = false
    }

    func clearSearchResults() {
        cancelSearch()
        searchResults = []
    }

    func select(_ package: MacPortsPackage) {
        selectedPackage = applyingOutdated(package)
        guard let path = portPath ?? Self.detectPortPath(),
              MacPortsCommandBuilder.isValidPortName(package.name) else { return }
        detailsGeneration += 1
        let generation = detailsGeneration
        isLoadingDetails = true
        let command = MacPortsCommandBuilder.info(portPath: path, name: package.name)
        run(command, timeout: 15) { [weak self] status, output in
            DispatchQueue.main.async {
                guard let self, generation == self.detailsGeneration else { return }
                self.isLoadingDetails = false
                guard status == 0 else { return }
                let enriched = MacPortsParser.parseInfo(output, existing: self.applyingOutdated(package))
                self.selectedPackage = enriched
            }
        }
    }

    func selectByName(_ name: String) {
        guard MacPortsCommandBuilder.isValidPortName(name) else { return }
        if let existing = installed.first(where: { $0.name == name })
            ?? searchResults.first(where: { $0.name == name }) {
            select(existing)
        } else {
            let stub = MacPortsPackage(name: name, version: nil, variants: nil,
                                       isActive: false, isInstalled: false)
            select(stub)
        }
    }

    func clearSelection() {
        detailsGeneration += 1
        selectedPackage = nil
        isLoadingDetails = false
    }

    func commandText(for action: MacPortsPendingAction) -> String? {
        guard let path = portPath ?? Self.detectPortPath() else { return nil }
        return MacPortsCommandBuilder.shellCommand(for: action, portPath: path)
    }

    func performInTerminal(_ action: MacPortsPendingAction) {
        guard let raw = commandText(for: action) else { return }
        let wrapped = MacPortsCommandBuilder.terminalExecutionCommand(raw)
        openRawCommandInTerminal(wrapped, displayCommand: raw)
    }

    func copyCommand(_ command: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
    }

    func openInstallPage() {
        NSWorkspace.shared.open(MacPortsCommandBuilder.installPageURL)
    }

    private func openRawCommandInTerminal(_ command: String, displayCommand: String) {
        do {
            let scriptURL = try HomebrewTerminalScript.write(command: command)
            NSWorkspace.shared.open(scriptURL)
            lastTerminalCommand = displayCommand
            awaitingTerminalRefresh = true
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func applyingOutdated(_ package: MacPortsPackage) -> MacPortsPackage {
        var copy = package
        copy.update = outdatedByName[package.name]
        return copy
    }

    private func run(_ command: MacPortsCommand,
                     timeout: TimeInterval,
                     completion: @escaping (Int32, String) -> Void) {
        workQueue.async {
            let result = BoundedProcessRunner.run(command.executable,
                                                  command.arguments,
                                                  timeout: timeout,
                                                  maxOutputBytes: 8 * 1024 * 1024)
            let text = String(decoding: result.output, as: UTF8.self)
            completion(result.status, text)
        }
    }
}
