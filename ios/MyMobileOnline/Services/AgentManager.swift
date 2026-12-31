import Foundation
import UIKit
import Network
import Combine

@MainActor
final class AgentManager: ObservableObject {

    @Published var isPaired: Bool = SharedConfig.isPaired
    @Published var serverUrl: String = SharedConfig.serverUrl.isEmpty ? BuildConfig.defaultServerUrl : SharedConfig.serverUrl
    @Published var deviceName: String = SharedConfig.deviceName.isEmpty ? UIDevice.current.name : SharedConfig.deviceName
    @Published var wsConnected: Bool = false
    @Published var pairingBusy: Bool = false
    @Published var pairingError: String = ""

    // Live ReplayKit status polled from App Group
    @Published var isBroadcasting: Bool = false
    @Published var liveFps: Int = 0
    @Published var liveKbps: Int = 0
    @Published var liveResolution: String = "—"

    // Live telemetry summary
    @Published var lastBatteryPct: Int?
    @Published var lastNetwork: String = "—"
    @Published var lastPingMs: Int?
    @Published var lastLocalIp: String = "—"
    @Published var lastThermal: String = "NONE"
    @Published var lastRamLabel: String = "—"
    @Published var lastIntegrityStatus: String = "Not checked"
    @Published var lastSyncTime: String = "Never"
    @Published var appsCount: Int = 0
    @Published var statusLog: String = "Connecting..."
    @Published var recentLogs: [String] = []

    @Published var streamFps: Int = SharedConfig.streamFps {
        didSet { SharedConfig.streamFps = streamFps }
    }
    @Published var streamWidth: Int = SharedConfig.streamWidth {
        didSet { SharedConfig.streamWidth = streamWidth }
    }
    @Published var streamQuality: Int = SharedConfig.streamQuality {
        didSet { SharedConfig.streamQuality = streamQuality }
    }

