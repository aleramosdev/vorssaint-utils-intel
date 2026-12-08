// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum MacPortsFeatureTests {
    static func run(_ suite: TestSuite) {
        suite.expect(MacPortsCommandBuilder.isValidPortName("git"),
                     "plain port names are accepted")
        suite.expect(MacPortsCommandBuilder.isValidPortName("p5.34-io-socket-ssl"),
                     "dotted and hyphenated port names are accepted")
        suite.expect(MacPortsCommandBuilder.isValidPortName("g++"),
                     "plus-suffixed port names are accepted")
        for invalid in ["", "-rf", "../etc", "foo/bar", "foo bar", "foo;rm"] {
            suite.expect(!MacPortsCommandBuilder.isValidPortName(invalid),
                         "unsafe port name is rejected: \(invalid)")
        }

        let installedOutput = """
        The following ports are currently installed:
          curl @8.22.0_0+ssl
          curl @8.23.0_2+brotli+http2+ssl (active)
          gettext @1.0_0 (active)
          git @2.56.1_0+credential_osxkeychain+pcre (active)
          zlib @1.4_0 (active)
        """
        var installed = MacPortsParser.parseInstalled(installedOutput)
        suite.expect(installed.map(\.name) == ["curl", "gettext", "git", "zlib"],
                     "port installed deduplicates inactive versions and sorts alphabetically")
        let curl = installed.first { $0.name == "curl" }
        suite.expect(curl?.version == "8.23.0_2"
                        && curl?.variants == "+brotli+http2+ssl"
                        && curl?.isActive == true
                        && curl?.isInstalled == true
                        && curl?.hasInactiveVersions == true
                        && curl?.inactiveCount == 1,
                     "active version, variants and inactive count are tracked accurately")

        let requestedSet = MacPortsParser.parsePortList("  git @2.56.1_0+pcre\n  curl @8.23.0_2\n")
        let leavesSet = MacPortsParser.parsePortList("  gettext @1.0_0\n")
        suite.expect(requestedSet == ["git", "curl"] && leavesSet == ["gettext"],
                     "port echo requested/leaves extracts valid port names")

        let outdatedOutput = """
        The following installed ports are outdated:
        curl                           8.23.0_2 < 8.24.0_0
        zlib                           1.4_0 < 1.4.1_0
        """
        let outdated = MacPortsParser.parseOutdated(outdatedOutput)
        suite.expect(outdated.count == 2
                        && outdated["curl"]?.installedVersion == "8.23.0_2"
                        && outdated["curl"]?.latestVersion == "8.24.0_0"
                        && outdated["zlib"]?.versionSummary == "1.4_0 -> 1.4.1_0",
                     "port outdated extracts installed and latest versions")
        suite.expect(MacPortsParser.parseOutdated("No installed ports are outdated.\n").isEmpty,
                     "empty outdated report produces no updates")

        installed = installed.map { pkg in
            var copy = pkg
            copy.isRequested = requestedSet.contains(pkg.name)
            copy.isLeaf = leavesSet.contains(pkg.name)
            copy.update = outdated[pkg.name]
            return copy
        }
        suite.expect(MacPortsParser.filtered(installed, filter: .requested).map(\.name) == ["curl", "git"],
                     "requested filter shows only user-requested ports with updates first")
        suite.expect(MacPortsParser.filtered(installed, filter: .outdated).map(\.name) == ["curl", "zlib"],
                     "outdated filter shows only ports with updates")
        suite.expect(MacPortsParser.filtered(installed, filter: .cleanup).map(\.name) == ["curl", "gettext"],
                     "cleanup filter surfaces both inactive duplicates and unused leaves")
        suite.expect(MacPortsParser.filtered(installed, filter: .all, localQuery: "get").map(\.name) == ["gettext"],
                     "local query narrows installed ports case-insensitively")

        suite.expect(MacPortsUpdateAdvice.isRecommended(portName: "openssl3")
                        && MacPortsUpdateAdvice.isRecommended(portName: "git")
                        && MacPortsUpdateAdvice.isRecommended(portName: "gh")
                        && !MacPortsUpdateAdvice.isRecommended(portName: "zlib"),
                     "security update advice prioritizes crypto and network tooling")

        let searchOutput = """
        my-git-helper\t1.0\tdevel\tHelper for git
        git-lfs\t3.6.0\tdevel\tLarge File Storage
        git\t2.56.1\tdevel\tA fast version control system
        gh\t2.106.1\tdevel\tGitHub on the command line
        """
        let results = MacPortsParser.parseSearch(searchOutput, query: "git", installed: installed)
        suite.expect(results.map(\.name) == ["git", "git-lfs", "gh", "my-git-helper"],
                     "port search ranks exact match first, then prefix, then remaining hits")
        suite.expect(results[0].isInstalled == true && results[0].categories == "devel",
                     "port search reconciles installed state while enriching catalog metadata")

        let infoOutput = """
        git @2.56.1 (devel)
        Variants:             [+]credential_osxkeychain, [+]pcre, universal
        Description:          Git is a fast, scalable, distributed open source version
                              control system focusing on speed and efficiency.
        Homepage:             https://git-scm.com/
        Library Dependencies: curl, zlib, expat
        Runtime Dependencies: perl5.34, curl
        License:              GPL-2 and LGPL-2.1+
        """
        let enriched = MacPortsParser.parseInfo(infoOutput, existing: results[0])
        suite.expect(enriched.homepage == "https://git-scm.com/"
                        && enriched.license == "GPL-2 and LGPL-2.1+"
                        && enriched.desc?.contains("speed and efficiency") == true
                        && enriched.availableVariants == ["[+]credential_osxkeychain", "[+]pcre", "universal"]
                        && enriched.libraryDependencies == ["curl", "zlib", "expat"]
                        && enriched.runtimeDependencies == ["perl5.34", "curl"]
                        && enriched.allDependencies == ["curl", "zlib", "expat", "perl5.34"],
                     "port info extracts multiline description, homepage, license, variants and deduplicated dependencies")

        let searchCmd = MacPortsCommandBuilder.search(portPath: "/opt/local/bin/port", query: "gh")
        suite.expect(searchCmd.arguments == ["search", "--line", "--glob", "*gh*"],
                     "search wraps plain queries in glob wildcards")
        suite.expect(MacPortsCommandBuilder.installShellCommand(portPath: "/opt/local/bin/port", name: "gh")
                        == "sudo /opt/local/bin/port install gh",
                     "install builds safe sudo port command")
        suite.expect(MacPortsCommandBuilder.installShellCommand(portPath: "/opt/local/bin/port", name: "gh; rm -rf /") == nil,
                     "install refuses shell-injection port names")
        suite.expect(MacPortsCommandBuilder.selfupdateShellCommand(portPath: "/opt/local/bin/port")
                        == "sudo /opt/local/bin/port selfupdate",
                     "selfupdate uses sudo port selfupdate")
        suite.expect(MacPortsCommandBuilder.upgradeOutdatedShellCommand(portPath: "/opt/local/bin/port")
                        == "sudo /opt/local/bin/port upgrade outdated",
                     "upgrade all uses sudo port upgrade outdated")
        suite.expect(MacPortsCommandBuilder.reclaimShellCommand(portPath: "/opt/local/bin/port")
                        == "sudo /opt/local/bin/port reclaim",
                     "reclaim uses sudo port reclaim")
        suite.expect(MacPortsCommandBuilder.uninstallInactiveShellCommand(portPath: "/opt/local/bin/port")
                        == "sudo /opt/local/bin/port uninstall inactive",
                     "uninstall inactive uses sudo port uninstall inactive")
        suite.expect(MacPortsCommandBuilder.uninstallLeavesShellCommand(portPath: "/opt/local/bin/port")
                        == "sudo /opt/local/bin/port uninstall leaves",
                     "uninstall leaves uses sudo port uninstall leaves")
        suite.expect(MacPortsCommandBuilder.isShellProfileConfigured(contents: #"export PATH="/opt/local/bin:/opt/local/sbin:$PATH""#)
                        && !MacPortsCommandBuilder.isShellProfileConfigured(contents: "export PATH=/usr/bin"),
                     "shell profile detection checks for /opt/local/bin")
        suite.expect(MacPortsCommandBuilder.shellPathLine(shellPath: "/usr/local/bin/fish")
                        == "fish_add_path /opt/local/bin /opt/local/sbin",
                     "fish shell uses fish_add_path for MacPorts")

        let en = MacPortsStrings.localized(.enUS)
        let pt = MacPortsStrings.localized(.ptBR)
        suite.expect(!en.name.isEmpty && !pt.name.isEmpty && en.install != pt.install && en.reclaim != pt.reclaim,
                     "MacPorts strings provide English and Portuguese localizations")

        let claudeEn = NotchExtrasStrings.localized(.enUS)
        let claudePt = NotchExtrasStrings.localized(.ptBR)
        suite.expect(!claudeEn.claudePlanTitle.isEmpty && claudeEn.claudePlanTitle != claudePt.claudePlanTitle
                        && claudeEn.claudeApproveAction != claudePt.claudeApproveAction
                        && claudeEn.claudeShowInFinderAction != claudePt.claudeShowInFinderAction,
                     "Claude Code Live Dynamic Island strings are localized in English and Portuguese")
    }
}
