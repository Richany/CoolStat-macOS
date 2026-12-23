import Foundation

/// The personal bundle ships without the upstream widget, public updater or global integrations.
enum MonitorBuild {
    static let isLocal = Bundle.main.object(forInfoDictionaryKey: "CoolStatLocalBuild") as? Bool == true
        || Bundle.main.object(forInfoDictionaryKey: "RicLocalBuild") as? Bool == true
    static let hasUpdateFeed = (Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String)?.isEmpty == false
    static let displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "CoolStat"

    static func branded(_ text: String, local: Bool = isLocal) -> String {
        local ? text.replacingOccurrences(of: "FanBar", with: displayName) : text
    }
}
