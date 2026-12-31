import SwiftUI

private let bgDark = Color(red: 0.03, green: 0.05, blue: 0.08)
private let cardDark = Color(red: 0.07, green: 0.10, blue: 0.16)
private let borderDark = Color(red: 0.12, green: 0.16, blue: 0.25)
private let accentCyan = Color(red: 0.22, green: 0.74, blue: 0.97)
private let accentEmerald = Color(red: 0.06, green: 0.73, blue: 0.51)
private let accentRose = Color(red: 0.96, green: 0.25, blue: 0.37)
private let textMuted = Color(red: 0.55, green: 0.61, blue: 0.71)

struct ContentView: View {
    @EnvironmentObject private var agent: AgentManager
    @State private var pairingToken: String = ""

    var body: some View {
        ZStack {
            bgDark.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    headerView
                    if !agent.isPaired {
                        pairingCard
                    } else {
                        broadcastCard
                        telemetryCard
                        Button(action: { agent.unpair() }) {
                            Label("Disconnect & Unpair iPhone", systemImage: "link.badge.plus")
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
                .padding(18)
            }
        }
    }

    private var headerView: some View {
        HStack {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(accentCyan)
                        .frame(width: 40, height: 40)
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
            HStack(spacing: 6) {
                Circle()
                    .fill(agent.wsConnected ? accentEmerald : textMuted)
                    .frame(width: 7, height: 7)
                Text(agent.wsConnected ? "ONLINE" : "OFFLINE")
                    .font(.caption2.monospaced().weight(.bold))
                    .foregroundColor(agent.wsConnected ? accentEmerald : textMuted)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background((agent.wsConnected ? accentEmerald : textMuted).opacity(0.14))
            .clipShape(Capsule())
        }
    }

    private var pairingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Pair with Self-Hosted Dashboard")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white)
            Text("Keep iPhone and PC on the same Wi-Fi network.")
                .font(.caption)
                .foregroundColor(textMuted)

            TextField("Server URL (http://192.168.1.33:3001)", text: $agent.serverUrl)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(10)
                .background(bgDark)
                .cornerRadius(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(borderDark))

            TextField("Pairing Token (MMO-XXXX-XXXX-XXXX)", text: $pairingToken)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .padding(10)
                .background(bgDark)
                .cornerRadius(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(borderDark))

            TextField("Device Name", text: $agent.deviceName)
                .padding(10)
                .background(bgDark)
                .cornerRadius(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(borderDark))

            if !agent.pairingError.isEmpty {
                Text(agent.pairingError)
                    .font(.caption)
                    .foregroundColor(accentRose)
            }

            if !BuildConfig.autoPairKey.isEmpty {
                Button(action: { Task { await agent.autoPair() } }) {
                    Text(agent.pairingBusy ? "Auto-Pairing..." : "Auto-Pair Now")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(Color(red: 0.02, green: 0.06, blue: 0.11))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(accentEmerald)
                        .cornerRadius(12)
                }
                .disabled(agent.pairingBusy)
            }

            Button(action: { Task { await agent.pair(token: pairingToken) } }) {
                Text(agent.pairingBusy ? "Pairing..." : "Pair with Token")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(Color(red: 0.02, green: 0.06, blue: 0.11))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(accentCyan)
                    .cornerRadius(12)
            }
            .disabled(agent.pairingBusy || pairingToken.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(16)
        .background(cardDark)
        .cornerRadius(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(borderDark))
    }

    private var broadcastCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Live Screen Broadcast (ReplayKit)", systemImage: "record.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Spacer()
            }

            Text("Tap the broadcast button below, pick \"MMO Live Screen\", then tap Start Broadcast.")
                .font(.caption)
                .foregroundColor(textMuted)

            HStack {
                Spacer()
                BroadcastPickerView(preferredExtension: SharedConfig.broadcastBundleId)
                    .frame(width: 64, height: 64)
                    .background(accentCyan.opacity(0.16))
                    .clipShape(Circle())
                    .overlay(Circle().stroke(accentCyan, lineWidth: 1.5))
                Spacer()
            }
            .padding(.vertical, 6)

            Picker("Width", selection: $agent.streamWidth) {
                Text("360p").tag(360)
                Text("480p").tag(480)
                Text("720p").tag(720)
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading, spacing: 4) {
                Text("Target FPS: \(agent.streamFps)").font(.caption).foregroundColor(textMuted)
                Slider(
                    value: Binding(get: { Double(agent.streamFps) }, set: { agent.streamFps = Int($0) }),
                    in: 2...12,
                    step: 1
                )
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("JPEG Quality: \(agent.streamQuality)%").font(.caption).foregroundColor(textMuted)
                Slider(
                    value: Binding(get: { Double(agent.streamQuality) }, set: { agent.streamQuality = Int($0) }),
                    in: 25...85,
                    step: 5
                )
            }
        }
        .padding(16)
        .background(cardDark)
        .cornerRadius(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(accentCyan.opacity(0.5)))
    }

    private var telemetryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Live Telemetry & App Attest")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white)

            infoRow("Server", agent.serverUrl)
            infoRow("Battery", agent.lastBatteryPct.map { "\($0)%" } ?? "Pending")
            infoRow("Network", agent.lastNetwork)
            infoRow("App Attest", agent.lastIntegrityStatus)
            infoRow("Last Sync", agent.lastSyncTime)
            infoRow("Status", agent.statusLog)

            HStack(spacing: 10) {
                Button(action: { Task { await agent.syncTelemetry(); await agent.syncApps() } }) {
                    Label("Sync Stats", systemImage: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(bgDark)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(borderDark))
                }
                Button(action: { Task { await agent.runAppAttest() } }) {
                    Label("App Attest", systemImage: "checkmark.shield")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(bgDark)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(borderDark))
                }
            }
        }
        .padding(16)
        .background(cardDark)
        .cornerRadius(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(borderDark))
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
