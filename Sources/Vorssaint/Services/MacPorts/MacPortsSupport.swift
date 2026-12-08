// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct MacPortsPackage: Identifiable, Hashable {
    let name: String
    var version: String?
    var variants: String?
    var isActive: Bool
    var isInstalled: Bool
    var categories: String?
    var desc: String?
    var homepage: String?
    var license: String?
    var update: MacPortsUpdate?

    var id: String { name }
    var hasUpdateAvailable: Bool { update != nil }

    var versionText: String? {
        guard let version, !version.isEmpty else { return nil }
        return version
    }
}

struct MacPortsUpdate: Hashable {
    let name: String
    let installedVersion: String
    let latestVersion: String

    var versionSummary: String {
        "\(installedVersion) -> \(latestVersion)"
    }
}

struct MacPortsCommand: Equatable {
    let executable: String
    let arguments: [String]
}

enum MacPortsCommandBuilder {
    static let candidatePaths = ["/opt/local/bin/port"]
    static let installPageURL = URL(string: "https://www.macports.org/install.php")!

    static func isValidPortName(_ name: String) -> Bool {
        guard !name.isEmpty,
              !name.hasPrefix("-"),
              !name.contains(".."),
              !name.contains("/") else { return false }
        return name.range(of: #"^[A-Za-z0-9][A-Za-z0-9._+-]*$"#,
                          options: .regularExpression) != nil
    }

    static func installed(portPath: String) -> MacPortsCommand {
        MacPortsCommand(executable: portPath, arguments: ["installed"])
    }

    static func outdated(portPath: String) -> MacPortsCommand {
        MacPortsCommand(executable: portPath, arguments: ["outdated"])
    }

    static func search(portPath: String, query: String) -> MacPortsCommand {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = trimmed.contains("*") ? trimmed : "*\(trimmed)*"
        return MacPortsCommand(executable: portPath, arguments: ["search", "--line", "--glob", pattern])
    }

    static func info(portPath: String, name: String) -> MacPortsCommand {
        MacPortsCommand(executable: portPath, arguments: ["info", name])
    }

    static func selfupdateShellCommand(portPath: String) -> String {
        "sudo \(HomebrewCommandBuilder.shellQuote(portPath)) selfupdate"
    }

    static func upgradeOutdatedShellCommand(portPath: String) -> String {
        "sudo \(HomebrewCommandBuilder.shellQuote(portPath)) upgrade outdated"
    }

    static func installShellCommand(portPath: String, name: String) -> String? {
        guard isValidPortName(name) else { return nil }
        return "sudo \(HomebrewCommandBuilder.shellQuote(portPath)) install \(HomebrewCommandBuilder.shellQuote(name))"
    }

    static func uninstallShellCommand(portPath: String, name: String) -> String? {
        guard isValidPortName(name) else { return nil }
        return "sudo \(HomebrewCommandBuilder.shellQuote(portPath)) uninstall \(HomebrewCommandBuilder.shellQuote(name))"
    }

    static func upgradeShellCommand(portPath: String, name: String) -> String? {
        guard isValidPortName(name) else { return nil }
        return "sudo \(HomebrewCommandBuilder.shellQuote(portPath)) upgrade \(HomebrewCommandBuilder.shellQuote(name))"
    }
}

