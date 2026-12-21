// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// A local LLM currently loaded into memory/VRAM on this Mac (Ollama or LM Studio).
struct LocalLLMModel: Identifiable, Equatable {
    enum Runtime: String, Equatable {
        case ollama = "Ollama"
        case lmStudio = "LM Studio"
    }

    let id: String
    let name: String
    let runtime: Runtime
    let sizeBytes: Int64?
    let vramBytes: Int64?
    let parameterSize: String?
}

/// Pure parsers and localhost-only read-only observer for local LLM runtimes
/// (Ollama on 127.0.0.1:11434 and LM Studio on 127.0.0.1:1234). Zero network
/// traffic leaves the Mac and nothing runs unless explicitly refreshed.
final class LocalLLMMonitor: ObservableObject {
    static let shared = LocalLLMMonitor()
    static let maxResponseBytes = 262_144
    private static let refreshCooldown: TimeInterval = 5.0

    @Published private(set) var loadedModels: [LocalLLMModel] = []
    @Published private(set) var lastChecked: Date?

    private let queue = DispatchQueue(label: "com.vorssaint.local-llm-monitor", qos: .utility)
    private var inFlight = false
    private var lastRefreshStarted: Date = .distantPast
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 0.6
        config.timeoutIntervalForResource = 0.8
        config.httpCookieStorage = nil
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    private init() {}

    func refresh(force: Bool = false) {
        queue.async { [weak self] in
            guard let self, !self.inFlight else { return }
            let now = Date()
            if !force, now.timeIntervalSince(self.lastRefreshStarted) < Self.refreshCooldown {
                return
            }
            self.inFlight = true
            self.lastRefreshStarted = now
            let group = DispatchGroup()
            var ollamaModels: [LocalLLMModel] = []
            var lmStudioModels: [LocalLLMModel] = []

            group.enter()
            self.fetchLocalhost(URL(string: "http://127.0.0.1:11434/api/ps")!) { data in
                let parsed = data.map(Self.parseOllamaPS) ?? []
                self.queue.async {
                    ollamaModels = parsed
                    group.leave()
                }
            }

            group.enter()
            self.fetchLocalhost(URL(string: "http://127.0.0.1:1234/v1/models")!) { data in
                let parsed = data.map(Self.parseLMStudioModels) ?? []
                self.queue.async {
                    lmStudioModels = parsed
                    group.leave()
                }
            }

            group.notify(queue: self.queue) { [weak self] in
                guard let self else { return }
                self.inFlight = false
                let combined = Self.deduplicated(ollamaModels + lmStudioModels)
                let checked = Date()
                DispatchQueue.main.async {
                    self.loadedModels = combined
                    self.lastChecked = checked
                }
            }
        }
    }

    static func deduplicated(_ models: [LocalLLMModel]) -> [LocalLLMModel] {
        var seen = Set<String>()
        return models.filter { seen.insert($0.id).inserted }
    }

    static func parseOllamaPS(_ data: Data) -> [LocalLLMModel] {
        guard data.count <= maxResponseBytes,
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let models = root["models"] as? [[String: Any]] else { return [] }
        let parsed: [LocalLLMModel] = models.compactMap { entry in
            guard let name = entry["name"] as? String, !name.isEmpty else { return nil }
            let size = (entry["size"] as? NSNumber)?.int64Value
            let vram = (entry["size_vram"] as? NSNumber)?.int64Value
            let details = entry["details"] as? [String: Any]
            let params = details?["parameter_size"] as? String
            return LocalLLMModel(id: "ollama:\(name)", name: name, runtime: .ollama,
                                 sizeBytes: size, vramBytes: vram, parameterSize: params)
        }
        return deduplicated(parsed)
    }

    static func parseLMStudioModels(_ data: Data) -> [LocalLLMModel] {
        guard data.count <= maxResponseBytes,
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let items = root["data"] as? [[String: Any]] else { return [] }
        let parsed: [LocalLLMModel] = items.compactMap { entry in
            guard let id = entry["id"] as? String, !id.isEmpty else { return nil }
            return LocalLLMModel(id: "lmstudio:\(id)", name: id, runtime: .lmStudio,
                                 sizeBytes: nil, vramBytes: nil, parameterSize: nil)
        }
        return deduplicated(parsed)
    }

    private func fetchLocalhost(_ url: URL, completion: @escaping (Data?) -> Void) {
        session.dataTask(with: url) { data, response, error in
            let ok = error == nil
                && (response as? HTTPURLResponse)?.statusCode == 200
                && (data?.count ?? 0) <= Self.maxResponseBytes
            completion(ok ? data : nil)
        }.resume()
    }
}
