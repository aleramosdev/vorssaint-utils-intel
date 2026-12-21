// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads Google Antigravity (AGY) local transcripts at
/// `~/.gemini/antigravity/brain/<conversation-id>/.system_generated/logs/transcript.jsonl`.
/// Extracts only turn timing, model names, step indices and token counters;
/// prompt text, thinking blocks and tool outputs are never decoded or stored.
struct AntigravityReader: AgentHarnessReader {
    var provider: AgentProvider { .antigravity }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let envelope = AgentLogObject(line),
              let type = envelope.string("type", maxBytes: 64) else { return [] }
        let date = envelope.string("created_at", maxBytes: 64).flatMap(AgentTimestamp.parse) ?? now

        switch type {
        case "USER_INPUT":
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

        case "PLANNER_RESPONSE":
            let model = envelope.string("model", maxBytes: 128) ?? state.model
            if !model.isEmpty { state.model = AgentLogParser.native(model) }
            let event: AgentLogEntry = state.turnOpen ? .turnActive(date) : .turnBegan(date)
            state.turnOpen = true
            var entries: [AgentLogEntry] = [event]
            if !state.model.isEmpty || !state.project.isEmpty {
                entries.append(.turnContext(model: state.model, project: state.project))
            }
            let input = min(envelope.unsignedInteger("input_tokens") ?? 0, 1_000_000_000_000)
            let cacheRead = min(envelope.unsignedInteger("cache_read_tokens") ?? 0, 1_000_000_000_000)
            let output = min(envelope.unsignedInteger("output_tokens") ?? 0, 1_000_000_000_000)
            let tokens = AgentTokens(input: input, cacheWrite: 0, cacheRead: cacheRead,
                                     output: output, reasoning: 0)
            if tokens.total > 0 {
                let stepKey = envelope.unsignedInteger("step_index").map(String.init)
                    ?? "\(Int64(date.timeIntervalSince1970 * 1000)):\(tokens.total)"
                let session = state.session.isEmpty ? "antigravity" : state.session
                let key = "antigravity:\(session):\(stepKey)"
                let billable = AgentBillable(tokens: tokens)
                let priced = AgentPricing.cost(billable, model: state.model, at: date)
                let record = AgentUsageRecord(
                    provider: .antigravity,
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
            return entries

        case "GENERIC":
            guard state.turnOpen else { return [] }
            return [.turnActive(date)]

        case "CHECKPOINT":
            guard state.turnOpen else { return [] }
            state.turnOpen = false
            return [.turnSettled(date)]

        default:
            return []
        }
    }

    /// Adopts the conversation UUID from
    /// `.../.gemini/antigravity/brain/<conversation-id>/.system_generated/logs/transcript.jsonl`.
    static func adopt(path: String, into state: inout AgentLogState) {
        guard state.session.isEmpty else { return }
        let parts = path.split(separator: "/").map(String.init)
        if let brainIndex = parts.lastIndex(of: "brain"), brainIndex + 1 < parts.count {
            let conversationID = parts[brainIndex + 1]
            if !conversationID.isEmpty, !conversationID.hasPrefix(".") {
                state.session = AgentLogParser.native(conversationID)
                if state.project.isEmpty {
                    state.project = "Antigravity"
                }
            }
        }
    }
}
