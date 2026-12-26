import Foundation

/// How each browser tells that a window is private: by the end of its title, which the browser writes and no page can take
/// away. Language by language, because no browser says it in any other way. S-34 is a best effort: what was tried, and what
/// is known not to work, stands in plan/handoffs/P2-C.md.
enum Browser: String, CaseIterable {
    case safari = "com.apple.Safari", chrome = "com.google.Chrome", chromium = "org.chromium.Chromium", edge = "com.microsoft.edgemac", brave = "com.brave.Browser",
         arc = "company.thebrowser", vivaldi = "com.vivaldi.Vivaldi", opera = "com.operasoftware.Opera", firefox = "org.mozilla."

    /// Betas and nightly builds count too.
    init?(_ bundleID: String) {
        guard let found = Self.allCases.first(where: { bundleID.lowercased().hasPrefix($0.rawValue.lowercased()) }) else { return nil }
        self = found
    }

    /// Quotes, brackets and the marks that set the direction of writing.
    var isChromium: Bool { switch self { case .chrome, .chromium, .edge, .brave, .arc, .vivaldi, .opera: true; default: false } }
    private static let wrapping = CharacterSet(charactersIn: " \u{200E}\u{200F}\u{2068}\u{2069}\"“”„‘’()（）「」[]")

    func isPrivate(title: String) -> Bool {
        let title = title.lowercased().trimmingCharacters(in: .whitespaces)
        switch self {
        case .safari, .firefox:
            // Thai puts it first.
            if self == .safari, title.hasPrefix("ท่องเว็บแบบส่วนตัว") { return true }
            let plain = title.trimmingCharacters(in: Self.wrapping)
            return (self == .safari ? Self.safariWords : Self.firefoxWords).contains { word in
                guard plain.hasSuffix(word) else { return false }
                guard let before = plain.dropLast(word.count).trimmingCharacters(in: Self.wrapping).last else { return true }
                // "Page, Private Browsing" and "Page — Private Browsing", but not a page that is about it.
                return ",،、，—–-".contains(before) || word.hasPrefix("con ")
            }
        case .chrome, .chromium, .edge, .brave, .arc, .vivaldi, .opera:
            guard let last = title.last, ")）]".contains(last), let start = title.lastIndex(where: { "(（[".contains($0) }) else { return false }
            let word = title[start...].trimmingCharacters(in: Self.wrapping)
            return Self.chromiumWords.contains(word) || word.hasPrefix("private")
        }
    }

    private static func words(_ lines: [String]) -> Set<String> { Set(lines.flatMap { $0.split(separator: "|").map(String.init) }) }

    /// "%@, Private Browsing" in Safari on macOS 26.6.2, every language it has.
    private static let safariWords = words([
        "التصفح الخاص|navegació privada|anonymní procházení|privat browser|privates surfen|ιδιωτική περιήγηση|private browsing|con navegación privada",
        "navegación privada|yksityinen selaus|navigation privée|בגלישה פרטית|गोपनीय ब्राउज़िंग|privatno pretraživanje|privát böngészés|penelusuran pribadi",
        "navigazione privata|プライベートブラウズ|개인정보 보호 브라우징|pelayaran peribadi|privémodus|privat nettlesing|przeglądanie prywatne|navegação privada|navigare privată",
        "частный доступ|anonymné prezeranie|zasebno brskanje|privat surfning|özel dolaşma|приватний перегляд|duyệt riêng tư|无痕浏览|私密瀏覽",
    ])
    /// `browser-main-private-suffix-for-content` in 29 languages of mozilla-l10n/firefox-l10n, 2026-12-25.
    private static let firefoxWords = words([
        "private browsing|privater modus|navigation privée|navegación privada|navigazione anonima|プライベートブラウジング|privénavigatie|tryb prywatny|navegação privativa",
        "navegação privada|приватный просмотр|privat surfning|隐私浏览|隱私瀏覽模式|사생활 보호 모드|gizli gezinti|anonymní prohlížení|privat browsing|privat nettlesing",
        "yksityinen selaus|приватний перегляд|גלישה פרטית|التصفح الخاص|privát böngészés|navigare privată|ιδιωτική περιήγηση|penjelajahan pribadi",
        "duyệt web riêng tư|การท่องเว็บแบบส่วนตัว",
    ])
    /// `IDS_ACCESSIBLE_INCOGNITO_WINDOW_TITLE_FORMAT` and the same for isolated windows, every language of Chromium, 2026-12-25. Then Edge.
    private static let chromiumWords = words([
        "aislada|aislado|anhysbys|anonimni način|anonimno|anonym|anonymní režim|aïllada|bez arhiviranja|e fshehtë|einangrað|eristetty|ezkutuko moduan|geïsoleer",
        "geïsoleerd|gizli mod|hali fiche|huliðsgluggi|huru|i izoluar|i-incognito|illado|in incognito|incognito|incògnit|incógnito|inkognito|inkognito režīms",
        "inkognitó mód|inkoqnito|inprivate|isolado|isolata|isolated|isolatuta|isoleeritud|isolerat|isoleret|isolert|isoliert|isolé|izolată|izolirani način",
        "izolirano|izoliuota|izolovano|izolované|izolováno|izolyatsiyalangan|izolált|izolēts|i̇zolə edilmiş|modo anônimo|modo isolado|navegação anónima",
        "navigation privée|okuhlukanisiwe|private|samaran|terasing|terisolasi|tryb przeglądania prywatnego|tách biệt|yalıtılmış|ynysig|ανώνυμη περιήγηση",
        "απομονωμένο|анонімний перегляд|без архивирања|жашыруун|изолиран режим|изолировано|изоловано|инкогнито|нууцлал|окчундатылган|оқшау|тусгаарласан",
        "ізаляваны рэжым|ізольовано|інкогніта|ինկոգնիտո|մեկուսացված|גלישה בסתר|מבודד|التصفح المتخفي|الگ تھلگ|مجزا|ناشناس|نافذة تصفّح معزول|پوشیدگی|अलिप्त",
        "आइसोलेटेड|गुप्त|আইচ’লেটেড|আইসোলেটেড|ইনক’গনিট’|ছদ্মবেশী|ਆਇਸੋਲੇਟਿਡ|ਗੁਮਨਾਮ|આઇસોલેટેડ|છૂપી|ଆଇସୋଲେଟେଡ|ଇନ୍‌କଗ୍ନିଟୋ|ஐசோலேட்டட்|மறைநிலை|అజ్ఞాతంగా|ఐసోలేటెడ్",
        "ಅದೃಶ್ಯ|ಐಸೋಲೆಟೆಡ್|ആള്‍മാറാട്ടം|ഐസൊലേറ്റഡ്|හුදකලා කළ|แยก|โหมดไม่ระบุตัวตน|ບໍ່ເປີດເຜີຍຕົນຕົວ|ແຍກ|ရုပ်ဖျက်|သီးခြားခွဲထားသည်|იზოლირებული|ინკოგნიტო",
        "ማንነትን የማያሳውቅ|ተገልሏል|ដាច់ដោយឡែក|អនាមិក|ẩn danh|アイソレート|シークレット モード|已隔離|无痕|無痕模式|隔离|隔離|분리됨|시크릿 모드",
    ])
}
