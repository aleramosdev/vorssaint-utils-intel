// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads Google Gemini CLI (`@google/gemini-cli`) local chat logs at
/// `~/.gemini/tmp/<project_hash>/chats/session-*.jsonl`.
/// Extracts only turn timing, model identifiers and token counters.
struct GeminiCLIReader: AgentHarnessReader {
    var provider: AgentProvider { .geminiCLI }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let envelope = AgentLogObject(line) else { return [] }
        let type = (envelope.string("type", maxBytes: 64) ?? envelope.string("role", maxBytes: 64) ?? "").lowercased()
        let date = envelope.string("timestamp", maxBytes: 64).flatMap(AgentTimestamp.parse)
            ?? envelope.unsignedInteger("timestamp").flatMap { AgentLogParser.seconds($0) }
            ?? Self.doubleTimestamp(in: envelope, key: "timestamp")
            ?? now

        if let cwd = envelope.string("cwd", maxBytes: 512), !cwd.isEmpty {
            state.project = AgentLogParser.projectName(cwd)
        }
        if let sessionID = envelope.string("sessionId", maxBytes: 128), !sessionID.isEmpty {
            state.session = AgentLogParser.native(sessionID)
        }

        switch type {
        case "user", "human":
            var entries: [AgentLogEntry] = []
            if state.turnOpen {
                entries.append(.turnEnded(date, completed: true, duration: nil))
            }
            state.turnOpen = true
            entries.append(.turnBegan(date))
            if !state.model.isEmpty || !state.project.isEmpty {
                entries.append(.turnContext(model: state.model, project: state.project))
            }
            return entries

        case "gemini", "model", "assistant":
            let model = envelope.string("model", maxBytes: 128) ?? state.model
            if !model.isEmpty { state.model = AgentLogParser.native(model) }
            let event: AgentLogEntry = state.turnOpen ? .turnActive(date) : .turnBegan(date)
            state.turnOpen = true
            var entries: [AgentLogEntry] = [event]
            if !state.model.isEmpty || !state.project.isEmpty {
                entries.append(.turnContext(model: state.model, project: state.project))
            }
            let tokens = Self.extractTokens(from: envelope)
            if tokens.total > 0 {
                let id = envelope.string("id", maxBytes: 128)
                    ?? "\(Int64(date.timeIntervalSince1970 * 1000)):\(tokens.total)"
                let session = state.session.isEmpty ? "gemini-cli" : state.session
                let key = "gemini-cli:\(session):\(id)"
                let billable = AgentBillable(tokens: tokens)
                let priced = AgentPricing.cost(billable, model: state.model, at: date)
                let record = AgentUsageRecord(
                    provider: .geminiCLI,
                    date: date,
                    model: state.model,
                    project: state.project,
                    session: session,
                    tokens: tokens,
                    cost: priced.cost,
                    savings: priced.savings
                )
                entries.append(.usage(key: key, record: record, billable: billable))
            }
            if envelope.string("finishReason", maxBytes: 64) != nil {
                state.turnOpen = false
                entries.append(.turnEnded(date, completed: true, duration: nil))
            }
            return entries

        default:
            return []
        }
    }

    private static func doubleTimestamp(in envelope: AgentLogObject, key: String) -> Date? {
        guard let number = envelope.value(key) as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return AgentLogParser.seconds(number)
    }

    private static func extractTokens(from envelope: AgentLogObject) -> AgentTokens {
        func clamp(_ value: Int?) -> Int { min(max(0, value ?? 0), 1_000_000_000_000) }
        if let tokens = envelope.object("tokens") {
            let rawInput = clamp(tokens.unsignedInteger("input") ?? tokens.unsignedInteger("prompt"))
            let cached = clamp(tokens.unsignedInteger("cached") ?? tokens.unsignedInteger("cacheRead"))
            let thoughts = clamp(tokens.unsignedInteger("thoughts") ?? tokens.unsignedInteger("reasoning"))
            let output = clamp(tokens.unsignedInteger("output") ?? tokens.unsignedInteger("candidates")) + thoughts
            let input = cached <= rawInput ? rawInput - cached : rawInput
            return AgentTokens(input: input, cacheWrite: 0, cacheRead: cached,
                               output: output, reasoning: min(thoughts, output))
        }
        if let meta = envelope.object("usageMetadata") {
            let prompt = clamp(meta.unsignedInteger("promptTokenCount"))
            let cached = clamp(meta.unsignedInteger("cachedContentTokenCount"))
            let thoughts = clamp(meta.unsignedInteger("thoughtsTokenCount"))
            let candidates = clamp(meta.unsignedInteger("candidatesTokenCount"))
            let input = max(0, prompt - cached)
            let output = candidates + thoughts
            return AgentTokens(input: input, cacheWrite: 0, cacheRead: cached,
                               output: output, reasoning: min(thoughts, output))
        }
        return AgentTokens()
    }

    static func adopt(path: String, into state: inout AgentLogState) {
        if state.session.isEmpty {
            let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            if !name.isEmpty { state.session = AgentLogParser.native(name) }
        }
        if state.project.isEmpty {
            let parts = path.split(separator: "/").map(String.init)
            if let chatsIndex = parts.lastIndex(of: "chats"), chatsIndex >= 1 {
                let hash = parts[chatsIndex - 1]
                if !hash.isEmpty {
                    state.project = "Gemini · \(String(hash.prefix(8)))"
                }
            }
        }
    }
}
