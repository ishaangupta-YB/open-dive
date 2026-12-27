import Foundation

/// Where an action happens: apps by bundle ID, web pages by address. Neither can be changed by what a
/// page shows. Apple's IDs were read from macOS 26 and the others from Homebrew's cask definitions.
public enum Places {
    /// Reading or using these is for the person alone.
    public static let secretStores: Set<String> = [
        "com.apple.passwords", "com.apple.keychainaccess", "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
        "com.lastpass.lastpass", "com.lastpass.lastpassmacdesktop", "org.keepassxc.keepassxc", "com.hicknhacksoftware.macpass", "in.sinew.enpass-desktop",
        "me.proton.pass.electron", "com.nordsec.nordpass", "com.keepersecurity.passwordmanager", "io.ente.auth.mac", "com.yubico.yubioath",
        "com.maxgoedjen.secretive.host", "org.gpgtools.gpgkeychain",
    ]
    /// Passwords, permission prompts and security settings.
    public static let systemPrompts: Set<String> = [
        "com.apple.systempreferences", "com.apple.securityagent", "com.apple.localauthentication.uiagent", "com.apple.localauthenticationremoteservice",
        "com.apple.usernotificationcenter", "com.apple.accessibility.universalaccessauthwarn", "com.apple.loginwindow", "com.apple.netauthagent",
        "com.apple.mcx.profilehelper", "com.apple.mdmmigrationtrampoline", "com.apple.escrowsecurityalert", "com.apple.security.keychain-circle-notification",
        "com.apple.directoryutility", "com.apple.kerberosagent", "com.apple.passkit.paymentauthorizationuiextension", "com.apple.passkituixpcservice",
    ]
    public static func isProtected(_ bundleID: String) -> Bool {
        let id = bundleID.lowercased()
        return secretStores.contains(id) || systemPrompts.contains(id)
    }

    // MARK: Apps

    enum Kind: Hashable, Sendable {
        case secrets, systemPrompt
        /// Anything typed or pressed here can run code: terminals, script and automation editors, launchers.
        case shell
        /// Code editors contain terminals that accessibility often cannot tell from the text.
        case editor
        /// Screens of other computers. Accessibility sees nothing inside.
        case remote
        case installer, appStore, finder, disks, browser
        /// Return sends.
        case chat
        /// Return makes a new line; replying only opens a draft.
        case mail
        case money
        /// Amounts here are content, not prices.
        case documents
        /// Return works out the result, whatever has the focus, and "Delete" takes back a digit.
        case calculator
    }

    static func kinds(ofApp bundleID: String) -> Set<Kind> {
        let id = bundleID.lowercased()
        var out = byID[id] ?? []
        for (prefix, kind) in prefixes where id.hasPrefix(prefix) { out.insert(kind) }
        return out
    }

