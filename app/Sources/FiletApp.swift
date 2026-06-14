import SwiftUI

@main
struct FiletApp: App {
    @StateObject private var controller = ServerController()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(controller)
        }
    }
}
