// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct CleanerDeepStrings {
    let browserCachesTitle: String
    let browserCachesCaption: String
    let packageManagersTitle: String
    let packageManagersCaption: String
    let oldInstallersTitle: String
    let oldInstallersCaption: String
    let largeFilesTitle: String
    let largeFilesCaption: String
    let profileQuick: String
    let profileDeveloper: String
    let profileDeep: String
    let diskSummaryTitle: String
    let diskAvailableFormat: String
    let diskPurgeableFormat: String
    let diskSnapshotsFormat: String
}

extension FeatureStrings {
    static func cleanerDeep(_ language: AppLanguage) -> CleanerDeepStrings {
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

private extension CleanerDeepStrings {
    static let enUS = CleanerDeepStrings(
        browserCachesTitle: "Browser & app caches",
        browserCachesCaption: "Rebuildable GPU, code and web caches from browsers and Electron apps. Cookies, logins and bookmarks are never touched.",
        packageManagersTitle: "Package managers",
        packageManagersCaption: "Download and build caches from MacPorts, Homebrew, npm, pnpm, bun, pip, uv, Cargo, Go and Gradle.",
        oldInstallersTitle: "Old installers",
        oldInstallersCaption: "Disk images and installer packages (.dmg, .pkg, .iso, .xip) in Downloads untouched for 14+ days.",
        largeFilesTitle: "Large files (100 MB+)",
        largeFilesCaption: "Largest files in your user folders for manual review. Never pre-selected.",
        profileQuick: "Quick",
        profileDeveloper: "Developer",
        profileDeep: "Deep",
        diskSummaryTitle: "APFS Storage",
        diskAvailableFormat: "%@ available",
        diskPurgeableFormat: "%@ purgeable",
        diskSnapshotsFormat: "%d local Time Machine snapshots"
    )

    static let ptBR = CleanerDeepStrings(
        browserCachesTitle: "Caches de navegadores e apps",
        browserCachesCaption: "Caches reconstruíveis de GPU, código e web de navegadores e apps Electron. Cookies, logins e favoritos nunca são tocados.",
        packageManagersTitle: "Gerenciadores de pacotes",
        packageManagersCaption: "Caches de download e compilação do MacPorts, Homebrew, npm, pnpm, bun, pip, uv, Cargo, Go e Gradle.",
        oldInstallersTitle: "Instaladores antigos",
        oldInstallersCaption: "Imagens de disco e pacotes (.dmg, .pkg, .iso, .xip) em Downloads sem uso há 14 dias ou mais.",
        largeFilesTitle: "Arquivos grandes (100 MB+)",
        largeFilesCaption: "Maiores arquivos nas suas pastas de usuário para revisão manual. Nunca pré-selecionados.",
        profileQuick: "Rápida",
        profileDeveloper: "Desenvolvedor",
        profileDeep: "Profunda",
        diskSummaryTitle: "Armazenamento APFS",
        diskAvailableFormat: "%@ livres",
        diskPurgeableFormat: "%@ expurgáveis",
        diskSnapshotsFormat: "%d snapshots locais do Time Machine"
    )

    static let tr = CleanerDeepStrings(
        browserCachesTitle: "Tarayıcı ve uygulama önbellekleri",
        browserCachesCaption: "Tarayıcı ve Electron uygulamalarının yeniden oluşturulabilir önbellekleri. Çerezler ve oturumlar korunur.",
        packageManagersTitle: "Paket yöneticileri",
        packageManagersCaption: "MacPorts, Homebrew, npm, pnpm, bun, pip, uv, Cargo, Go ve Gradle indirme ve derleme önbellekleri.",
        oldInstallersTitle: "Eski yükleyiciler",
        oldInstallersCaption: "İndirilenler klasöründe 14+ gündür kullanılmayan .dmg, .pkg, .iso ve .xip dosyaları.",
        largeFilesTitle: "Büyük dosyalar (100 MB+)",
        largeFilesCaption: "Elle inceleme için en büyük kullanıcı dosyaları. Hiçbir zaman önceden seçilmez.",
        profileQuick: "Hızlı",
        profileDeveloper: "Geliştirici",
        profileDeep: "Derin",
        diskSummaryTitle: "APFS Depolama",
        diskAvailableFormat: "%@ kullanılabilir",
        diskPurgeableFormat: "%@ temizlenebilir",
        diskSnapshotsFormat: "%d yerel Time Machine anlık görüntüsü"
    )

    static let ru = CleanerDeepStrings(
        browserCachesTitle: "Кэш браузеров и приложений",
        browserCachesCaption: "Восстанавливаемый кэш браузеров и Electron-приложений. Куки, входы и закладки не затрагиваются.",
        packageManagersTitle: "Пакетные менеджеры",
        packageManagersCaption: "Кэш загрузок и сборок MacPorts, Homebrew, npm, pnpm, bun, pip, uv, Cargo, Go и Gradle.",
        oldInstallersTitle: "Старые установщики",
        oldInstallersCaption: "Образы и пакеты (.dmg, .pkg, .iso, .xip) в Загрузках, не открывавшиеся более 14 дней.",
        largeFilesTitle: "Крупные файлы (100 МБ+)",
        largeFilesCaption: "Самые большие файлы в пользовательских папках для ручной проверки.",
        profileQuick: "Быстрая",
        profileDeveloper: "Разработчик",
        profileDeep: "Глубокая",
        diskSummaryTitle: "Хранилище APFS",
        diskAvailableFormat: "Доступно %@",
        diskPurgeableFormat: "Очищаемо %@",
        diskSnapshotsFormat: "Локальных снимков Time Machine: %d"
    )

    static let es = CleanerDeepStrings(
        browserCachesTitle: "Cachés de navegadores y apps",
        browserCachesCaption: "Cachés reconstruibles de navegadores y apps Electron. Nunca se tocan cookies ni sesiones.",
        packageManagersTitle: "Gestores de paquetes",
        packageManagersCaption: "Cachés de descarga y compilación de MacPorts, Homebrew, npm, pnpm, bun, pip, uv, Cargo, Go y Gradle.",
        oldInstallersTitle: "Instaladores antiguos",
        oldInstallersCaption: "Imágenes y paquetes (.dmg, .pkg, .iso, .xip) en Descargas sin usar durante 14 días o más.",
        largeFilesTitle: "Archivos grandes (100 MB+)",
        largeFilesCaption: "Archivos más grandes en tus carpetas para revisión manual. Nunca preseleccionados.",
        profileQuick: "Rápida",
        profileDeveloper: "Desarrollador",
        profileDeep: "Profunda",
        diskSummaryTitle: "Almacenamiento APFS",
        diskAvailableFormat: "%@ disponibles",
        diskPurgeableFormat: "%@ purgables",
        diskSnapshotsFormat: "%d instantáneas locales de Time Machine"
    )

    static let sk = CleanerDeepStrings(
        browserCachesTitle: "Vyrovnávacia pamäť prehliadačov",
        browserCachesCaption: "Obnoviteľné cache prehliadačov a Electron aplikácií. Súbory cookie a prihlásenia zostávajú nedotknuté.",
        packageManagersTitle: "Správcovia balíkov",
        packageManagersCaption: "Cache sťahovania a zostavovania z MacPorts, Homebrew, npm, pnpm, bun, pip, uv, Cargo, Go a Gradle.",
        oldInstallersTitle: "Staré inštalátory",
        oldInstallersCaption: "Súbory .dmg, .pkg, .iso a .xip v priečinku Stiahnuté nepoužívané 14+ dní.",
        largeFilesTitle: "Veľké súbory (100 MB+)",
        largeFilesCaption: "Najväčšie súbory na manuálnu kontrolu. Nikdy nie sú predvolene vybrané.",
        profileQuick: "Rýchla",
        profileDeveloper: "Vývojár",
        profileDeep: "Hĺbková",
        diskSummaryTitle: "Úložisko APFS",
        diskAvailableFormat: "%@ voľných",
        diskPurgeableFormat: "%@ uvoľniteľných",
        diskSnapshotsFormat: "%d lokálnych snímok Time Machine"
    )

    static let de = CleanerDeepStrings(
        browserCachesTitle: "Browser- & App-Caches",
        browserCachesCaption: "Wiederherstellbare Caches von Browsern und Electron-Apps. Cookies und Logins bleiben unangetastet.",
        packageManagersTitle: "Paketmanager",
        packageManagersCaption: "Download- und Build-Caches von MacPorts, Homebrew, npm, pnpm, bun, pip, uv, Cargo, Go und Gradle.",
        oldInstallersTitle: "Alte Installationsdateien",
        oldInstallersCaption: ".dmg-, .pkg-, .iso- und .xip-Dateien in Downloads, seit 14+ Tagen unbenutzt.",
        largeFilesTitle: "Große Dateien (100 MB+)",
        largeFilesCaption: "Größte Dateien zur manuellen Prüfung. Nie vorausgewählt.",
        profileQuick: "Schnell",
        profileDeveloper: "Entwickler",
        profileDeep: "Tief",
        diskSummaryTitle: "APFS-Speicher",
        diskAvailableFormat: "%@ verfügbar",
        diskPurgeableFormat: "%@ löschbar",
        diskSnapshotsFormat: "%d lokale Time-Machine-Schnappschüsse"
    )

    static let fr = CleanerDeepStrings(
        browserCachesTitle: "Caches navigateurs et apps",
        browserCachesCaption: "Caches recréables des navigateurs et apps Electron. Les cookies et connexions ne sont jamais touchés.",
        packageManagersTitle: "Gestionnaires de paquets",
        packageManagersCaption: "Caches de téléchargement et compilation de MacPorts, Homebrew, npm, pnpm, bun, pip, uv, Cargo, Go et Gradle.",
        oldInstallersTitle: "Anciens installateurs",
        oldInstallersCaption: "Fichiers .dmg, .pkg, .iso et .xip dans Téléchargements inutilisés depuis 14 jours ou plus.",
        largeFilesTitle: "Fichiers volumineux (100 Mo+)",
        largeFilesCaption: "Plus gros fichiers pour vérification manuelle. Jamais présélectionnés.",
        profileQuick: "Rapide",
        profileDeveloper: "Développeur",
        profileDeep: "Profond",
        diskSummaryTitle: "Stockage APFS",
        diskAvailableFormat: "%@ disponibles",
        diskPurgeableFormat: "%@ purgeables",
        diskSnapshotsFormat: "%d instantanés locaux Time Machine"
    )

    static let it = CleanerDeepStrings(
        browserCachesTitle: "Cache browser e app",
        browserCachesCaption: "Cache ricreabili di browser e app Electron. Cookie, accessi e preferiti non vengono mai toccati.",
        packageManagersTitle: "Gestori di pacchetti",
        packageManagersCaption: "Cache di download e compilazione di MacPorts, Homebrew, npm, pnpm, bun, pip, uv, Cargo, Go e Gradle.",
        oldInstallersTitle: "Vecchi installer",
        oldInstallersCaption: "File .dmg, .pkg, .iso e .xip in Download inutilizzati da 14 o più giorni.",
        largeFilesTitle: "File di grandi dimensioni (100 MB+)",
        largeFilesCaption: "I file più grandi nelle tue cartelle per revisione manuale. Mai preselezionati.",
        profileQuick: "Rapida",
        profileDeveloper: "Sviluppatore",
        profileDeep: "Profonda",
        diskSummaryTitle: "Archiviazione APFS",
        diskAvailableFormat: "%@ disponibili",
        diskPurgeableFormat: "%@ eliminabili",
        diskSnapshotsFormat: "%d istantanee locali di Time Machine"
    )

    static let ja = CleanerDeepStrings(
        browserCachesTitle: "ブラウザ・アプリのキャッシュ",
        browserCachesCaption: "ブラウザやElectronアプリの再生成可能なキャッシュ。Cookieやログイン情報は保持されます。",
        packageManagersTitle: "パッケージマネージャ",
        packageManagersCaption: "MacPorts、Homebrew、npm、pnpm、bun、pip、uv、Cargo、Go、Gradleのキャッシュ。",
        oldInstallersTitle: "古いインストーラ",
        oldInstallersCaption: "ダウンロードフォルダ内で14日以上未使用の .dmg / .pkg / .iso / .xip ファイル。",
        largeFilesTitle: "大容量ファイル (100 MB+)",
        largeFilesCaption: "手動確認用の大きなファイル一覧。自動選択はされません。",
        profileQuick: "クイック",
        profileDeveloper: "開発者",
        profileDeep: "ディープ",
        diskSummaryTitle: "APFS ストレージ",
        diskAvailableFormat: "空き %@",
        diskPurgeableFormat: "パージ可能 %@",
        diskSnapshotsFormat: "ローカル Time Machine スナップショット: %d"
    )

    static let ko = CleanerDeepStrings(
        browserCachesTitle: "브라우저 및 앱 캐시",
        browserCachesCaption: "브라우저와 Electron 앱의 재생성 가능한 캐시입니다. 쿠키와 로그인 정보는 유지됩니다.",
        packageManagersTitle: "패키지 관리자",
        packageManagersCaption: "MacPorts, Homebrew, npm, pnpm, bun, pip, uv, Cargo, Go, Gradle 다운로드 및 빌드 캐시.",
        oldInstallersTitle: "오래된 설치 파일",
        oldInstallersCaption: "다운로드 폴더에서 14일 이상 사용하지 않은 .dmg, .pkg, .iso, .xip 파일.",
        largeFilesTitle: "대용량 파일 (100 MB+)",
        largeFilesCaption: "수동 검토용 대용량 파일 목록입니다. 미리 선택되지 않습니다.",
        profileQuick: "빠른 정리",
        profileDeveloper: "개발자",
        profileDeep: "정밀 정리",
        diskSummaryTitle: "APFS 저장 공간",
        diskAvailableFormat: "%@ 사용 가능",
        diskPurgeableFormat: "%@ 제거 가능",
        diskSnapshotsFormat: "로컬 Time Machine 스냅샷 %d개"
    )

    static let uk = CleanerDeepStrings(
        browserCachesTitle: "Кеш браузерів і програм",
        browserCachesCaption: "Відновлюваний кеш браузерів та Electron-програм. Файли cookie та входи не зачіпаються.",
        packageManagersTitle: "Менеджери пакетів",
        packageManagersCaption: "Кеш завантажень і збірок MacPorts, Homebrew, npm, pnpm, bun, pip, uv, Cargo, Go та Gradle.",
        oldInstallersTitle: "Старі інсталятори",
        oldInstallersCaption: "Файли .dmg, .pkg, .iso та .xip у Завантаженнях, якими не користувалися 14+ днів.",
        largeFilesTitle: "Великі файли (100 МБ+)",
        largeFilesCaption: "Найбільші файли для ручної перевірки. Ніколи не вибираються автоматично.",
        profileQuick: "Швидке",
        profileDeveloper: "Розробник",
        profileDeep: "Глибоке",
        diskSummaryTitle: "Сховище APFS",
        diskAvailableFormat: "Доступно %@",
        diskPurgeableFormat: "Очищувано %@",
        diskSnapshotsFormat: "Локальних знімків Time Machine: %d"
    )

    static let zhHans = CleanerDeepStrings(
        browserCachesTitle: "浏览器与应用缓存",
        browserCachesCaption: "浏览器和 Electron 应用的可重建缓存，绝不触碰 Cookie、登录状态和书签。",
        packageManagersTitle: "包管理器缓存",
        packageManagersCaption: "MacPorts、Homebrew、npm、pnpm、bun、pip、uv、Cargo、Go 与 Gradle 的下载与构建缓存。",
        oldInstallersTitle: "旧安装包",
        oldInstallersCaption: "“下载”文件夹中 14 天以上未使用的 .dmg、.pkg、.iso、.xip 文件。",
        largeFilesTitle: "大文件 (100 MB+)",
        largeFilesCaption: "用户目录中体积最大的文件，仅供手动检查，不会自动勾选。",
        profileQuick: "快速",
        profileDeveloper: "开发者",
        profileDeep: "深度",
        diskSummaryTitle: "APFS 存储空间",
        diskAvailableFormat: "可用 %@",
        diskPurgeableFormat: "可清除 %@",
        diskSnapshotsFormat: "%d 个本地时间机器快照"
    )

    static let zhHK = CleanerDeepStrings(
        browserCachesTitle: "瀏覽器及應用程式快取",
        browserCachesCaption: "瀏覽器及 Electron 應用程式的可重建快取，絕不影響 Cookie、登入狀態及書籤。",
        packageManagersTitle: "套件管理器快取",
        packageManagersCaption: "MacPorts、Homebrew、npm、pnpm、bun、pip、uv、Cargo、Go 及 Gradle 下載與建置快取。",
        oldInstallersTitle: "舊安裝檔",
        oldInstallersCaption: "「下載項目」內超過 14 日未使用的 .dmg、.pkg、.iso 及 .xip 檔案。",
        largeFilesTitle: "大型檔案 (100 MB+)",
        largeFilesCaption: "使用者資料夾中最大檔案供手動檢視，絕不會預先勾選。",
        profileQuick: "快速",
        profileDeveloper: "開發者",
        profileDeep: "深度",
        diskSummaryTitle: "APFS 儲存空間",
        diskAvailableFormat: "可用 %@",
        diskPurgeableFormat: "可清除 %@",
        diskSnapshotsFormat: "%d 個本機時光機快照"
    )

    static let zhTW = CleanerDeepStrings(
        browserCachesTitle: "瀏覽器與應用程式快取",
        browserCachesCaption: "瀏覽器與 Electron 應用程式的可重建快取，絕不影響 Cookie、登入狀態與書籤。",
        packageManagersTitle: "套件管理器快取",
        packageManagersCaption: "MacPorts、Homebrew、npm、pnpm、bun、pip、uv、Cargo、Go 與 Gradle 下載與建置快取。",
        oldInstallersTitle: "舊安裝檔",
        oldInstallersCaption: "「下載項目」中超過 14 天未使用的 .dmg、.pkg、.iso 與 .xip 檔案。",
        largeFilesTitle: "大型檔案 (100 MB+)",
        largeFilesCaption: "使用者資料夾中最大的檔案，供手動檢視，絕不預先勾選。",
        profileQuick: "快速",
        profileDeveloper: "開發者",
        profileDeep: "深度",
        diskSummaryTitle: "APFS 儲存空間",
        diskAvailableFormat: "可用 %@",
        diskPurgeableFormat: "可清除 %@",
        diskSnapshotsFormat: "%d 個本機時光機快照"
    )
}
