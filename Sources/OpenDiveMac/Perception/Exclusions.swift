import Foundation

/// What must never be read or captured: secrets, and the prompts that protect them (S-27). Always applied,
/// on top of whatever the person excludes.
public enum Exclusions {
    /// Starts of bundle IDs, so that helpers, betas and extensions of the same product count too. IDs
    /// outside Apple's come from the apps' Homebrew entries.
    static let families = [
        // Passwords and keys
        "com.apple.passwords", "com.apple.keychainaccess", "com.1password.", "com.agilebits.", "com.bitwarden.", "com.dashlane.", "com.lastpass.",
        "org.keepassx", "com.hicknhacksoftware.macpass", "com.markmcguill.strongbox", "in.sinew.enpass", "com.keepersecurity.", "com.nordsec.nordpass",
        "me.proton.pass", "com.sibersystems.", "net.antelle.keeweb", "pw.buttercup.", "app.elpass.", "app.padloc", "io.ente.auth", "com.yubico.",
        // Wallets
        "com.ledger.", "io.trezor.", "io.atomicwallet", "org.org.pythonmac.unspecified.electrum", "org.bitcoin", "org.getmonero.", "org.monero-project.",
        // Authentication prompts
        "com.apple.securityagent", "com.apple.localauthentication", "com.apple.loginwindow", "com.apple.authenticationservices",
        "com.apple.accessibility.universalaccessauthwarn",
    ]

    public static func contains(_ bundleID: String) -> Bool {
        let id = bundleID.lowercased()
        return families.contains(where: id.hasPrefix)
    }
}
