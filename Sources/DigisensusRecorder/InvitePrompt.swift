import Foundation

enum InvitePrompt {
    static let shownKey = "invitePromptShown"

    static func isDue(signedIn: Bool, invitesAreOpen: Bool = true, in defaults: UserDefaults = .standard) -> Bool {
        signedIn && invitesAreOpen && !defaults.bool(forKey: shownKey)
    }

    static func markShown(in defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: shownKey)
    }
}
