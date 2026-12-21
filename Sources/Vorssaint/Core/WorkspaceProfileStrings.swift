// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Localized strings for Unified Workspace Profiles across all 15 languages.
struct WorkspaceProfileStrings {
    let sectionTitle: String
    let sectionCaption: String
    let savePlaceholder: String
    let saveButton: String
    let applyButton: String
    let cycleCommandTitle: String
    let emptyHint: String
    let activeBadge: String
    let deleteTooltip: String
    let displayBlackoutCommand: String
    let tactileCycleCommand: String
    let menuBarToggleCommand: String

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
        sectionTitle: "Workspace Profiles",
        sectionCaption: "Save Display Studio, audio output, Tactile Audio, Keep Awake and Menu Bar state together and switch in one click.",
        savePlaceholder: "Profile name (e.g. Coding, Studio, Presentation)",
        saveButton: "Save Current",
        applyButton: "Apply",
        cycleCommandTitle: "Cycle Workspace Profile",
        emptyHint: "No workspace profiles saved yet. Configure your display, audio and tools, then click Save Current.",
        activeBadge: "Active",
        deleteTooltip: "Delete workspace profile",
        displayBlackoutCommand: "Toggle Display Blackout",
        tactileCycleCommand: "Cycle Tactile Audio Profile",
        menuBarToggleCommand: "Toggle Menu Bar Organizer"
    )

    static let ptBR = Self(
        sectionTitle: "Perfis de Espaço de Trabalho",
        sectionCaption: "Salve Estúdio de Telas, saída de áudio, Acústica Tátil, Manter Acordado e Barra de Menus juntos e alterne em 1 clique.",
        savePlaceholder: "Nome do perfil (ex.: Código, Estúdio, Apresentação)",
        saveButton: "Salvar Atual",
        applyButton: "Aplicar",
        cycleCommandTitle: "Alternar Perfil de Espaço de Trabalho",
        emptyHint: "Nenhum perfil de espaço de trabalho salvo ainda. Ajuste tela, áudio e ferramentas e clique em Salvar Atual.",
        activeBadge: "Ativo",
        deleteTooltip: "Excluir perfil de espaço de trabalho",
        displayBlackoutCommand: "Alternar Blackout de Tela",
        tactileCycleCommand: "Trocar Perfil de Acústica Tátil",
        menuBarToggleCommand: "Alternar Organizador da Barra de Menus"
    )

    static let tr = Self(
        sectionTitle: "Çalışma Alanı Profilleri",
        sectionCaption: "Ekran Stüdyosu, ses çıkışı, Dokunsal Ses, Uyanık Tut ve Menü Çubuğu durumunu birlikte kaydedin ve tek tıkla geçin.",
        savePlaceholder: "Profil adı (örn. Kodlama, Stüdyo, Sunum)",
        saveButton: "Mevcut Durumu Kaydet",
        applyButton: "Uygula",
        cycleCommandTitle: "Çalışma Alanı Profilini Değiştir",
        emptyHint: "Henüz kayıtlı çalışma alanı profili yok. Ekran, ses ve araçlarınızı ayarlayıp Mevcut Durumu Kaydet düğmesine tıklayın.",
        activeBadge: "Aktif",
        deleteTooltip: "Çalışma alanı profilini sil",
        displayBlackoutCommand: "Ekran Karartmayı Değiştir",
        tactileCycleCommand: "Dokunsal Ses Profilini Değiştir",
        menuBarToggleCommand: "Menü Çubuğu Düzenleyiciyi Değiştir"
    )

    static let ru = Self(
        sectionTitle: "Профили рабочего пространства",
        sectionCaption: "Сохраните настройки дисплеев, вывода звука, тактильного отклика, режима без сна и строки меню для переключения в один клик.",
        savePlaceholder: "Имя профиля (например, Код, Студия, Презентация)",
        saveButton: "Сохранить текущее",
        applyButton: "Применить",
        cycleCommandTitle: "Переключить профиль рабочего пространства",
        emptyHint: "Профили рабочего пространства еще не сохранены. Настройте экраны, звук и инструменты, затем нажмите Сохранить текущее.",
        activeBadge: "Активен",
        deleteTooltip: "Удалить профиль рабочего пространства",
        displayBlackoutCommand: "Переключить затемнение экрана",
        tactileCycleCommand: "Сменить профиль тактильного звука",
        menuBarToggleCommand: "Переключить органайзер строки меню"
    )

    static let es = Self(
        sectionTitle: "Perfiles de espacio de trabajo",
        sectionCaption: "Guarda Estudio de Pantallas, salida de audio, Acústica Táctil, Mantener activo y barra de menús juntos para cambiar en un clic.",
        savePlaceholder: "Nombre del perfil (p. ej. Código, Estudio, Presentación)",
        saveButton: "Guardar actual",
        applyButton: "Aplicar",
        cycleCommandTitle: "Cambiar perfil de espacio de trabajo",
        emptyHint: "Aún no hay perfiles guardados. Ajusta pantalla, audio y herramientas y pulsa Guardar actual.",
        activeBadge: "Activo",
        deleteTooltip: "Eliminar perfil de espacio de trabajo",
        displayBlackoutCommand: "Alternar pantalla en negro",
        tactileCycleCommand: "Cambiar perfil de Acústica Táctil",
        menuBarToggleCommand: "Alternar organizador de barra de menús"
    )

    static let sk = Self(
        sectionTitle: "Profily pracovného priestoru",
        sectionCaption: "Uložte Štúdio displejov, zvukový výstup, Hmatový zvuk, Zabrániť spánku a lištu ponúk spolu na prepnutie jedným kliknutím.",
        savePlaceholder: "Názov profilu (napr. Kódovanie, Štúdio, Prezentácia)",
        saveButton: "Uložiť aktuálny",
        applyButton: "Použiť",
        cycleCommandTitle: "Prepnúť profil pracovného priestoru",
        emptyHint: "Zatiaľ nie sú uložené žiadne profily. Nastavte displeje, zvuk a nástroje a kliknite na Uložiť aktuálny.",
        activeBadge: "Aktívny",
        deleteTooltip: "Odstrániť profil pracovného priestoru",
        displayBlackoutCommand: "Prepnúť zatemnenie displeja",
        tactileCycleCommand: "Prepnúť profil hmatového zvuku",
        menuBarToggleCommand: "Prepnúť organizér lišty ponúk"
    )

    static let de = Self(
        sectionTitle: "Arbeitsbereich-Profile",
        sectionCaption: "Speichern Sie Display-Studio, Audioausgang, Taktile Akustik, Wachhalten und Menüleiste zusammen für den Wechsel per Klick.",
        savePlaceholder: "Profilname (z. B. Coding, Studio, Präsentation)",
        saveButton: "Aktuellen Stand sichern",
        applyButton: "Anwenden",
        cycleCommandTitle: "Arbeitsbereich-Profil wechseln",
        emptyHint: "Noch keine Arbeitsbereich-Profile gespeichert. Konfigurieren Sie Display, Audio und Werkzeuge und klicken Sie auf Sichern.",
        activeBadge: "Aktiv",
        deleteTooltip: "Arbeitsbereich-Profil löschen",
        displayBlackoutCommand: "Display-Abdunkelung umschalten",
        tactileCycleCommand: "Taktiles Akustikprofil wechseln",
        menuBarToggleCommand: "Menüleisten-Organizer umschalten"
    )

    static let fr = Self(
        sectionTitle: "Profils d’espace de travail",
        sectionCaption: "Enregistrez Studio d’écran, sortie audio, Acoustique tactile, Rester éveillé et barre des menus ensemble pour basculer en un clic.",
        savePlaceholder: "Nom du profil (ex. Code, Studio, Présentation)",
        saveButton: "Enregistrer l’état actuel",
        applyButton: "Appliquer",
        cycleCommandTitle: "Changer de profil d’espace de travail",
        emptyHint: "Aucun profil d’espace de travail enregistré. Réglez l’écran, l’audio et les outils puis cliquez sur Enregistrer.",
        activeBadge: "Actif",
        deleteTooltip: "Supprimer le profil d’espace de travail",
        displayBlackoutCommand: "Basculer l’écran noir",
        tactileCycleCommand: "Changer le profil d’acoustique tactile",
        menuBarToggleCommand: "Basculer l’organiseur de barre des menus"
    )

    static let it = Self(
        sectionTitle: "Profili spazio di lavoro",
        sectionCaption: "Salva Studio Schermi, uscita audio, Acustica tattile, Mantieni attivo e barra dei menu insieme per cambiare con un clic.",
        savePlaceholder: "Nome profilo (es. Codice, Studio, Presentazione)",
        saveButton: "Salva attuale",
        applyButton: "Applica",
        cycleCommandTitle: "Cambia profilo spazio di lavoro",
        emptyHint: "Nessun profilo salvato. Configura schermi, audio e strumenti, quindi fai clic su Salva attuale.",
        activeBadge: "Attivo",
        deleteTooltip: "Elimina profilo spazio di lavoro",
        displayBlackoutCommand: "Attiva/disattiva schermo nero",
        tactileCycleCommand: "Cambia profilo Acustica tattile",
        menuBarToggleCommand: "Attiva/disattiva organizzatore barra menu"
    )

    static let ja = Self(
        sectionTitle: "ワークスペースプロファイル",
        sectionCaption: "ディスプレイスタジオ、オーディオ出力、タクタイル音響、スリープ防止、メニューバー状態をまとめて保存しワンクリックで切り替えます。",
        savePlaceholder: "プロファイル名（例：開発、スタジオ、発表）",
        saveButton: "現在を保存",
        applyButton: "適用",
        cycleCommandTitle: "ワークスペースプロファイルを切り替え",
        emptyHint: "保存されたワークスペースプロファイルはまだありません。画面や音声を整えてから現在を保存をクリックしてください。",
        activeBadge: "適用中",
        deleteTooltip: "ワークスペースプロファイルを削除",
        displayBlackoutCommand: "ディスプレイ暗転を切り替え",
        tactileCycleCommand: "タクタイル音響プロファイルを切り替え",
        menuBarToggleCommand: "メニューバー整理を切り替え"
    )

    static let ko = Self(
        sectionTitle: "작업 공간 프로필",
        sectionCaption: "디스플레이 스튜디오, 오디오 출력, 촉각 오디오, 잠자기 방지, 메뉴 막대 상태를 함께 저장하고 한 번에 전환합니다.",
        savePlaceholder: "프로필 이름 (예: 코딩, 스튜디오, 발표)",
        saveButton: "현재 상태 저장",
        applyButton: "적용",
        cycleCommandTitle: "작업 공간 프로필 전환",
        emptyHint: "저장된 작업 공간 프로필이 없습니다. 화면, 오디오 및 도구를 설정한 뒤 현재 상태 저장을 클릭하세요.",
        activeBadge: "활성",
        deleteTooltip: "작업 공간 프로필 삭제",
        displayBlackoutCommand: "화면 블랙아웃 전환",
        tactileCycleCommand: "촉각 오디오 프로필 전환",
        menuBarToggleCommand: "메뉴 막대 정리기 전환"
    )

    static let uk = Self(
        sectionTitle: "Профілі робочого простору",
        sectionCaption: "Зберігайте параметри дисплеїв, виведення звуку, тактильного звуку, режиму без сну та смуги меню разом для перемикання в один клік.",
        savePlaceholder: "Назва профілю (напр. Код, Студія, Презентація)",
        saveButton: "Зберегти поточний",
        applyButton: "Застосувати",
        cycleCommandTitle: "Перемкнути профіль робочого простору",
        emptyHint: "Профілів робочого простору ще не збережено. Налаштуйте екран, звук та інструменти й натисніть Зберегти поточний.",
        activeBadge: "Активний",
        deleteTooltip: "Видалити профіль робочого простору",
        displayBlackoutCommand: "Перемкнути затемнення екрана",
        tactileCycleCommand: "Змінити профіль тактильного звуку",
        menuBarToggleCommand: "Перемкнути органайзер смуги меню"
    )

    static let zhHans = Self(
        sectionTitle: "工作区配置",
        sectionCaption: "将显示器工作室、音频输出、触感声学、防休眠与菜单栏状态打包保存，一键切换。",
        savePlaceholder: "配置名称（例如 编程、工作室、演示）",
        saveButton: "保存当前",
        applyButton: "应用",
        cycleCommandTitle: "切换工作区配置",
        emptyHint: "尚未保存工作区配置。调整好显示器、音频和工具后，点击保存当前。",
        activeBadge: "当前",
        deleteTooltip: "删除工作区配置",
        displayBlackoutCommand: "切换显示器黑屏",
        tactileCycleCommand: "切换触感声学配置",
        menuBarToggleCommand: "切换菜单栏整理器"
    )

    static let zhTW = Self(
        sectionTitle: "工作區設定檔",
        sectionCaption: "將顯示器工作室、音訊輸出、觸感聲學、防休眠與選單列狀態整合儲存，一鍵切換。",
        savePlaceholder: "設定檔名稱（例如 開發、工作室、簡報）",
        saveButton: "儲存目前狀態",
        applyButton: "套用",
        cycleCommandTitle: "切換工作區設定檔",
        emptyHint: "尚未儲存工作區設定檔。調整好顯示器、音訊與工具後，點擊儲存目前狀態。",
        activeBadge: "使用中",
        deleteTooltip: "刪除工作區設定檔",
        displayBlackoutCommand: "切換顯示器黑屏",
        tactileCycleCommand: "切換觸感聲學設定檔",
        menuBarToggleCommand: "切換選單列整理器"
    )

    static let zhHK = Self(
        sectionTitle: "工作區設定檔",
        sectionCaption: "將顯示器工作室、音訊輸出、觸感聲學、防休眠同選單列狀態一齊儲存，一鍵切換。",
        savePlaceholder: "設定檔名稱（例如 寫程式、工作室、簡報）",
        saveButton: "儲存目前狀態",
        applyButton: "套用",
        cycleCommandTitle: "切換工作區設定檔",
        emptyHint: "未有儲存嘅工作區設定檔。調好顯示器、音訊同工具後，撳儲存目前狀態。",
        activeBadge: "使用中",
        deleteTooltip: "刪除工作區設定檔",
        displayBlackoutCommand: "切換顯示器黑屏",
        tactileCycleCommand: "切換觸感聲學設定檔",
        menuBarToggleCommand: "切換選單列整理器"
    )
}

extension FeatureStrings {
    static func workspaceProfiles(_ language: AppLanguage) -> WorkspaceProfileStrings {
        WorkspaceProfileStrings.localized(language)
    }
}
