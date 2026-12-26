import Foundation

/// Who runs the phone.
enum Brain: String, CaseIterable, Sendable {
    /// Skydive is one OpenAI model that listens, watches and acts. `mix` is a
    /// speech service and a vision model of the owner's choice, both paid from
    /// their OpenRouter account. `custom` is any OpenAI-compatible server with
    /// the owner's own key (BYOK); speech stays on this iPhone.
    case skydive, mix, custom
    private static let slot = "brain"
    static var chosen: Self {
        get { UserDefaults.standard.string(forKey: slot).flatMap(Self.init) ?? .skydive }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: slot) }
    }
    /// The OpenRouter "Your own mix" path.
    var routed: Bool { self == .mix }
    /// An owner-supplied OpenAI-compatible endpoint and key.
    var ownAPI: Bool { self == .custom }
    /// What the app calls it in a sentence or on a button.
    var name: String { self == .skydive ? "Skydive" : "Mobile Dive" }
    /// What its account is called on screen.
    var account: String {
        switch self {
        case .skydive: "ChatGPT"
        case .mix: "OpenRouter"
        case .custom: "Your API"
        }
    }
}