enum MacPortsParser {
    /// Parses `port installed` output. When multiple versions of the same port
    /// are installed, prefers the `(active)` entry so each port appears once.
    static func parseInstalled(_ output: String) -> [MacPortsPackage] {
        var byName: [String: MacPortsPackage] = [:]
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty,
                  !line.hasPrefix("The following ports"),
                  !line.hasPrefix("None of the specified ports") else { continue }
            guard let atIndex = line.firstIndex(of: "@") else { continue }
            let name = String(line[..<atIndex]).trimmingCharacters(in: .whitespaces)
            guard MacPortsCommandBuilder.isValidPortName(name) else { continue }
            var rest = String(line[line.index(after: atIndex)...]).trimmingCharacters(in: .whitespaces)
            let isActive = rest.hasSuffix("(active)")
            if isActive {
                rest = rest.replacingOccurrences(of: "(active)", with: "")
                    .trimmingCharacters(in: .whitespaces)
            }
            let version: String
            let variants: String?
            if let plusIndex = rest.firstIndex(of: "+") {
                version = String(rest[..<plusIndex])
                variants = String(rest[plusIndex...])
            } else {
                version = rest
                variants = nil
            }
            let candidate = MacPortsPackage(
                name: name,
                version: version.isEmpty ? nil : version,
                variants: variants,
                isActive: isActive,
                isInstalled: true,
                categories: nil,
                desc: nil,
                homepage: nil,
                license: nil,
                update: nil
            )
            if let existing = byName[name], existing.isActive && !candidate.isActive {
                continue
            }
            byName[name] = candidate
        }
        return byName.values.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    /// Parses `port outdated` lines of the form: `curl  8.22.0_0 < 8.23.0_2`
    static func parseOutdated(_ output: String) -> [String: MacPortsUpdate] {
        var updates: [String: MacPortsUpdate] = [:]
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty,
                  !line.hasPrefix("The following installed ports"),
                  !line.hasPrefix("No installed ports") else { continue }
            guard let ltRange = line.range(of: " < ") else { continue }
            let left = String(line[..<ltRange.lowerBound]).trimmingCharacters(in: .whitespaces)
            let latest = String(line[ltRange.upperBound...]).trimmingCharacters(in: .whitespaces)
            let parts = left.split(whereSeparator: \.isWhitespace)
            guard parts.count >= 2 else { continue }
            let name = String(parts[0])
            let installedVersion = String(parts[1])
            guard MacPortsCommandBuilder.isValidPortName(name), !latest.isEmpty else { continue }
            updates[name] = MacPortsUpdate(name: name,
                                           installedVersion: installedVersion,
                                           latestVersion: latest)
        }
        return updates
    }

    /// Parses `port search --line` tab-separated output (`name\tversion\tcategories\tdescription`).
    static func parseSearch(_ output: String,
                            installed: [MacPortsPackage]) -> [MacPortsPackage] {
        let installedByName = Dictionary(uniqueKeysWithValues: installed.map { ($0.name, $0) })
        var results: [MacPortsPackage] = []
        var seen: Set<String> = []
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .newlines)
            guard !line.isEmpty,
                  !line.hasPrefix("No match for") else { continue }
            let columns = line.components(separatedBy: "\t")
            guard columns.count >= 2 else { continue }
            let name = columns[0].trimmingCharacters(in: .whitespaces)
            guard MacPortsCommandBuilder.isValidPortName(name), seen.insert(name).inserted else { continue }
            let version = columns[1].trimmingCharacters(in: .whitespaces)
            let categories = columns.count >= 3 ? columns[2].trimmingCharacters(in: .whitespaces) : nil
            let desc = columns.count >= 4 ? columns[3...].joined(separator: " ").trimmingCharacters(in: .whitespaces) : nil

            if var current = installedByName[name] {
                if current.categories == nil || current.categories?.isEmpty == true {
                    current.categories = categories
                }
                if current.desc == nil || current.desc?.isEmpty == true {
                    current.desc = desc
                }
                results.append(current)
            } else {
                results.append(MacPortsPackage(
                    name: name,
                    version: version.isEmpty ? nil : version,
                    variants: nil,
                    isActive: false,
                    isInstalled: false,
                    categories: categories?.isEmpty == true ? nil : categories,
                    desc: desc?.isEmpty == true ? nil : desc,
                    homepage: nil,
                    license: nil,
                    update: nil
                ))
            }
        }
        return results
    }

    /// Enriches a package from `port info <name>` output.
    static func parseInfo(_ output: String, existing: MacPortsPackage) -> MacPortsPackage {
        var updated = existing
        var currentField: String?
        var fieldValues: [String: String] = [:]

        for rawLine in output.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                currentField = nil
                continue
            }
            if updated.categories == nil,
               trimmed.hasPrefix("\(existing.name) @"),
               let open = trimmed.firstIndex(of: "("),
               let close = trimmed.lastIndex(of: ")"),
               open < close {
                let cats = String(trimmed[trimmed.index(after: open)..<close])
                    .trimmingCharacters(in: .whitespaces)
                if !cats.isEmpty {
                    updated.categories = cats
                }
                continue
            }
            if rawLine.first?.isWhitespace == true, let field = currentField {
                let prev = fieldValues[field] ?? ""
                fieldValues[field] = prev.isEmpty ? trimmed : "\(prev) \(trimmed)"
                continue
            }
            if let colon = trimmed.firstIndex(of: ":") {
                let key = String(trimmed[..<colon]).trimmingCharacters(in: .whitespaces)
                let val = String(trimmed[trimmed.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                currentField = key
                if !val.isEmpty {
                    fieldValues[key] = val
                }
            } else {
                currentField = nil
            }
        }

        if let desc = fieldValues["Description"], !desc.isEmpty {
            updated.desc = desc
        }
        if let homepage = fieldValues["Homepage"], !homepage.isEmpty {
            updated.homepage = homepage
        }
        if let license = fieldValues["License"], !license.isEmpty {
            updated.license = license
        }
        return updated
    }

    static func updatesFirst(_ packages: [MacPortsPackage]) -> [MacPortsPackage] {
        packages.filter(\.hasUpdateAvailable) + packages.filter { !$0.hasUpdateAvailable }
    }
}

