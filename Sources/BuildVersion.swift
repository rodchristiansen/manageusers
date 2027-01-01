import Foundation

/// The version this command reports: the release version of the build it is
/// part of. The command is the executable of Managed Users Cleanup.app, so the
/// app's Info.plist is the one place the release version is written.
public enum BuildVersion {
    /// Shown when the command is not running from a stamped app bundle, for
    /// example a `swift build` during development.
    public static let unstamped = "development"

    public static var current: String {
        string(from: Bundle.main.infoDictionary)
    }

    /// Joins the two parts the release version is stored as, `2026.10.06` and
    /// `1342`, back into `2026.10.06.1342`.
    public static func string(from info: [String: Any]?) -> String {
        guard let short = part(info?["CFBundleShortVersionString"]) else { return unstamped }
        guard let build = part(info?["CFBundleVersion"]) else { return short }
        return "\(short).\(build)"
    }

    private static func part(_ value: Any?) -> String? {
        guard let text = value as? String else { return nil }
        let allowed = CharacterSet(charactersIn: "0123456789.")
        guard !text.isEmpty, text.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return text
    }
}
