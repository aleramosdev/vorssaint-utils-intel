// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Localized copy across all 15 languages for Magic Mouse & Mouse Pro
/// (Multi-Touch gestures, Edge/Palm guard, Acceleration Curve editor,
/// per-device VID/PID profiles and Click-and-Drag window gestures).
struct MagicMouseStrings {
    let tabGeneral: String
    let tabMagicPro: String
    let detectedDevicesTitle: String
    let refreshDevicesButton: String
    let noExternalMouseNote: String
    let magicMouseSection: String
    let magicMouseToggle: String
    let magicMouseCaption: String
    let edgeGuardToggle: String
    let edgeGuardCaption: String
    let edgeGuardMarginLabel: String
    let gestureThreeFingerTap: String
    let gestureTipTapLeft: String
    let gestureTipTapRight: String
    let gestureTwoFingerUp: String
    let gestureTwoFingerDown: String
    let gestureThreeFingerLeft: String
    let gestureThreeFingerRight: String
    let curveSection: String
    let curveToggle: String
    let curveCaption: String
    let presetLinearGamer: String
    let presetWindowsLike: String
    let presetMacClassic: String
    let presetPrecision: String
    let sensitivityLabel: String
    let dragSection: String
    let dragToggle: String
    let dragCaption: String
    let dragButtonLabel: String
    let dragUpLabel: String
    let dragDownLabel: String
    let dragLeftLabel: String
    let dragRightLabel: String
    let activeBadge: String

    static func localized(_ language: AppLanguage) -> Self {
        switch language {
        case .enUS: return .enUS
        case .ptBR: return .ptBR
        case .es: return .es
        case .de: return .de
        case .fr: return .fr
        case .it: return .it
        case .tr: return .tr
        case .ru: return .ru
        case .uk: return .uk
        case .sk: return .sk
        case .ja: return .ja
        case .ko: return .ko
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        }
    }

    static let enUS = Self(
        tabGeneral: "Mouse & Scroll",
        tabMagicPro: "Magic Mouse & Pro",
        detectedDevicesTitle: "Connected Pointer Devices",
        refreshDevicesButton: "Refresh",
        noExternalMouseNote: "Connect a Magic Mouse or external USB/Bluetooth mouse to configure per-device profiles.",
        magicMouseSection: "Magic Mouse Multi-Touch Pro",
        magicMouseToggle: "Enable Magic Mouse Multi-Touch Gestures",
        magicMouseCaption: "Adds 3-finger middle click, TipTap tab switching, multi-finger swipes and accidental edge-scroll protection.",
        edgeGuardToggle: "Edge & Palm Guard (Block Accidental Horizontal Scroll)",
        edgeGuardCaption: "Ignores resting fingers along the left and right edges of the Magic Mouse while moving the pointer.",
        edgeGuardMarginLabel: "Dead Zone",
        gestureThreeFingerTap: "3-Finger Tap",
        gestureTipTapLeft: "TipTap Left",
        gestureTipTapRight: "TipTap Right",
        gestureTwoFingerUp: "2-Finger Swipe Up",
        gestureTwoFingerDown: "2-Finger Swipe Down",
        gestureThreeFingerLeft: "3-Finger Swipe Left",
        gestureThreeFingerRight: "3-Finger Swipe Right",
        curveSection: "Acceleration Curve & Sensitivity",
        curveToggle: "Enable Custom Pointer Curve",
        curveCaption: "Shapes mouse response curves (Linear Gamer, Windows-like, Classic or Precision) without altering your Trackpad.",
        presetLinearGamer: "Linear Gamer",
        presetWindowsLike: "Windows-like",
        presetMacClassic: "macOS Classic",
        presetPrecision: "Precision",
        sensitivityLabel: "Sensitivity",
        dragSection: "Side-Button Click-and-Drag Gestures",
        dragToggle: "Enable Click-and-Drag Window Gestures",
        dragCaption: "Hold a side mouse button and drag up, down, left or right to tile windows or switch Spaces.",
        dragButtonLabel: "Trigger Button",
        dragUpLabel: "Drag Up",
        dragDownLabel: "Drag Down",
        dragLeftLabel: "Drag Left",
        dragRightLabel: "Drag Right",
        activeBadge: "Active"
    )

