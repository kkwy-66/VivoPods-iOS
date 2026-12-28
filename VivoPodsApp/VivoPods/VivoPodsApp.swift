import SwiftUI

@main
struct VivoPodsApp: App {
    @StateObject private var ble = VivoBLEManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(ble)
        }
    }
}
