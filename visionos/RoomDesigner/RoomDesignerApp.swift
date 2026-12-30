import SwiftUI

@main
struct RoomDesignerApp: App {
    static let miniatureID = "miniature"
    static let insideID = "inside"

    @State private var store = RoomStore()

    var body: some Scene {
        WindowGroup(id: Self.miniatureID) {
            MiniatureView(store: store)
        }
        .windowStyle(.volumetric)
        .defaultSize(width: 0.9, height: 0.45, depth: 0.9, in: .meters)

        ImmersiveSpace(id: Self.insideID) {
            InsideView(store: store)
        }
        .immersionStyle(selection: .constant(.full), in: .full)
    }
}