    static let ptBR = Self(
        tabGeneral: "Mouse e Rolagem",
        tabMagicPro: "Magic Mouse e Pro",
        detectedDevicesTitle: "Dispositivos Apontadores Conectados",
        refreshDevicesButton: "Atualizar",
        noExternalMouseNote: "Conecte um Magic Mouse ou mouse USB/Bluetooth externo para configurar perfis por dispositivo.",
        magicMouseSection: "Magic Mouse Multi-Touch Pro",
        magicMouseToggle: "Ativar Gestos Multi-Touch do Magic Mouse",
        magicMouseCaption: "Adiciona clique do meio com 3 dedos, troca de abas com TipTap, deslizes e proteção contra toque na borda.",
        edgeGuardToggle: "Proteção de Borda (Bloquear Scroll Horizontal Acidental)",
        edgeGuardCaption: "Ignora dedos apoiados nas bordas laterais do Magic Mouse ao movimentar o cursor.",
        edgeGuardMarginLabel: "Zona Morta",
        gestureThreeFingerTap: "Toque com 3 Dedos",
        gestureTipTapLeft: "TipTap Esquerdo",
        gestureTipTapRight: "TipTap Direito",
        gestureTwoFingerUp: "Deslizar 2 Dedos Cima",
        gestureTwoFingerDown: "Deslizar 2 Dedos Baixo",
        gestureThreeFingerLeft: "Deslizar 3 Dedos Esquerda",
        gestureThreeFingerRight: "Deslizar 3 Dedos Direita",
        curveSection: "Curva de Aceleração e Sensibilidade",
        curveToggle: "Ativar Curva Personalizada do Mouse",
        curveCaption: "Ajusta a resposta do cursor (Linear Gamer, Estilo Windows, Clássico ou Precisão) sem afetar o Trackpad.",
        presetLinearGamer: "Linear Gamer",
        presetWindowsLike: "Estilo Windows",
        presetMacClassic: "macOS Clássico",
        presetPrecision: "Precisão",
        sensitivityLabel: "Sensibilidade",
        dragSection: "Gestos de Arrasto com Botão Lateral",
        dragToggle: "Ativar Gestos de Janela ao Arrastar",
        dragCaption: "Segure um botão lateral do mouse e arraste para cima, baixo, esquerda ou direita para organizar janelas ou trocar Spaces.",
        dragButtonLabel: "Botão Gatilho",
        dragUpLabel: "Arrastar Cima",
        dragDownLabel: "Arrastar Baixo",
        dragLeftLabel: "Arrastar Esquerda",
        dragRightLabel: "Arrastar Direita",
        activeBadge: "Ativo"
    )

    static let es = Self(
        tabGeneral: "Ratón y desplazamiento",
        tabMagicPro: "Magic Mouse y Pro",
        detectedDevicesTitle: "Dispositivos señaladores conectados",
        refreshDevicesButton: "Actualizar",
        noExternalMouseNote: "Conecta un Magic Mouse o ratón USB/Bluetooth externo para perfiles por dispositivo.",
        magicMouseSection: "Magic Mouse Multi-Touch Pro",
        magicMouseToggle: "Activar gestos Multi-Touch del Magic Mouse",
        magicMouseCaption: "Añade clic central con 3 dedos, TipTap para pestañas, deslizamientos y protección de bordes.",
        edgeGuardToggle: "Protección de borde (evitar scroll horizontal accidental)",
        edgeGuardCaption: "Ignora dedos apoyados en los bordes del Magic Mouse al mover el cursor.",
        edgeGuardMarginLabel: "Zona muerta",
        gestureThreeFingerTap: "Toque con 3 dedos",
        gestureTipTapLeft: "TipTap izquierdo",
        gestureTipTapRight: "TipTap derecho",
        gestureTwoFingerUp: "Deslizar 2 dedos arriba",
        gestureTwoFingerDown: "Deslizar 2 dedos abajo",
        gestureThreeFingerLeft: "Deslizar 3 dedos izquierda",
        gestureThreeFingerRight: "Deslizar 3 dedos derecha",
        curveSection: "Curva de aceleración y sensibilidad",
        curveToggle: "Activar curva personalizada",
        curveCaption: "Ajusta curvas del cursor (Gamer lineal, estilo Windows, clásico o precisión) sin tocar el Trackpad.",
        presetLinearGamer: "Gamer lineal",
        presetWindowsLike: "Estilo Windows",
        presetMacClassic: "macOS clásico",
        presetPrecision: "Precisión",
        sensitivityLabel: "Sensibilidad",
        dragSection: "Gestos de arrastre con botón lateral",
        dragToggle: "Activar gestos de ventana al arrastrar",
        dragCaption: "Mantén un botón lateral y arrastra en 4 direcciones para organizar ventanas o cambiar Spaces.",
        dragButtonLabel: "Botón",
        dragUpLabel: "Arrastrar arriba",
        dragDownLabel: "Arrastrar abajo",
        dragLeftLabel: "Arrastrar izquierda",
        dragRightLabel: "Arrastrar derecha",
        activeBadge: "Activo"
    )