    private let pathMonitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "com.mymobileonline.netmonitor")
    private var networkTransport: String = "WIFI"
    private var isNetConnected: Bool = true
    private var isExpensive: Bool = false
    private var isConstrained: Bool = false
    private var pingMsInternal: Int?

    private var webSocket: URLSessionWebSocketTask?
    private var telemetryTimer: Timer?
    private var uiPollTimer: Timer?
    private var reconnectTask: Task<Void, Never>?
    private var autoPairLoopTask: Task<Void, Never>?
    private var activeObserver: NSObjectProtocol?

    init() {
        startNetworkMonitor()
        observeAppActive()
        startBroadcastPollTimer()
        if isPaired {
            startConnectedServices()
        } else {
            startAutoPairLoop()
        }
    }

    deinit {
        if let obs = activeObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        pathMonitor.cancel()
        telemetryTimer?.invalidate()
        uiPollTimer?.invalidate()
        autoPairLoopTask?.cancel()
    }

    private func log(_ msg: String) {
        statusLog = msg
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        let line = "[\(fmt.string(from: Date()))] \(msg)"
        recentLogs.insert(line, at: 0)
        if recentLogs.count > 6 {
            recentLogs.removeLast()
        }
    }

    private func observeAppActive() {
        activeObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                if self.isPaired {
                    if !self.wsConnected {
                        self.connectWebSocket()
                    }
                    await self.syncTelemetry()
                } else {
                    await self.autoPair()
                }
            }
        }
    }

    private func startBroadcastPollTimer() {
        uiPollTimer?.invalidate()
        uiPollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                self.isBroadcasting = SharedConfig.isBroadcasting
                self.liveFps = self.isBroadcasting ? SharedConfig.liveFps : 0
                self.liveKbps = self.isBroadcasting ? SharedConfig.liveKbps : 0
                let w = SharedConfig.liveWidth
                let h = SharedConfig.liveHeight
                self.liveResolution = (w > 0 && h > 0) ? "\(w)×\(h)" : "—"
            }
        }
    }

    private func startNetworkMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            let expensive = path.isExpensive
            let constrained = path.isConstrained
            let transport: String
            if !connected {
                transport = "OFFLINE"
            } else if path.usesInterfaceType(.wifi) {
                transport = "WIFI"
            } else if path.usesInterfaceType(.cellular) {
                transport = "CELLULAR"
            } else if path.usesInterfaceType(.wiredEthernet) {
                transport = "ETHERNET"
            } else {
                transport = "OTHER"
            }
            Task { @MainActor in
                guard let self = self else { return }
                let changed = self.networkTransport != transport || self.isNetConnected != connected
                self.isNetConnected = connected
                self.isExpensive = expensive
                self.isConstrained = constrained
                self.networkTransport = transport
                self.lastNetwork = transport
                if changed && connected {
                    self.log("Network → \(transport)")
                    if self.isPaired {
                        if !self.wsConnected {
                            self.connectWebSocket()
                        }
                        await self.syncTelemetry()
                    } else {
                        await self.autoPair()
                    }
                }
            }
        }
        pathMonitor.start(queue: monitorQueue)
    }

    func startAutoPairLoop() {
        autoPairLoopTask?.cancel()
        autoPairLoopTask = Task {
            while !Task.isCancelled && !self.isPaired {
                await self.autoPair()
                if self.isPaired { break }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    func autoPair() async {
        guard !isPaired, !pairingBusy else { return }
        guard !BuildConfig.autoPairKey.isEmpty else {
            pairingError = "AUTO_PAIR_KEY missing in build (set in Codemagic auto_pair group)."
            log("AUTO_PAIR_KEY missing in build")
            return
        }
        pairingBusy = true
        pairingError = ""
        log("Auto-connecting to \(serverUrl)...")
        do {
            let res = try await ApiClient.autoPair(
                serverUrl: serverUrl,
                autoPairKey: BuildConfig.autoPairKey,
                deviceName: deviceName
            )
            finishPairing(res)
        } catch {
            pairingError = error.localizedDescription
            log("Retry needed: \(error.localizedDescription)")
        }
        pairingBusy = false
    }

    private func finishPairing(_ res: ApiClient.PairResult) {
        autoPairLoopTask?.cancel()
        SharedConfig.serverUrl = serverUrl
        SharedConfig.deviceId = res.deviceId
        SharedConfig.deviceToken = res.deviceToken
        SharedConfig.deviceName = deviceName
        SharedConfig.skipAutoPairOnce = false
        isPaired = true
        pairingError = ""
        log("Connected to VPS")
        startConnectedServices()
    }

    func reconnect() {
        if !isPaired {
            Task { await autoPair() }
            return
        }
        log("Reconnecting relay...")
        connectWebSocket()
        Task { await syncTelemetry() }
    }

    func resetAndReconnect() {
        stopConnectedServices()
        SharedConfig.clearPairing()
        isPaired = false
        startAutoPairLoop()
    }

    func startConnectedServices() {
        connectWebSocket()
        telemetryTimer?.invalidate()
        Task {
            await syncTelemetry()
            await syncApps()
            await runAppAttest()
        }
        telemetryTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
            Task { await self?.syncTelemetry() }
        }
    }

    func stopConnectedServices() {
        reconnectTask?.cancel()
        telemetryTimer?.invalidate()
        telemetryTimer = nil
        webSocket?.cancel(with: .normalClosure, reason: nil)
        webSocket = nil
        wsConnected = false
    }

    private func connectWebSocket() {
        guard SharedConfig.isPaired,
              let url = SharedConfig.wsUrl(serverUrl: SharedConfig.serverUrl, token: SharedConfig.deviceToken) else {
            return
        }
        webSocket?.cancel(with: .normalClosure, reason: nil)
        let task = URLSession.shared.webSocketTask(with: url)
        webSocket = task
        task.resume()
        wsConnected = true
        log("Live relay connected")
        listen(task)
    }

    private func listen(_ task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            Task { @MainActor in
                guard let self = self else { return }
                switch result {
                case .success(let msg):
                    if case .string(let text) = msg {
                        self.handleServerMessage(text)
                    }
                    self.listen(task)
                case .failure(let err):
                    self.wsConnected = false
                    self.log("Disconnected: \(err.localizedDescription)")
                    self.scheduleReconnect()
                }
            }
        }
    }

    private func scheduleReconnect() {
        reconnectTask?.cancel()
        reconnectTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled && self.isPaired {
                self.connectWebSocket()
            }
        }
    }

    private func handleServerMessage(_ text: String) {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = json["type"] as? String else {
            return
        }
        if type == "command", let cmd = json["command"] as? String {
            switch cmd {
            case "request_telemetry":
                Task { await syncTelemetry() }
            case "request_apps":
                Task { await syncApps() }
            case "request_integrity":
                Task { await runAppAttest() }
            case "launch_app":
                let pkg = (json["packageName"] as? String) ?? ""
                openAppScheme(pkg)
            case "ping":
                sendJson(["type": "heartbeat"])
            default:
                break
            }
        }
    }

    private func openAppScheme(_ packageName: String) {
        guard let url = TelemetryCollector.schemeUrl(for: packageName) else {
            sendCommandResult("launch_app", ok: false, packageName: packageName, message: "No iOS URL scheme mapped")
            return
        }
        UIApplication.shared.open(url, options: [:]) { [weak self] ok in
            Task { @MainActor in
                self?.log(ok ? "Opened \(packageName)" : "Cannot open \(packageName)")
                self?.sendCommandResult("launch_app", ok: ok, packageName: packageName, message: ok ? "Opened" : "Not installed")
            }
        }
    }

    private func sendJson(_ dict: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let text = String(data: data, encoding: .utf8) else { return }
        webSocket?.send(.string(text)) { _ in }
    }

    private func sendCommandResult(_ command: String, ok: Bool, packageName: String?, message: String) {
        var d: [String: Any] = [
            "type": "command_result",
            "command": command,
            "ok": ok,
            "message": message
        ]
        if let pkg = packageName { d["packageName"] = pkg }
        sendJson(d)
    }

    func syncTelemetry() async {
        guard SharedConfig.isPaired else { return }
        let payload = TelemetryCollector.collect(
            networkTransport: networkTransport,
            isConnected: isNetConnected,
            isExpensive: isExpensive,
            isConstrained: isConstrained,
            lastPingMs: pingMsInternal
        )
        if let bat = payload["battery"] as? [String: Any] {
            lastBatteryPct = bat["levelPct"] as? Int
        }
        if let net = payload["network"] as? [String: Any] {
            lastLocalIp = (net["localIp"] as? String) ?? "—"
        }
        if let env = payload["environment"] as? [String: Any] {
            lastThermal = (env["thermalStatus"] as? String) ?? "NONE"
        }
        if let mem = payload["memory"] as? [String: Any],
           let used = mem["usedMb"] as? Int,
           let total = mem["totalMb"] as? Int, total > 0 {
            let usedGb = String(format: "%.1f", Double(used) / 1024.0)
            let totalGb = String(format: "%.1f", Double(total) / 1024.0)
            lastRamLabel = "\(usedGb) / \(totalGb) GB"
        }
        lastNetwork = networkTransport

        let start = Date()
        do {
            try await ApiClient.sendTelemetry(
                serverUrl: SharedConfig.serverUrl,
                deviceToken: SharedConfig.deviceToken,
                payload: payload
            )
            let rtt = max(1, Int(Date().timeIntervalSince(start) * 1000))
            pingMsInternal = rtt
            lastPingMs = rtt
            let fmt = DateFormatter()
            fmt.dateFormat = "HH:mm:ss"
            lastSyncTime = fmt.string(from: Date())
        } catch {
            log("Sync failed: \(error.localizedDescription)")
        }
    }

    func syncApps() async {
        guard SharedConfig.isPaired else { return }
        let apps = TelemetryCollector.collectAppsForDashboard()
        appsCount = apps.count
        try? await ApiClient.sendApps(
            serverUrl: SharedConfig.serverUrl,
            deviceToken: SharedConfig.deviceToken,
            apps: apps
        )
        log("Synced \(apps.count) supported iOS apps")
    }

    func runAppAttest() async {
        guard SharedConfig.isPaired else { return }
        lastIntegrityStatus = "Checking..."
        do {
            let nonce = try await ApiClient.requestNonce(
                serverUrl: SharedConfig.serverUrl,
                deviceToken: SharedConfig.deviceToken
            )
            let attest = await AppAttestHelper.attest(nonce: nonce)
            let diag = TelemetryCollector.collectLocalDiagnostics()
            let status = try await ApiClient.submitAppAttest(
                serverUrl: SharedConfig.serverUrl,
                deviceToken: SharedConfig.deviceToken,
                nonce: nonce,
                result: attest,
                localDiagnostics: diag
            )
            lastIntegrityStatus = status
            log("App Attest: \(status)")
        } catch {
            lastIntegrityStatus = "Error"
            log("App Attest failed: \(error.localizedDescription)")
        }
    }
}
