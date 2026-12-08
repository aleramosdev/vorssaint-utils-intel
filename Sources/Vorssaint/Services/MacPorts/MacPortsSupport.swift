// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum MacPortsFilter: String, CaseIterable, Identifiable {
    case requested
    case all
    case outdated
    case cleanup

    var id: String { rawValue }
}

struct MacPortsPackage: Identifiable, Hashable {
    let name: String
    var version: String?
    var variants: String?
    var availableVariants: [String] = []
    var isActive: Bool
    var isInstalled: Bool
    var isRequested: Bool = false
    var isLeaf: Bool = false
    var hasInactiveVersions: Bool = false
    var inactiveCount: Int = 0
    var categories: String?
    var desc: String?
    var homepage: String?
    var license: String?
    var libraryDependencies: [String] = []
    var runtimeDependencies: [String] = []
    var update: MacPortsUpdate?

    var id: String { name }
    var hasUpdateAvailable: Bool { update != nil }
    var needsCleanup: Bool { !isActive || hasInactiveVersions || isLeaf }

    var versionText: String? {
        guard let version, !version.isEmpty else { return nil }
        return version
    }

    var allDependencies: [String] {
        var seen: Set<String> = []
        return (libraryDependencies + runtimeDependencies).filter { seen.insert($0).inserted }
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

enum MacPortsUpdateAdvice {
    private static let securityPorts: Set<String> = [
        "ca-certificates", "curl", "curl-ca-bundle", "gh", "git", "gnupg", "gnupg2",
        "gnutls", "kerberos5", "libressl", "libssh2", "nss", "openssh", "openssl",
        "openssl3", "sudo", "wget",
    ]

    static func isRecommended(portName: String) -> Bool {
        let lower = portName.lowercased()
        return securityPorts.contains(lower)
            || lower.hasPrefix("openssl")
            || lower.hasPrefix("python3")
            || lower.hasPrefix("gnupg")
    }
}

struct MacPortsCommand: Equatable {
    let executable: String
    let arguments: [String]
}

struct MacPortsPendingAction: Identifiable {
    enum Action: String {
        case install
        case uninstall
        case upgrade
        case upgradeAll
        case selfupdate
        case reclaim
        case uninstallInactive
        case uninstallLeaves
    }

    let action: Action
    let package: MacPortsPackage?

    var id: String { "\(action.rawValue):\(package?.name ?? "")" }

    init(action: Action, package: MacPortsPackage? = nil) {
        self.action = action
        self.package = package
    }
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

    static func requested(portPath: String) -> MacPortsCommand {
        MacPortsCommand(executable: portPath, arguments: ["echo", "requested"])
    }

    static func leaves(portPath: String) -> MacPortsCommand {
        MacPortsCommand(executable: portPath, arguments: ["echo", "leaves"])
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

    static func reclaimShellCommand(portPath: String) -> String {
        "sudo \(HomebrewCommandBuilder.shellQuote(portPath)) reclaim"
    }

    static func uninstallInactiveShellCommand(portPath: String) -> String {
        "sudo \(HomebrewCommandBuilder.shellQuote(portPath)) uninstall inactive"
    }

    static func uninstallLeavesShellCommand(portPath: String) -> String {
        "sudo \(HomebrewCommandBuilder.shellQuote(portPath)) uninstall leaves"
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

    static func shellCommand(for action: MacPortsPendingAction, portPath: String) -> String? {
        switch action.action {
        case .install:
            guard let pkg = action.package else { return nil }
            return installShellCommand(portPath: portPath, name: pkg.name)
        case .uninstall:
            guard let pkg = action.package else { return nil }
            return uninstallShellCommand(portPath: portPath, name: pkg.name)
        case .upgrade:
            guard let pkg = action.package else { return nil }
            return upgradeShellCommand(portPath: portPath, name: pkg.name)
        case .upgradeAll:
            return upgradeOutdatedShellCommand(portPath: portPath)
        case .selfupdate:
            return selfupdateShellCommand(portPath: portPath)
        case .reclaim:
            return reclaimShellCommand(portPath: portPath)
        case .uninstallInactive:
            return uninstallInactiveShellCommand(portPath: portPath)
        case .uninstallLeaves:
            return uninstallLeavesShellCommand(portPath: portPath)
        }
    }

    /// Wraps a MacPorts shell command so the user sees a clear header and final
    /// result in Terminal before returning to Vorssaint.
    static func terminalExecutionCommand(_ command: String) -> String {
        let banner = HomebrewCommandBuilder.shellQuote("▸ \(command)")
        let ok = HomebrewCommandBuilder.shellQuote("✓ Done. Return to Vorssaint to refresh your MacPorts list.")
        let fail = HomebrewCommandBuilder.shellQuote("✗ Command finished with an error. Review the output above.")
        return "echo \(banner); echo; if \(command); then echo; echo \(ok); else echo; echo \(fail); fi"
    }

    static func shellPathLine(shellPath: String = HomebrewCommandBuilder.currentShellPath) -> String {
        if URL(fileURLWithPath: shellPath).lastPathComponent == "fish" {
            return "fish_add_path /opt/local/bin /opt/local/sbin"
        }
        return #"export PATH="/opt/local/bin:/opt/local/sbin:$PATH""#
    }

    static func isShellProfileConfigured(contents: String) -> Bool {
        contents.contains("/opt/local/bin")
    }

    static func shellConfigCommand(portPath: String,
                                   homeDirectory: String = NSHomeDirectory(),
                                   shellPath: String = HomebrewCommandBuilder.currentShellPath) -> String {
        let profile = HomebrewCommandBuilder.shellProfilePath(homeDirectory: homeDirectory,
                                                              shellPath: shellPath)
        let profileDirectory = URL(fileURLWithPath: profile).deletingLastPathComponent().path
        let line = shellPathLine(shellPath: shellPath)
        let setup = [
            "PROFILE=\(HomebrewCommandBuilder.shellQuote(profile))",
            "LINE=\(HomebrewCommandBuilder.shellQuote(line))",
            "/bin/mkdir -p \(HomebrewCommandBuilder.shellQuote(profileDirectory))",
            #"/usr/bin/touch "$PROFILE""#,
            #"if /usr/bin/grep -qF "/opt/local/bin" "$PROFILE" 2>/dev/null; then echo "MacPorts PATH already configured in $PROFILE"; else { echo; echo "$LINE"; } >> "$PROFILE"; echo "Added MacPorts PATH to $PROFILE"; fi"#,
        ].joined(separator: "; ")
        return [
            "/bin/sh -c \(HomebrewCommandBuilder.shellQuote(setup))",
            "\(HomebrewCommandBuilder.shellQuote(portPath)) version",
        ].joined(separator: "; ")
    }
}

enum MacPortsParser {
    /// Parses `port installed` output. Deduplicates multiple versions of the
    /// same port by preferring the `(active)` entry while recording how many
    /// inactive versions remain installed on disk.
    static func parseInstalled(_ output: String) -> [MacPortsPackage] {
        var byName: [String: MacPortsPackage] = [:]
        var inactiveCounts: [String: Int] = [:]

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
            } else {
                inactiveCounts[name, default: 0] += 1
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

        return byName.values
            .map { package in
                var copy = package
                let count = inactiveCounts[package.name] ?? 0
                copy.inactiveCount = count
                copy.hasInactiveVersions = count > 0
                return copy
            }
            .sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
    }

    /// Parses `port echo requested`, `port echo leaves`, or `port echo inactive` output.
    static func parsePortList(_ output: String) -> Set<String> {
        var names: Set<String> = []
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            guard let first = line.split(whereSeparator: \.isWhitespace).first else { continue }
            let name = String(first)
            if MacPortsCommandBuilder.isValidPortName(name) {
                names.insert(name)
            }
        }
        return names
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

    /// Parses `port search --line` tab-separated output (`name\tversion\tcategories\tdescription`)
    /// and ranks exact/prefix matches above broad substring hits.
    static func parseSearch(_ output: String,
                            query: String = "",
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
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "*", with: "")
        guard !needle.isEmpty else { return results }
        return results.sorted { lhs, rhs in
            let lName = lhs.name.lowercased()
            let rName = rhs.name.lowercased()
            let lRank = lName == needle ? 0 : (lName.hasPrefix(needle) ? 1 : (lhs.isInstalled ? 2 : 3))
            let rRank = rName == needle ? 0 : (rName.hasPrefix(needle) ? 1 : (rhs.isInstalled ? 2 : 3))
            if lRank != rRank { return lRank < rRank }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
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
        if let variantsRaw = fieldValues["Variants"], !variantsRaw.isEmpty {
            updated.availableVariants = parseCommaList(variantsRaw)
        }
        if let libDeps = fieldValues["Library Dependencies"], !libDeps.isEmpty {
            updated.libraryDependencies = parseCommaList(libDeps)
        }
        if let runDeps = fieldValues["Runtime Dependencies"], !runDeps.isEmpty {
            updated.runtimeDependencies = parseCommaList(runDeps)
        }
        return updated
    }

    private static func parseCommaList(_ raw: String) -> [String] {
        raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func updatesFirst(_ packages: [MacPortsPackage]) -> [MacPortsPackage] {
        packages.filter(\.hasUpdateAvailable) + packages.filter { !$0.hasUpdateAvailable }
    }

    static func filtered(_ packages: [MacPortsPackage],
                         filter: MacPortsFilter,
                         localQuery: String = "") -> [MacPortsPackage] {
        let base: [MacPortsPackage]
        switch filter {
        case .requested:
            let req = packages.filter(\.isRequested)
            base = req.isEmpty ? packages : req
        case .all:
            base = packages
        case .outdated:
            base = packages.filter(\.hasUpdateAvailable)
        case .cleanup:
            base = packages.filter(\.needsCleanup)
        }
        let needle = localQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matched = needle.isEmpty ? base : base.filter { pkg in
            pkg.name.lowercased().contains(needle)
                || (pkg.desc?.lowercased().contains(needle) == true)
                || (pkg.categories?.lowercased().contains(needle) == true)
        }
        return updatesFirst(matched)
    }
}

struct MacPortsStrings {
    let name: String
    let panelCaption: String
    let backendHomebrew: String
    let backendMacPorts: String
    let searchPlaceholder: String
    let filterInstalledPlaceholder: String
    let searchButton: String
    let cancelSearch: String
    let filterRequested: String
    let filterAll: String
    let filterOutdated: String
    let filterCleanup: String
    let installedTitle: String
    let searchResultsTitle: String
    let refresh: String
    let selfupdate: String
    let reclaim: String
    let uninstallInactive: String
    let uninstallLeaves: String
    let updates: String
    let upgradeAll: String
    let install: String
    let uninstall: String
    let upgrade: String
    let copyCommand: String
    let copiedCommand: String
    let activeBadge: String
    let inactiveBadge: String
    let requestedBadge: String
    let dependencyBadge: String
    let leafBadge: String
    let installedBadge: String
    let notInstalledBadge: String
    let updateAvailableBadge: String
    let updateRecommendedBadge: String
    let updateOptionalBadge: String
    let detailsTitle: String
    let noSelection: String
    let noPackages: String
    let noCleanupNeeded: String
    let noOutdated: String
    let searchEmpty: String
    let loading: String
    let versionLabel: String
    let variantsLabel: String
    let availableVariantsLabel: String
    let categoriesLabel: String
    let licenseLabel: String
    let dependenciesLabel: String
    let homepageAction: String
    let terminalNotice: String
    let terminalOpenedFormat: String
    let shellSetupTitle: String
    let shellSetupBody: String
    let shellSetupOpened: String
    let shellSetupButton: String
    let confirmInstallTitle: String
    let confirmUninstallTitle: String
    let confirmUpgradeTitle: String
    let confirmUpgradeAllTitle: String
    let confirmSelfupdateTitle: String
    let confirmReclaimTitle: String
    let confirmActionBodyFormat: String
    let intelAlternativeTitle: String
    let intelAlternativeBody: String
    let downloadMacPorts: String

    static func localized(_ language: AppLanguage) -> MacPortsStrings {
        switch language {
        case .ptBR:
            return MacPortsStrings(
                name: "MacPorts",
                panelCaption: "Busque, instale, atualize e limpe ports do MacPorts",
                backendHomebrew: "Homebrew",
                backendMacPorts: "MacPorts",
                searchPlaceholder: "Buscar no catálogo MacPorts…",
                filterInstalledPlaceholder: "Filtrar instalados…",
                searchButton: "Buscar",
                cancelSearch: "Cancelar",
                filterRequested: "Solicitados",
                filterAll: "Todos",
                filterOutdated: "Atualizações",
                filterCleanup: "Limpeza",
                installedTitle: "Instalados",
                searchResultsTitle: "Catálogo MacPorts",
                refresh: "Atualizar lista",
                selfupdate: "Selfupdate",
                reclaim: "Limpar espaço (reclaim)",
                uninstallInactive: "Remover inativos",
                uninstallLeaves: "Remover órfãos",
                updates: "Atualizações",
                upgradeAll: "Atualizar tudo",
                install: "Instalar no Terminal",
                uninstall: "Desinstalar no Terminal",
                upgrade: "Atualizar no Terminal",
                copyCommand: "Copiar comando",
                copiedCommand: "Copiado!",
                activeBadge: "Ativo",
                inactiveBadge: "Inativo",
                requestedBadge: "Solicitado",
                dependencyBadge: "Dependência",
                leafBadge: "Órfão",
                installedBadge: "Instalado",
                notInstalledBadge: "Não instalado",
                updateAvailableBadge: "Atualização disponível",
                updateRecommendedBadge: "Recomendada",
                updateOptionalBadge: "Opcional",
                detailsTitle: "Detalhes do port",
                noSelection: "Selecione um port para ver versão, variantes, dependências, licença e ações.",
                noPackages: "Nenhum port encontrado.",
                noCleanupNeeded: "Nenhum port inativo ou órfão para limpar.",
                noOutdated: "Todos os ports estão atualizados.",
                searchEmpty: "Nenhum port corresponde à busca.",
                loading: "Carregando…",
                versionLabel: "Versão",
                variantsLabel: "Variantes ativas",
                availableVariantsLabel: "Variantes disponíveis",
                categoriesLabel: "Categorias",
                licenseLabel: "Licença",
                dependenciesLabel: "Dependências",
                homepageAction: "Abrir site",
                terminalNotice: "Ações administrativas do MacPorts (sudo port) abrem no seu Terminal. O Vorssaint nunca captura sua senha e atualiza a lista automaticamente quando você voltar.",
                terminalOpenedFormat: "Aberto no Terminal: %@",
                shellSetupTitle: "Configurar MacPorts no Terminal",
                shellSetupBody: "O MacPorts está instalado em /opt/local/bin, mas não foi detectado no perfil do seu shell. Configure o PATH para usar o comando port em qualquer terminal.",
                shellSetupOpened: "Comando de configuração do PATH aberto no Terminal.",
                shellSetupButton: "Configurar PATH",
                confirmInstallTitle: "Instalar port via MacPorts?",
                confirmUninstallTitle: "Desinstalar port via MacPorts?",
                confirmUpgradeTitle: "Atualizar port via MacPorts?",
                confirmUpgradeAllTitle: "Atualizar todos os ports desatualizados?",
                confirmSelfupdateTitle: "Atualizar catálogo e base do MacPorts?",
                confirmReclaimTitle: "Limpar ports inativos, órfãos e distfiles?",
                confirmActionBodyFormat: "Este comando será aberto no seu Terminal para execução com sudo:\n\n%@",
                intelAlternativeTitle: "Usando Mac Intel sem Homebrew?",
                intelAlternativeBody: "Em Macs Intel com macOS recente, o MacPorts (/opt/local/bin/port) funciona nativamente e é detectado automaticamente aqui.",
                downloadMacPorts: "Baixar MacPorts"
            )
        default:
            return MacPortsStrings(
                name: "MacPorts",
                panelCaption: "Search, install, update and clean MacPorts packages",
                backendHomebrew: "Homebrew",
                backendMacPorts: "MacPorts",
                searchPlaceholder: "Search MacPorts catalog…",
                filterInstalledPlaceholder: "Filter installed…",
                searchButton: "Search",
                cancelSearch: "Cancel",
                filterRequested: "Requested",
                filterAll: "All",
                filterOutdated: "Outdated",
                filterCleanup: "Cleanup",
                installedTitle: "Installed",
                searchResultsTitle: "MacPorts catalog",
                refresh: "Refresh list",
                selfupdate: "Selfupdate",
                reclaim: "Reclaim space",
                uninstallInactive: "Remove inactive",
                uninstallLeaves: "Remove leaves",
                updates: "Updates",
                upgradeAll: "Upgrade all",
                install: "Install in Terminal",
                uninstall: "Uninstall in Terminal",
                upgrade: "Upgrade in Terminal",
                copyCommand: "Copy command",
                copiedCommand: "Copied!",
                activeBadge: "Active",
                inactiveBadge: "Inactive",
                requestedBadge: "Requested",
                dependencyBadge: "Dependency",
                leafBadge: "Leaf (unused)",
                installedBadge: "Installed",
                notInstalledBadge: "Not installed",
                updateAvailableBadge: "Update available",
                updateRecommendedBadge: "Recommended",
                updateOptionalBadge: "Optional",
                detailsTitle: "Port details",
                noSelection: "Select a port to view its version, variants, dependencies, license and actions.",
                noPackages: "No ports found.",
                noCleanupNeeded: "No inactive or unused leaf ports to clean up.",
                noOutdated: "All installed ports are up to date.",
                searchEmpty: "No ports matched your search.",
                loading: "Loading…",
                versionLabel: "Version",
                variantsLabel: "Active variants",
                availableVariantsLabel: "Available variants",
                categoriesLabel: "Categories",
                licenseLabel: "License",
                dependenciesLabel: "Dependencies",
                homepageAction: "Open homepage",
                terminalNotice: "Administrative MacPorts actions (sudo port) open in your Terminal. Vorssaint never captures your password and refreshes automatically when you return.",
                terminalOpenedFormat: "Opened in Terminal: %@",
                shellSetupTitle: "Configure MacPorts in Terminal",
                shellSetupBody: "MacPorts is installed at /opt/local/bin, but it was not found in your shell profile. Configure PATH so the port command works in every terminal.",
                shellSetupOpened: "PATH configuration command opened in Terminal.",
                shellSetupButton: "Configure PATH",
                confirmInstallTitle: "Install port with MacPorts?",
                confirmUninstallTitle: "Uninstall port with MacPorts?",
                confirmUpgradeTitle: "Upgrade port with MacPorts?",
                confirmUpgradeAllTitle: "Upgrade all outdated ports?",
                confirmSelfupdateTitle: "Run MacPorts selfupdate?",
                confirmReclaimTitle: "Clean up inactive ports, leaves and distfiles?",
                confirmActionBodyFormat: "This command will open in your Terminal to run with sudo:\n\n%@",
                intelAlternativeTitle: "On an Intel Mac without Homebrew?",
                intelAlternativeBody: "On Intel Macs running newer macOS, MacPorts (/opt/local/bin/port) works natively and is automatically detected here.",
                downloadMacPorts: "Get MacPorts"
            )
        }
    }
}
