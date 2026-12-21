// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Exports aggregated local AI usage snapshots as plain RFC-4180 CSV with no
/// prompt or reply content.
enum AgentUsageExporter {
    static func csv(from snapshot: AgentUsageSnapshot, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"

        var lines = ["date,provider,requests,input_tokens,cache_write_tokens,cache_read_tokens,output_tokens,estimated_cost_usd,cache_savings_usd"]
        for bucket in snapshot.days.sorted(by: { $0.start < $1.start }) {
            let day = formatter.string(from: bucket.start)
            for provider in AgentProvider.allCases {
                guard let totals = bucket.byProvider[provider], totals.tokens.total > 0 || totals.requests > 0 else { continue }
                let cost = totals.cost.isFinite ? totals.cost : 0
                let savings = totals.savings.isFinite ? totals.savings : 0
                let row = [
                    day,
                    provider.rawValue,
                    "\(totals.requests)",
                    "\(totals.tokens.input)",
                    "\(totals.tokens.cacheWrite)",
                    "\(totals.tokens.cacheRead)",
                    "\(totals.tokens.output)",
                    String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), cost),
                    String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), savings),
                ].joined(separator: ",")
                lines.append(row)
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
