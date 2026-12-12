import Foundation

/// Public URLs shown inside the app. The privacy policy link must stay reachable from the app
/// (App Review Guideline 5.1.1(i)) and match the URL entered in App Store Connect.
enum AppLinks {
    static let privacyPolicy = URL(string: "https://github.com/matriiix67/ohmytodo/blob/main/PRIVACY.md")!
    static let support = URL(string: "https://github.com/matriiix67/ohmytodo/issues")!

    /// "1.1.0 (4)" style version string read from the bundle.
    static var versionDescription: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }
}
