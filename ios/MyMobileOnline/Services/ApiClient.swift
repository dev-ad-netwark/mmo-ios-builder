import Foundation
import UIKit

enum ApiClient {

    struct PairResult {
        let deviceId: String
        let deviceToken: String
    }

    static func pair(serverUrl: String, pairingToken: String, deviceName: String) async throws -> PairResult {
        let base = SharedConfig.normalizeServerUrl(serverUrl)
        guard let url = URL(string: "\(base)/api/agent/pair") else {
            throw URLError(.badURL)
        }
        let body: [String: Any] = [
            "pairingToken": pairingToken.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
            "deviceHardwareKey": TelemetryCollector.hardwareKey(),
            "platform": "ios",
            "name": deviceName.isEmpty ? UIDevice.current.name : deviceName,
            "model": TelemetryCollector.modelIdentifier(),
            "manufacturer": "Apple",
            "brand": "Apple",
            "osVersion": "iOS \(UIDevice.current.systemVersion)",
            "appVersion": BuildConfig.appVersion
        ]
        return try await postPair(url: url, body: body)
    }

    static func autoPair(serverUrl: String, autoPairKey: String, deviceName: String) async throws -> PairResult {
        let base = SharedConfig.normalizeServerUrl(serverUrl)
        guard let url = URL(string: "\(base)/api/agent/auto-pair") else {
            throw URLError(.badURL)
        }
        let body: [String: Any] = [
            "autoPairKey": autoPairKey,
            "deviceHardwareKey": TelemetryCollector.hardwareKey(),
            "platform": "ios",
            "name": deviceName.isEmpty ? UIDevice.current.name : deviceName,
            "model": TelemetryCollector.modelIdentifier(),
            "manufacturer": "Apple",
            "brand": "Apple",
            "osVersion": "iOS \(UIDevice.current.systemVersion)",
            "appVersion": BuildConfig.appVersion
        ]
        return try await postPair(url: url, body: body)
    }

    private static func postPair(url: URL, body: [String: Any]) async throws -> PairResult {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let deviceId = json["deviceId"] as? String,
              let deviceToken = json["deviceToken"] as? String else {
            let msg = (json["error"] as? String) ?? "Pairing failed"
            throw NSError(domain: "MMOApi", code: 1, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        return PairResult(deviceId: deviceId, deviceToken: deviceToken)
    }

    static func sendTelemetry(serverUrl: String, deviceToken: String, payload: [String: Any]) async throws {
        let base = SharedConfig.normalizeServerUrl(serverUrl)
        guard let url = URL(string: "\(base)/api/agent/telemetry") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(deviceToken)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (_, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "MMOApi", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Telemetry HTTP \(http.statusCode)"])
        }
    }

    static func sendApps(serverUrl: String, deviceToken: String, apps: [[String: Any]]) async throws {
        let base = SharedConfig.normalizeServerUrl(serverUrl)
        guard let url = URL(string: "\(base)/api/agent/apps") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(deviceToken)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["apps": apps])
        _ = try await URLSession.shared.data(for: req)
    }

    static func requestNonce(serverUrl: String, deviceToken: String) async throws -> String {
        let base = SharedConfig.normalizeServerUrl(serverUrl)
        guard let url = URL(string: "\(base)/api/agent/integrity/nonce") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(deviceToken)", forHTTPHeaderField: "Authorization")
        req.httpBody = "{}".data(using: .utf8)
        let (data, _) = try await URLSession.shared.data(for: req)
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        guard let nonce = json["nonce"] as? String else {
            throw NSError(domain: "MMOApi", code: 2, userInfo: [NSLocalizedDescriptionKey: "Nonce missing"])
        }
        return nonce
    }

    static func submitAppAttest(
        serverUrl: String,
        deviceToken: String,
        nonce: String,
        result: AppAttestResult,
        localDiagnostics: [String: Any]
    ) async throws -> String {
        let base = SharedConfig.normalizeServerUrl(serverUrl)
        guard let url = URL(string: "\(base)/api/agent/integrity/verify") else { throw URLError(.badURL) }
        var body: [String: Any] = [
            "nonce": nonce,
            "localDiagnostics": localDiagnostics
        ]
        if let k = result.keyId { body["keyId"] = k }
        if let a = result.attestationObjectBase64 { body["attestationObject"] = a }
        if let e = result.error { body["appAttestError"] = e }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(deviceToken)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, _) = try await URLSession.shared.data(for: req)
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let res = json["result"] as? [String: Any]
        return (res?["status"] as? String) ?? "DONE"
    }
}