    static let de = Self(
        tabGeneral: "Maus & Scrollen",
        tabMagicPro: "Magic Mouse & Pro",
        detectedDevicesTitle: "Verbundene Zeigegeräte",
        refreshDevicesButton: "Aktualisieren",
        noExternalMouseNote: "Verbinde eine Magic Mouse oder externe Maus für gerätespezifische Profile.",
        magicMouseSection: "Magic Mouse Multi-Touch Pro",
        magicMouseToggle: "Magic Mouse Multi-Touch-Gesten aktivieren",
        magicMouseCaption: "Fügt 3-Finger-Mittelklick, TipTap-Tabwechsel, Wischgesten und Kantenschutz hinzu.",
        edgeGuardToggle: "Kantenschutz (versehentliches horizontales Scrollen blockieren)",
        edgeGuardCaption: "Ignoriert ruhende Finger an den Seitenkanten der Magic Mouse.",
        edgeGuardMarginLabel: "Totzone",
        gestureThreeFingerTap: "3-Finger-Tippen",
        gestureTipTapLeft: "TipTap Links",
        gestureTipTapRight: "TipTap Rechts",
        gestureTwoFingerUp: "2-Finger-Wischen hoch",
        gestureTwoFingerDown: "2-Finger-Wischen runter",
        gestureThreeFingerLeft: "3-Finger-Wischen links",
        gestureThreeFingerRight: "3-Finger-Wischen rechts",
        curveSection: "Beschleunigungskurve & Empfindlichkeit",
        curveToggle: "Eigene Zeigerkurve aktivieren",
        curveCaption: "Formt die Mauskurve (Linear Gamer, Windows-ähnlich, Klassisch, Präzision) ohne das Trackpad zu ändern.",
        presetLinearGamer: "Linear Gamer",
        presetWindowsLike: "Windows-ähnlich",
        presetMacClassic: "macOS Klassisch",
        presetPrecision: "Präzision",
        sensitivityLabel: "Empfindlichkeit",
        dragSection: "Seitentasten-Ziehgesten",
        dragToggle: "Fenstergesten beim Ziehen aktivieren",
        dragCaption: "Seitentaste gedrückt halten und ziehen, um Fenster anzuordnen oder Spaces zu wechseln.",
        dragButtonLabel: "Auslösetaste",
        dragUpLabel: "Nach oben ziehen",
        dragDownLabel: "Nach unten ziehen",
        dragLeftLabel: "Nach links ziehen",
        dragRightLabel: "Nach rechts ziehen",
        activeBadge: "Aktiv"
    )

    static let fr = Self(
        tabGeneral: "Souris et défilement",
        tabMagicPro: "Magic Mouse et Pro",
        detectedDevicesTitle: "Dispositifs de pointage connectés",
        refreshDevicesButton: "Actualiser",
        noExternalMouseNote: "Connectez une Magic Mouse ou une souris externe pour les profils par appareil.",
        magicMouseSection: "Magic Mouse Multi-Touch Pro",
        magicMouseToggle: "Activer les gestes Multi-Touch Magic Mouse",
        magicMouseCaption: "Ajoute clic central à 3 doigts, TipTap pour les onglets, balayages et protection des bords.",
        edgeGuardToggle: "Protection de bord (bloquer le défilement horizontal accidentel)",
        edgeGuardCaption: "Ignore les doigts posés sur les bords latéraux de la Magic Mouse.",
        edgeGuardMarginLabel: "Zone morte",
        gestureThreeFingerTap: "Toucher 3 doigts",
        gestureTipTapLeft: "TipTap gauche",
        gestureTipTapRight: "TipTap droit",
        gestureTwoFingerUp: "Balayage 2 doigts haut",
        gestureTwoFingerDown: "Balayage 2 doigts bas",
        gestureThreeFingerLeft: "Balayage 3 doigts gauche",
        gestureThreeFingerRight: "Balayage 3 doigts droite",
        curveSection: "Courbe d’accélération et sensibilité",
        curveToggle: "Activer la courbe personnalisée",
        curveCaption: "Façonne la courbe du curseur (Linéaire Gamer, Windows, Classique, Précision) sans affecter le Trackpad.",
        presetLinearGamer: "Linéaire Gamer",
        presetWindowsLike: "Style Windows",
        presetMacClassic: "macOS Classique",
        presetPrecision: "Précision",
        sensitivityLabel: "Sensibilité",
        dragSection: "Gestes glisser-déposer avec bouton latéral",
        dragToggle: "Activer les gestes de fenêtre par glissement",
        dragCaption: "Maintenez un bouton latéral et glissez dans 4 directions pour organiser les fenêtres.",
        dragButtonLabel: "Bouton",
        dragUpLabel: "Glisser haut",
        dragDownLabel: "Glisser bas",
        dragLeftLabel: "Glisser gauche",
        dragRightLabel: "Glisser droite",
        activeBadge: "Actif"
    )

