import Foundation
import UIKit
import Network
import AVFoundation
import DeviceCheck
import Darwin

enum TelemetryCollector {

    static let supportedUrlSchemes: [(name: String, packageName: String, scheme: String)] = [
        ("Instagram", "com.instagram.android", "instagram://"),
        ("Facebook", "com.facebook.katana", "fb://"),
        ("Messenger", "com.facebook.orca", "fb-messenger://"),
        ("WhatsApp", "com.whatsapp", "whatsapp://"),
        ("WA Business", "com.whatsapp.w4b", "whatsapp-business://"),
        ("Chrome", "com.android.chrome", "googlechrome://"),
        ("Telegram", "org.telegram.messenger", "tg://"),
        ("X", "com.twitter.android", "twitter://"),
        ("YouTube", "com.google.android.youtube", "youtube://")
    ]

    static func modelIdentifier() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let mirror = Mirror(reflecting: systemInfo.machine)
        return mirror.children.reduce(into: "") { id, element in
            guard let value = element.value as? Int8, value != 0 else { return }
            id.append(String(UnicodeScalar(UInt8(value))))
        }
    }

    static func hardwareKey() -> String {
        let vendor = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
        return "ios-\(modelIdentifier())-\(vendor)"
    }

    static func collect(
        networkTransport: String,
        isConnected: Bool,
        isExpensive: Bool,
        lastPingMs: Int?
    ) -> [String: Any] {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let device = UIDevice.current
        let modelId = modelIdentifier()
        let process = ProcessInfo.processInfo

        let batteryPct: Int? = device.batteryLevel >= 0 ? Int((device.batteryLevel * 100).rounded()) : nil
        let isCharging = device.batteryState == .charging || device.batteryState == .full
        let batteryStatus: String
        switch device.batteryState {
        case .charging: batteryStatus = "Charging"
        case .full: batteryStatus = "Full"
        case .unplugged: batteryStatus = "Discharging"
        default: batteryStatus = "Unknown"
        }

        var batteryDict: [String: Any] = [
            "isCharging": isCharging,
            "status": batteryStatus
        ]
        if let pct = batteryPct { batteryDict["levelPct"] = pct }

        let totalRamMb = Int(process.physicalMemory / (1024 * 1024))
        let usedRamMb = currentAppOrEstimatedUsedRamMb()

        let storage = collectStorage()
        let screenBounds = UIScreen.main.nativeBounds
        let screenScale = Int(UIScreen.main.nativeScale)
        let localIp = findLocalIpv4()
        let tz = TimeZone.current
        let offsetHours = Double(tz.secondsFromGMT()) / 3600.0
        let offsetLabel = offsetHours >= 0 ? "UTC+\(offsetHours)" : "UTC\(offsetHours)"
        let thermal = thermalLabel(process.thermalState)
        let volumePct = Int((AVAudioSession.sharedInstance().outputVolume * 100).rounded())
        let isVpn = detectVpnInterface()

        var netDict: [String: Any] = [
            "isConnected": isConnected,
            "isValidated": isConnected,
            "transport": networkTransport,
            "isMetered": isExpensive,
            "isVpnActive": isVpn
        ]
        if let ip = localIp { netDict["localIp"] = ip }
        if let ping = lastPingMs { netDict["serverRttMs"] = ping }

        let socialApps = collectSocialAppsStatus()

        return [
            "timestamp": Int(Date().timeIntervalSince1970 * 1000),
            "uptimeSec": Int(process.systemUptime),
            "device": [
                "model": modelId,
                "brand": "Apple",
                "manufacturer": "Apple",
                "device": modelId,
                "hardware": "arm64",
                "primaryAbi": "arm64",
                "osVersion": "iOS \(device.systemVersion)",
                "appVersion": BuildConfig.appVersion
            ],
            "battery": batteryDict,
            "network": netDict,
            "memory": [
                "totalMb": totalRamMb,
                "usedMb": usedRamMb,
                "availableMb": max(0, totalRamMb - usedRamMb),
                "lowMemory": false
            ],
            "storage": storage,
            "screen": [
                "widthPx": Int(screenBounds.width),
                "heightPx": Int(screenBounds.height),
                "densityDpi": screenScale * 160
            ],
            "environment": [
                "timezoneId": tz.identifier,
                "timezoneOffset": offsetLabel,
                "locale": Locale.current.identifier,
                "autoTimeEnabled": true,
                "autoTimezoneEnabled": true,
                "isScreenOn": true,
                "isScreenLocked": false,
                "isPowerSaveMode": process.isLowPowerModeEnabled,
                "isDozeMode": false,
                "thermalStatus": thermal,
                "mediaVolumePct": volumePct
            ],
            "socialApps": socialApps,
            "remoteControl": [
                "accessibilityEnabled": false,
                "overlayEnabled": false
            ],
            "integrityDiagnostics": collectLocalDiagnostics()
        ]
    }

    static func collectLocalDiagnostics() -> [String: Any] {
        #if targetEnvironment(simulator)
        let isSim = true
        #else
        let isSim = false
        #endif

        #if DEBUG
        let isDebug = true
        #else
        let isDebug = false
        #endif

        let jbPaths = [
            "/Applications/Cydia.app",
            "/Library/MobileSubstrate/MobileSubstrate.dylib",
            "/bin/bash",
            "/usr/sbin/sshd",
            "/etc/apt",
            "/var/jb"
        ]
        let hasJbHint = !isSim && jbPaths.contains { FileManager.default.fileExists(atPath: $0) }
        let appAttestSupported: Bool
        if #available(iOS 14.0, *) {
            appAttestSupported = DCAppAttestService.shared.isSupported
        } else {
            appAttestSupported = false
        }

        return [
            "appAttestSupported": appAttestSupported,
            "isSimulator": isSim,
            "isDebugBuild": isDebug,
            "hasJailbreakHint": hasJbHint,
            "modelIdentifier": modelIdentifier(),
            "thermalState": thermalLabel(ProcessInfo.processInfo.thermalState)
        ]
    }

    static func collectSocialAppsStatus() -> [[String: Any]] {
        supportedUrlSchemes.map { item in
            let installed: Bool
            if let url = URL(string: item.scheme) {
                installed = UIApplication.shared.canOpenURL(url)
            } else {
                installed = false
            }
            return [
                "label": item.name,
                "packageName": item.packageName,
                "installed": installed,
                "versionName": installed ? "iOS App" : NSNull()
            ]
        }
    }

    static func collectAppsForDashboard() -> [[String: Any]] {
        supportedUrlSchemes.compactMap { item in
            guard let url = URL(string: item.scheme),
                  UIApplication.shared.canOpenURL(url) else {
                return nil
            }
            return [
                "name": item.name,
                "packageName": item.packageName,
                "versionName": "URL Scheme",
                "isSystemApp": false
            ]
        }
    }

    static func schemeUrl(for packageName: String) -> URL? {
        guard let item = supportedUrlSchemes.first(where: { $0.packageName == packageName }) else {
            return nil
        }
        return URL(string: item.scheme)
    }

    private static func thermalLabel(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return "NONE"
        case .fair: return "LIGHT"
        case .serious: return "MODERATE"
        case .critical: return "CRITICAL"
        @unknown default: return "UNKNOWN"
        }
    }

    private static func collectStorage() -> [String: Any] {
        let gb = 1024.0 * 1024.0 * 1024.0
        guard let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
              let total = attrs[.systemSize] as? NSNumber,
              let free = attrs[.systemFreeSize] as? NSNumber else {
            return [:]
        }
        let totalGb = (total.doubleValue / gb * 10).rounded() / 10
        let freeGb = (free.doubleValue / gb * 10).rounded() / 10
        let usedGb = max(0, ((totalGb - freeGb) * 10).rounded() / 10)
        return [
            "totalGb": totalGb,
            "usedGb": usedGb,
            "freeGb": freeGb
        ]
    }

    private static func currentAppOrEstimatedUsedRamMb() -> Int {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        let kerr: kern_return_t = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: 1) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        if kerr == KERN_SUCCESS {
            return Int(info.resident_size / (1024 * 1024))
        }
        return 0
    }

    private static func findLocalIpv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var candidate: String?
        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let interface = ptr.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family
            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" || name == "pdp_ip0" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(
                        interface.ifa_addr,
                        socklen_t(interface.ifa_addr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        0,
                        NI_NUMERICHOST
                    )
                    let ip = String(cString: hostname)
                    if !ip.isEmpty && !ip.hasPrefix("169.254.") {
                        if name == "en0" { return ip }
                        candidate = ip
                    }
                }
            }
        }
        return candidate
    }

    private static func detectVpnInterface() -> Bool {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return false }
        defer { freeifaddrs(ifaddr) }

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let name = String(cString: ptr.pointee.ifa_name)
            if name.hasPrefix("utun") || name.hasPrefix("ipsec") || name.hasPrefix("ppp") {
                return true
            }
        }
        return false
    }
}