    private static let byID: [String: Set<Kind>] = {
        let lists: [(Kind, Set<String>)] = [
            (.secrets, secretStores), (.systemPrompt, systemPrompts),
            (.shell, [
                "com.apple.terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm",
                "co.zeit.hyper", "org.tabby", "com.raphaelamorim.rio", "com.termius-dmg.mac", "com.cmuxterm.app", "dev.commandline.waveterm",
                "com.apple.scripteditor2", "com.apple.automator", "com.apple.shortcuts", "com.apple.scriptmonitor",
                "com.apple.spotlight", "com.apple.siri", "com.raycast.macos", "com.runningwithcrayons.alfred", "at.obdev.launchbar", "com.blacktree.quicksilver",
                "org.hammerspoon.hammerspoon", "com.stairways.keyboardmaestro.editor", "com.hegenberg.bettertouchtool",
            ]),
            (.editor, [
                "com.apple.dt.xcode", "dev.zed.zed", "com.panic.nova", "com.barebones.bbedit", "com.macromates.textmate", "com.google.antigravity",
                "com.google.android.studio", "com.rstudio.desktop", "co.posit.positron", "com.openai.codex", "org.gnu.emacs", "org.vim.macvim", "com.neovide.neovide", "org.python.idle", "org.jupyter.jupyterlab-desktop", "com.exafunction.windsurf",
            ]),
            (.remote, [
                "com.apple.screensharing", "com.apple.screencontinuity", "com.apple.remotedesktop", "com.microsoft.rdc.macos", "com.vmware.fusion", "com.utmapp.utm",
                "com.philandro.anydesk", "com.carriez.rustdesk", "com.realvnc.vncviewer", "com.tigervnc.tigervnc", "tv.parsec.www", "com.moonlight-stream.moonlight",
                "com.nomachine.nxdock", "com.splashtop.stb.macosx", "com.lemonmojo.royaltsx.app",
            ]),
            (.installer, ["com.apple.installer", "com.apple.coreservices.uiagent", "com.apple.migrateassistant"]),
            (.appStore, ["com.apple.appstore"]), (.finder, ["com.apple.finder"]), (.disks, ["com.apple.diskutility"]),
            (.browser, [
                "com.apple.safari", "com.apple.safaritechnologypreview", "org.chromium.chromium", "company.thebrowser.browser", "com.kagi.kagimacos",
                "org.torproject.torbrowser", "app.zen-browser.zen", "com.duckduckgo.macos.browser", "ai.perplexity.comet", "company.thebrowser.dia",
            ]),
            (.chat, [
                "com.apple.mobilesms", "com.apple.facetime", "com.tinyspeck.slackmacgap", "com.hnc.discord", "net.whatsapp.whatsapp", "ru.keepcoder.telegram",
                "com.tdesktop.telegram", "org.whispersystems.signal-desktop", "im.riot.app", "mattermost.desktop", "chat.rocket", "org.zulip.zulip-electron",
                "com.viber.osx", "com.tencent.xinwechat", "com.tencent.qq", "us.zoom.xos", "cisco-systems.spark", "com.skype.skype", "com.automattic.beeper.desktop",
                "com.alibaba.dingtalkmac", "com.electron.lark", "com.larksuite.larkapp", "com.wearezeta.zclient.mac", "com.loki-project.messenger-desktop",
                "jp.naver.line.mac", "com.kakao.kakaotalkmac", "com.facebook.archon",
            ]),
            (.mail, [
                "com.apple.mail", "com.microsoft.outlook", "org.mozilla.thunderbird", "com.mimestream.mimestream", "com.superhuman.electron", "com.superhuman.mail",
                "com.missiveapp.osx", "com.frontapp.front", "com.freron.mailmate", "com.postbox-inc.postbox", "com.readdle.smartemail-mac", "it.bloop.airmail2",
            ]),
            (.money, [
                "com.ledger.live", "io.trezor.trezorsuite", "org.org.pythonmac.unspecified.electrum", "org.bitcoinfoundation.bitcoin-qt", "com.sparrowwallet.sparrow",
                "com.tradingview.tradingviewapp.desktop", "com.binance.binancedesktop", "zksnacks.wasabiwallet", "org.monero-project.monero-wallet-gui",
            ]),
            (.documents, [
                "com.apple.iwork.numbers", "com.apple.iwork.pages", "com.apple.iwork.keynote", "com.microsoft.excel", "com.microsoft.word", "com.microsoft.powerpoint",
                "org.libreoffice.script", "org.openoffice.script", "com.apple.preview", "com.apple.textedit", "com.apple.notes", "com.apple.ical", "com.apple.reminders", "com.apple.calculator",
            ]),
        ]
        var map: [String: Set<Kind>] = ["com.apple.calculator": [.calculator]]
        for (kind, ids) in lists { for id in ids { map[id, default: []].insert(kind) } }
        return map
    }()

