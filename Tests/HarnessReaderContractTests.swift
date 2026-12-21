// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Every provider resolves to the reader for its own harness, and each reader
/// parses its harness's lines into the entries the island keeps.
enum HarnessReaderContractTests {
    static func run(_ suite: TestSuite) {
        readersCoverProviders(suite)
        claudeGolden(suite)
        codexGolden(suite)
        openCodeGolden(suite)
        copilotGolden(suite)
        cursorGolden(suite)
        antigravityGolden(suite)
        geminiCLIGolden(suite)
        clineGolden(suite)
    }

    private static func line(_ json: String) -> Data { Data(json.utf8) }

    private static func readersCoverProviders(_ suite: TestSuite) {
        for provider in AgentProvider.allCases {
            let reader = provider.reader
            suite.expect(reader.provider == provider,
                         "\(provider.rawValue) resolves to its own harness reader")
            suite.expect(reader.readsFullHistoryFirst == (provider == .copilot),
                         "only the Copilot reader rereads history on its first pass")
        }
    }

    private static func claudeGolden(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 0)
        var state = AgentLogState()
        let reader = AgentProvider.claude.reader
        let began = Date(timeIntervalSince1970: 1_790_088_000)
        let prompt = line(#"{"type":"user","timestamp":1790088000,"sessionId":"s","cwd":"/Users/me/code/app","message":{"content":"work"}}"#)
        suite.expect(reader.parse(prompt, state: &state, now: now) == [.turnBegan(began)],
                     "a Claude prompt opens its turn")
        let interrupted = line(#"{"type":"user","timestamp":1790088010,"sessionId":"s","message":{"content":"[Request interrupted by user for now"}}"#)
        suite.expect(reader.parse(interrupted, state: &state, now: now)
                        == [.turnEnded(nil, completed: false, duration: nil)],
                     "an interrupted Claude prompt ends its turn unfinished")
        let sidechain = line(#"{"type":"user","timestamp":1790088020,"sessionId":"s","isSidechain":true,"message":{"content":"work"}}"#)
        suite.expect(reader.parse(sidechain, state: &state, now: now).isEmpty,
                     "a Claude subagent prompt never opens a turn")
        let clear = line(#"{"type":"user","timestamp":1790088030,"sessionId":"s2","cwd":"/Users/me/code/app","message":{"content":"<command-name>/clear</command-name>\n    <command-message>clear</command-message>\n    <command-args></command-args>"}}"#)
        suite.expect(reader.parse(clear, state: &state, now: now).isEmpty && !state.turnOpen
                        && state.session == "s2" && state.project == "app",
                     "/clear adopts the session and project without opening a turn")
        for alias in ["reset", "new"] {
            let reset = line(#"{"type":"user","message":{"content":[{"type":"text","text":"<command-message>clear</command-message>\n <command-name>/\#(alias)</command-name>\n <command-args>previous session</command-args>"}]}}"#)
            suite.expect(reader.parse(reset, state: &state, now: now).isEmpty && !state.turnOpen,
                         "the /\(alias) alias also resets the context without work")
        }
        let cleared = line(#"{"type":"system","subtype":"local_command","timestamp":1790088031,"sessionId":"s2","content":"<local-command-stdout></local-command-stdout>"}"#)
        suite.expect(reader.parse(cleared, state: &state, now: now).isEmpty,
                     "a Claude local command's output parses to nothing")
        // Claude Code writes that output on a line whose outer type varies.
        let clearedUser = line(#"{"type":"user","timestamp":1790088032,"sessionId":"s2","message":{"content":"<local-command-stdout></local-command-stdout>"}}"#)
        suite.expect(reader.parse(clearedUser, state: &state, now: now).isEmpty && !state.turnOpen,
                     "a Claude local command's output never opens a turn")
        let clearedReply = line(#"{"type":"assistant","timestamp":1790088033,"sessionId":"s2","message":{"role":"assistant","content":[{"type":"text","text":"<local-command-stdout>Context cleared</local-command-stdout>"}]}}"#)
        suite.expect(reader.parse(clearedReply, state: &state, now: now).isEmpty && !state.turnOpen,
                     "a Claude local command's output written as a reply opens no turn")
        let next = line(#"{"type":"user","timestamp":1790088040,"sessionId":"s2","cwd":"/Users/me/code/app","message":{"content":"<command-name>/clear</command-name>\nExplain this log entry."}}"#)
        suite.expect(reader.parse(next, state: &state, now: now)
                        == [.turnBegan(Date(timeIntervalSince1970: 1_790_088_040))],
                     "a prompt asking about the command still opens its own turn")
        let quoted = line(#"{"type":"assistant","timestamp":1790088041,"message":{"model":"claude-opus-5-5","content":[{"type":"text","text":"<local-command-stderr>example</local-command-stderr>"}],"stop_reason":null}}"#)
        suite.expect(reader.parse(quoted, state: &state, now: now) == [.turnActive(Date(timeIntervalSince1970: 1_790_088_041))],
                     "a model reply quoting local output still reports activity")
        var idle = AgentLogState()
        let question = line(#"{"type":"user","timestamp":1790088040,"message":{"content":"<local-command-stdout>ready</local-command-stdout>\nWhat does this mean?"}}"#)
        suite.expect(reader.parse(question, state: &idle, now: now) == [.turnBegan(Date(timeIntervalSince1970: 1_790_088_040))],
                     "a question quoting local output opens its own turn")
        let childOutput = line(#"{"type":"user","isSidechain":true,"message":{"content":"<local-command-stdout>Set model</local-command-stdout>"}}"#)
        suite.expect(reader.parse(childOutput, state: &state, now: now).isEmpty && state.turnOpen,
                     "a child command cannot end the parent turn")
        let unfinished = line(#"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","id":"interrupted-tool"}],"stop_reason":"tool_use"}}"#)
        _ = reader.parse(unfinished, state: &state, now: now)
        suite.expect(state.runningCommands.contains("interrupted-tool")
                     && reader.parse(clear, state: &state, now: now) == [.turnEnded(nil, completed: false, duration: nil)]
                     && !state.turnOpen && state.runningCommands.isEmpty,
                     "clearing a resumed session drops its unfinished turn and command without a finish notice")
    }

    private static func codexGolden(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 0)
        var state = AgentLogState()
        let reader = AgentProvider.codex.reader
        let meta = line(#"{"type":"session_meta","timestamp":1790088000,"payload":{"id":"s","cwd":"/tmp/example"}}"#)
        suite.expect(reader.parse(meta, state: &state, now: now).isEmpty
                        && state.session == "s" && state.project == "example",
                     "Codex session metadata names the session and project")
        let started = line(#"{"type":"event_msg","timestamp":1790088000,"payload":{"type":"task_started"}}"#)
        suite.expect(reader.parse(started, state: &state, now: now)
                        == [.turnBegan(Date(timeIntervalSince1970: 1_790_088_000))],
                     "a Codex task start opens its turn")
        let bogus = line(#"{"type":"bogus","timestamp":1790088000,"payload":{}}"#)
        suite.expect(reader.parse(bogus, state: &state, now: now).isEmpty,
                     "an unknown Codex line parses to nothing")
    }

    private static func openCodeGolden(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 0)
        var state = AgentLogState()
        let reader = AgentProvider.opencode.reader
        let user = line(#"{"session_id":"s_oc_1","time_created":1790088000,"directory":"/Users/me/code/backend","role":"user","parts":[{"type":"text","text":"go"}]}"#)
        suite.expect(reader.parse(user, state: &state, now: now)
                        == [.turnBegan(Date(timeIntervalSince1970: 1_790_088_000))],
                     "an OpenCode prompt opens its session turn")
        let stop = line(#"{"id":"msg_2","session_id":"s_oc_1","time_created":1790088020,"directory":"/Users/me/code/backend","role":"assistant","model_id":"stealth/ox-alpha","provider_id":"relay","cost":0.0015,"tokens":{"total":500,"input":400,"output":100,"reasoning":0,"cache":{"read":0,"write":0}},"finish":"stop"}"#)
        let stopped = reader.parse(stop, state: &state, now: now)
        suite.expect(stopped.last == .turnEnded(Date(timeIntervalSince1970: 1_790_088_020),
                                                completed: true, duration: 20),
                     "a finished OpenCode reply ends its turn with its duration")
        let reset = line(#"{"type":"reset"}"#)
        suite.expect(reader.parse(reset, state: &state, now: now) == [.reset(now)],
                     "an OpenCode reset restarts every session")
    }

    private static func copilotGolden(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 0)
        var state = AgentLogState()
        let reader = AgentProvider.copilot.reader
        let start = line(#"{"id":"start","timestamp":1790088000,"type":"session.start","data":{"sessionId":"s","selectedModel":"gpt-6-sol","context":{"cwd":"/tmp/example"}}}"#)
        suite.expect(reader.parse(start, state: &state, now: now).isEmpty
                        && state.session == "s" && state.model == "gpt-6-sol" && state.project == "example",
                     "a Copilot session start names the session, model and project")
        let prompt = line(#"{"id":"turn","timestamp":1790088000,"type":"user.message","data":{"turnId":"0","content":"private"}}"#)
        suite.expect(reader.parse(prompt, state: &state, now: now)
                        == [.turnBegan(Date(timeIntervalSince1970: 1_790_088_000)),
                            .turnContext(model: "gpt-6-sol", project: "example")],
                     "a Copilot prompt opens its turn with its context")
        let reply = line(#"{"id":"message","timestamp":1790088000,"type":"assistant.message","data":{"model":"gpt-6-sol","content":"private"}}"#)
        suite.expect(reader.parse(reply, state: &state, now: now).count == 3,
                     "a Copilot reply counts its request and keeps the turn active")
        let end = line(#"{"id":"end","timestamp":1790088020,"type":"assistant.turn_end","data":{"turnId":"0"}}"#)
        suite.expect(reader.parse(end, state: &state, now: now)
                        == [.turnEnded(Date(timeIntervalSince1970: 1_790_088_020),
                                       completed: true, duration: nil)],
                     "a Copilot turn end finishes its turn")
        let checkpoint = line(#"{"id":"c","timestamp":1790088020,"type":"session.usage_checkpoint","data":{}}"#)
        suite.expect(reader.parse(checkpoint, state: &state, now: now).isEmpty,
                     "a Copilot usage checkpoint parses to nothing")
    }

    private static func cursorGolden(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 1_790_088_000)
        var state = AgentLogState()
        CursorReader.adopt(
            path: "/Users/me/.cursor/projects/Users-me-code-app/agent-transcripts/s/s.jsonl",
            into: &state)
        let reader = AgentProvider.cursor.reader
        suite.expect(state.session == "s" && !state.project.isEmpty,
                     "a Cursor transcript path names the session and project")
        let prompt = line(#"{"role":"user","message":{"content":[{"type":"text","text":"<timestamp>Wednesday, Nov 18, 2026, 6:00 PM (UTC+0)</timestamp>\n<user_query>hi</user_query>"}]}}"#)
        let began = reader.parse(prompt, state: &state, now: now)
        suite.expect(began == [.turnBegan(now), .turnContext(model: "", project: state.project)]
                        && state.turnOpen && state.cursorPromptCount == 1,
                     "a Cursor user prompt supplies turn activity without inventing usage")
        let step = line(#"{"role":"assistant","message":{"content":[{"type":"tool_use","name":"Shell","input":{}}]}}"#)
        suite.expect(reader.parse(step, state: &state, now: now).contains {
            if case .turnActive = $0 { return true }; return false
        } && state.turnOpen, "a Cursor tool step keeps the turn active")
        let end = line(#"{"type":"turn_ended","status":"success"}"#)
        suite.expect(reader.parse(end, state: &state, now: now)
                        == [.turnEnded(now, completed: true, duration: nil)] && !state.turnOpen,
                     "a Cursor turn_ended finishes its turn")
    }

    private static func antigravityGolden(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 1_790_088_000)
        var state = AgentLogState()
        AntigravityReader.adopt(
            path: "/Users/me/.gemini/antigravity/brain/conv-123/.system_generated/logs/transcript.jsonl",
            into: &state)
        let reader = AgentProvider.antigravity.reader
        suite.expect(state.session == "conv-123" && state.project == "Antigravity",
                     "an Antigravity transcript path names its conversation session")
        let input = line(#"{"type":"USER_INPUT","created_at":"2026-12-10T18:00:00Z","step_index":0}"#)
        let began = reader.parse(input, state: &state, now: now)
        suite.expect(began.contains { if case .turnBegan = $0 { return true }; return false } && state.turnOpen,
                     "an Antigravity USER_INPUT opens a turn")
        let reply = line(#"{"type":"PLANNER_RESPONSE","created_at":"2026-12-10T18:00:05Z","step_index":1,"model":"gemini-4-neon-xhigh","input_tokens":10000,"cache_read_tokens":50000,"output_tokens":2000}"#)
        let parsed = reader.parse(reply, state: &state, now: now)
        let usageRecord = parsed.compactMap { entry -> AgentUsageRecord? in
            if case let .usage(_, record, _) = entry { return record }
            return nil
        }.first
        suite.expect(usageRecord?.provider == .antigravity
                     && usageRecord?.tokens.input == 10_000
                     && usageRecord?.tokens.cacheRead == 50_000
                     && usageRecord?.tokens.output == 2_000
                     && (usageRecord?.cost ?? 0) > 0,
                     "an Antigravity PLANNER_RESPONSE records tokens and Gemini list pricing")
        let checkpoint = line(#"{"type":"CHECKPOINT","created_at":"2026-12-10T18:00:12Z"}"#)
        suite.expect(reader.parse(checkpoint, state: &state, now: now).contains {
            if case .turnSettled = $0 { return true }; return false
        } && !state.turnOpen, "an Antigravity CHECKPOINT settles the open turn")

        // Missing step_index falls back to timestamp+tokens rather than colliding on :0
        let noStepA = line(#"{"type":"PLANNER_RESPONSE","created_at":"2026-12-10T18:01:00Z","model":"gemini-4-neon-xhigh","input_tokens":1000,"output_tokens":200}"#)
        let noStepB = line(#"{"type":"PLANNER_RESPONSE","created_at":"2026-12-10T18:01:05Z","model":"gemini-4-neon-xhigh","input_tokens":1500,"output_tokens":300}"#)
        let keyA = reader.parse(noStepA, state: &state, now: now).compactMap { entry -> String? in
            if case let .usage(key, _, _) = entry { return key }
            return nil
        }.first
        let keyB = reader.parse(noStepB, state: &state, now: now).compactMap { entry -> String? in
            if case let .usage(key, _, _) = entry { return key }
            return nil
        }.first
        suite.expect(keyA != nil && keyB != nil && keyA != keyB && keyA?.hasSuffix(":0") == false,
                     "Antigravity PLANNER_RESPONSE without step_index produces distinct non-colliding keys")
    }

    private static func geminiCLIGolden(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 1_790_088_000)
        var state = AgentLogState()
        GeminiCLIReader.adopt(path: "/Users/me/.gemini/tmp/abcdef123456/chats/session-1.jsonl", into: &state)
        let reader = AgentProvider.geminiCLI.reader
        suite.expect(state.session == "session-1" && state.project == "Gemini · abcdef12",
                     "a Gemini CLI chat path names its session and project hash")
        let prompt = line(#"{"type":"user","timestamp":"2026-12-10T18:00:00Z","cwd":"/Users/me/code/app"}"#)
        _ = reader.parse(prompt, state: &state, now: now)
        suite.expect(state.project == "app" && state.turnOpen, "Gemini CLI user turn adopts cwd and opens turn")
        let reply = line(#"{"id":"g1","type":"gemini","timestamp":"2026-12-10T18:00:04Z","model":"gemini-2.5-pro","tokens":{"input":4000,"cached":10000,"output":1000,"thoughts":500},"finishReason":"STOP"}"#)
        let parsed = reader.parse(reply, state: &state, now: now)
        suite.expect(parsed.contains { if case .usage(_, let r, _) = $0 { return r.tokens.reasoning == 500 && (r.cost ?? 0) > 0 }; return false }
                     && !state.turnOpen,
                     "Gemini CLI reply parses tokens, thoughts, Gemini pricing and closes on finishReason")

        let floatReply = line(#"{"id":"g2","type":"gemini","timestamp":1790088004.5,"model":"gemini-2.5-pro","tokens":{"input":14000,"cached":10000,"output":1000},"finishReason":"STOP"}"#)
        let floatRecord = reader.parse(floatReply, state: &state, now: now).compactMap { entry -> AgentUsageRecord? in
            if case let .usage(_, r, _) = entry { return r }
            return nil
        }.first
        suite.expect(floatRecord.map { abs($0.date.timeIntervalSince1970 - 1_790_088_004.5) < 0.001 } == true
                     && floatRecord?.tokens.input == 4000 && floatRecord?.tokens.cacheRead == 10_000,
                     "Gemini CLI supports floating-point Unix timestamps and subtracts cached tokens when cached <= input")
    }

    private static func clineGolden(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 1_790_088_000)
        var state = AgentLogState()
        ClineReader.adopt(path: "/Users/me/Library/Application Support/Code/User/globalStorage/saoudrizwan.claude-dev/tasks/1740000/ui_messages.json", into: &state)
        let reader = AgentProvider.cline.reader
        suite.expect(state.session == "1740000" && state.project == "Cline",
                     "Cline task path names its session and extension")
        let req = line(#"{"kind":"api_req","session":"1740000","index":2,"ts":1790088000000,"model":"deepseek-r1","tokensIn":8000,"tokensOut":1500,"cacheWrites":0,"cacheReads":2000,"cost":0.012}"#)
        let parsed = reader.parse(req, state: &state, now: now)
        suite.expect(parsed.contains { if case .usage(_, let r, _) = $0 { return r.provider == .cline && r.tokens.total == 11_500 && (r.cost ?? 0) > 0 }; return false },
                     "Cline api_req event parses token counts and DeepSeek pricing")
        let done = line(#"{"kind":"task_completed","session":"1740000","ts":1790088020000}"#)
        suite.expect(reader.parse(done, state: &state, now: now).contains { if case .turnEnded = $0 { return true }; return false },
                     "Cline task_completed closes the active turn")

        // Windsurf log roots are included for Cline / Roo Code
        let roots = AgentLogRoot.all(home: URL(fileURLWithPath: "/Users/me"), providers: [.cline])
        suite.expect(roots.contains(where: { $0.url.path.contains("/Windsurf/User/globalStorage/saoudrizwan.claude-dev/tasks") })
                     && roots.contains(where: { $0.url.path.contains("/Windsurf/User/globalStorage/rooveterinaryinc.roo-cline/tasks") }),
                     "AgentLogRoot.all includes Windsurf roots for Cline and Roo Code")

        // ClineReader.readAppended rejects symlinks (lstat), detects truncation/rollback and emits .reset,
        // and falls back to file modification date when ts == 0
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("vorssaint-cline-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tmp) }
        do {
            let taskDir = tmp.appendingPathComponent("task-42", isDirectory: true)
            try fm.createDirectory(at: taskDir, withIntermediateDirectories: true)
            let realFile = taskDir.appendingPathComponent("ui_messages.json")
            let msg1 = #"{"say":"api_req_started","ts":0,"text":"{\"tokensIn\":1000,\"tokensOut\":200,\"cost\":0.005,\"model\":\"custom-unlisted\"}"}"#
            let msg2 = #"{"say":"api_req_started","ts":1790088010000,"text":"{\"tokensIn\":2000,\"tokensOut\":300,\"cost\":0.008,\"model\":\"custom-unlisted\"}"}"#
            let twoMessages = "[\(msg1),\(msg2)]"
            try Data(twoMessages.utf8).write(to: realFile)
            let fixedModified = Date(timeIntervalSince1970: 1_790_000_000)
            try fm.setAttributes([.modificationDate: fixedModified], ofItemAtPath: realFile.path)

            // Symlink rejection
            let symDir = tmp.appendingPathComponent("sym-task", isDirectory: true)
            try fm.createDirectory(at: symDir, withIntermediateDirectories: true)
            let symlinkFile = symDir.appendingPathComponent("ui_messages.json")
            try fm.createSymbolicLink(at: symlinkFile, withDestinationURL: realFile)
            let symCursor = AgentLogCursor(path: symlinkFile.path, provider: .cline)
            var symLines: [Data] = []
            ClineReader.readAppended(symCursor) { symLines.append($0) }
            suite.expect(symLines.isEmpty, "ClineReader.readAppended rejects symlinked ui_messages.json via lstat")

            // Initial read + ts==0 fallback to modified date
            let cursor = AgentLogCursor(path: realFile.path, provider: .cline)
            let store = AgentUsageStore()
            ClineReader.readAppended(cursor) { data in
                let entries = reader.parse(data, state: &cursor.state, now: now)
                store.apply(entries, file: cursor.path, provider: .cline, tracksTurns: true,
                            modified: cursor.modified, now: now)
            }
            suite.expect(store.records.count == 2
                         && store.records.first.map { abs($0.date.timeIntervalSince1970 - fixedModified.timeIntervalSince1970) < 2 } == true,
                         "ClineReader reads ui_messages.json and uses file modified date when ts == 0")

            // Truncation / checkpoint rollback emits .reset and clears rolled-back record
            let rolledBack = "[\(msg1)]"
            try Data(rolledBack.utf8).write(to: realFile)
            var sawReset = false
            ClineReader.readAppended(cursor) { data in
                let entries = reader.parse(data, state: &cursor.state, now: now)
                if entries.contains(where: { if case .reset = $0 { return true }; return false }) {
                    sawReset = true
                }
                store.apply(entries, file: cursor.path, provider: .cline, tracksTurns: true,
                            modified: cursor.modified, now: now)
            }
            suite.expect(sawReset && store.records.count == 1,
                         "ClineReader detects truncation/rollback, emits .reset and drops rolled-back records")
        } catch {
            suite.expect(false, "ClineReader filesystem test failed: \(error)")
        }
    }
}
