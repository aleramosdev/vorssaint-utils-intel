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
    @Published private(set) var errorMessage: String?
    @Published private(set) var lastTerminalCommand: String?

    private let workQueue = DispatchQueue(label: "com.vorssaint.macports", qos: .userInitiated)
    private var searchGeneration = 0
    private var detailsGeneration = 0
    private var outdatedGeneration = 0

    var isBusy: Bool {
        isLoadingInstalled || isSearching || isLoadingDetails
    }

    var outdatedCount: Int {
        outdatedByName.count
    }

    private init() {
        portPath = Self.detectPortPath()
    }

    static func detectPortPath() -> String? {
        MacPortsCommandBuilder.candidatePaths.first {
            FileManager.default.isExecutableFile(atPath: $0)
        }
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
            errorMessage = nil
            return
        }
        portPath = path
        isLoadingInstalled = true
        errorMessage = nil
        let command = MacPortsCommandBuilder.installed(portPath: path)
        run(command, timeout: 30) { [weak self] status, output in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isLoadingInstalled = false
                guard status == 0 else {
                    self.errorMessage = output.trimmingCharacters(in: .whitespacesAndNewlines)
                    return
                }
                let parsed = MacPortsParser.parseInstalled(output)
                self.installed = parsed.map(self.applyingOutdated)
                if let selected = self.selectedPackage,
                   let match = self.installed.first(where: { $0.name == selected.name }) {
                    var merged = match
                    merged.desc = selected.desc ?? merged.desc
                    merged.homepage = selected.homepage ?? merged.homepage
                    merged.categories = selected.categories ?? merged.categories
                    merged.license = selected.license ?? merged.license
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
        run(command, timeout: 45) { [weak self] status, output in
            DispatchQueue.main.async {
                guard let self, generation == self.searchGeneration else { return }
                self.isSearching = false
                if status == 0 {
                    let parsed = MacPortsParser.parseSearch(output, installed: self.installed)
                    self.searchResults = parsed.map(self.applyingOutdated)
                } else {
                    self.searchResults = []
                    let message = output.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !message.localizedCaseInsensitiveContains("No match for") {
                        self.errorMessage = message
                    }
                }
            }
        }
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

    func clearSelection() {
        detailsGeneration += 1
        selectedPackage = nil
        isLoadingDetails = false
    }

    func runSelfupdateInTerminal() {
        guard let path = portPath ?? Self.detectPortPath() else { return }
        openInTerminal(MacPortsCommandBuilder.selfupdateShellCommand(portPath: path))
    }

    func runUpgradeOutdatedInTerminal() {
        guard let path = portPath ?? Self.detectPortPath() else { return }
        openInTerminal(MacPortsCommandBuilder.upgradeOutdatedShellCommand(portPath: path))
    }

    func runInstallInTerminal(_ package: MacPortsPackage) {
        guard let path = portPath ?? Self.detectPortPath(),
              let cmd = MacPortsCommandBuilder.installShellCommand(portPath: path, name: package.name) else { return }
        openInTerminal(cmd)
    }

    func runUninstallInTerminal(_ package: MacPortsPackage) {
        guard let path = portPath ?? Self.detectPortPath(),
              let cmd = MacPortsCommandBuilder.uninstallShellCommand(portPath: path, name: package.name) else { return }
        openInTerminal(cmd)
    }

    func runUpgradeInTerminal(_ package: MacPortsPackage) {
        guard let path = portPath ?? Self.detectPortPath(),
              let cmd = MacPortsCommandBuilder.upgradeShellCommand(portPath: path, name: package.name) else { return }
        openInTerminal(cmd)
    }

    func openInstallPage() {
        NSWorkspace.shared.open(MacPortsCommandBuilder.installPageURL)
    }

    private func openInTerminal(_ command: String) {
        do {
            let scriptURL = try HomebrewTerminalScript.write(command: command)
            NSWorkspace.shared.open(scriptURL)
            lastTerminalCommand = command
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