    private static let prefixes: [(String, Kind)] = [
        ("dev.warp.warp", .shell), ("com.agilebits.onepassword", .secrets), ("com.1password.", .secrets), ("com.apple.securityagent", .systemPrompt),
        ("com.microsoft.vscode", .editor), ("com.vscodium", .editor), ("com.todesktop.230313mzl4w4u92", .editor), ("com.jetbrains.", .editor), ("com.sublimetext.", .editor), ("com.trae.", .editor),
        ("com.parallels.desktop", .remote), ("org.virtualbox.app", .remote), ("com.teamviewer.", .remote), ("com.citrix.receiver", .remote), ("com.p5sys.jump", .remote),
        ("com.google.chrome", .browser), ("org.mozilla.firefox", .browser), ("org.mozilla.nightly", .browser), ("com.brave.browser", .browser),
        ("com.microsoft.edgemac", .browser), ("com.operasoftware.opera", .browser), ("com.vivaldi.vivaldi", .browser), ("com.microsoft.teams", .chat),
    ]

    /// Names `openApp` accepts that belong to a protected app.
    static func isSecretStore(named name: String) -> Bool {
        let id = name.lowercased().replacingOccurrences(of: ".app", with: "")
        return kinds(ofApp: name).contains(.secrets) || id.hasPrefix("1password") || ["passwords", "keychain access", "bitwarden", "lastpass", "keepassxc", "enpass", "nordpass",
                                                         "proton pass", "dashlane", "macpass", "strongbox", "secretive"].contains(id)
    }

    // MARK: Web pages

    enum Page: Hashable, Sendable {
        case secrets, shell, remote, chat, mail
        case checkout, bank, signing, permission, extensions, securitySettings
    }

    static func kinds(of page: WebAddress) -> Set<Page> {
        var out: Set<Page> = []
        let host = page.host, site = page.site
        if page.isBrowserInternal {
            let where_ = page.host + page.path
            if ["password", "login", "wallet"].contains(where: where_.contains) { out.insert(.secrets) }
            if ["extension", "addons"].contains(where: where_.contains) { out.insert(.extensions) }
            if ["flags", "config", "security", "privacy", "certificate"].contains(where: where_.contains) { out.insert(.securitySettings) }
            return out
        }
        for (kind, sites) in bySite where sites.contains(site) || sites.contains(host) { out.insert(kind) }
        for (kind, address, path) in byPath where host == address && page.path.hasPrefix(path) { out.insert(kind) }

        // "/en/checkout.php" and "#/place-order" alike.
        let parts = Set((page.path + "/" + page.fragment).lowercased().split(separator: "/").map { $0.prefix { $0 != "." && $0 != "?" }.filter { $0.isLetter || $0.isNumber } })
        let first = host.split(separator: ".").first.map(String.init) ?? ""
        let isReading = ["docs", "developer", "developers", "help", "support", "blog", "learn", "news"].contains(first) || ["wikipedia.org", "github.com", "gitlab.com", "stackoverflow.com"].contains(site)
        if !isReading, !parts.isDisjoint(with: checkoutParts) || hasCheckout(page) || ["checkout", "pay", "payment", "payments", "buy", "secure-checkout"].contains(first) { out.insert(.checkout) }
        if host.hasSuffix(".bank") || host.contains("banking") { out.insert(.bank) }
        // A notebook or terminal server on this machine or the local network.
        if page.isNumeric, !parts.isDisjoint(with: ["lab", "notebooks", "terminals", "tree"]) { out.insert(.shell) }
        let path = page.path.lowercased()
        if !parts.isDisjoint(with: ["oauth", "oauth2", "oauthconsent", "oauthchooseaccount", "authorize", "consent", "oauthconsentsummary"]) && !isReading
            || path.contains("login/oauth/authorize") { out.insert(.permission) }
        if ["api-keys", "api_keys", "apikeys", "settings/tokens", "personal-access-tokens", "access_tokens", "access-tokens", "security_credentials", "apis/credentials"].contains(where: path.contains) {
            out.insert(.permission)
        }
        return out
    }

    /// "/checkout-step-2" and "/en-checkout", but not "/how-to-use-checkout-in-git".
    private static func hasCheckout(_ page: WebAddress) -> Bool {
        (page.path + "/" + page.fragment).lowercased().split(separator: "/").contains { part in
            let words = part.split { !$0.isLetter && !$0.isNumber }
            return words.count <= 3 && words.contains { $0.hasPrefix("checkout") }
        }
    }

