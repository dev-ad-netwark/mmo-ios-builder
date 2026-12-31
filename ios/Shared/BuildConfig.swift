import Foundation

// Default placeholder — overwritten during CI build from GitHub Secrets (AUTO_PAIR_KEY, DEFAULT_SERVER_URL)
enum BuildConfig {
    static let defaultServerUrl = "http://13.140.200.211:3001"
    static let autoPairKey = ""
    static let appVersion = "1.0.0"
}
