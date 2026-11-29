import Foundation

/// Plain words about Buddy's API key, shared by onboarding, the Buddy tab and Settings.
enum BuddyCopy {
    static let keyExplainer = "Buddy needs an API key, a code from Anthropic that links Buddy to your own account. Anthropic bills that account for what you use, usually a few cents a question."
    /// Opened only when you click Get a Key.
    static let keysURL = URL(string: "https://console.anthropic.com/settings/keys")!
}
