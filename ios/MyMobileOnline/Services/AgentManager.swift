import Foundation
import UIKit
import Network
import Combine

@MainActor
final class AgentManager: ObservableObject {

    @Published var isPaired: Bool = SharedConfig.isPaired
    @Published var serverUrl: String = SharedConfig.serverUrl
    @Published var deviceName: String = SharedConfig.deviceName.isEmpty ? UIDevice.current.name : SharedConfig.deviceName
    @Published var wsConnected: Bool = false
    @Published var pairingBusy: Bool = false
    @Published var pairingError: String = ""
    @Published var lastBatteryPct: Int?
    @Published var lastNetwork: String = "—"
    @Published var lastIntegrityStatus: String = "Not checked"
    @Published var lastSyncTime: String = "Never"
    @Published var statusLog: String = "Idle"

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
    private var lastPingMs: Int?

    private var webSocket: URLSessionWebSocketTask?
    private var telemetryTimer: Timer?
    private var reconnectTask: Task<Void, Never>?

    init() {
        startNetworkMonitor()
        if isPaired {
            startConnectedServices()
        } else if !SharedConfig.skipAutoPairOnce && !BuildConfig.autoPairKey.isEmpty {
            Task { await autoPair() }
        }
    }

    private func startNetworkMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            let expensive = path.isExpensive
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
                self?.isNetConnected = connected
                self?.isExpensive = expensive
                self?.networkTransport = transport
                self?.lastNetwork = transport
            }
        }
        pathMonitor.start(queue: monitorQueue)
    }

    func autoPair() async {
        guard !BuildConfig.autoPairKey.isEmpty else {
            pairingError = "Auto-pair key not baked into this build. Enter pairing token."
            return
        }
        pairingBusy = true
        pairingError = ""
        do {
            let res = try await ApiClient.autoPair(
                serverUrl: serverUrl,
                autoPairKey: BuildConfig.autoPairKey,
                deviceName: deviceName
            )
            finishPairing(res)
        } catch {
            pairingError = "Auto-pair: \(error.localizedDescription)"
        }
        pairingBusy = false
    }

    func pair(token: String) async {
        pairingBusy = true
        pairingError = ""
        do {
            let res = try await ApiClient.pair(
                serverUrl: serverUrl,
                pairingToken: token,
                deviceName: deviceName
            )
            finishPairing(res)
        } catch {
            pairingError = error.localizedDescription
        }
        pairingBusy = false
    }

    private func finishPairing(_ res: ApiClient.PairResult) {
        SharedConfig.serverUrl = serverUrl
        SharedConfig.deviceId = res.deviceId
        SharedConfig.deviceToken = res.deviceToken
        SharedConfig.deviceName = deviceName
        SharedConfig.skipAutoPairOnce = false
        isPaired = true
        statusLog = "Paired successfully"
        startConnectedServices()
    }

    func unpair() {
        stopConnectedServices()
        SharedConfig.clearPairing()
        SharedConfig.skipAutoPairOnce = true
        isPaired = false
        statusLog = "Unpaired"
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
        statusLog = "Live relay connected"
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
                    self.statusLog = "Disconnected: \(err.localizedDescription)"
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
                self?.statusLog = ok ? "Opened \(packageName)" : "Cannot open \(packageName)"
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
            lastPingMs: lastPingMs
        )
        let bat = (payload["battery"] as? [String: Any])?["levelPct"] as? Int
        lastBatteryPct = bat
        lastNetwork = networkTransport

        let start = Date()
        do {
            try await ApiClient.sendTelemetry(
                serverUrl: SharedConfig.serverUrl,
                deviceToken: SharedConfig.deviceToken,
                payload: payload
            )
            lastPingMs = max(1, Int(Date().timeIntervalSince(start) * 1000))
            let fmt = DateFormatter()
            fmt.dateFormat = "HH:mm:ss"
            lastSyncTime = fmt.string(from: Date())
        } catch {
            statusLog = "Sync failed: \(error.localizedDescription)"
        }
    }

    func syncApps() async {
        guard SharedConfig.isPaired else { return }
        let apps = TelemetryCollector.collectAppsForDashboard()
        try? await ApiClient.sendApps(
            serverUrl: SharedConfig.serverUrl,
            deviceToken: SharedConfig.deviceToken,
            apps: apps
        )
        statusLog = "Synced \(apps.count) supported iOS apps"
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
            statusLog = "App Attest: \(status)"
        } catch {
            lastIntegrityStatus = "Error"
            statusLog = "App Attest failed: \(error.localizedDescription)"
        }
    }
}
