// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Localized copy across all 15 languages for Key Remapper Pro (HID per-device
/// remapping, Windows Keyboard Mode, Dual-Role Tap/Hold keys, per-app shortcut
/// actions, interactive ANSI/ISO/ABNT2 visual keyboard map and Panic Reset).
struct KeyRemapperStrings {
    let tabSuperKey: String
    let tabRemapper: String
    let enableToggle: String
    let enableCaption: String
    let panicResetButton: String
    let panicResetHint: String
    let visualMapSection: String
    let visualMapHint: String
    let layoutLabel: String
    let windowsModeSection: String
    let windowsModeToggle: String
    let windowsModeCaption: String
    let swapWinAltToggle: String
    let homeEndNavToggle: String
    let ctrlCopyPasteToggle: String
    let hidRulesSection: String
    let hidRulesCaption: String
    let sourceKeyLabel: String
    let destinationKeyLabel: String
    let deviceScopeLabel: String
    let scopeAllKeyboards: String
    let scopeBuiltInOnly: String
    let scopeExternalOnly: String
    let addRuleButton: String
    let noRulesYet: String
    let detectedKeyboardsLabel: String
    let refreshKeyboardsButton: String
    let dualRoleSection: String
    let dualRoleCaption: String
    let perAppSection: String
    let perAppCaption: String
    let addActionRuleButton: String
    let appScopeAll: String
    let actionLabel: String
    let activeBadge: String