    static let it = Self(
        tabGeneral: "Mouse e scorrimento",
        tabMagicPro: "Magic Mouse e Pro",
        detectedDevicesTitle: "Dispositivi di puntamento connessi",
        refreshDevicesButton: "Aggiorna",
        noExternalMouseNote: "Collega un Magic Mouse o un mouse esterno per i profili per dispositivo.",
        magicMouseSection: "Magic Mouse Multi-Touch Pro",
        magicMouseToggle: "Attiva gesti Multi-Touch Magic Mouse",
        magicMouseCaption: "Aggiunge clic centrale a 3 dita, TipTap per schede, scorrimenti e protezione dei bordi.",
        edgeGuardToggle: "Protezione bordi (blocca scorrimento orizzontale accidentale)",
        edgeGuardCaption: "Ignora le dita appoggiate ai bordi del Magic Mouse durante il movimento.",
        edgeGuardMarginLabel: "Zona morta",
        gestureThreeFingerTap: "Tocco 3 dita",
        gestureTipTapLeft: "TipTap sinistro",
        gestureTipTapRight: "TipTap destro",
        gestureTwoFingerUp: "Scorrimento 2 dita su",
        gestureTwoFingerDown: "Scorrimento 2 dita giù",
        gestureThreeFingerLeft: "Scorrimento 3 dita sinistra",
        gestureThreeFingerRight: "Scorrimento 3 dita destra",
        curveSection: "Curva di accelerazione e sensibilità",
        curveToggle: "Attiva curva cursore personalizzata",
        curveCaption: "Modella la risposta del mouse senza alterare il Trackpad.",
        presetLinearGamer: "Lineare Gamer",
        presetWindowsLike: "Stile Windows",
        presetMacClassic: "macOS Classico",
        presetPrecision: "Precisione",
        sensitivityLabel: "Sensibilità",
        dragSection: "Gesti trascinamento tasto laterale",
        dragToggle: "Attiva gesti finestra con trascinamento",
        dragCaption: "Tieni premuto un tasto laterale e trascina in 4 direzioni per disporre finestre o cambiare Space.",
        dragButtonLabel: "Tasto",
        dragUpLabel: "Trascina su",
        dragDownLabel: "Trascina giù",
        dragLeftLabel: "Trascina sinistra",
        dragRightLabel: "Trascina destra",
        activeBadge: "Attivo"
    )

    static let tr = Self(
        tabGeneral: "Fare ve Kaydırma",
        tabMagicPro: "Magic Mouse ve Pro",
        detectedDevicesTitle: "Bağlı İşaret Aygıtları",
        refreshDevicesButton: "Yenile",
        noExternalMouseNote: "Aygıt profilleri için bir Magic Mouse veya harici fare bağlayın.",
        magicMouseSection: "Magic Mouse Multi-Touch Pro",
        magicMouseToggle: "Magic Mouse Multi-Touch Hareketlerini Etkinleştir",
        magicMouseCaption: "3 parmak orta tıklama, TipTap sekme geçişi, kaydırma hareketleri ve kenar koruması ekler.",
        edgeGuardToggle: "Kenar Koruması (Yanlışlıkla Yatay Kaydırmayı Engelle)",
        edgeGuardCaption: "İmleci hareket ettirirken kenarlara değen parmakları yok sayar.",
        edgeGuardMarginLabel: "Ölü Bölge",
        gestureThreeFingerTap: "3 Parmak Dokunma",
        gestureTipTapLeft: "Sol TipTap",
        gestureTipTapRight: "Sağ TipTap",
        gestureTwoFingerUp: "2 Parmak Yukarı Kaydır",
        gestureTwoFingerDown: "2 Parmak Aşağı Kaydır",
        gestureThreeFingerLeft: "3 Parmak Sola Kaydır",
        gestureThreeFingerRight: "3 Parmak Sağa Kaydır",
        curveSection: "Hızlanma Eğrisi ve Hassasiyet",
        curveToggle: "Özel İmleç Eğrisini Etkinleştir",
        curveCaption: "Trackpad’i etkilemeden fare tepki eğrisini özelleştirir.",
        presetLinearGamer: "Doğrusal Oyuncu",
        presetWindowsLike: "Windows Tarzı",
        presetMacClassic: "macOS Klasik",
        presetPrecision: "Hassas",
        sensitivityLabel: "Hassasiyet",
        dragSection: "Yan Düğme Sürükleme Hareketleri",
        dragToggle: "Sürükleyerek Pencere Hareketlerini Etkinleştir",
        dragCaption: "Yan düğmeyi basılı tutup 4 yöne sürükleyerek pencereleri hizalayın veya Space değiştirin.",
        dragButtonLabel: "Düğme",
        dragUpLabel: "Yukarı Sürükle",
        dragDownLabel: "Aşağı Sürükle",
        dragLeftLabel: "Sola Sürükle",
        dragRightLabel: "Sağa Sürükle",
        activeBadge: "Aktif"
    )

