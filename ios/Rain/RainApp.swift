import SwiftUI

@main
struct RainApp: App {
    @State private var store = RainStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
        }
    }
}