    static func localized(_ language: AppLanguage) -> Self {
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
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        }
    }

    static let enUS = Self(
        tabSuperKey: "Super Key",
        tabRemapper: "Key Remapper Pro",
        enableToggle: "Enable Key Remapper Pro",
        enableCaption: "Zero-latency kernel HID remapping per keyboard plus Windows Mode, Dual-Role keys and per-app actions.",
        panicResetButton: "Panic Reset",
        panicResetHint: "Emergency shortcut: ⌃⌥⌘Esc disables all remaps instantly.",
        visualMapSection: "Interactive Keyboard Map",
        visualMapHint: "Click any highlighted key to select it as the source for a new remap.",
        layoutLabel: "Layout",
        windowsModeSection: "Windows Keyboard Mode",
        windowsModeToggle: "Enable Windows Keyboard Mode",
        windowsModeCaption: "Makes external PC keyboards feel native on macOS without affecting your built-in MacBook keyboard.",
        swapWinAltToggle: "Swap Win/Alt to Command/Option on external keyboards",
        homeEndNavToggle: "Home / End jump to start and end of line (⌘← / ⌘→)",
        ctrlCopyPasteToggle: "Map Ctrl+C/V/X/Z/A/F/S/T/W to Command outside terminals",
        hidRulesSection: "Kernel HID 1-to-1 Remaps",
        hidRulesCaption: "Applied at the macOS HID layer with zero latency; works inside password fields and restores on quit.",
        sourceKeyLabel: "From Key",
        destinationKeyLabel: "To Key",
        deviceScopeLabel: "Keyboard",
        scopeAllKeyboards: "All Keyboards",
        scopeBuiltInOnly: "Built-in Keyboard Only",
        scopeExternalOnly: "External Keyboards Only",
        addRuleButton: "Add Remap",
        noRulesYet: "No custom key remaps yet.",
        detectedKeyboardsLabel: "Connected Keyboards",
        refreshKeyboardsButton: "Refresh",
        dualRoleSection: "Dual-Role Keys (Tap vs Hold)",
        dualRoleCaption: "Hold behaves as a normal modifier; a quick solo tap sends the paired key.",
        perAppSection: "Quick Actions & Per-App Shortcuts",
        perAppCaption: "Trigger Vorssaint actions or media controls from any function key or shortcut.",
        addActionRuleButton: "Add Action Rule",
        appScopeAll: "All Applications",
        actionLabel: "Action",
        activeBadge: "Active"
    )

    static let ptBR = Self(
        tabSuperKey: "Super Key",
        tabRemapper: "Remapeador Pro",
        enableToggle: "Ativar Remapeador de Teclas Pro",
        enableCaption: "Remapeamento HID no kernel com latência zero por teclado, Modo Windows, teclas Dual-Role e ações por app.",
        panicResetButton: "Reset de Emergência",
        panicResetHint: "Atalho de emergência: ⌃⌥⌘Esc desativa todos os remapeamentos na hora.",
        visualMapSection: "Mapa Visual Interativo",
        visualMapHint: "Clique em qualquer tecla destacada para selecioná-la como origem de um novo remapeamento.",
        layoutLabel: "Layout",
        windowsModeSection: "Modo Teclado Windows",
        windowsModeToggle: "Ativar Modo Teclado Windows",
        windowsModeCaption: "Deixa teclados externos de PC confortáveis no macOS sem alterar o teclado interno do MacBook.",
        swapWinAltToggle: "Inverter Win/Alt para Command/Option em teclados externos",
        homeEndNavToggle: "Home / End vão para início e fim da linha (⌘← / ⌘→)",
        ctrlCopyPasteToggle: "Mapear Ctrl+C/V/X/Z/A/F/S/T/W para Command fora de terminais",
        hidRulesSection: "Remapeamento HID 1-para-1 (Kernel)",
        hidRulesCaption: "Aplicado na camada HID do macOS sem latência; funciona em campos de senha e restaura ao sair.",
        sourceKeyLabel: "Tecla de Origem",
        destinationKeyLabel: "Tecla de Destino",
        deviceScopeLabel: "Teclado",
        scopeAllKeyboards: "Todos os Teclados",
        scopeBuiltInOnly: "Apenas Teclado Interno",
        scopeExternalOnly: "Apenas Teclados Externos",
        addRuleButton: "Adicionar Regra",
        noRulesYet: "Nenhum remapeamento personalizado criado.",
        detectedKeyboardsLabel: "Teclados Conectados",
        refreshKeyboardsButton: "Atualizar",
        dualRoleSection: "Teclas Dual-Role (Toque vs Segurar)",
        dualRoleCaption: "Segurar funciona como modificador normal; toque rápido envia a tecla configurada.",
        perAppSection: "Ações Rápidas e Regras por Aplicativo",
        perAppCaption: "Dispare ações do Vorssaint ou controles de mídia com qualquer tecla de função ou atalho.",
        addActionRuleButton: "Adicionar Ação",
        appScopeAll: "Todos os Aplicativos",
        actionLabel: "Ação",
        activeBadge: "Ativo"
    )

    static let es = Self(
        tabSuperKey: "Super Key",
        tabRemapper: "Remapeador Pro",
        enableToggle: "Activar Remapeador de Teclas Pro",
        enableCaption: "Remapeo HID en el kernel sin latencia por teclado, Modo Windows, teclas Dual-Role y acciones por app.",
        panicResetButton: "Reinicio de emergencia",
        panicResetHint: "Atajo de emergencia: ⌃⌥⌘Esc desactiva todos los remapeos al instante.",
        visualMapSection: "Mapa visual interactivo",
        visualMapHint: "Haz clic en cualquier tecla resaltada para elegirla como origen de un remapeo.",
        layoutLabel: "Distribución",
        windowsModeSection: "Modo teclado Windows",
        windowsModeToggle: "Activar Modo teclado Windows",
        windowsModeCaption: "Hace que teclados PC externos se sientan nativos en macOS sin afectar el teclado interno.",
        swapWinAltToggle: "Intercambiar Win/Alt a Command/Option en teclados externos",
        homeEndNavToggle: "Inicio / Fin saltan al principio y final de línea (⌘← / ⌘→)",
        ctrlCopyPasteToggle: "Mapear Ctrl+C/V/X/Z/A/F/S/T/W a Command fuera de terminales",
        hidRulesSection: "Remapeos HID 1-a-1 (Kernel)",
        hidRulesCaption: "Aplicado en la capa HID de macOS sin latencia; funciona en contraseñas y se restaura al salir.",
        sourceKeyLabel: "Tecla origen",
        destinationKeyLabel: "Tecla destino",
        deviceScopeLabel: "Teclado",
        scopeAllKeyboards: "Todos los teclados",
        scopeBuiltInOnly: "Solo teclado integrado",
        scopeExternalOnly: "Solo teclados externos",
        addRuleButton: "Añadir regla",
        noRulesYet: "Aún no hay remapeos personalizados.",
        detectedKeyboardsLabel: "Teclados conectados",
        refreshKeyboardsButton: "Actualizar",
        dualRoleSection: "Teclas Dual-Role (Toque vs Mantener)",
        dualRoleCaption: "Mantener actúa como modificador; un toque rápido envía la tecla asignada.",
        perAppSection: "Acciones rápidas y reglas por app",
        perAppCaption: "Ejecuta acciones de Vorssaint o controles multimedia desde cualquier tecla de función.",
        addActionRuleButton: "Añadir acción",
        appScopeAll: "Todas las aplicaciones",
        actionLabel: "Acción",
        activeBadge: "Activo"
    )

    static let de = Self(
        tabSuperKey: "Super Key",
        tabRemapper: "Tasten-Remapper Pro",
        enableToggle: "Tasten-Remapper Pro aktivieren",
        enableCaption: "Latenzfreies Kernel-HID-Remapping pro Tastatur, Windows-Modus, Dual-Role-Tasten und App-Aktionen.",
        panicResetButton: "Notfall-Reset",
        panicResetHint: "Notfall-Kurzbefehl: ⌃⌥⌘Esc deaktiviert alle Umbelegungen sofort.",
        visualMapSection: "Interaktive Tastaturkarte",
        visualMapHint: "Klicke auf eine markierte Taste, um sie als Quelle auszuwählen.",
        layoutLabel: "Layout",
        windowsModeSection: "Windows-Tastaturmodus",
        windowsModeToggle: "Windows-Tastaturmodus aktivieren",
        windowsModeCaption: "Passt externe PC-Tastaturen an macOS an, ohne die interne Tastatur zu verändern.",
        swapWinAltToggle: "Win/Alt auf externen Tastaturen mit Command/Option tauschen",
        homeEndNavToggle: "Pos1 / Ende springen an Zeilenanfang und -ende (⌘← / ⌘→)",
        ctrlCopyPasteToggle: "Ctrl+C/V/X/Z/A/F/S/T/W außerhalb von Terminals auf Command legen",
        hidRulesSection: "Kernel-HID 1-zu-1-Belegungen",
        hidRulesCaption: "Direkt auf HID-Ebene ohne Verzögerung; funktioniert auch in Passwortfeldern.",
        sourceKeyLabel: "Quelltaste",
        destinationKeyLabel: "Zieltaste",
        deviceScopeLabel: "Tastatur",
        scopeAllKeyboards: "Alle Tastaturen",
        scopeBuiltInOnly: "Nur interne Tastatur",
        scopeExternalOnly: "Nur externe Tastaturen",
        addRuleButton: "Regel hinzufügen",
        noRulesYet: "Noch keine eigenen Tastenbelegungen.",
        detectedKeyboardsLabel: "Verbundene Tastaturen",
        refreshKeyboardsButton: "Aktualisieren",
        dualRoleSection: "Dual-Role-Tasten (Tippen vs. Halten)",
        dualRoleCaption: "Halten wirkt als normaler Modifikator; kurzes Tippen sendet die gewählte Taste.",
        perAppSection: "Schnellaktionen & App-Regeln",
        perAppCaption: "Starte Vorssaint-Aktionen oder Mediensteuerung per Funktionstaste oder Kurzbefehl.",
        addActionRuleButton: "Aktion hinzufügen",
        appScopeAll: "Alle Apps",
        actionLabel: "Aktion",
        activeBadge: "Aktiv"
    )

    static let fr = Self(
        tabSuperKey: "Super Key",
        tabRemapper: "Remappeur Pro",
        enableToggle: "Activer le Remappeur Pro",
        enableCaption: "Remappage HID noyau sans latence par clavier, Mode Windows, touches Dual-Role et actions par app.",
        panicResetButton: "Réinitialisation d’urgence",
        panicResetHint: "Raccourci d’urgence : ⌃⌥⌘Esc désactive tout immédiatement.",
        visualMapSection: "Carte clavier interactive",
        visualMapHint: "Cliquez sur une touche mise en avant pour la définir comme source.",
        layoutLabel: "Disposition",
        windowsModeSection: "Mode clavier Windows",
        windowsModeToggle: "Activer le Mode clavier Windows",
        windowsModeCaption: "Adapte les claviers PC externes à macOS sans toucher au clavier intégré.",
        swapWinAltToggle: "Inverser Win/Alt en Command/Option sur les claviers externes",
        homeEndNavToggle: "Début / Fin vont au début et à la fin de ligne (⌘← / ⌘→)",
        ctrlCopyPasteToggle: "Mapper Ctrl+C/V/X/Z/A/F/S/T/W vers Command hors terminaux",
        hidRulesSection: "Remappages HID 1-pour-1 (Noyau)",
        hidRulesCaption: "Appliqué au niveau HID macOS sans latence ; fonctionne dans les mots de passe.",
        sourceKeyLabel: "Touche source",
        destinationKeyLabel: "Touche cible",
        deviceScopeLabel: "Clavier",
        scopeAllKeyboards: "Tous les claviers",
        scopeBuiltInOnly: "Clavier intégré uniquement",
        scopeExternalOnly: "Claviers externes uniquement",
        addRuleButton: "Ajouter",
        noRulesYet: "Aucun remappage personnalisé.",
        detectedKeyboardsLabel: "Claviers connectés",
        refreshKeyboardsButton: "Actualiser",
        dualRoleSection: "Touches Dual-Role (Appui court / long)",
        dualRoleCaption: "Maintenir agit comme modificateur ; un appui bref envoie la touche associée.",
        perAppSection: "Actions rapides et règles par app",
        perAppCaption: "Déclenchez des actions Vorssaint ou médias depuis une touche de fonction.",
        addActionRuleButton: "Ajouter une action",
        appScopeAll: "Toutes les applications",
        actionLabel: "Action",
        activeBadge: "Actif"
    )

    static let it = Self(
        tabSuperKey: "Super Key",
        tabRemapper: "Rimappatore Pro",
        enableToggle: "Attiva Rimappatore Tasti Pro",
        enableCaption: "Rimappatura HID kernel a latenza zero per tastiera, Modalità Windows, Dual-Role e azioni per app.",
        panicResetButton: "Reset di emergenza",
        panicResetHint: "Scorciatoia di emergenza: ⌃⌥⌘Esc disattiva tutto all’istante.",
        visualMapSection: "Mappa tastiera interattiva",
        visualMapHint: "Fai clic su un tasto evidenziato per sceglierlo come origine.",
        layoutLabel: "Layout",
        windowsModeSection: "Modalità tastiera Windows",
        windowsModeToggle: "Attiva Modalità tastiera Windows",
        windowsModeCaption: "Adatta le tastiere PC esterne a macOS senza modificare la tastiera integrata.",
        swapWinAltToggle: "Scambia Win/Alt in Command/Option sulle tastiere esterne",
        homeEndNavToggle: "Home / Fine vanno a inizio e fine riga (⌘← / ⌘→)",
        ctrlCopyPasteToggle: "Mappa Ctrl+C/V/X/Z/A/F/S/T/W su Command fuori dai terminali",
        hidRulesSection: "Rimappature HID 1-a-1 (Kernel)",
        hidRulesCaption: "Applicato a livello HID macOS senza latenza; funziona anche nei campi password.",
        sourceKeyLabel: "Tasto origine",
        destinationKeyLabel: "Tasto destinazione",
        deviceScopeLabel: "Tastiera",
        scopeAllKeyboards: "Tutte le tastiere",
        scopeBuiltInOnly: "Solo tastiera integrata",
        scopeExternalOnly: "Solo tastiere esterne",
        addRuleButton: "Aggiungi regola",
        noRulesYet: "Nessuna rimappatura personalizzata.",
        detectedKeyboardsLabel: "Tastiere connesse",
        refreshKeyboardsButton: "Aggiorna",
        dualRoleSection: "Tasti Dual-Role (Tocco vs Pressione)",
        dualRoleCaption: "Tenere premuto funge da modificatore; un tocco rapido invia il tasto associato.",
        perAppSection: "Azioni rapide e regole per app",
        perAppCaption: "Avvia azioni Vorssaint o controlli multimediali da qualsiasi tasto funzione.",
        addActionRuleButton: "Aggiungi azione",
        appScopeAll: "Tutte le app",
        actionLabel: "Azione",
        activeBadge: "Attivo"
    )

    static let tr = Self(
        tabSuperKey: "Super Key",
        tabRemapper: "Tuş Eşleyici Pro",
        enableToggle: "Tuş Eşleyici Pro’yu Etkinleştir",
        enableCaption: "Klavye bazında sıfır gecikmeli HID eşleme, Windows Modu, Dual-Role tuşlar ve uygulama kuralları.",
        panicResetButton: "Acil Sıfırlama",
        panicResetHint: "Acil kısayol: ⌃⌥⌘Esc tüm eşlemeleri anında kapatır.",
        visualMapSection: "Etkileşimli Klavye Haritası",
        visualMapHint: "Kaynak tuş olarak seçmek için vurgulanan herhangi bir tuşa tıklayın.",
        layoutLabel: "Düzen",
        windowsModeSection: "Windows Klavye Modu",
        windowsModeToggle: "Windows Klavye Modunu Etkinleştir",
        windowsModeCaption: "Dahili klavyeyi etkilemeden harici PC klavyelerini macOS’a uyumlu hale getirir.",
        swapWinAltToggle: "Harici klavyelerde Win/Alt ile Command/Option tuşlarını değiştir",
        homeEndNavToggle: "Home / End satır başına ve sonuna gider (⌘← / ⌘→)",
        ctrlCopyPasteToggle: "Terminaller dışında Ctrl+C/V/X/Z/A/F/S/T/W kısayollarını Command yap",
        hidRulesSection: "Çekirdek HID 1’e 1 Eşlemeler",
        hidRulesCaption: "macOS HID katmanında gecikmesiz çalışır; parola alanlarında da geçerlidir.",
        sourceKeyLabel: "Kaynak Tuş",
        destinationKeyLabel: "Hedef Tuş",
        deviceScopeLabel: "Klavye",
        scopeAllKeyboards: "Tüm Klavyeler",
        scopeBuiltInOnly: "Yalnızca Dahili Klavye",
        scopeExternalOnly: "Yalnızca Harici Klavyeler",
        addRuleButton: "Kural Ekle",
        noRulesYet: "Henüz özel tuş eşlemesi yok.",
        detectedKeyboardsLabel: "Bağlı Klavyeler",
        refreshKeyboardsButton: "Yenile",
        dualRoleSection: "Dual-Role Tuşlar (Dokun / Basılı Tut)",
        dualRoleCaption: "Basılı tutma normal değiştirici gibi çalışır; hızlı dokunuş eşli tuşu gönderir.",
        perAppSection: "Hızlı Eylemler ve Uygulama Kuralları",
        perAppCaption: "Herhangi bir işlev tuşundan Vorssaint eylemlerini veya medya kontrollerini tetikleyin.",
        addActionRuleButton: "Eylem Ekle",
        appScopeAll: "Tüm Uygulamalar",
        actionLabel: "Eylem",
        activeBadge: "Aktif"
    )

    static let ru = Self(
        tabSuperKey: "Super Key",
        tabRemapper: "Переназначение Pro",
        enableToggle: "Включить переназначение клавиш Pro",
        enableCaption: "HID-переназначение на уровне ядра для каждой клавиатуры, режим Windows, Dual-Role и действия.",
        panicResetButton: "Аварийный сброс",
        panicResetHint: "Экстренная комбинация: ⌃⌥⌘Esc мгновенно отключает все правила.",
        visualMapSection: "Интерактивная карта клавиатуры",
        visualMapHint: "Нажмите на любую выделенную клавишу, чтобы выбрать её как источник.",
        layoutLabel: "Раскладка",
        windowsModeSection: "Режим клавиатуры Windows",
        windowsModeToggle: "Включить режим клавиатуры Windows",
        windowsModeCaption: "Адаптирует внешние PC-клавиатуры под macOS, не затрагивая встроенную.",
        swapWinAltToggle: "Поменять Win/Alt на Command/Option на внешних клавиатурах",
        homeEndNavToggle: "Home / End переходят в начало и конец строки (⌘← / ⌘→)",
        ctrlCopyPasteToggle: "Ctrl+C/V/X/Z/A/F/S/T/W как Command вне терминалов",
        hidRulesSection: "HID-правила 1-к-1 (Ядро)",
        hidRulesCaption: "Нулевая задержка на уровне HID macOS; работает в полях ввода паролей.",
        sourceKeyLabel: "Исходная клавиша",
        destinationKeyLabel: "Целевая клавиша",
        deviceScopeLabel: "Клавиатура",
        scopeAllKeyboards: "Все клавиатуры",
        scopeBuiltInOnly: "Только встроенная",
        scopeExternalOnly: "Только внешние",
        addRuleButton: "Добавить",
        noRulesYet: "Пользовательских правил пока нет.",
        detectedKeyboardsLabel: "Подключённые клавиатуры",
        refreshKeyboardsButton: "Обновить",
        dualRoleSection: "Клавиши Dual-Role (Нажатие / Удержание)",
        dualRoleCaption: "Удержание работает как модификатор; короткое нажатие отправляет выбранную клавишу.",
        perAppSection: "Быстрые действия и правила для приложений",
        perAppCaption: "Запускайте действия Vorssaint или управление медиа с функциональных клавиш.",
        addActionRuleButton: "Добавить действие",
        appScopeAll: "Все приложения",
        actionLabel: "Действие",
        activeBadge: "Активно"
    )

    static let uk = Self(
        tabSuperKey: "Super Key",
        tabRemapper: "Перепризначення Pro",
        enableToggle: "Увімкнути перепризначення клавіш Pro",
        enableCaption: "HID-перепризначення на рівні ядра для кожної клавіатури, режим Windows, Dual-Role та дії.",
        panicResetButton: "Аварійне скидання",
        panicResetHint: "Екстрене поєднання: ⌃⌥⌘Esc миттєво вимикає всі правила.",
        visualMapSection: "Інтерактивна мапа клавіатури",
        visualMapHint: "Натисніть будь-яку підсвічену клавішу, щоб обрати її як джерело.",
        layoutLabel: "Розкладка",
        windowsModeSection: "Режим клавіатури Windows",
        windowsModeToggle: "Увімкнути режим клавіатури Windows",
        windowsModeCaption: "Адаптує зовнішні PC-клавіатури для macOS, не змінюючи вбудовану.",
        swapWinAltToggle: "Поміняти Win/Alt на Command/Option на зовнішніх клавіатурах",
        homeEndNavToggle: "Home / End переходять на початок і кінець рядка (⌘← / ⌘→)",
        ctrlCopyPasteToggle: "Ctrl+C/V/X/Z/A/F/S/T/W як Command поза терміналами",
        hidRulesSection: "HID-правила 1-до-1 (Ядро)",
        hidRulesCaption: "Нульова затримка на рівні HID macOS; працює у полях паролів.",
        sourceKeyLabel: "Вихідна клавіша",
        destinationKeyLabel: "Цільова клавіша",
        deviceScopeLabel: "Клавіатура",
        scopeAllKeyboards: "Усі клавіатури",
        scopeBuiltInOnly: "Лише вбудована",
        scopeExternalOnly: "Лише зовнішні",
        addRuleButton: "Додати",
        noRulesYet: "Власних правил ще немає.",
        detectedKeyboardsLabel: "Підключені клавіатури",
        refreshKeyboardsButton: "Оновити",
        dualRoleSection: "Клавіші Dual-Role (Дотик / Утримання)",
        dualRoleCaption: "Утримання діє як модифікатор; коротке натискання надсилає обрану клавішу.",
        perAppSection: "Швидкі дії та правила для програм",
        perAppCaption: "Запускайте дії Vorssaint або керування медіа з функціональних клавіш.",
        addActionRuleButton: "Додати дію",
        appScopeAll: "Усі програми",
        actionLabel: "Дія",
        activeBadge: "Активно"
    )

    static let sk = Self(
        tabSuperKey: "Super Key",
        tabRemapper: "Premapovanie Pro",
        enableToggle: "Povoliť Premapovanie klávesov Pro",
        enableCaption: "HID premapovanie bez oneskorenia pre každú klávesnicu, režim Windows, Dual-Role a akcie.",
        panicResetButton: "Núdzový reset",
        panicResetHint: "Núdzová skratka: ⌃⌥⌘Esc okamžite vypne všetky pravidlá.",
        visualMapSection: "Interaktívna mapa klávesnice",
        visualMapHint: "Kliknutím na zvýraznený kláves ho vyberiete ako zdroj.",
        layoutLabel: "Rozloženie",
        windowsModeSection: "Režim Windows klávesnice",
        windowsModeToggle: "Povoliť režim Windows klávesnice",
        windowsModeCaption: "Prispôsobí externé PC klávesnice pre macOS bez zmeny vstavanej klávesnice.",
        swapWinAltToggle: "Vymeniť Win/Alt za Command/Option na externých klávesniciach",
        homeEndNavToggle: "Home / End skáču na začiatok a koniec riadka (⌘← / ⌘→)",
        ctrlCopyPasteToggle: "Mapovať Ctrl+C/V/X/Z/A/F/S/T/W na Command mimo terminálov",
        hidRulesSection: "Kernel HID 1-na-1 pravidlá",
        hidRulesCaption: "Aplikované na HID vrstve macOS bez latencie; funguje aj v poliach pre heslo.",
        sourceKeyLabel: "Zdrojový kláves",
        destinationKeyLabel: "Cieľový kláves",
        deviceScopeLabel: "Klávesnica",
        scopeAllKeyboards: "Všetky klávesnice",
        scopeBuiltInOnly: "Len vstavaná klávesnica",
        scopeExternalOnly: "Len externé klávesnice",
        addRuleButton: "Pridať pravidlo",
        noRulesYet: "Zatiaľ žiadne vlastné pravidlá.",
        detectedKeyboardsLabel: "Pripojené klávesnice",
        refreshKeyboardsButton: "Obnoviť",
        dualRoleSection: "Dual-Role klávesy (Ťuknutie / Podržanie)",
        dualRoleCaption: "Podržanie funguje ako modifikátor; rýchle ťuknutie odošle priradený kláves.",
        perAppSection: "Rýchle akcie a pravidlá pre aplikácie",
        perAppCaption: "Spúšťajte akcie Vorssaint alebo médiá ľubovoľným funkčným klávesom.",
        addActionRuleButton: "Pridať akciu",
        appScopeAll: "Všetky aplikácie",
        actionLabel: "Akcia",
        activeBadge: "Aktívne"
    )

    static let ja = Self(
        tabSuperKey: "Super Key",
        tabRemapper: "キーリマッパー Pro",
        enableToggle: "キーリマッパー Pro を有効にする",
        enableCaption: "キーボード別の低遅延カーネル HID リマップ、Windows モード、Dual-Role、アプリ別アクション。",
        panicResetButton: "緊急リセット",
        panicResetHint: "緊急ショートカット: ⌃⌥⌘Esc ですべてのリマップを即時解除します。",
        visualMapSection: "インタラクティブキーボードマップ",
        visualMapHint: "強調表示されたキーをクリックしてリマップ元に選択します。",
        layoutLabel: "配列",
        windowsModeSection: "Windows キーボードモード",
        windowsModeToggle: "Windows キーボードモードを有効にする",
        windowsModeCaption: "内蔵キーボードに影響せず、外付け PC キーボードを macOS で快適に使えます。",
        swapWinAltToggle: "外付けキーボードで Win/Alt と Command/Option を入替",
        homeEndNavToggle: "Home / End で行頭・行末へ移動 (⌘← / ⌘→)",
        ctrlCopyPasteToggle: "ターミナル以外で Ctrl+C/V/X/Z/A/F/S/T/W を Command に変換",
        hidRulesSection: "カーネル HID 1対1 リマップ",
        hidRulesCaption: "macOS HID 層で遅延なく動作し、パスワード入力欄でも有効です。",
        sourceKeyLabel: "元のキー",
        destinationKeyLabel: "変更先キー",
        deviceScopeLabel: "キーボード",
        scopeAllKeyboards: "すべてのキーボード",
        scopeBuiltInOnly: "内蔵キーボードのみ",
        scopeExternalOnly: "外付けキーボードのみ",
        addRuleButton: "ルールを追加",
        noRulesYet: "カスタムリマップはまだありません。",
        detectedKeyboardsLabel: "接続中のキーボード",
        refreshKeyboardsButton: "更新",
        dualRoleSection: "Dual-Role キー（タップ / 長押し）",
        dualRoleCaption: "長押しは通常の修飾キー、単独の素早いタップで指定キーを送信します。",
        perAppSection: "クイックアクションとアプリ別ルール",
        perAppCaption: "ファンクションキーやショートカットから Vorssaint やメディアを操作します。",
        addActionRuleButton: "アクションを追加",
        appScopeAll: "すべてのアプリ",
        actionLabel: "アクション",
        activeBadge: "有効"
    )

    static let ko = Self(
        tabSuperKey: "Super Key",
        tabRemapper: "키 리매퍼 Pro",
        enableToggle: "키 리매퍼 Pro 활성화",
        enableCaption: "키보드별 무지연 커널 HID 리매핑, Windows 모드, Dual-Role 키 및 앱별 동작을 제공합니다.",
        panicResetButton: "긴급 초기화",
        panicResetHint: "긴급 단축키: ⌃⌥⌘Esc로 모든 리매핑을 즉시 해제합니다.",
        visualMapSection: "대화형 키보드 지도",
        visualMapHint: "강조된 키를 클릭해 새 리매핑의 원본 키로 선택하세요.",
        layoutLabel: "배열",
        windowsModeSection: "Windows 키보드 모드",
        windowsModeToggle: "Windows 키보드 모드 활성화",
        windowsModeCaption: "내장 키보드에 영향을 주지 않고 외장 PC 키보드를 macOS에 맞게 조정합니다.",
        swapWinAltToggle: "외장 키보드에서 Win/Alt를 Command/Option과 교체",
        homeEndNavToggle: "Home / End로 줄 처음/끝 이동 (⌘← / ⌘→)",
        ctrlCopyPasteToggle: "터미널 외 앱에서 Ctrl+C/V/X/Z/A/F/S/T/W를 Command로 변환",
        hidRulesSection: "커널 HID 1:1 리매핑",
        hidRulesCaption: "macOS HID 계층에서 지연 없이 동작하며 암호 입력창에서도 작동합니다.",
        sourceKeyLabel: "원본 키",
        destinationKeyLabel: "대상 키",
        deviceScopeLabel: "키보드",
        scopeAllKeyboards: "모든 키보드",
        scopeBuiltInOnly: "내장 키보드만",
        scopeExternalOnly: "외장 키보드만",
        addRuleButton: "규칙 추가",
        noRulesYet: "사용자 지정 키 리매핑이 없습니다.",
        detectedKeyboardsLabel: "연결된 키보드",
        refreshKeyboardsButton: "새로고침",
        dualRoleSection: "Dual-Role 키 (탭 / 길게 누르기)",
        dualRoleCaption: "길게 누르면 보조 키, 짧게 단독 탭하면 지정 키를 입력합니다.",
        perAppSection: "빠른 동작 및 앱별 단축키",
        perAppCaption: "기능 키나 단축키로 Vorssaint 동작 또는 미디어 제어를 실행합니다.",
        addActionRuleButton: "동작 추가",
        appScopeAll: "모든 앱",
        actionLabel: "동작",
        activeBadge: "활성"
    )

    static let zhHans = Self(
        tabSuperKey: "Super Key",
        tabRemapper: "改键器 Pro",
        enableToggle: "启用键盘改键器 Pro",
        enableCaption: "按设备零延迟内核 HID 改键、Windows 键盘模式、Dual-Role 双功能键与应用专属动作。",
        panicResetButton: "紧急重置",
        panicResetHint: "紧急快捷键：⌃⌥⌘Esc 立即停用全部改键。",
        visualMapSection: "交互式键盘视图",
        visualMapHint: "点击任意高亮按键即可选作新改键规则的源按键。",
        layoutLabel: "布局",
        windowsModeSection: "Windows 键盘模式",
        windowsModeToggle: "启用 Windows 键盘模式",
        windowsModeCaption: "让外接 PC 键盘在 macOS 上更顺手，同时不影响 MacBook 内置键盘。",
        swapWinAltToggle: "在外接键盘上互换 Win/Alt 与 Command/Option",
        homeEndNavToggle: "Home / End 跳转行首与行尾 (⌘← / ⌘→)",
        ctrlCopyPasteToggle: "在终端外将 Ctrl+C/V/X/Z/A/F/S/T/W 映射为 Command",
        hidRulesSection: "内核 HID 一对一改键",
        hidRulesCaption: "在 macOS HID 层零延迟生效，密码框同样可用，退出自动还原。",
        sourceKeyLabel: "源按键",
        destinationKeyLabel: "目标按键",
        deviceScopeLabel: "键盘",
        scopeAllKeyboards: "全部键盘",
        scopeBuiltInOnly: "仅内置键盘",
        scopeExternalOnly: "仅外接键盘",
        addRuleButton: "添加规则",
        noRulesYet: "尚无自定义改键规则。",
        detectedKeyboardsLabel: "已连接键盘",
        refreshKeyboardsButton: "刷新",
        dualRoleSection: "双功能键（轻按 / 长按）",
        dualRoleCaption: "长按保持修饰键功能，快速单按发送对应按键。",
        perAppSection: "快捷动作与应用规则",
        perAppCaption: "通过功能键或快捷键触发 Vorssaint 操作与媒体控制。",
        addActionRuleButton: "添加动作",
        appScopeAll: "所有应用",
        actionLabel: "动作",
        activeBadge: "已启用"
    )

    static let zhTW = Self(
        tabSuperKey: "Super Key",
        tabRemapper: "改鍵器 Pro",
        enableToggle: "啟用鍵盤改鍵器 Pro",
        enableCaption: "依裝置零延遲核心 HID 改鍵、Windows 鍵盤模式、Dual-Role 雙功能鍵與 App 專屬動作。",
        panicResetButton: "緊急重設",
        panicResetHint: "緊急快速鍵：⌃⌥⌘Esc 立即停用所有改鍵。",
        visualMapSection: "互動式鍵盤檢視",
        visualMapHint: "點選任一高亮按鍵即可設為新規則的來源按鍵。",
        layoutLabel: "配置",
        windowsModeSection: "Windows 鍵盤模式",
        windowsModeToggle: "啟用 Windows 鍵盤模式",
        windowsModeCaption: "讓外接 PC 鍵盤在 macOS 上更順手，且不影響 MacBook 內建鍵盤。",
        swapWinAltToggle: "在外接鍵盤上互換 Win/Alt 與 Command/Option",
        homeEndNavToggle: "Home / End 跳至行首與行尾 (⌘← / ⌘→)",
        ctrlCopyPasteToggle: "在終端機外將 Ctrl+C/V/X/Z/A/F/S/T/W 對應為 Command",
        hidRulesSection: "核心 HID 一對一改鍵",
        hidRulesCaption: "於 macOS HID 層零延遲生效，密碼欄同樣可用，結束時自動還原。",
        sourceKeyLabel: "來源按鍵",
        destinationKeyLabel: "目標按鍵",
        deviceScopeLabel: "鍵盤",
        scopeAllKeyboards: "全部鍵盤",
        scopeBuiltInOnly: "僅內建鍵盤",
        scopeExternalOnly: "僅外接鍵盤",
        addRuleButton: "新增規則",
        noRulesYet: "尚無自訂改鍵規則。",
        detectedKeyboardsLabel: "已連線鍵盤",
        refreshKeyboardsButton: "重新整理",
        dualRoleSection: "雙功能鍵（輕按 / 長按）",
        dualRoleCaption: "長按維持修飾鍵功能，快速單按送出指定按鍵。",
        perAppSection: "快速動作與 App 規則",
        perAppCaption: "透過功能鍵或快速鍵觸發 Vorssaint 操作與媒體控制。",
        addActionRuleButton: "新增動作",
        appScopeAll: "所有 App",
        actionLabel: "動作",
        activeBadge: "已啟用"
    )

    static let zhHK = Self(
        tabSuperKey: "Super Key",
        tabRemapper: "改鍵器 Pro",
        enableToggle: "啟用鍵盤改鍵器 Pro",
        enableCaption: "按裝置零延遲核心 HID 改鍵、Windows 鍵盤模式、Dual-Role 雙功能鍵同 App 專屬動作。",
        panicResetButton: "緊急重設",
        panicResetHint: "緊急快速鍵：⌃⌥⌘Esc 即時停用全部改鍵。",
        visualMapSection: "互動鍵盤地圖",
        visualMapHint: "撳任何高亮按鍵即可揀做新規則嘅來源按鍵。",
        layoutLabel: "排列",
        windowsModeSection: "Windows 鍵盤模式",
        windowsModeToggle: "啟用 Windows 鍵盤模式",
        windowsModeCaption: "令外置 PC 鍵盤喺 macOS 上更順手，唔會影響 MacBook 內置鍵盤。",
        swapWinAltToggle: "喺外置鍵盤互換 Win/Alt 同 Command/Option",
        homeEndNavToggle: "Home / End 跳去行頭同行尾 (⌘← / ⌘→)",
        ctrlCopyPasteToggle: "喺終端機以外將 Ctrl+C/V/X/Z/A/F/S/T/W 對應做 Command",
        hidRulesSection: "核心 HID 一對一改鍵",
        hidRulesCaption: "喺 macOS HID 層零延遲運作，密碼欄一樣用到，退出時自動還原。",
        sourceKeyLabel: "來源按鍵",
        destinationKeyLabel: "目標按鍵",
        deviceScopeLabel: "鍵盤",
        scopeAllKeyboards: "全部鍵盤",
        scopeBuiltInOnly: "只限內置鍵盤",
        scopeExternalOnly: "只限外置鍵盤",
        addRuleButton: "加入規則",
        noRulesYet: "未有自訂改鍵規則。",
        detectedKeyboardsLabel: "已連接鍵盤",
        refreshKeyboardsButton: "重新整理",
        dualRoleSection: "雙功能鍵（輕撳 / 長撳）",
        dualRoleCaption: "長撳保持修飾鍵功能，快速單撳會送出指定按鍵。",
        perAppSection: "快速動作同 App 規則",
        perAppCaption: "用功能鍵或快速鍵觸發 Vorssaint 操作同媒體控制。",
        addActionRuleButton: "加入動作",
        appScopeAll: "所有 App",
        actionLabel: "動作",
        activeBadge: "啟用中"
    )
}

extension FeatureStrings {
    static func keyRemapper(_ language: AppLanguage) -> KeyRemapperStrings {
        KeyRemapperStrings.localized(language)
    }
}