    static let ru = Self(
        tabGeneral: "Мышь и прокрутка",
        tabMagicPro: "Magic Mouse и Pro",
        detectedDevicesTitle: "Подключённые указательные устройства",
        refreshDevicesButton: "Обновить",
        noExternalMouseNote: "Подключите Magic Mouse или внешнюю мышь для настройки профилей.",
        magicMouseSection: "Magic Mouse Multi-Touch Pro",
        magicMouseToggle: "Включить жесты Multi-Touch для Magic Mouse",
        magicMouseCaption: "Добавляет средний клик 3 пальцами, TipTap для вкладок, свайпы и защиту краёв.",
        edgeGuardToggle: "Защита краёв (блокировать случайный горизонтальный скролл)",
        edgeGuardCaption: "Игнорирует пальцы на боковых краях Magic Mouse при движении курсора.",
        edgeGuardMarginLabel: "Мёртвая зона",
        gestureThreeFingerTap: "Касание 3 пальцами",
        gestureTipTapLeft: "TipTap влево",
        gestureTipTapRight: "TipTap вправо",
        gestureTwoFingerUp: "Свайп 2 пальцами вверх",
        gestureTwoFingerDown: "Свайп 2 пальцами вниз",
        gestureThreeFingerLeft: "Свайп 3 пальцами влево",
        gestureThreeFingerRight: "Свайп 3 пальцами вправо",
        curveSection: "Кривая ускорения и чувствительность",
        curveToggle: "Включить пользовательскую кривую",
        curveCaption: "Настраивает кривую отклика мыши (Линейная, Windows, Классическая, Точная) без влияния на трекпад.",
        presetLinearGamer: "Линейная (Игры)",
        presetWindowsLike: "Как в Windows",
        presetMacClassic: "Классика macOS",
        presetPrecision: "Точность",
        sensitivityLabel: "Чувствительность",
        dragSection: "Жесты перетаскивания боковой кнопкой",
        dragToggle: "Включить жесты окон при перетаскивании",
        dragCaption: "Удерживайте боковую кнопку и двигайте мышь в 4 стороны для окон и Spaces.",
        dragButtonLabel: "Кнопка",
        dragUpLabel: "Вверх",
        dragDownLabel: "Вниз",
        dragLeftLabel: "Влево",
        dragRightLabel: "Вправо",
        activeBadge: "Активно"
    )

    static let uk = Self(
        tabGeneral: "Миша та прокручування",
        tabMagicPro: "Magic Mouse та Pro",
        detectedDevicesTitle: "Підключені пристрої вказівника",
        refreshDevicesButton: "Оновити",
        noExternalMouseNote: "Підключіть Magic Mouse або зовнішню мишу для профілів пристроїв.",
        magicMouseSection: "Magic Mouse Multi-Touch Pro",
        magicMouseToggle: "Увімкнути жести Multi-Touch для Magic Mouse",
        magicMouseCaption: "Додає середній клік 3 пальцями, TipTap для вкладок, свайпи та захист країв.",
        edgeGuardToggle: "Захист країв (блокувати випадковий горизонтальний скрол)",
        edgeGuardCaption: "Ігнорує пальці на бокових краях Magic Mouse під час руху курсора.",
        edgeGuardMarginLabel: "Мертва зона",
        gestureThreeFingerTap: "Дотик 3 пальцями",
        gestureTipTapLeft: "TipTap ліворуч",
        gestureTipTapRight: "TipTap праворуч",
        gestureTwoFingerUp: "Свайп 2 пальцями вгору",
        gestureTwoFingerDown: "Свайп 2 пальцями вниз",
        gestureThreeFingerLeft: "Свайп 3 пальцями ліворуч",
        gestureThreeFingerRight: "Свайп 3 пальцями праворуч",
        curveSection: "Крива прискорення та чутливість",
        curveToggle: "Увімкнути власну криву курсора",
        curveCaption: "Налаштовує криву миші (Лінійна, Windows, Класична, Точність) без впливу на трекпад.",
        presetLinearGamer: "Лінійна (Ігри)",
        presetWindowsLike: "Стиль Windows",
        presetMacClassic: "Класика macOS",
        presetPrecision: "Точність",
        sensitivityLabel: "Чутливість",
        dragSection: "Жести перетягування бічною кнопкою",
        dragToggle: "Увімкнути жести вікон під час перетягування",
        dragCaption: "Утримуйте бічну кнопку та тягніть у 4 напрямках для вікон і Spaces.",
        dragButtonLabel: "Кнопка",
        dragUpLabel: "Вгору",
        dragDownLabel: "Вниз",
        dragLeftLabel: "Ліворуч",
        dragRightLabel: "Праворуч",
        activeBadge: "Активно"
    )

