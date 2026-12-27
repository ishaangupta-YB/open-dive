/// What is good to know about an app before the first step in it: which keys do in one step what takes ten clicks. Written by hand,
/// short, and only what holds in every version we know. A model reads the one for the app in front, once in a task.
///
/// Not in use: `SessionParts.guide` is nil until whole tasks with them have been compared with whole tasks without (P3B-F). Each line
/// also has to be tried on a Mac first; `tried` says which ones were.
public enum AppGuides {
    public static func text(for bundleID: String) -> String? { all[bundleID].map { "Good to know in this app: \($0)" } }

    /// Bundle IDs whose every line somebody has tried, with the version of macOS.
    static let tried: [String: String] = [:]

    private static let browser = "cmd+l goes to the address field, cmd+t opens a tab, cmd+f finds text on the page, cmd+[ goes back. open_url is faster than typing an address. The list has only what is visible: scroll for the rest of a page. A form is filled with set_value, field by field, all in one reply."

    static let all: [String: String] = [
        "com.apple.calculator": "Type the whole sum in one go, for example 249*18%= . It takes digits and + - * / % ( ) and = . Escape clears. Clicking the keys one by one is slow.",
        "com.apple.finder": "cmd+shift+n makes a folder, whose name can be typed at once and ends with Return. cmd+shift+g goes to a folder by its path. Return renames what is selected, cmd+down opens it. To move files: select them, cmd+c, go to the other folder, cmd+option+v. cmd+1, cmd+2 and cmd+3 change between icons, list and columns.",
        "com.apple.Safari": browser,
        "com.google.Chrome": browser,
        "com.apple.TextEdit": "cmd+n makes a new document. A text can be typed in one go, with its line breaks. cmd+shift+t changes between plain and formatted text. cmd+s asks for a name the first time.",
        "com.apple.Notes": "cmd+n makes a new note. Its first line is its title. Type the whole text in one go, with its line breaks. A note is saved by itself.",
        "com.apple.reminders": "cmd+n begins a new reminder in the list that is chosen. Type it and press Return: the next one begins on the line below. Escape ends that.",
        "com.apple.iCal": "cmd+n opens a small field for a new event that reads plain English: 'Lunch with Ann tomorrow 12:00 to 13:00', then Return. cmd+1 to cmd+4 change between day, week, month and year. cmd+t goes to today.",
        "com.apple.mail": "cmd+n begins a message, cmd+r answers the chosen one, cmd+shift+r answers everybody. Tab goes from the recipients to the subject and to the text. The user is asked before anything is sent.",
        "com.apple.systempreferences": "Type into the search field above the list at the left to get to a setting, then choose it below the field. Most settings count at once, without a button to save.",
        "com.microsoft.VSCode": "cmd+p opens a file by its name, cmd+shift+p finds any command by its name, ctrl+g goes to a line, cmd+shift+f searches all files, cmd+s saves.",
        "org.libreoffice.script": "Click a cell once and type: that replaces it, and Return goes one down, Tab one to the right. Typing with tabs and line breaks fills a whole table in one go. cmd+down goes to the last row that is filled.",
    ]
}
