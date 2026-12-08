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
          git @2.56.1_0+credential_osxkeychain+pcre (active)
          zlib @1.4_0 (active)
        """
        let installed = MacPortsParser.parseInstalled(installedOutput)
        suite.expect(installed.map(\.name) == ["curl", "git", "zlib"],
                     "port installed deduplicates inactive versions and sorts alphabetically")
        let curl = installed.first { $0.name == "curl" }
        suite.expect(curl?.version == "8.23.0_2"
                        && curl?.variants == "+brotli+http2+ssl"
                        && curl?.isActive == true
                        && curl?.isInstalled == true,
                     "active version and variants are preferred over inactive duplicates")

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

        let searchOutput = """
        git\t2.56.1\tdevel\tA fast version control system
        gh\t2.106.1\tdevel\tGitHub on the command line
        """
        let results = MacPortsParser.parseSearch(searchOutput, installed: installed)
        suite.expect(results.count == 2
                        && results[0].name == "git" && results[0].isInstalled == true
                        && results[0].categories == "devel"
                        && results[1].name == "gh" && results[1].isInstalled == false
                        && results[1].version == "2.106.1",
                     "port search reconciles installed state while enriching catalog metadata")

        let infoOutput = """
        gh @2.106.1 (devel)
        Description:          gh is GitHub on the command line.
                              It brings pull requests and issues to the terminal.
        Homepage:             https://cli.github.com
        License:              MIT
        """
        let enriched = MacPortsParser.parseInfo(infoOutput, existing: results[1])
        suite.expect(enriched.homepage == "https://cli.github.com"
                        && enriched.license == "MIT"
                        && enriched.desc?.contains("pull requests") == true,
                     "port info extracts multiline description, homepage and license")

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

        let en = MacPortsStrings.localized(.enUS)
        let pt = MacPortsStrings.localized(.ptBR)
        suite.expect(!en.name.isEmpty && !pt.name.isEmpty && en.install != pt.install,
                     "MacPorts strings provide English and Portuguese localizations")

        let claudeEn = NotchExtrasStrings.localized(.enUS)
        let claudePt = NotchExtrasStrings.localized(.ptBR)
        suite.expect(!claudeEn.claudePlanTitle.isEmpty && claudeEn.claudePlanTitle != claudePt.claudePlanTitle
                        && claudeEn.claudeApproveAction != claudePt.claudeApproveAction
                        && claudeEn.claudeShowInFinderAction != claudePt.claudeShowInFinderAction,
                     "Claude Code Live Dynamic Island strings are localized in English and Portuguese")
    }
}