    static let sk = Self(
        tabGeneral: "Myš a posúvanie",
        tabMagicPro: "Magic Mouse a Pro",
        detectedDevicesTitle: "Pripojené polohovacie zariadenia",
        refreshDevicesButton: "Obnoviť",
        noExternalMouseNote: "Pripojte Magic Mouse alebo externú myš pre profily zariadení.",
        magicMouseSection: "Magic Mouse Multi-Touch Pro",
        magicMouseToggle: "Povoliť Multi-Touch gestá Magic Mouse",
        magicMouseCaption: "Pridáva 3-prstový stredný klik, TipTap prepínanie kariet, potiahnutia a ochranu okrajov.",
        edgeGuardToggle: "Ochrana okrajov (blokovať náhodné vodorovné posúvanie)",
        edgeGuardCaption: "Ignoruje prsty položené na bokoch Magic Mouse počas pohybu.",
        edgeGuardMarginLabel: "Mŕtva zóna",
        gestureThreeFingerTap: "Ťuknutie 3 prstami",
        gestureTipTapLeft: "TipTap vľavo",
        gestureTipTapRight: "TipTap vpravo",
        gestureTwoFingerUp: "Potiahnutie 2 prstami nahor",
        gestureTwoFingerDown: "Potiahnutie 2 prstami nadol",
        gestureThreeFingerLeft: "Potiahnutie 3 prstami vľavo",
        gestureThreeFingerRight: "Potiahnutie 3 prstami vpravo",
        curveSection: "Krivka zrýchlenia a citlivosť",
        curveToggle: "Povoliť vlastnú krivku kurzora",
        curveCaption: "Upraví krivku odozvy myši bez vplyvu na Trackpad.",
        presetLinearGamer: "Lineárna (Hry)",
        presetWindowsLike: "Štýl Windows",
        presetMacClassic: "macOS Klasická",
        presetPrecision: "Presnosť",
        sensitivityLabel: "Citlivosť",
        dragSection: "Gestá potiahnutia bočným tlačidlom",
        dragToggle: "Povoliť okenné gestá potiahnutím",
        dragCaption: "Podržte bočné tlačidlo a potiahnite v 4 smeroch pre okná alebo Spaces.",
        dragButtonLabel: "Tlačidlo",
        dragUpLabel: "Potiahnuť nahor",
        dragDownLabel: "Potiahnuť nadol",
        dragLeftLabel: "Potiahnuť vľavo",
        dragRightLabel: "Potiahnuť vpravo",
        activeBadge: "Aktívne"
    )

    static let ja = Self(
        tabGeneral: "マウスとスクロール",
        tabMagicPro: "Magic Mouse & Pro",
        detectedDevicesTitle: "接続中のポインティングデバイス",
        refreshDevicesButton: "更新",
        noExternalMouseNote: "Magic Mouse または外付けマウスを接続してデバイス別プロファイルを設定できます。",
        magicMouseSection: "Magic Mouse Multi-Touch Pro",
        magicMouseToggle: "Magic Mouse マルチタッチジェスチャを有効にする",
        magicMouseCaption: "3本指中クリック、TipTap タブ切替、スワイプ、エッジ誤操作防止を追加します。",
        edgeGuardToggle: "エッジガード（誤った横スクロールを防止）",
        edgeGuardCaption: "カーソル移動中に Magic Mouse の左右の縁に触れた指を無視します。",
        edgeGuardMarginLabel: "無効領域",
        gestureThreeFingerTap: "3本指タップ",
        gestureTipTapLeft: "左 TipTap",
        gestureTipTapRight: "右 TipTap",
        gestureTwoFingerUp: "2本指上スワイプ",
        gestureTwoFingerDown: "2本指下スワイプ",
        gestureThreeFingerLeft: "3本指左スワイプ",
        gestureThreeFingerRight: "3本指右スワイプ",
        curveSection: "加速カーブと感度",
        curveToggle: "カスタムポインタカーブを有効にする",
        curveCaption: "トラックパッドに影響せずマウスの加速カーブと感度を調整します。",
        presetLinearGamer: "リニア (ゲーム)",
        presetWindowsLike: "Windows 風",
        presetMacClassic: "macOS 標準",
        presetPrecision: "精密",
        sensitivityLabel: "感度",
        dragSection: "サイドボタンドラッグジェスチャ",
        dragToggle: "ドラッグウィンドウジェスチャを有効にする",
        dragCaption: "サイドボタンを押しながら上下左右にドラッグしてウィンドウ整列や Space 切替を行います。",
        dragButtonLabel: "ボタン",
        dragUpLabel: "上にドラッグ",
        dragDownLabel: "下にドラッグ",
        dragLeftLabel: "左にドラッグ",
        dragRightLabel: "右にドラッグ",
        activeBadge: "有効"
    )

