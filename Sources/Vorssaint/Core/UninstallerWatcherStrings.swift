// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct UninstallerWatcherStrings {
    let removedTitleFormat: String
    let removedBodySimple: String
    let removedBodyWithSizeFormat: String
}

extension FeatureStrings {
    static func uninstallerWatcher(_ language: AppLanguage) -> UninstallerWatcherStrings {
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

private extension UninstallerWatcherStrings {
    static let enUS = UninstallerWatcherStrings(
        removedTitleFormat: "%@ was removed",
        removedBodySimple: "Open Vorssaint Utils Intel Uninstaller to review and clean leftover files.",
        removedBodyWithSizeFormat: "%@ of leftover files found. Open Uninstaller to review and clean."
    )

    static let ptBR = UninstallerWatcherStrings(
        removedTitleFormat: "%@ foi removido",
        removedBodySimple: "Abra o Desinstalador do Vorssaint Utils Intel para revisar e limpar resíduos.",
        removedBodyWithSizeFormat: "%@ de resíduos encontrados. Abra o Desinstalador para revisar e limpar."
    )

    static let tr = UninstallerWatcherStrings(
        removedTitleFormat: "%@ kaldırıldı",
        removedBodySimple: "Artık dosyaları inceleyip temizlemek için Vorssaint Utils Intel Kaldırıcıyı açın.",
        removedBodyWithSizeFormat: "%@ artık dosya bulundu. İnceleyip temizlemek için Kaldırıcıyı açın."
    )

    static let ru = UninstallerWatcherStrings(
        removedTitleFormat: "Приложение %@ удалено",
        removedBodySimple: "Откройте деинсталлятор Vorssaint Utils Intel, чтобы проверить и очистить остаточные файлы.",
        removedBodyWithSizeFormat: "Найдено %@ остаточных файлов. Откройте деинсталлятор для очистки."
    )

    static let es = UninstallerWatcherStrings(
        removedTitleFormat: "%@ fue eliminado",
        removedBodySimple: "Abre el Desinstalador de Vorssaint Utils Intel para revisar y limpiar archivos residuales.",
        removedBodyWithSizeFormat: "Se encontraron %@ de archivos residuales. Abre el Desinstalador para limpiar."
    )

    static let sk = UninstallerWatcherStrings(
        removedTitleFormat: "Aplikácia %@ bola odstránená",
        removedBodySimple: "Otvorte Odinštalátor Vorssaint Utils Intel na kontrolu a vyčistenie zvyšných súborov.",
        removedBodyWithSizeFormat: "Našlo sa %@ zvyšných súborov. Otvorte Odinštalátor na ich vyčistenie."
    )

    static let de = UninstallerWatcherStrings(
        removedTitleFormat: "%@ wurde entfernt",
        removedBodySimple: "Öffne den Vorssaint Utils Intel-Deinstaller, um übrige Dateien zu prüfen und zu bereinigen.",
        removedBodyWithSizeFormat: "%@ an Restdateien gefunden. Öffne den Deinstaller zum Bereinigen."
    )

    static let fr = UninstallerWatcherStrings(
        removedTitleFormat: "%@ a été supprimé",
        removedBodySimple: "Ouvrez le Désinstalleur Vorssaint Utils Intel pour vérifier et nettoyer les fichiers résiduels.",
        removedBodyWithSizeFormat: "%@ de fichiers résiduels trouvés. Ouvrez le Désinstalleur pour nettoyer."
    )

    static let it = UninstallerWatcherStrings(
        removedTitleFormat: "%@ è stato rimosso",
        removedBodySimple: "Apri il Disinstallatore di Vorssaint Utils Intel per verificare e pulire i file residui.",
        removedBodyWithSizeFormat: "Trovati %@ di file residui. Apri il Disinstallatore per pulirli."
    )

    static let ja = UninstallerWatcherStrings(
        removedTitleFormat: "%@ が削除されました",
        removedBodySimple: "Vorssaint Utils Intel アンインストーラを開いて関連ファイルを確認・削除できます。",
        removedBodyWithSizeFormat: "%@ の関連ファイルが見つかりました。アンインストーラで確認・削除できます。"
    )

    static let ko = UninstallerWatcherStrings(
        removedTitleFormat: "%@ 앱이 제거되었습니다",
        removedBodySimple: "Vorssaint Utils Intel 제거 도구를 열어 남은 파일을 확인하고 정리하세요.",
        removedBodyWithSizeFormat: "%@의 남은 파일이 발견되었습니다. 제거 도구에서 확인하고 정리하세요."
    )

    static let uk = UninstallerWatcherStrings(
        removedTitleFormat: "%@ видалено",
        removedBodySimple: "Відкрийте деінсталятор Vorssaint Utils Intel, щоб перевірити й очистити залишкові файли.",
        removedBodyWithSizeFormat: "Знайдено %@ залишкових файлів. Відкрийте деінсталятор для очищення."
    )

    static let zhHans = UninstallerWatcherStrings(
        removedTitleFormat: "已移除 %@",
        removedBodySimple: "打开 Vorssaint Utils Intel 卸载器以检查并清理残留文件。",
        removedBodyWithSizeFormat: "发现 %@ 残留文件，打开卸载器即可检查并清理。"
    )

    static let zhHK = UninstallerWatcherStrings(
        removedTitleFormat: "已移除 %@",
        removedBodySimple: "開啟 Vorssaint Utils Intel 解除安裝器以檢視及清理殘留檔案。",
        removedBodyWithSizeFormat: "發現 %@ 殘留檔案，開啟解除安裝器即可檢視並清理。"
    )

    static let zhTW = UninstallerWatcherStrings(
        removedTitleFormat: "已移除 %@",
        removedBodySimple: "開啟 Vorssaint Utils Intel 解除安裝器以檢視並清理殘留檔案。",
        removedBodyWithSizeFormat: "發現 %@ 殘留檔案，開啟解除安裝器即可檢視並清理。"
    )
}
