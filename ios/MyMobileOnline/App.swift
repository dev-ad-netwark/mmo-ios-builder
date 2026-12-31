import SwiftUI

@main
struct MyMobileOnlineApp: App {
    @StateObject private var agent = AgentManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(agent)
                .preferredColorScheme(.dark)
        }
    }
}
