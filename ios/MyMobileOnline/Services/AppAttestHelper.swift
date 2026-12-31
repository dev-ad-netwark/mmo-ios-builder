import Foundation
import DeviceCheck
import CryptoKit

struct AppAttestResult {
    let keyId: String?
    let attestationObjectBase64: String?
    let error: String?
}

enum AppAttestHelper {
    static func attest(nonce: String) async -> AppAttestResult {
        guard DCAppAttestService.shared.isSupported else {
            return AppAttestResult(
                keyId: nil,
                attestationObjectBase64: nil,
                error: "App Attest is not supported on this device/simulator."
            )
        }

        do {
            let keyId = try await generateKey()
            let hash = Data(SHA256.hash(data: Data(nonce.utf8)))
            let attestation = try await attestKey(keyId: keyId, clientDataHash: hash)
            return AppAttestResult(
                keyId: keyId,
                attestationObjectBase64: attestation.base64EncodedString(),
                error: nil
            )
        } catch {
            return AppAttestResult(
                keyId: nil,
                attestationObjectBase64: nil,
                error: error.localizedDescription
            )
        }
    }

    private static func generateKey() async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            DCAppAttestService.shared.generateKey { keyId, error in
                if let error = error {
                    cont.resume(throwing: error)
                } else if let keyId = keyId {
                    cont.resume(returning: keyId)
                } else {
                    cont.resume(throwing: NSError(domain: "AppAttest", code: -1))
                }
            }
        }
    }

    private static func attestKey(keyId: String, clientDataHash: Data) async throws -> Data {
        try await withCheckedThrowingContinuation { cont in
            DCAppAttestService.shared.attestKey(keyId, clientDataHash: clientDataHash) { data, error in
                if let error = error {
                    cont.resume(throwing: error)
                } else if let data = data {
                    cont.resume(returning: data)
                } else {
                    cont.resume(throwing: NSError(domain: "AppAttest", code: -2))
                }
            }
        }
    }
}