struct MacPortsStrings {
    let name: String
    let backendHomebrew: String
    let backendMacPorts: String
    let searchPlaceholder: String
    let searchButton: String
    let installedTitle: String
    let searchResultsTitle: String
    let refresh: String
    let selfupdate: String
    let updates: String
    let upgradeAll: String
    let install: String
    let uninstall: String
    let upgrade: String
    let activeBadge: String
    let installedBadge: String
    let notInstalledBadge: String
    let updateAvailableBadge: String
    let detailsTitle: String
    let noSelection: String
    let noPackages: String
    let searchEmpty: String
    let loading: String
    let versionLabel: String
    let variantsLabel: String
    let categoriesLabel: String
    let licenseLabel: String
    let homepageAction: String
    let terminalNotice: String
    let terminalOpenedFormat: String
    let intelAlternativeTitle: String
    let intelAlternativeBody: String
    let downloadMacPorts: String

    static func localized(_ language: AppLanguage) -> MacPortsStrings {
        switch language {
        case .ptBR:
            return MacPortsStrings(
                name: "MacPorts",
                backendHomebrew: "Homebrew",
                backendMacPorts: "MacPorts",
                searchPlaceholder: "Buscar ports…",
                searchButton: "Buscar",
                installedTitle: "Instalados",
                searchResultsTitle: "Resultados",
                refresh: "Atualizar lista",
                selfupdate: "Selfupdate",
                updates: "Atualizações",
                upgradeAll: "Atualizar tudo",
                install: "Instalar no Terminal",
                uninstall: "Desinstalar no Terminal",
                upgrade: "Atualizar no Terminal",
                activeBadge: "Ativo",
                installedBadge: "Instalado",
                notInstalledBadge: "Não instalado",
                updateAvailableBadge: "Atualização disponível",
                detailsTitle: "Detalhes do port",
                noSelection: "Selecione um port para ver versão, variantes, licença e ações.",
                noPackages: "Nenhum port encontrado.",
                searchEmpty: "Nenhum port corresponde à busca.",
                loading: "Carregando…",
                versionLabel: "Versão",
                variantsLabel: "Variantes",
                categoriesLabel: "Categorias",
                licenseLabel: "Licença",
                homepageAction: "Abrir site",
                terminalNotice: "Ações administrativas do MacPorts (sudo port) abrem no seu Terminal. O Vorssaint nunca captura sua senha.",
                terminalOpenedFormat: "Comando aberto no Terminal: %@",
                intelAlternativeTitle: "Usando Mac Intel sem Homebrew?",
                intelAlternativeBody: "Em Macs Intel com macOS recente, o MacPorts (/opt/local/bin/port) funciona nativamente e é detectado automaticamente aqui.",
                downloadMacPorts: "Baixar MacPorts"
            )
        default:
            return MacPortsStrings(
                name: "MacPorts",
                backendHomebrew: "Homebrew",
                backendMacPorts: "MacPorts",
                searchPlaceholder: "Search ports…",
                searchButton: "Search",
                installedTitle: "Installed",
                searchResultsTitle: "Results",
                refresh: "Refresh list",
                selfupdate: "Selfupdate",
                updates: "Updates",
                upgradeAll: "Upgrade all",
                install: "Install in Terminal",
                uninstall: "Uninstall in Terminal",
                upgrade: "Upgrade in Terminal",
                activeBadge: "Active",
                installedBadge: "Installed",
                notInstalledBadge: "Not installed",
                updateAvailableBadge: "Update available",
                detailsTitle: "Port details",
                noSelection: "Select a port to view its version, variants, license and actions.",
                noPackages: "No ports found.",
                searchEmpty: "No ports matched your search.",
                loading: "Loading…",
                versionLabel: "Version",
                variantsLabel: "Variants",
                categoriesLabel: "Categories",
                licenseLabel: "License",
                homepageAction: "Open homepage",
                terminalNotice: "Administrative MacPorts actions (sudo port) open in your Terminal. Vorssaint never captures your password.",
                terminalOpenedFormat: "Opened in Terminal: %@",
                intelAlternativeTitle: "On an Intel Mac without Homebrew?",
                intelAlternativeBody: "On Intel Macs running newer macOS, MacPorts (/opt/local/bin/port) works natively and is automatically detected here.",
                downloadMacPorts: "Get MacPorts"
            )
        }
    }
}
