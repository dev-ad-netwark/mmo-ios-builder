import Foundation
import ReplayKit
import CoreImage
import UIKit

final class SampleHandler: RPBroadcastSampleHandler {

    private var webSocket: URLSessionWebSocketTask?
    private var urlSession: URLSession?
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private let frameQueue = DispatchQueue(label: "com.mymobileonline.broadcast.frame")

    private var lastFrameSentAt: TimeInterval = 0
    private var isSending = false
    private var sentStreamState = false
    private var lastWidth = 0
    private var lastHeight = 0

    private var windowStart: TimeInterval = 0
    private var windowFrames = 0
    private var windowBytes = 0

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        guard SharedConfig.isPaired,
              let wsUrl = SharedConfig.wsUrl(serverUrl: SharedConfig.serverUrl, token: SharedConfig.deviceToken) else {
            let err = NSError(
                domain: "com.mymobileonline.broadcast",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Open My Mobile Online app and pair your iPhone first."]
            )
            finishBroadcastWithError(err)
            return
        }

        windowStart = Date().timeIntervalSince1970
        windowFrames = 0
        windowBytes = 0
        SharedConfig.isBroadcasting = true
        SharedConfig.lastFrameAt = windowStart

        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = true
        let session = URLSession(configuration: config)
        urlSession = session

        let task = session.webSocketTask(with: wsUrl)
        webSocket = task
        task.resume()
        listenForCommands(task)
    }

    override func broadcastPaused() {
        SharedConfig.isBroadcasting = false
        sendStreamState(streaming: false, width: lastWidth, height: lastHeight)
    }

    override func broadcastResumed() {
        SharedConfig.isBroadcasting = true
        sendStreamState(streaming: true, width: lastWidth, height: lastHeight)
    }

    override func broadcastFinished() {
        SharedConfig.clearBroadcastStats()
        sendStreamState(streaming: false, width: lastWidth, height: lastHeight)
        webSocket?.cancel(with: .normalClosure, reason: nil)
        webSocket = nil
        urlSession?.invalidateAndCancel()
        urlSession = nil
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video,
              CMSampleBufferDataIsReady(sampleBuffer),
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let ws = webSocket else {
            return
        }

        let now = Date().timeIntervalSince1970
        let minInterval = 1.0 / Double(SharedConfig.streamFps)
        guard now - lastFrameSentAt >= minInterval, !isSending else {
            return
        }
        lastFrameSentAt = now
        isSending = true

        let retainedBuffer = pixelBuffer
        frameQueue.async { [weak self] in
            guard let self = self else { return }
            defer { self.isSending = false }

            autoreleasepool {
                let ciImage = CIImage(cvPixelBuffer: retainedBuffer)
                let srcW = ciImage.extent.width
                let srcH = ciImage.extent.height
                guard srcW > 0, srcH > 0 else { return }

                let targetW = CGFloat(min(SharedConfig.streamWidth, Int(srcW)))
                let scale = targetW / srcW
                let scaled = ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                let outW = Int(scaled.extent.width.rounded())
                let outH = Int(scaled.extent.height.rounded())

                guard let cgImage = self.ciContext.createCGImage(scaled, from: scaled.extent) else {
                    return
                }

                let quality = CGFloat(SharedConfig.streamQuality) / 100.0
                guard let jpegData = UIImage(cgImage: cgImage).jpegData(compressionQuality: quality) else {
                    return
                }

                if !self.sentStreamState || outW != self.lastWidth || outH != self.lastHeight {
                    self.sentStreamState = true
                    self.lastWidth = outW
                    self.lastHeight = outH
                    SharedConfig.liveWidth = outW
                    SharedConfig.liveHeight = outH
                    self.sendStreamState(streaming: true, width: outW, height: outH)
                }

                ws.send(.data(jpegData)) { _ in }

                let sentAt = Date().timeIntervalSince1970
                self.windowFrames += 1
                self.windowBytes += jpegData.count
                SharedConfig.isBroadcasting = true
                SharedConfig.lastFrameAt = sentAt

                let elapsed = sentAt - self.windowStart
                if elapsed >= 1.5 {
                    let fps = Int((Double(self.windowFrames) / elapsed).rounded())
                    let kbps = Int(((Double(self.windowBytes) * 8.0) / 1000.0 / elapsed).rounded())
                    SharedConfig.liveFps = fps
                    SharedConfig.liveKbps = kbps
                    self.windowFrames = 0
                    self.windowBytes = 0
                    self.windowStart = sentAt
                }
            }
        }
    }

    private func sendStreamState(streaming: Bool, width: Int, height: Int) {
        let payload: [String: Any] = [
            "type": "stream_state",
            "streaming": streaming,
            "width": width,
            "height": height
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else {
            return
        }
        webSocket?.send(.string(text)) { _ in }
    }

    private func listenForCommands(_ task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let message):
                if case .string(let text) = message,
                   let data = text.data(using: .utf8),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let type = json["type"] as? String,
                   type == "command",
                   let cmd = json["command"] as? String,
                   cmd == "stop_stream" {
                    let err = NSError(
                        domain: "com.mymobileonline.broadcast",
                        code: 2,
                        userInfo: [NSLocalizedDescriptionKey: "Stopped from dashboard."]
                    )
                    self.finishBroadcastWithError(err)
                    return
                }
                self.listenForCommands(task)
            case .failure:
                break
            }
        }
    }
}
