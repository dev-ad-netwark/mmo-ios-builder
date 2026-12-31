import Foundation

enum SharedConfig {
    static let appGroupId = "group.com.mymobileonline.agent"
    static let broadcastBundleId = "com.mymobileonline.agent.broadcast"

    private static var store: UserDefaults {
        UserDefaults(suiteName: appGroupId) ?? .standard
    }

    private enum Keys {
        static let serverUrl = "mmo_server_url"
        static let deviceId = "mmo_device_id"
        static let deviceToken = "mmo_device_token"
        static let deviceName = "mmo_device_name"
        static let streamFps = "mmo_stream_fps"
        static let streamQuality = "mmo_stream_quality"
        static let streamWidth = "mmo_stream_width"
        static let skipAutoPairOnce = "mmo_skip_auto_pair_once"
    }

    static var serverUrl: String {
        get { store.string(forKey: Keys.serverUrl) ?? BuildConfig.defaultServerUrl }
        set { store.set(normalizeServerUrl(newValue), forKey: Keys.serverUrl) }
    }

    static var deviceId: String {
        get { store.string(forKey: Keys.deviceId) ?? "" }
        set { store.set(newValue, forKey: Keys.deviceId) }
    }

    static var deviceToken: String {
        get { store.string(forKey: Keys.deviceToken) ?? "" }
        set { store.set(newValue, forKey: Keys.deviceToken) }
    }

    static var deviceName: String {
        get { store.string(forKey: Keys.deviceName) ?? "" }
        set { store.set(newValue, forKey: Keys.deviceName) }
    }

    static var streamFps: Int {
        get {
            let v = store.integer(forKey: Keys.streamFps)
            return v == 0 ? 6 : min(max(v, 2), 12)
        }
        set { store.set(min(max(newValue, 2), 12), forKey: Keys.streamFps) }
    }

    static var streamQuality: Int {
        get {
            let v = store.integer(forKey: Keys.streamQuality)
            return v == 0 ? 55 : min(max(v, 25), 85)
        }
        set { store.set(min(max(newValue, 25), 85), forKey: Keys.streamQuality) }
    }

    static var streamWidth: Int {
        get {
            let v = store.integer(forKey: Keys.streamWidth)
            return v == 0 ? 480 : min(max(v, 320), 720)
        }
        set { store.set(min(max(newValue, 320), 720), forKey: Keys.streamWidth) }
    }

    static var skipAutoPairOnce: Bool {
        get { store.bool(forKey: Keys.skipAutoPairOnce) }
        set { store.set(newValue, forKey: Keys.skipAutoPairOnce) }
    }

    static var isPaired: Bool {
        !deviceToken.isEmpty && !serverUrl.isEmpty
    }

    static func clearPairing() {
        store.removeObject(forKey: Keys.deviceId)
        store.removeObject(forKey: Keys.deviceToken)
    }

    static func normalizeServerUrl(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        if !s.isEmpty && !s.hasPrefix("http://") && !s.hasPrefix("https://") {
            s = "http://\(s)"
        }
        return s
    }

    static func wsUrl(serverUrl: String, token: String) -> URL? {
        let base = normalizeServerUrl(serverUrl)
        let wsBase: String
        if base.hasPrefix("https://") {
            wsBase = "wss://" + base.dropFirst("https://".count)
        } else if base.hasPrefix("http://") {
            wsBase = "ws://" + base.dropFirst("http://".count)
        } else {
            wsBase = "ws://" + base
        }
        var comps = URLComponents(string: "\(wsBase)/ws/agent")
        comps?.queryItems = [URLQueryItem(name: "token", value: token)]
        return comps?.url
    }
}