    static let ko = Self(
        tabGeneral: "마우스 및 스크롤",
        tabMagicPro: "Magic Mouse & Pro",
        detectedDevicesTitle: "연결된 포인터 장치",
        refreshDevicesButton: "새로고침",
        noExternalMouseNote: "Magic Mouse 또는 외장 마우스를 연결해 장치별 프로필을 설정하세요.",
        magicMouseSection: "Magic Mouse Multi-Touch Pro",
        magicMouseToggle: "Magic Mouse 멀티터치 제스처 활성화",
        magicMouseCaption: "세 손가락 가운데 클릭, TipTap 탭 전환, 스와이프 및 가장자리 오작동 방지를 제공합니다.",
        edgeGuardToggle: "가장자리 보호 (실수 가로 스크롤 차단)",
        edgeGuardCaption: "포인터 이동 시 Magic Mouse 좌우 가장자리에 닿은 손가락을 무시합니다.",
        edgeGuardMarginLabel: "데드존",
        gestureThreeFingerTap: "세 손가락 탭",
        gestureTipTapLeft: "왼쪽 TipTap",
        gestureTipTapRight: "오른쪽 TipTap",
        gestureTwoFingerUp: "두 손가락 위로 스와이프",
        gestureTwoFingerDown: "두 손가락 아래로 스와이프",
        gestureThreeFingerLeft: "세 손가락 왼쪽 스와이프",
        gestureThreeFingerRight: "세 손가락 오른쪽 스와이프",
        curveSection: "가속 곡선 및 감도",
        curveToggle: "사용자 지정 포인터 곡선 활성화",
        curveCaption: "트랙패드에 영향을 주지 않고 마우스 응답 곡선과 감도를 조절합니다.",
        presetLinearGamer: "리니어 게이머",
        presetWindowsLike: "Windows 스타일",
        presetMacClassic: "macOS 클래식",
        presetPrecision: "정밀",
        sensitivityLabel: "감도",
        dragSection: "측면 버튼 클릭-드래그 제스처",
        dragToggle: "드래그 창 제스처 활성화",
        dragCaption: "측면 버튼을 누른 채 상하좌우로 드래그해 창 정렬 또는 Space 전환을 실행합니다.",
        dragButtonLabel: "트리거 버튼",
        dragUpLabel: "위로 드래그",
        dragDownLabel: "아래로 드래그",
        dragLeftLabel: "왼쪽으로 드래그",
        dragRightLabel: "오른쪽으로 드래그",
        activeBadge: "활성"
    )

    static let zhHans = Self(
        tabGeneral: "鼠标与滚动",
        tabMagicPro: "Magic Mouse 与 Pro",
        detectedDevicesTitle: "已连接的指针设备",
        refreshDevicesButton: "刷新",
        noExternalMouseNote: "连接 Magic Mouse 或外接 USB/蓝牙鼠标以配置独立设备方案。",
        magicMouseSection: "Magic Mouse 多点触控 Pro",
        magicMouseToggle: "启用 Magic Mouse 多点触控手势",
        magicMouseCaption: "提供三指中键、TipTap 切标签、多指轻扫与边缘误触保护。",
        edgeGuardToggle: "边缘防误触（阻止意外横向滚动）",
        edgeGuardCaption: "移动光标时忽略搭在 Magic Mouse 左右边缘的手指。",
        edgeGuardMarginLabel: "边缘死区",
        gestureThreeFingerTap: "三指轻点",
        gestureTipTapLeft: "左侧 TipTap",
        gestureTipTapRight: "右侧 TipTap",
        gestureTwoFingerUp: "双指上滑",
        gestureTwoFingerDown: "双指下滑",
        gestureThreeFingerLeft: "三指左滑",
        gestureThreeFingerRight: "三指右滑",
        curveSection: "加速曲线与灵敏度",
        curveToggle: "启用自定义指针曲线",
        curveCaption: "自定义鼠标加速曲线（线性游戏、Windows 风格、经典或精准）且不影响触控板。",
        presetLinearGamer: "线性游戏",
        presetWindowsLike: "Windows 风格",
        presetMacClassic: "macOS 经典",
        presetPrecision: "精准模式",
        sensitivityLabel: "灵敏度",
        dragSection: "侧键按住拖拽手势",
        dragToggle: "启用拖拽窗口手势",
        dragCaption: "按住侧键向上下左右拖拽以分屏窗口或切换桌面空间。",
        dragButtonLabel: "触发按键",
        dragUpLabel: "向上拖拽",
        dragDownLabel: "向下拖拽",
        dragLeftLabel: "向左拖拽",
        dragRightLabel: "向右拖拽",
        activeBadge: "已启用"
    )

