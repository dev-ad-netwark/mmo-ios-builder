import SwiftUI

private let bgDark = Color(red: 0.03, green: 0.05, blue: 0.08)
private let cardDark = Color(red: 0.07, green: 0.10, blue: 0.16)
private let borderDark = Color(red: 0.12, green: 0.16, blue: 0.25)
private let accentCyan = Color(red: 0.22, green: 0.74, blue: 0.97)
private let accentEmerald = Color(red: 0.06, green: 0.73, blue: 0.51)
private let accentAmber = Color(red: 0.96, green: 0.62, blue: 0.04)
private let accentRose = Color(red: 0.96, green: 0.25, blue: 0.37)
private let textMuted = Color(red: 0.55, green: 0.61, blue: 0.71)

struct ContentView: View {
    @EnvironmentObject private var agent: AgentManager

    var body: some View {
        ZStack {
            bgDark.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    headerView
                    if !agent.isPaired {
                        connectingBanner
                    }
                    broadcastCard
                    kpiStrip
                    telemetryCard
                    logsCard
                    if agent.isPaired {
                        Button(action: { agent.resetAndReconnect() }) {
                            Label("Reset & Reconnect", systemImage: "arrow.triangle.2.circlepath")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(accentRose)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(cardDark)
                                .cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(borderDark))
                        }
                    }
                }
                .padding(16)
            }
        }
    }

    private var headerView: some View {
        HStack {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(LinearGradient(colors: [accentCyan, accentEmerald], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 42, height: 42)
                    Image(systemName: "iphone")
                        .font(.title3.weight(.bold))
                        .foregroundColor(Color(red: 0.02, green: 0.06, blue: 0.11))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("My Mobile Online")
                        .font(.headline.weight(.bold))
                        .foregroundColor(.white)
                    Text("\(TelemetryCollector.modelIdentifier()) · iOS \(UIDevice.current.systemVersion)")
                        .font(.caption)
                        .foregroundColor(textMuted)
                }
            }
            Spacer()
            let pillColor = agent.isBroadcasting ? accentCyan : (agent.wsConnected ? accentEmerald : accentAmber)
            let pillText = agent.isBroadcasting ? "LIVE" : (agent.wsConnected ? "ONLINE" : (agent.isPaired ? "RECONNECT" : "CONNECTING"))
            HStack(spacing: 6) {
                Circle().fill(pillColor).frame(width: 7, height: 7)
                Text(pillText)
                    .font(.caption2.monospaced().weight(.bold))
                    .foregroundColor(pillColor)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(pillColor.opacity(0.14))
            .overlay(Capsule().stroke(pillColor.opacity(0.45), lineWidth: 1))
            .clipShape(Capsule())
        }
    }

    private var connectingBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(agent.pairingBusy ? "Auto-connecting to VPS..." : "Auto-Connect Pending")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Spacer()
                Button(action: { Task { await agent.autoPair() } }) {
                    Text("Retry")
                        .font(.caption.weight(.bold))
                        .foregroundColor(Color(red: 0.02, green: 0.06, blue: 0.11))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(accentCyan)
                        .clipShape(Capsule())
                }
            }
            Text("Server: \(agent.serverUrl)")
                .font(.caption.monospaced())
                .foregroundColor(textMuted)
            if !agent.pairingError.isEmpty {
                Text(agent.pairingError)
                    .font(.caption)
                    .foregroundColor(accentAmber)
            }
        }
        .padding(14)
        .background(cardDark)
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(accentAmber.opacity(0.5)))
    }

    private var broadcastCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Live Screen Broadcast (ReplayKit)", systemImage: "record.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Spacer()
                if agent.isBroadcasting {
                    Text("\(agent.liveFps) FPS · \(agent.liveKbps) kbps")
                        .font(.caption2.monospaced().weight(.bold))
                        .foregroundColor(accentCyan)
                }
            }

            Text(agent.isBroadcasting
                 ? "Streaming live (\(agent.liveResolution)). Tap the circle below to stop."
                 : "Tap the circle below → choose \"MMO Live Screen\" → Start Broadcast.")
                .font(.caption)
                .foregroundColor(agent.isBroadcasting ? accentCyan : textMuted)

            HStack {
                Spacer()
                BroadcastPickerView(preferredExtension: SharedConfig.broadcastBundleId)
                    .frame(width: 66, height: 66)
                    .background((agent.isBroadcasting ? accentRose : accentCyan).opacity(0.16))
                    .clipShape(Circle())
                    .overlay(Circle().stroke(agent.isBroadcasting ? accentRose : accentCyan, lineWidth: 2))
                Spacer()
            }
            .padding(.vertical, 4)

            Picker("Width", selection: $agent.streamWidth) {
                Text("360p").tag(360)
                Text("540p").tag(540)
                Text("720p").tag(720)
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading, spacing: 3) {
                Text("Target FPS: \(agent.streamFps)").font(.caption).foregroundColor(textMuted)
                Slider(
                    value: Binding(get: { Double(agent.streamFps) }, set: { agent.streamFps = Int($0) }),
                    in: 2...15,
                    step: 1
                )
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("JPEG Quality: \(agent.streamQuality)%").font(.caption).foregroundColor(textMuted)
                Slider(
                    value: Binding(get: { Double(agent.streamQuality) }, set: { agent.streamQuality = Int($0) }),
                    in: 25...90,
                    step: 5
                )
            }
        }
        .padding(16)
        .background(cardDark)
        .cornerRadius(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(agent.isBroadcasting ? accentCyan : borderDark, lineWidth: 1.2))
    }

    private var kpiStrip: some View {
        HStack(spacing: 10) {
            kpiBox("Battery", agent.lastBatteryPct.map { "\($0)%" } ?? "—", accentEmerald)
            kpiBox("Network", agent.lastNetwork, accentCyan)
            kpiBox("Ping", agent.lastPingMs.map { "\($0) ms" } ?? "—", accentAmber)
        }
    }

    private func kpiBox(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption2).foregroundColor(textMuted)
            Text(value).font(.subheadline.monospaced().weight(.bold)).foregroundColor(color).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(cardDark)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(borderDark))
    }

    private var telemetryCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Live Telemetry & App Attest")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white)

            infoRow("Server", agent.serverUrl)
            infoRow("Local IP", agent.lastLocalIp)
            infoRow("RAM Used", agent.lastRamLabel)
            infoRow("Thermal", agent.lastThermal)
            infoRow("URL Apps", "\(agent.appsCount) detected")
            infoRow("App Attest", agent.lastIntegrityStatus)
            infoRow("Last Sync", agent.lastSyncTime)

            HStack(spacing: 8) {
                Button(action: { Task { await agent.syncTelemetry(); await agent.syncApps() } }) {
                    Label("Sync", systemImage: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(bgDark)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(borderDark))
                }
                Button(action: { Task { await agent.runAppAttest() } }) {
                    Label("Attest", systemImage: "checkmark.shield")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(bgDark)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(borderDark))
                }
                Button(action: { agent.reconnect() }) {
                    Label("Reconnect", systemImage: "bolt.horizontal")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(bgDark)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(borderDark))
                }
            }
            .padding(.top, 4)
        }
        .padding(16)
        .background(cardDark)
        .cornerRadius(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(borderDark))
    }

    private var logsCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Activity Log")
                .font(.caption.weight(.semibold))
                .foregroundColor(textMuted)
            if agent.recentLogs.isEmpty {
                Text("Waiting for events...").font(.caption2.monospaced()).foregroundColor(textMuted)
            } else {
                ForEach(agent.recentLogs, id: \.self) { line in
                    Text(line)
                        .font(.caption2.monospaced())
                        .foregroundColor(.white.opacity(0.85))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(14)
        .background(cardDark)
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderDark))
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.caption).foregroundColor(textMuted)
            Spacer()
            Text(value)
                .font(.caption.monospaced())
                .foregroundColor(.white)
                .lineLimit(1)
        }
    }
}
