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

        // Live ReplayKit broadcast telemetry shared back to main app
        static let isBroadcasting = "mmo_is_broadcasting"
        static let liveFps = "mmo_live_fps"
        static let liveKbps = "mmo_live_kbps"
        static let liveWidth = "mmo_live_width"
        static let liveHeight = "mmo_live_height"
        static let lastFrameAt = "mmo_last_frame_at"
    }

    static var serverUrl: String {
        get {
            let stored = store.string(forKey: Keys.serverUrl) ?? ""
            if stored.isEmpty || stored.contains("192.168.1.33") {
                return BuildConfig.defaultServerUrl
            }
            return stored
        }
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
            return v == 0 ? 8 : min(max(v, 2), 15)
        }
        set { store.set(min(max(newValue, 2), 15), forKey: Keys.streamFps) }
    }

    static var streamQuality: Int {
        get {
            let v = store.integer(forKey: Keys.streamQuality)
            return v == 0 ? 60 : min(max(v, 25), 90)
        }
        set { store.set(min(max(newValue, 25), 90), forKey: Keys.streamQuality) }
    }

    static var streamWidth: Int {
        get {
            let v = store.integer(forKey: Keys.streamWidth)
            return v == 0 ? 540 : min(max(v, 360), 720)
        }
        set { store.set(min(max(newValue, 360), 720), forKey: Keys.streamWidth) }
    }

    static var skipAutoPairOnce: Bool {
        get { store.bool(forKey: Keys.skipAutoPairOnce) }
        set { store.set(newValue, forKey: Keys.skipAutoPairOnce) }
    }

    // Live Broadcast stats
    static var isBroadcasting: Bool {
        get {
            guard store.bool(forKey: Keys.isBroadcasting) else { return false }
            let last = store.double(forKey: Keys.lastFrameAt)
            return last == 0 || (Date().timeIntervalSince1970 - last) < 10.0
        }
        set { store.set(newValue, forKey: Keys.isBroadcasting) }
    }

    static var liveFps: Int {
        get { store.integer(forKey: Keys.liveFps) }
        set { store.set(newValue, forKey: Keys.liveFps) }
    }

    static var liveKbps: Int {
        get { store.integer(forKey: Keys.liveKbps) }
        set { store.set(newValue, forKey: Keys.liveKbps) }
    }

    static var liveWidth: Int {
        get { store.integer(forKey: Keys.liveWidth) }
        set { store.set(newValue, forKey: Keys.liveWidth) }
    }

    static var liveHeight: Int {
        get { store.integer(forKey: Keys.liveHeight) }
        set { store.set(newValue, forKey: Keys.liveHeight) }
    }

    static var lastFrameAt: TimeInterval {
        get { store.double(forKey: Keys.lastFrameAt) }
        set { store.set(newValue, forKey: Keys.lastFrameAt) }
    }

    static func clearBroadcastStats() {
        store.set(false, forKey: Keys.isBroadcasting)
        store.set(0, forKey: Keys.liveFps)
        store.set(0, forKey: Keys.liveKbps)
        store.set(0, forKey: Keys.lastFrameAt)
    }

    static var isPaired: Bool {
        !deviceToken.isEmpty && !serverUrl.isEmpty
    }

    static func clearPairing() {
        store.removeObject(forKey: Keys.deviceId)
        store.removeObject(forKey: Keys.deviceToken)
        clearBroadcastStats()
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
