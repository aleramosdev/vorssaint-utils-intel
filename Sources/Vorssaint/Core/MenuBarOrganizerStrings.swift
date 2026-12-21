// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Localized copy for the native Menu Bar Icon Organizer across all 15 languages.
struct MenuBarOrganizerStrings {
    let cardTitle: String
    let enableToggle: String
    let enableCaption: String
    let autoCollapseLabel: String
    let autoCollapseNever: String
    let autoCollapseSecondsFormat: String
    let toggleNowButton: String
    let usageHint: String
}

extension FeatureStrings {
    static func menuBarOrganizer(_ language: AppLanguage) -> MenuBarOrganizerStrings {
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

private extension MenuBarOrganizerStrings {
    static let enUS = MenuBarOrganizerStrings(
        cardTitle: "Menu Bar Icon Organizer",
        enableToggle: "Collapse extra menu bar icons",
        enableCaption: "Adds a clean chevron toggle and divider to hide cluttered third-party menu bar icons.",
        autoCollapseLabel: "Auto-collapse after revealing",
        autoCollapseNever: "Never",
        autoCollapseSecondsFormat: "%d s",
        toggleNowButton: "Toggle hidden icons",
        usageHint: "Hold ⌘ and drag any menu bar icon to the left of the “·” divider, then click the chevron to hide or reveal them."
    )

    static let ptBR = MenuBarOrganizerStrings(
        cardTitle: "Organizador da Barra de Menus",
        enableToggle: "Recolher ícones extras da barra de menus",
        enableCaption: "Adiciona uma seta discreta e separador para ocultar ícones de terceiros na barra de menus.",
        autoCollapseLabel: "Recolher automaticamente após revelar",
        autoCollapseNever: "Nunca",
        autoCollapseSecondsFormat: "%d s",
        toggleNowButton: "Alternar ícones ocultos",
        usageHint: "Segure ⌘ e arraste qualquer ícone da barra de menus para a esquerda do separador “·”; depois clique na seta para ocultar ou revelar."
    )

    static let es = MenuBarOrganizerStrings(
        cardTitle: "Organizador de la barra de menús",
        enableToggle: "Ocultar iconos extra de la barra de menús",
        enableCaption: "Añade una flecha y separador para contraer iconos de terceros en la barra de menús.",
        autoCollapseLabel: "Contraer automáticamente tras mostrar",
        autoCollapseNever: "Nunca",
        autoCollapseSecondsFormat: "%d s",
        toggleNowButton: "Alternar iconos ocultos",
        usageHint: "Mantén pulsado ⌘ y arrastra cualquier icono a la izquierda del separador “·”."
    )

    static let fr = MenuBarOrganizerStrings(
        cardTitle: "Organiseur de barre des menus",
        enableToggle: "Masquer les icônes superflues de la barre des menus",
        enableCaption: "Ajoute un chevron discret et un séparateur pour replier les icônes tierces.",
        autoCollapseLabel: "Replier automatiquement après affichage",
        autoCollapseNever: "Jamais",
        autoCollapseSecondsFormat: "%d s",
        toggleNowButton: "Basculer les icônes masquées",
        usageHint: "Maintenez ⌘ et glissez les icônes à gauche du séparateur «\u{00A0}·\u{00A0}»."
    )

    static let de = MenuBarOrganizerStrings(
        cardTitle: "Menüleisten-Organizer",
        enableToggle: "Zusätzliche Menüleisten-Symbole ausblenden",
        enableCaption: "Fügt einen kompakten Pfeil und Trenner zum Einklappen von Drittanbieter-Symbolen hinzu.",
        autoCollapseLabel: "Nach dem Einblenden automatisch einklappen",
        autoCollapseNever: "Nie",
        autoCollapseSecondsFormat: "%d s",
        toggleNowButton: "Verborgene Symbole umschalten",
        usageHint: "Halte ⌘ gedrückt und ziehe Symbole links neben den Trenner „·“."
    )

    static let it = MenuBarOrganizerStrings(
        cardTitle: "Organizzatore barra dei menu",
        enableToggle: "Comprimi icone extra nella barra dei menu",
        enableCaption: "Aggiunge una freccia discreta e un divisore per nascondere le icone superflue.",
        autoCollapseLabel: "Richiudi automaticamente dopo l’apertura",
        autoCollapseNever: "Mai",
        autoCollapseSecondsFormat: "%d s",
        toggleNowButton: "Mostra/nascondi icone",
        usageHint: "Tieni premuto ⌘ e trascina le icone a sinistra del divisore “·”."
    )

    static let tr = MenuBarOrganizerStrings(
        cardTitle: "Menü Çubuğu Simge Düzenleyici",
        enableToggle: "Fazla menü çubuğu simgelerini gizle",
        enableCaption: "Üçüncü taraf menü çubuğu simgelerini daraltmak için sade bir ok ve ayırıcı ekler.",
        autoCollapseLabel: "Açıldıktan sonra otomatik daralt",
        autoCollapseNever: "Asla",
        autoCollapseSecondsFormat: "%d sn",
        toggleNowButton: "Gizli simgeleri değiştir",
        usageHint: "⌘ tuşunu basılı tutup simgeleri “·” ayırıcısının soluna sürükleyin."
    )

    static let ru = MenuBarOrganizerStrings(
        cardTitle: "Организатор строки меню",
        enableToggle: "Скрывать лишние значки в строке меню",
        enableCaption: "Добавляет аккуратную стрелку и разделитель для сворачивания значков сторонних программ.",
        autoCollapseLabel: "Автосворачивание после показа",
        autoCollapseNever: "Никогда",
        autoCollapseSecondsFormat: "%d с",
        toggleNowButton: "Показать/скрыть значки",
        usageHint: "Удерживайте ⌘ и перетащите нужные значки левее разделителя «·»."
    )

    static let uk = MenuBarOrganizerStrings(
        cardTitle: "Організатор рядка меню",
        enableToggle: "Приховувати зайві значки у рядку меню",
        enableCaption: "Додає стрілку та розділювач для згортання значків сторонніх програм.",
        autoCollapseLabel: "Автозгортання після показу",
        autoCollapseNever: "Ніколи",
        autoCollapseSecondsFormat: "%d с",
        toggleNowButton: "Показати/приховати значки",
        usageHint: "Утримуйте ⌘ та перетягніть значки ліворуч від розділювача «·»."
    )

    static let sk = MenuBarOrganizerStrings(
        cardTitle: "Organizér lišty ponúk",
        enableToggle: "Skryť nadbytočné ikony v lište ponúk",
        enableCaption: "Pridá nenápadnú šípku a oddeľovač na zbalenie ikon tretích strán.",
        autoCollapseLabel: "Automaticky zbaliť po zobrazení",
        autoCollapseNever: "Nikdy",
        autoCollapseSecondsFormat: "%d s",
        toggleNowButton: "Prepnúť skryté ikony",
        usageHint: "Podržte ⌘ a presuňte ikony doľava od oddeľovača „·“."
    )

    static let ja = MenuBarOrganizerStrings(
        cardTitle: "メニューバーアイコン整理",
        enableToggle: "余分なメニューバーアイコンを折りたたむ",
        enableCaption: "シンプルな矢印と区切りを追加し、サードパーティアイコンを1クリックで隠せます。",
        autoCollapseLabel: "表示後に自動で折りたたむ",
        autoCollapseNever: "なし",
        autoCollapseSecondsFormat: "%d秒",
        toggleNowButton: "非表示アイコンを切替",
        usageHint: "⌘キーを押しながらアイコンを「·」の左へドラッグしてください。"
    )

    static let ko = MenuBarOrganizerStrings(
        cardTitle: "메뉴 막대 아이콘 정리기",
        enableToggle: "추가 메뉴 막대 아이콘 접기",
        enableCaption: "화살표 버튼과 구분선을 추가해 복잡한 메뉴 막대 아이콘을 숨깁니다.",
        autoCollapseLabel: "표시 후 자동 접기",
        autoCollapseNever: "안 함",
        autoCollapseSecondsFormat: "%d초",
        toggleNowButton: "숨겨진 아이콘 전환",
        usageHint: "⌘ 키를 누른 채 아이콘을 “·” 구분선 왼쪽으로 드래그하세요."
    )

    static let zhHans = MenuBarOrganizerStrings(
        cardTitle: "菜单栏图标整理器",
        enableToggle: "折叠多余的菜单栏图标",
        enableCaption: "添加一个简洁箭头与分隔点，一键隐藏杂乱的第三方菜单栏图标。",
        autoCollapseLabel: "展开后自动重新折叠",
        autoCollapseNever: "从不",
        autoCollapseSecondsFormat: "%d 秒",
        toggleNowButton: "切换隐藏图标",
        usageHint: "按住 ⌘ 将图标拖到“·”分隔点左侧，点击箭头即可隐藏或展开。"
    )

    static let zhHK = MenuBarOrganizerStrings(
        cardTitle: "選單列圖示整理器",
        enableToggle: "摺疊多餘的選單列圖示",
        enableCaption: "加入簡潔箭頭與分隔點，一鍵隱藏雜亂的第三方選單列圖示。",
        autoCollapseLabel: "展開後自動重新摺疊",
        autoCollapseNever: "永不",
        autoCollapseSecondsFormat: "%d 秒",
        toggleNowButton: "切換隱藏圖示",
        usageHint: "按住 ⌘ 將圖示拖至「·」分隔點左側，點擊箭頭即可隱藏或展開。"
    )

    static let zhTW = MenuBarOrganizerStrings(
        cardTitle: "選單列圖示整理器",
        enableToggle: "摺疊多餘的選單列圖示",
        enableCaption: "新增簡潔箭頭與分隔點，一鍵隱藏雜亂的第三方選單列圖示。",
        autoCollapseLabel: "展開後自動重新摺疊",
        autoCollapseNever: "永不",
        autoCollapseSecondsFormat: "%d 秒",
        toggleNowButton: "切換隱藏圖示",
        usageHint: "按住 ⌘ 將圖示拖至「·」分隔點左側，點擊箭頭即可隱藏或展開。"
    )
}