    private static let checkoutParts: Set<String> = [
        "checkout", "checkouts", "checkoutnow", "onepagecheckout", "pay", "payment", "payments", "placeorder", "orderpay", "confirmorder", "billing", "purchase", "buy", "kasse", "zahlung", "paiement", "pago", "pagamento",
        "cassa", "afrekenen", "betaling", "zamowienie", "platnosc", "oplata", "odeme",
    ]

    static let bankSites: Set<String> = [
        "paypal.com", "venmo.com", "wise.com", "revolut.com", "cash.app", "zellepay.com", "stripe.com", "klarna.com", "n26.com", "monzo.com",
        "chase.com", "bankofamerica.com", "wellsfargo.com", "citi.com", "capitalone.com", "americanexpress.com", "usbank.com", "hsbc.com", "barclays.co.uk", "lloydsbank.co.uk",
        "natwest.com", "santander.com", "santander.co.uk", "bbva.com", "caixabank.es", "bnpparibas.net", "credit-agricole.fr", "societegenerale.fr", "deutsche-bank.de", "commerzbank.de",
        "sparkasse.de", "ing.de", "ing.nl", "ing.com", "rabobank.nl", "abnamro.nl", "intesasanpaolo.com", "unicredit.it", "pkobp.pl", "mbank.pl",
        "sberbank.ru", "tbank.ru", "garantibbva.com.tr", "isbank.com.tr", "itau.com.br", "nubank.com.br", "bradesco.com.br", "hdfcbank.com", "icicibank.com", "onlinesbi.sbi",
        "robinhood.com", "fidelity.com", "schwab.com", "etrade.com", "vanguard.com", "interactivebrokers.com", "traderepublic.com", "etoro.com",
        "coinbase.com", "binance.com", "kraken.com", "crypto.com", "bybit.com", "okx.com", "blockchain.com", "metamask.io", "uniswap.org", "alipay.com",
    ]

    private static let bySite: [(Page, Set<String>)] = [
        (.secrets, ["passwords.google.com", "vault.bitwarden.com", "vault.bitwarden.eu", "1password.com", "1password.eu", "lastpass.com", "pass.proton.me", "app.dashlane.com", "account.microsoft.com"]),
        (.shell, ["shell.cloud.google.com", "ssh.cloud.google.com", "vscode.dev", "github.dev", "gitpod.io", "replit.com", "codesandbox.io", "stackblitz.com", "colab.research.google.com", "cloudshell.aws.amazon.com", "shell.azure.com"]),
        (.remote, ["remotedesktop.google.com", "app.kasmweb.com", "windows.cloud.microsoft", "windows365.microsoft.com"]),
        (.chat, ["web.whatsapp.com", "app.slack.com", "discord.com", "messenger.com", "web.telegram.org", "teams.microsoft.com", "teams.live.com", "chat.google.com", "app.element.io", "messages.google.com", "web.wechat.com"]),
        (.mail, ["mail.google.com", "outlook.live.com", "outlook.office.com", "outlook.office365.com", "outlook.cloud.microsoft", "mail.yahoo.com", "mail.proton.me", "app.fastmail.com", "mail.zoho.com"]),
        (.bank, bankSites),
        (.signing, ["docusign.com", "docusign.net", "hellosign.com", "echosign.com", "adobesign.com", "acrobat.adobe.com", "pandadoc.com", "signnow.com", "yousign.com", "yousign.app", "skribble.com", "signwell.com"]),
        (.extensions, ["chromewebstore.google.com", "addons.mozilla.org", "microsoftedge.microsoft.com", "addons.opera.com"]),
        (.permission, ["id.apple.com", "myaccount.google.com"]),
    ]

    private static let byPath: [(Page, String, String)] = [
        (.chat, "www.facebook.com", "/messages"), (.chat, "www.linkedin.com", "/messaging"), (.chat, "www.instagram.com", "/direct"), (.chat, "x.com", "/messages"),
        (.chat, "mail.google.com", "/chat"), (.checkout, "www.amazon.com", "/gp/buy"), (.securitySettings, "account.apple.com", "/account/manage"),
    ]
}
