// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Localized copy for the SMC Battery Charge Limiter across all 15 languages.
struct BatteryChargeLimitStrings {
    let cardTitle: String
    let enableToggle: String
    let enableCaption: String
    let limitLabel: String
    let topUpButton: String
    let topUpCancelButton: String
    let statusLimitedFormat: String
    let statusTopUp: String
    let statusNeedsApproval: String
    let statusUnsupported: String
    let statusFailed: String
    let authorizeButton: String
}

extension FeatureStrings {
    static func batteryChargeLimit(_ language: AppLanguage) -> BatteryChargeLimitStrings {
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

private extension BatteryChargeLimitStrings {
    static let enUS = BatteryChargeLimitStrings(
        cardTitle: "Battery Charge Limiter (SMC)",
        enableToggle: "Limit maximum battery charge",
        enableCaption: "Preserves battery longevity when plugged in by capping SMC charging (typically 80%). Restored automatically on uninstall.",
        limitLabel: "Charge limit",
        topUpButton: "Charge to 100% now",
        topUpCancelButton: "Cancel top-up",
        statusLimitedFormat: "SMC limit active at %d%%.",
        statusTopUp: "Topping up to 100% (resumes limit automatically afterward).",
        statusNeedsApproval: "Approve the background SMC helper in System Settings → Login Items to apply charge limits.",
        statusUnsupported: "Battery charge limiting SMC keys were not found on this Mac.",
        statusFailed: "Could not apply the SMC battery charge limit. Check helper permissions or try again.",
        authorizeButton: "Authorize SMC helper"
    )

    static let ptBR = BatteryChargeLimitStrings(
        cardTitle: "Limitador de Carga da Bateria (SMC)",
        enableToggle: "Limitar carga máxima da bateria",
        enableCaption: "Preserva a saúde da bateria quando conectado à tomada limitando a carga no SMC (ex.: 80%). Restaurado automaticamente ao desinstalar.",
        limitLabel: "Limite de carga",
        topUpButton: "Carregar até 100% agora",
        topUpCancelButton: "Cancelar carga total",
        statusLimitedFormat: "Limite SMC ativo em %d%%.",
        statusTopUp: "Carregando até 100% (retoma o limite automaticamente ao concluir).",
        statusNeedsApproval: "Aprove o helper SMC em Ajustes do Sistema → Itens de Início para aplicar o limite de carga.",
        statusUnsupported: "Chaves SMC de limite de carga não encontradas neste Mac.",
        statusFailed: "Não foi possível aplicar o limite de carga SMC. Verifique as permissões do helper ou tente novamente.",
        authorizeButton: "Autorizar helper SMC"
    )

    static let es = BatteryChargeLimitStrings(
        cardTitle: "Limitador de carga de batería (SMC)",
        enableToggle: "Limitar la carga máxima de la batería",
        enableCaption: "Protege la vida útil de la batería conectado a la corriente limitando la carga SMC (ej. 80%).",
        limitLabel: "Límite de carga",
        topUpButton: "Cargar al 100% ahora",
        topUpCancelButton: "Cancelar carga completa",
        statusLimitedFormat: "Límite SMC activo al %d%%.",
        statusTopUp: "Cargando hasta el 100%.",
        statusNeedsApproval: "Aprueba el asistente SMC en Ajustes del Sistema → Ítems de inicio.",
        statusUnsupported: "No se encontraron claves SMC de carga en este Mac.",
        statusFailed: "No se pudo aplicar el límite de carga SMC. Comprueba los permisos del asistente o inténtalo de nuevo.",
        authorizeButton: "Autorizar asistente SMC"
    )

    static let fr = BatteryChargeLimitStrings(
        cardTitle: "Limiteur de charge batterie (SMC)",
        enableToggle: "Limiter la charge maximale de la batterie",
        enableCaption: "Préserve la longévité de la batterie sur secteur en plafonnant la charge SMC (ex. 80%).",
        limitLabel: "Limite de charge",
        topUpButton: "Charger à 100% maintenant",
        topUpCancelButton: "Annuler la charge complète",
        statusLimitedFormat: "Limite SMC active à %d%%.",
        statusTopUp: "Charge complète jusqu’à 100% en cours.",
        statusNeedsApproval: "Autorisez l’utilitaire SMC dans Réglages Système → Ouverture.",
        statusUnsupported: "Clés SMC de limite de charge introuvables sur ce Mac.",
        statusFailed: "Impossible d’appliquer la limite de charge SMC. Vérifiez les autorisations de l’utilitaire ou réessayez.",
        authorizeButton: "Autoriser l’utilitaire SMC"
    )

    static let de = BatteryChargeLimitStrings(
        cardTitle: "Batterie-Ladelimit (SMC)",
        enableToggle: "Maximale Batterieladung begrenzen",
        enableCaption: "Schont den Akku am Netzteil durch ein SMC-Ladelimit (z. B. 80%). Wird bei Deinstallation zurückgesetzt.",
        limitLabel: "Ladelimit",
        topUpButton: "Jetzt auf 100% laden",
        topUpCancelButton: "Vollladen abbrechen",
        statusLimitedFormat: "SMC-Limit aktiv bei %d%%.",
        statusTopUp: "Lädt einmalig auf 100%.",
        statusNeedsApproval: "SMC-Hilfsprogramm in Systemeinstellungen → Anmeldeobjekte erlauben.",
        statusUnsupported: "Keine SMC-Ladelimit-Schlüssel auf diesem Mac gefunden.",
        statusFailed: "Das SMC-Ladelimit konnte nicht angewendet werden. Prüfe die Berechtigungen des Helfers oder versuche es erneut.",
        authorizeButton: "SMC-Helfer autorisieren"
    )

    static let it = BatteryChargeLimitStrings(
        cardTitle: "Limitatore di carica batteria (SMC)",
        enableToggle: "Limita carica massima della batteria",
        enableCaption: "Preserva la salute della batteria collegata all’alimentazione limitando la carica SMC (es. 80%).",
        limitLabel: "Limite di carica",
        topUpButton: "Carica al 100% ora",
        topUpCancelButton: "Annulla ricarica completa",
        statusLimitedFormat: "Limite SMC attivo al %d%%.",
        statusTopUp: "Ricarica fino al 100% in corso.",
        statusNeedsApproval: "Approva il helper SMC in Impostazioni di Sistema → Elementi login.",
        statusUnsupported: "Chiavi SMC di limite carica non trovate su questo Mac.",
        statusFailed: "Impossibile applicare il limite di carica SMC. Verifica i permessi dell’helper o riprova.",
        authorizeButton: "Autorizza helper SMC"
    )

    static let tr = BatteryChargeLimitStrings(
        cardTitle: "Pil Şarj Sınırlayıcı (SMC)",
        enableToggle: "Maksimum pil şarjını sınırla",
        enableCaption: "Prize takılıyken SMC şarjını (ör. %80) sınırlayarak pil ömrünü korur.",
        limitLabel: "Şarj sınırı",
        topUpButton: "Şimdi %100’e şarj et",
        topUpCancelButton: "Tam şarjı iptal et",
        statusLimitedFormat: "SMC sınırı %%%d olarak etkin.",
        statusTopUp: "%100’e kadar şarj ediliyor.",
        statusNeedsApproval: "SMC yardımcısını Sistem Ayarları → Oturum Açma Öğeleri’nden onaylayın.",
        statusUnsupported: "Bu Mac’te pil şarj sınırı SMC anahtarları bulunamadı.",
        statusFailed: "SMC pil şarj sınırı uygulanamadı. Yardımcı izinlerini kontrol edin veya tekrar deneyin.",
        authorizeButton: "SMC yardımcısını yetkilendir"
    )

    static let ru = BatteryChargeLimitStrings(
        cardTitle: "Ограничитель заряда батареи (SMC)",
        enableToggle: "Ограничить максимальный заряд батареи",
        enableCaption: "Продлевает срок службы аккумулятора при работе от сети с помощью лимита SMC (напр. 80%).",
        limitLabel: "Лимит заряда",
        topUpButton: "Зарядить до 100% сейчас",
        topUpCancelButton: "Отменить полную зарядку",
        statusLimitedFormat: "Лимит SMC активен: %d%%.",
        statusTopUp: "Зарядка до 100%.",
        statusNeedsApproval: "Разрешите фоновый SMC-помощник в Системных настройках → Объекты входа.",
        statusUnsupported: "Ключи SMC для ограничения заряда не найдены на этом Mac.",
        statusFailed: "Не удалось применить лимит заряда SMC. Проверьте разрешения помощника или повторите попытку.",
        authorizeButton: "Авторизовать SMC-помощник"
    )

    static let uk = BatteryChargeLimitStrings(
        cardTitle: "Обмежувач заряду батареї (SMC)",
        enableToggle: "Обмежити максимальний заряд батареї",
        enableCaption: "Зберігає ресурс акумулятора під час роботи від мережі за допомогою ліміту SMC (напр. 80%).",
        limitLabel: "Ліміт заряду",
        topUpButton: "Зарядити до 100% зараз",
        topUpCancelButton: "Скасувати повний заряд",
        statusLimitedFormat: "Ліміт SMC активний: %d%%.",
        statusTopUp: "Заряджання до 100%.",
        statusNeedsApproval: "Дозвольте фоновий SMC-помічник у Системних параметрах → Об’єкти входу.",
        statusUnsupported: "Ключі SMC для обмеження заряду не знайдено на цьому Mac.",
        statusFailed: "Не вдалося застосувати ліміт заряду SMC. Перевірте дозволи помічника або спробуйте ще раз.",
        authorizeButton: "Авторизувати SMC-помічник"
    )

    static let sk = BatteryChargeLimitStrings(
        cardTitle: "Obmedzovač nabíjania batérie (SMC)",
        enableToggle: "Obmedziť maximálne nabitie batérie",
        enableCaption: "Šetrí životnosť batérie na napájaní obmedzením nabíjania SMC (napr. 80%).",
        limitLabel: "Limit nabíjania",
        topUpButton: "Nabiť teraz na 100%",
        topUpCancelButton: "Zrušiť plné nabitie",
        statusLimitedFormat: "SMC limit aktívny na %d%%.",
        statusTopUp: "Nabíjanie do 100%.",
        statusNeedsApproval: "Povoľte SMC pomocníka v Nastaveniach systému → Položky prihlásenia.",
        statusUnsupported: "SMC kľúče pre limit nabíjania sa na tomto Macu nenašli.",
        statusFailed: "Nepodarilo sa použiť limit nabíjania SMC. Skontrolujte oprávnenia pomocníka alebo to skúste znova.",
        authorizeButton: "Autorizovať SMC pomocníka"
    )

    static let ja = BatteryChargeLimitStrings(
        cardTitle: "バッテリー充電リミッター (SMC)",
        enableToggle: "最大充電量を制限する",
        enableCaption: "電源接続時のSMC充電上限（例：80%）を設定してバッテリー寿命を保護します。",
        limitLabel: "充電上限",
        topUpButton: "今すぐ100%まで充電",
        topUpCancelButton: "フル充電をキャンセル",
        statusLimitedFormat: "SMCリミット有効（%d%%）。",
        statusTopUp: "100%まで充電中。",
        statusNeedsApproval: "システム設定 → ログイン項目でSMCヘルパーを許可してください。",
        statusUnsupported: "このMacでは充電制限SMCキーが見つかりませんでした。",
        statusFailed: "SMC充電上限を適用できませんでした。ヘルパーの権限を確認するか、もう一度お試しください。",
        authorizeButton: "SMCヘルパーを許可"
    )

    static let ko = BatteryChargeLimitStrings(
        cardTitle: "배터리 충전 제한 (SMC)",
        enableToggle: "최대 배터리 충전 제한",
        enableCaption: "전원 연결 시 SMC 충전 상한(예: 80%)을 설정하여 배터리 수명을 보호합니다.",
        limitLabel: "충전 상한",
        topUpButton: "지금 100%까지 충전",
        topUpCancelButton: "완충 취소",
        statusLimitedFormat: "SMC 제한 활성화됨 (%d%%).",
        statusTopUp: "100%까지 충전 중.",
        statusNeedsApproval: "시스템 설정 → 로그인 항목에서 SMC 도우미를 승인하세요.",
        statusUnsupported: "이 Mac에서 충전 제한 SMC 키를 찾을 수 없습니다.",
        statusFailed: "SMC 배터리 충전 제한을 적용할 수 없습니다. 도우미 권한을 확인하거나 다시 시도하세요.",
        authorizeButton: "SMC 도우미 승인"
    )

    static let zhHans = BatteryChargeLimitStrings(
        cardTitle: "电池充电上限 (SMC)",
        enableToggle: "限制电池最大充电量",
        enableCaption: "插电使用时通过 SMC 限制充电上限（例如 80%）以延长电池寿命，卸载时自动恢复。",
        limitLabel: "充电上限",
        topUpButton: "立即充至 100%",
        topUpCancelButton: "取消充满",
        statusLimitedFormat: "SMC 上限已启用：%d%%。",
        statusTopUp: "正在充至 100%。",
        statusNeedsApproval: "请在系统设置 → 登录项中批准后台 SMC 助手。",
        statusUnsupported: "此 Mac 上未检测到电池充电限制 SMC 键。",
        statusFailed: "无法应用 SMC 电池充电上限。请检查助手权限或重试。",
        authorizeButton: "授权 SMC 助手"
    )

    static let zhHK = BatteryChargeLimitStrings(
        cardTitle: "電池充電上限 (SMC)",
        enableToggle: "限制電池最大充電量",
        enableCaption: "插電使用時透過 SMC 限制充電上限（例如 80%）以延長電池壽命。",
        limitLabel: "充電上限",
        topUpButton: "立即充至 100%",
        topUpCancelButton: "取消充滿",
        statusLimitedFormat: "SMC 上限已啟用：%d%%。",
        statusTopUp: "正在充至 100%。",
        statusNeedsApproval: "請於系統設定 → 登入項目批准後台 SMC 助手。",
        statusUnsupported: "此 Mac 上找不到電池充電限制 SMC 鍵。",
        statusFailed: "無法套用 SMC 電池充電上限。請檢查助手權限或重試。",
        authorizeButton: "授權 SMC 助手"
    )

    static let zhTW = BatteryChargeLimitStrings(
        cardTitle: "電池充電上限 (SMC)",
        enableToggle: "限制電池最大充電量",
        enableCaption: "插電使用時透過 SMC 限制充電上限（例如 80%）以延長電池壽命。",
        limitLabel: "充電上限",
        topUpButton: "立即充至 100%",
        topUpCancelButton: "取消充滿",
        statusLimitedFormat: "SMC 上限已啟用：%d%%。",
        statusTopUp: "正在充至 100%。",
        statusNeedsApproval: "請在系統設定 → 登入項目中核准背景 SMC 助手。",
        statusUnsupported: "此 Mac 上找不到電池充電限制 SMC 鍵。",
        statusFailed: "無法套用 SMC 電池充電上限。請檢查助手權限或重試。",
        authorizeButton: "授權 SMC 助手"
    )
}
