import Foundation

/// What a control on a web page is, from the page's own code, when it has no name and no help: `<button class="btn icon-trash">`, a link
/// to /notifications, a picture called cart.svg.
///
/// Only words of a fixed list get through, so a page cannot tell the model anything this way but what a button is for.
public enum WebHint {
    /// `names` are classes and an ID, `addresses` where a link leads and where a picture comes from. Nil when nothing is known.
    public static func words(names: [String], addresses: [URL] = []) -> String? {
        var found: [String] = []
        // The address first: a class often names the family of a button, an address the one thing behind it.
        for url in addresses where url.scheme?.hasPrefix("http") ?? false || url.isFileURL {
            found += known(in: url.deletingPathExtension().lastPathComponent)
        }
        found += names.prefix(40).flatMap(known)
        var seen: Set<String> = []
        let unique = found.filter { seen.insert($0).inserted }
        return unique.isEmpty ? nil : unique.prefix(3).joined(separator: " ")
    }

    /// "btn-iconTrash_x3f" → "trash"
    static func known(in name: String) -> [String] {
        guard name.count <= 80 else { return [] }
        var words: [String] = [], word = "", last: Character = " "
        for c in name {
            if !c.isASCII || !c.isLetter { words.append(word); word = "" } else {
                if c.isUppercase, last.isLowercase { words.append(word); word = "" }
                word.append(c)
            }
            last = c
        }
        let all = (words + [word]).map { $0.lowercased() }, isSign = all.contains(where: marks.contains)
        return all.filter { signs.contains($0) && (isSign || !layout.contains($0)) }
    }

    /// Names of the usual sets of icons: "fa-list" is a sign, "list" is how the page is laid out.
    private static let marks: Set<String> = ["icon", "ico", "icons", "fa", "bi", "mdi", "svg", "glyph", "glyphicon", "btn", "button", "symbol", "lucide", "octicon", "feather", "codicon", "tabler", "ti", "ri", "ph"]
    private static let layout: Set<String> = ["back", "color", "colour", "column", "down", "dropdown", "font", "grid", "group", "heading", "hide", "label", "left", "light", "line", "link", "list", "menu", "move", "music", "order", "orders",
                                              "outline", "right", "rotate", "screen", "select", "start", "tab", "table", "text", "time", "up", "view", "visible"]

    private static let signs: Set<String> = Set("""
        add alarm align archive arrow attach attachment back backward bag ban basket bell bold bolt bookmark brush bug calendar call camera cancel cart cast chart chat check
        chevron clear clip clipboard clock close cloud code cog collapse color colour column comment compose contact contacts copy crop cursor cut dashboard date delete dislike
        dismiss document dollar down download draft drag draw dropdown duplicate edit eject email emoji envelope eraser exit expand export eye favorite favourite fax feed file
        film filter find flag folder font forward fullscreen gear gif gift globe grid group hamburger heading headphones heart help hide highlight history home image import inbox
        info information insert invite italic kebab key keyboard label language left light like line link list location lock login logout magnifier mail map mark maximize menu
        message mic microphone minimize minus mobile money moon more move music mute new next note notification notifications open order orders outbox palette paperclip paste
        pause pen pencil person phone photo picture pin play plus poll power prev preview previous print printer profile question quote reaction read redo refresh reload remove
        rename reply report repost reset restore resume retweet right rotate ruler save schedule screen search security select send sent settings share shield shuffle sidebar
        signin signout signup skip smiley snooze sort sound spam speaker star start stop strikethrough sun swap switch sync tab table tag text theme thumb thumbs tick time
        timer toggle tool tools translate trash tweet underline undo unlock unmute up upload user users video view volume wallet warning wifi world write zoom
        """.split(whereSeparator: \.isWhitespace).map(String.init))
}
