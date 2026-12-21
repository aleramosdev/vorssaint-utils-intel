// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct AgentPanelStrings {
    let localModelsTitle: String
    let localModelFreeLabel: String
    let exportCSVButton: String
    let exportedNotice: String
}

extension FeatureStrings {
    static func agentPanel(_ language: AppLanguage) -> AgentPanelStrings {
        switch language {
        case .enUS: return .enUS
        case .ptBR: return .ptBR
        case .tr: return .tr
        case .ru: return .ru
        case .es: return .es
        case .sk: return .sk
        case .de: return .de
        case .fr: return .fr
        case .it: return .it
        case .ja: return .ja
        case .ko: return .ko
        case .uk: return .uk
        case .zhHans: return .zhHans
        case .zhHK: return .zhHK
        case .zhTW: return .zhTW
        }
    }
}

private extension AgentPanelStrings {
    static let enUS = AgentPanelStrings(
        localModelsTitle: "Local LLMs",
        localModelFreeLabel: "Local · $0",
        exportCSVButton: "Export CSV",
        exportedNotice: "Usage exported to CSV"
    )

    static let ptBR = AgentPanelStrings(
        localModelsTitle: "LLMs locais",
        localModelFreeLabel: "Local · $0",
        exportCSVButton: "Exportar CSV",
        exportedNotice: "Uso exportado para CSV"
    )

    static let tr = AgentPanelStrings(
        localModelsTitle: "Yerel LLM’ler",
        localModelFreeLabel: "Yerel · $0",
        exportCSVButton: "CSV Dışa Aktar",
        exportedNotice: "Kullanım CSV olarak dışa aktarıldı"
    )

    static let ru = AgentPanelStrings(
        localModelsTitle: "Локальные LLM",
        localModelFreeLabel: "Локально · $0",
        exportCSVButton: "Экспорт CSV",
        exportedNotice: "Статистика экспортирована в CSV"
    )

    static let es = AgentPanelStrings(
        localModelsTitle: "LLMs locales",
        localModelFreeLabel: "Local · $0",
        exportCSVButton: "Exportar CSV",
        exportedNotice: "Uso exportado a CSV"
    )

    static let sk = AgentPanelStrings(
        localModelsTitle: "Lokálne LLM",
        localModelFreeLabel: "Lokálne · $0",
        exportCSVButton: "Exportovať CSV",
        exportedNotice: "Využitie exportované do CSV"
    )

    static let de = AgentPanelStrings(
        localModelsTitle: "Lokale LLMs",
        localModelFreeLabel: "Lokal · $0",
        exportCSVButton: "CSV exportieren",
        exportedNotice: "Nutzung als CSV exportiert"
    )

    static let fr = AgentPanelStrings(
        localModelsTitle: "LLMs locaux",
        localModelFreeLabel: "Local · $0",
        exportCSVButton: "Exporter CSV",
        exportedNotice: "Utilisation exportée en CSV"
    )

    static let it = AgentPanelStrings(
        localModelsTitle: "LLM locali",
        localModelFreeLabel: "Locale · $0",
        exportCSVButton: "Esporta CSV",
        exportedNotice: "Utilizzo esportato in CSV"
    )

    static let ja = AgentPanelStrings(
        localModelsTitle: "ローカル LLM",
        localModelFreeLabel: "ローカル · $0",
        exportCSVButton: "CSV を書き出す",
        exportedNotice: "使用量を CSV に書き出しました"
    )

    static let ko = AgentPanelStrings(
        localModelsTitle: "로컬 LLM",
        localModelFreeLabel: "로컬 · $0",
        exportCSVButton: "CSV 내보내기",
        exportedNotice: "사용량이 CSV로 내보내졌습니다"
    )

    static let uk = AgentPanelStrings(
        localModelsTitle: "Локальні LLM",
        localModelFreeLabel: "Локально · $0",
        exportCSVButton: "Експорт CSV",
        exportedNotice: "Використання експортовано в CSV"
    )

    static let zhHans = AgentPanelStrings(
        localModelsTitle: "本地大语言模型",
        localModelFreeLabel: "本地 · $0",
        exportCSVButton: "导出 CSV",
        exportedNotice: "已导出使用统计 CSV"
    )

    static let zhHK = AgentPanelStrings(
        localModelsTitle: "本機大型語言模型",
        localModelFreeLabel: "本機 · $0",
        exportCSVButton: "匯出 CSV",
        exportedNotice: "已匯出使用統計 CSV"
    )

    static let zhTW = AgentPanelStrings(
        localModelsTitle: "本機大型語言模型",
        localModelFreeLabel: "本機 · $0",
        exportCSVButton: "匯出 CSV",
        exportedNotice: "已匯出使用統計 CSV"
    )
}
