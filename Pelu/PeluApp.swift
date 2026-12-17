import SwiftUI

@main
struct PeluApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
        }
    }
}
