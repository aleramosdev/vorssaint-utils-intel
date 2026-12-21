// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// Reads Cline (`saoudrizwan.claude-dev`) and Roo Code (`rooveterinaryinc.roo-cline`)
/// local task telemetry from VS Code / Cursor / Windsurf `globalStorage/*/tasks/<id>/ui_messages.json`.
/// Only extracts `api_req_started` token counters, model and reported cost; never retains chat text.
struct ClineReader: AgentHarnessReader {
    var provider: AgentProvider { .cline }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let envelope = AgentLogObject(line),
              let kind = envelope.string("kind", maxBytes: 32) else { return [] }
        let date = envelope.unsignedInteger("ts").flatMap { AgentLogParser.seconds($0) } ?? now
        if let session = envelope.string("session", maxBytes: 128), !session.isEmpty {
            state.session = AgentLogParser.native(session)
        }
        if let model = envelope.string("model", maxBytes: 128), !model.isEmpty {
            state.model = AgentLogParser.native(model)
        }
        switch kind {
        case "task_started":
            state.turnOpen = true
            return [.turnBegan(date), .turnContext(model: state.model, project: state.project)]
        case "api_req":
            let input = min(envelope.unsignedInteger("tokensIn") ?? 0, 1_000_000_000_000)
            let output = min(envelope.unsignedInteger("tokensOut") ?? 0, 1_000_000_000_000)
            let cacheWrite = min(envelope.unsignedInteger("cacheWrites") ?? 0, 1_000_000_000_000)
            let cacheRead = min(envelope.unsignedInteger("cacheReads") ?? 0, 1_000_000_000_000)
            let tokens = AgentTokens(input: input, cacheWrite: cacheWrite, cacheRead: cacheRead,
                                     output: output, reasoning: 0)
            guard tokens.total > 0 else { return [.turnActive(date)] }
            let index = envelope.unsignedInteger("index") ?? 0
            let session = state.session.isEmpty ? "cline" : state.session
            let key = "cline:\(session):\(index)"
            let billable = AgentBillable(tokens: tokens)
            let priced = AgentPricing.cost(billable, model: state.model, at: date)
            let reported = priced.cost == nil ? Self.reportedCost(in: line) : nil
            let finalCost = priced.cost ?? reported
            let record = AgentUsageRecord(
                provider: .cline,
                date: date,
                model: state.model,
                project: state.project.isEmpty ? "Cline / Roo" : state.project,
                session: session,
                tokens: tokens,
                cost: finalCost,
                savings: priced.savings,
                reportedCost: priced.cost == nil && reported != nil
            )
            let event: AgentLogEntry = state.turnOpen ? .turnActive(date) : .turnBegan(date)
            state.turnOpen = true
            return [event, .turnContext(model: state.model, project: record.project),
                    .usage(key: key, record: record, billable: billable)]
        case "task_completed":
            guard state.turnOpen else { return [] }
            state.turnOpen = false
            return [.turnEnded(date, completed: true, duration: nil)]
        case "reset":
            state.turnOpen = false
            return [.reset(date)]
        default:
            return []
        }
    }

    private static func reportedCost(in line: Data) -> Double? {
        guard let object = AgentLogParser.object(line),
              let number = object["cost"] as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let value = number.doubleValue
        return value.isFinite && value >= 0 ? value : nil
    }

    /// Reads a `ui_messages.json` array only when its mtime or size changed,
    /// yielding compact synthetic JSONL events for `ClineReader.parse`.
    static func readAppended(_ cursor: AgentLogCursor,
                             since horizon: Date = .distantPast,
                             shouldContinue: () -> Bool = { true },
                             line: (Data) -> Void) {
        guard shouldContinue() else { return }
        var info = stat()
        guard lstat(cursor.path, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return }
        let size = UInt64(max(0, info.st_size))
        let identity = UInt64(info.st_ino)
        let modified = AgentLogCursor.modificationDate(info)
        let modifiedMS = Int64(modified.timeIntervalSince1970 * 1000)
        // Skip oversized arrays (> 16 MB).
        guard size <= 16 * 1024 * 1024 else { return }
        let truncated = cursor.offset > 0 && size < cursor.offset
        if !truncated && cursor.identity == identity && cursor.offset == size && cursor.modified == modified {
            return
        }
        if truncated {
            cursor.startOver(identity: identity)
            if let resetEvent = try? JSONSerialization.data(withJSONObject: ["kind": "reset", "ts": modifiedMS]) {
                line(resetEvent)
            }
        }
        cursor.identity = identity
        cursor.offset = size
        cursor.modified = modified
        guard size > 0 else { return }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: cursor.path)),
              let messages = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            return
        }
        let session = ((cursor.path as NSString).deletingLastPathComponent as NSString).lastPathComponent
        let minMS = Int64(horizon.timeIntervalSince1970 * 1000)
        for (index, msg) in messages.enumerated() {
            guard shouldContinue() else { return }
            let rawTS = (msg["ts"] as? NSNumber)?.int64Value ?? 0
            let ts = rawTS > 0 ? rawTS : modifiedMS
            if ts > 0 && ts < minMS { continue }
            let say = msg["say"] as? String ?? ""
            if say == "api_req_started", let text = msg["text"] as? String,
               let payload = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] {
                var event: [String: Any] = [
                    "kind": "api_req",
                    "session": session,
                    "index": index,
                    "ts": ts,
                    "tokensIn": AgentLogParser.int(payload["tokensIn"]),
                    "tokensOut": AgentLogParser.int(payload["tokensOut"]),
                    "cacheWrites": AgentLogParser.int(payload["cacheWrites"]),
                    "cacheReads": AgentLogParser.int(payload["cacheReads"]),
                ]
                if let cost = payload["cost"] as? NSNumber, CFGetTypeID(cost) != CFBooleanGetTypeID() {
                    event["cost"] = cost.doubleValue
                }
                if let model = payload["model"] as? String, !model.isEmpty {
                    event["model"] = model
                }
                if let encoded = try? JSONSerialization.data(withJSONObject: event) {
                    line(encoded)
                }
            } else if say == "completion_result" {
                let event: [String: Any] = ["kind": "task_completed", "session": session, "ts": ts]
                if let encoded = try? JSONSerialization.data(withJSONObject: event) {
                    line(encoded)
                }
            }
        }
    }

    static func adopt(path: String, into state: inout AgentLogState) {
        if state.session.isEmpty {
            let folder = ((path as NSString).deletingLastPathComponent as NSString).lastPathComponent
            if !folder.isEmpty { state.session = AgentLogParser.native(folder) }
        }
        if state.project.isEmpty {
            state.project = path.contains("roo-cline") ? "Roo Code" : "Cline"
        }
    }
}
