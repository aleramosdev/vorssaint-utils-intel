// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct UpdateSigningStrings {
    let stableActiveTitle: String
    let stableActiveCaption: String
    let developerIDCaption: String
    let adHocTitle: String
    let adHocCaption: String
    let enableButton: String
    let enablingButton: String
}

extension FeatureStrings {
    static func updateSigning(_ language: AppLanguage) -> UpdateSigningStrings {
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

private extension UpdateSigningStrings {
    static let enUS = UpdateSigningStrings(
        stableActiveTitle: "Stable update signature active",
        stableActiveCaption: "macOS permissions stay intact when Vorssaint Utils Intel updates.",
        developerIDCaption: "Signed with Apple Developer ID. macOS permissions stay intact across updates.",
        adHocTitle: "Ad-hoc signature (permissions reset on update)",
        adHocCaption: "Enable local stable signing once so future updates keep Accessibility, Screen Recording and Automation grants.",
        enableButton: "Enable stable signing",
        enablingButton: "Enabling…"
    )

    static let ptBR = UpdateSigningStrings(
        stableActiveTitle: "Assinatura estável ativa",
        stableActiveCaption: "Suas permissões do macOS permanecem intactas nas atualizações.",
        developerIDCaption: "Assinado com Apple Developer ID. Suas permissões permanecem intactas nas atualizações.",
        adHocTitle: "Assinatura temporária (permissões resetam ao atualizar)",
        adHocCaption: "Ative a assinatura local estável uma vez para manter Acessibilidade, Gravação de Tela e Automação nas próximas atualizações.",
        enableButton: "Ativar assinatura estável",
        enablingButton: "Ativando…"
    )

    static let tr = UpdateSigningStrings(
        stableActiveTitle: "Kararlı güncelleme imzası etkin",
        stableActiveCaption: "Vorssaint Utils Intel güncellendiğinde macOS izinleri korunur.",
        developerIDCaption: "Apple Developer ID ile imzalandı. Güncellemelerde izinler korunur.",
        adHocTitle: "Geçici imza (güncellemede izinler sıfırlanır)",
        adHocCaption: "Gelecekteki güncellemelerde izinlerin korunması için yerel kararlı imzayı bir kez etkinleştirin.",
        enableButton: "Kararlı imzayı etkinleştir",
        enablingButton: "Etkinleştiriliyor…"
    )

    static let ru = UpdateSigningStrings(
        stableActiveTitle: "Стабильная подпись обновлений активна",
        stableActiveCaption: "Разрешения macOS сохраняются при обновлениях Vorssaint Utils Intel.",
        developerIDCaption: "Подписано Apple Developer ID. Разрешения macOS сохраняются при обновлениях.",
        adHocTitle: "Временная подпись (разрешения сбрасываются при обновлении)",
        adHocCaption: "Включите локальную стабильную подпись один раз, чтобы обновления сохраняли права доступа.",
        enableButton: "Включить стабильную подпись",
        enablingButton: "Включение…"
    )

    static let es = UpdateSigningStrings(
        stableActiveTitle: "Firma estable de actualización activa",
        stableActiveCaption: "Los permisos de macOS se mantienen intactos al actualizar Vorssaint Utils Intel.",
        developerIDCaption: "Firmado con Apple Developer ID. Los permisos de macOS se mantienen al actualizar.",
        adHocTitle: "Firma temporal (los permisos se reinician al actualizar)",
        adHocCaption: "Activa la firma local estable una vez para conservar Accesibilidad, Grabación de pantalla y Automatización.",
        enableButton: "Activar firma estable",
        enablingButton: "Activando…"
    )

    static let sk = UpdateSigningStrings(
        stableActiveTitle: "Stabilný podpis aktualizácií je aktívny",
        stableActiveCaption: "Povolenia macOS zostávajú pri aktualizácii Vorssaint Utils Intel zachované.",
        developerIDCaption: "Podpísané pomocou Apple Developer ID. Povolenia zostávajú zachované.",
        adHocTitle: "Dočasný podpis (povolenia sa pri aktualizácii resetujú)",
        adHocCaption: "Zapnite raz lokálny stabilný podpis, aby budúce aktualizácie zachovali udelené povolenia.",
        enableButton: "Zapnúť stabilný podpis",
        enablingButton: "Zapína sa…"
    )

    static let de = UpdateSigningStrings(
        stableActiveTitle: "Stabile Update-Signatur aktiv",
        stableActiveCaption: "macOS-Berechtigungen bleiben bei Updates von Vorssaint Utils Intel erhalten.",
        developerIDCaption: "Mit Apple Developer ID signiert. Berechtigungen bleiben bei Updates erhalten.",
        adHocTitle: "Ad-hoc-Signatur (Berechtigungen gehen bei Updates verloren)",
        adHocCaption: "Aktiviere einmalig die lokale stabile Signatur, damit künftige Updates alle Berechtigungen behalten.",
        enableButton: "Stabile Signatur aktivieren",
        enablingButton: "Aktivieren…"
    )

    static let fr = UpdateSigningStrings(
        stableActiveTitle: "Signature de mise à jour stable active",
        stableActiveCaption: "Les autorisations macOS restent intactes lors des mises à jour de Vorssaint Utils Intel.",
        developerIDCaption: "Signé avec Apple Developer ID. Les autorisations restent intactes lors des mises à jour.",
        adHocTitle: "Signature ad-hoc (autorisations réinitialisées à la mise à jour)",
        adHocCaption: "Activez la signature locale stable une fois pour conserver vos autorisations lors des prochaines mises à jour.",
        enableButton: "Activer la signature stable",
        enablingButton: "Activation…"
    )

    static let it = UpdateSigningStrings(
        stableActiveTitle: "Firma di aggiornamento stabile attiva",
        stableActiveCaption: "I permessi di macOS restano intatti quando Vorssaint Utils Intel si aggiorna.",
        developerIDCaption: "Firmato con Apple Developer ID. I permessi restano intatti negli aggiornamenti.",
        adHocTitle: "Firma temporanea (i permessi si azzerano agli aggiornamenti)",
        adHocCaption: "Attiva una volta la firma locale stabile per mantenere Accessibilità, Registrazione schermo e Automazione.",
        enableButton: "Attiva firma stabile",
        enablingButton: "Attivazione…"
    )

    static let ja = UpdateSigningStrings(
        stableActiveTitle: "安定したアップデート署名が有効",
        stableActiveCaption: "Vorssaint Utils Intelのアップデート後もmacOSの権限が維持されます。",
        developerIDCaption: "Apple Developer IDで署名済みです。アップデート後も権限が維持されます。",
        adHocTitle: "一時的な署名（アップデート時に権限がリセットされます）",
        adHocCaption: "ローカル安定署名を一度有効にすると、今後のアップデートでも権限が保持されます。",
        enableButton: "安定署名を有効にする",
        enablingButton: "有効化中…"
    )

    static let ko = UpdateSigningStrings(
        stableActiveTitle: "안정적인 업데이트 서명 활성화됨",
        stableActiveCaption: "Vorssaint Utils Intel 업데이트 시 macOS 권한이 그대로 유지됩니다.",
        developerIDCaption: "Apple Developer ID로 서명되었습니다. 업데이트 시 권한이 유지됩니다.",
        adHocTitle: "임시 서명 (업데이트 시 권한 초기화)",
        adHocCaption: "로컬 안정 서명을 한 번 활성화하면 이후 업데이트에서도 접근성 및 화면 기록 권한이 유지됩니다.",
        enableButton: "안정 서명 활성화",
        enablingButton: "활성화 중…"
    )

    static let uk = UpdateSigningStrings(
        stableActiveTitle: "Стабільний підпис оновлень активний",
        stableActiveCaption: "Дозволи macOS зберігаються під час оновлень Vorssaint Utils Intel.",
        developerIDCaption: "Підписано Apple Developer ID. Дозволи macOS зберігаються під час оновлень.",
        adHocTitle: "Тимчасовий підпис (дозволи скидаються при оновленні)",
        adHocCaption: "Увімкніть локальний стабільний підпис один раз, щоб майбутні оновлення зберігали надані дозволи.",
        enableButton: "Увімкнути стабільний підпис",
        enablingButton: "Увімкнення…"
    )

    static let zhHans = UpdateSigningStrings(
        stableActiveTitle: "稳定更新签名已启用",
        stableActiveCaption: "更新 Vorssaint Utils Intel 时，macOS 权限将保持不变。",
        developerIDCaption: "已使用 Apple Developer ID 签名，更新时权限保持不变。",
        adHocTitle: "临时签名（更新后权限会重置）",
        adHocCaption: "启用一次本地稳定签名后，后续更新将保留辅助功能、屏幕录制与自动化权限。",
        enableButton: "启用稳定签名",
        enablingButton: "正在启用…"
    )

    static let zhHK = UpdateSigningStrings(
        stableActiveTitle: "穩定更新簽署已啟用",
        stableActiveCaption: "更新 Vorssaint Utils Intel 時，macOS 權限將保持不變。",
        developerIDCaption: "已使用 Apple Developer ID 簽署，更新時權限保持不變。",
        adHocTitle: "臨時簽署（更新後權限會重設）",
        adHocCaption: "啟用一次本地穩定簽署後，日後更新將保留輔助使用、螢幕錄製及自動化權限。",
        enableButton: "啟用穩定簽署",
        enablingButton: "正在啟用…"
    )

    static let zhTW = UpdateSigningStrings(
        stableActiveTitle: "穩定更新簽章已啟用",
        stableActiveCaption: "更新 Vorssaint Utils Intel 時，macOS 權限會保持不變。",
        developerIDCaption: "已使用 Apple Developer ID 簽署，更新時權限會保持不變。",
        adHocTitle: "臨時簽章（更新後權限會重設）",
        adHocCaption: "啟用一次本地穩定簽章後，未來更新將保留輔助使用、螢幕錄製與自動化權限。",
        enableButton: "啟用穩定簽章",
        enablingButton: "正在啟用…"
    )
}
