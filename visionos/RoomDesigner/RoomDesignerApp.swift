import SwiftUI

@main
struct RoomDesignerApp: App {
    @State private var store = RoomStore()

    var body: some Scene {
        WindowGroup {
            RoomView(store: store)
        }
        .windowStyle(.volumetric)
        .defaultSize(width: 0.9, height: 0.5, depth: 0.9, in: .meters)
    }
}