    static let zhTW = Self(
        tabGeneral: "滑鼠與捲動",
        tabMagicPro: "Magic Mouse 與 Pro",
        detectedDevicesTitle: "已連線的指標裝置",
        refreshDevicesButton: "重新整理",
        noExternalMouseNote: "連接 Magic Mouse 或外接滑鼠以設定獨立裝置設定檔。",
        magicMouseSection: "Magic Mouse 多點觸控 Pro",
        magicMouseToggle: "啟用 Magic Mouse 多點觸控手勢",
        magicMouseCaption: "提供三指中鍵、TipTap 切分頁、多指滑動與邊緣防誤觸。",
        edgeGuardToggle: "邊緣防誤觸（阻擋意外水平捲動）",
        edgeGuardCaption: "移動游標時忽略靠在 Magic Mouse 左右邊緣的手指。",
        edgeGuardMarginLabel: "邊緣死區",
        gestureThreeFingerTap: "三指輕點",
        gestureTipTapLeft: "左側 TipTap",
        gestureTipTapRight: "右側 TipTap",
        gestureTwoFingerUp: "雙指上滑",
        gestureTwoFingerDown: "雙指下滑",
        gestureThreeFingerLeft: "三指左滑",
        gestureThreeFingerRight: "三指右滑",
        curveSection: "加速曲線與靈敏度",
        curveToggle: "啟用自訂游標曲線",
        curveCaption: "調整滑鼠反應曲線（線性遊戲、Windows 風格、經典或精準），不影響觸控式軌跡板。",
        presetLinearGamer: "線性遊戲",
        presetWindowsLike: "Windows 風格",
        presetMacClassic: "macOS 經典",
        presetPrecision: "精準模式",
        sensitivityLabel: "靈敏度",
        dragSection: "側鍵按住拖曳手勢",
        dragToggle: "啟用拖曳視窗手勢",
        dragCaption: "按住側鍵朝四個方向拖曳以排列視窗或切換空間。",
        dragButtonLabel: "觸發按鍵",
        dragUpLabel: "向上拖曳",
        dragDownLabel: "向下拖曳",
        dragLeftLabel: "向左拖曳",
        dragRightLabel: "向右拖曳",
        activeBadge: "已啟用"
    )

    static let zhHK = Self(
        tabGeneral: "滑鼠同捲動",
        tabMagicPro: "Magic Mouse 同 Pro",
        detectedDevicesTitle: "已連接嘅指標裝置",
        refreshDevicesButton: "重新整理",
        noExternalMouseNote: "連接 Magic Mouse 或外置滑鼠即可設定個別裝置檔案。",
        magicMouseSection: "Magic Mouse 多點觸控 Pro",
        magicMouseToggle: "啟用 Magic Mouse 多點觸控手勢",
        magicMouseCaption: "加入三指中鍵、TipTap 轉分頁、多指掃動同邊緣防誤觸。",
        edgeGuardToggle: "邊緣防誤觸（阻擋意外橫向捲動）",
        edgeGuardCaption: "郁動游標時忽略掂住 Magic Mouse 左右邊緣嘅手指。",
        edgeGuardMarginLabel: "邊緣死區",
        gestureThreeFingerTap: "三指輕撳",
        gestureTipTapLeft: "左邊 TipTap",
        gestureTipTapRight: "右邊 TipTap",
        gestureTwoFingerUp: "雙指上掃",
        gestureTwoFingerDown: "雙指下掃",
        gestureThreeFingerLeft: "三指左掃",
        gestureThreeFingerRight: "三指右掃",
        curveSection: "加速曲線同靈敏度",
        curveToggle: "啟用自訂游標曲線",
        curveCaption: "調整滑鼠加速曲線同靈敏度，唔會影響觸控板。",
        presetLinearGamer: "線性遊戲",
        presetWindowsLike: "Windows 風格",
        presetMacClassic: "macOS 經典",
        presetPrecision: "精準模式",
        sensitivityLabel: "靈敏度",
        dragSection: "側鍵按住拖曳手勢",
        dragToggle: "啟用拖曳視窗手勢",
        dragCaption: "按住側鍵向四個方向拖曳嚟排列視窗或轉 Space。",
        dragButtonLabel: "觸發按鍵",
        dragUpLabel: "向上拖曳",
        dragDownLabel: "向下拖曳",
        dragLeftLabel: "向左拖曳",
        dragRightLabel: "向右拖曳",
        activeBadge: "啟用中"
    )
}

extension FeatureStrings {
    static func magicMouse(_ language: AppLanguage) -> MagicMouseStrings {
        MagicMouseStrings.localized(language)
    }
}
