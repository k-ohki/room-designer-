import RealityKit
import SwiftUI

struct RoomView: View {
    let store: RoomStore
    @State private var scene = RoomScene()
    @State private var isReady = false
    @State private var loadError: String?

    var body: some View {
        GeometryReader3D { proxy in
            RealityView { content, attachments in
                content.add(scene.root)
                if let tools = attachments.entity(for: "tools") { content.add(tools) }
            } update: { content, attachments in
                guard isReady else { return }
                scene.fit(to: content.convert(proxy.frame(in: .local), from: .local, to: .scene))
                scene.sync(store)
                if let tools = attachments.entity(for: "tools") {
                    let position = scene.toolPosition(for: store.selection, store: store)
                    tools.isEnabled = position != nil
                    if let position { tools.position = position }
                }
            } attachments: {
                Attachment(id: "tools") { PieceTools(store: store) }
            }
            .gesture(drag)
            .gesture(tap)
        }
        .overlay {
            if let loadError { Text(loadError).padding().glassBackgroundEffect() }
            else if !isReady { ProgressView("おへやを準備中…") }
        }
        .ornament(attachmentAnchor: .scene(.bottomFront), contentAlignment: .top) {
            CatalogPanel(store: store)
        }
        .task {
            guard !isReady else { return }
            do {
                try await scene.load()
                isReady = true
            } catch {
                loadError = "素材を読み込めませんでした: \(error.localizedDescription)"
            }
        }
    }

    private var tap: some Gesture {
        TapGesture().targetedToAnyEntity().onEnded { value in
            let id = scene.pieceID(of: value.entity)
            store.selection = id == store.selection ? nil : id
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 5).targetedToAnyEntity()
            .onChanged { value in
                let from = value.convert(value.startLocation3D, from: .local, to: scene.root)
                let to = value.convert(value.location3D, from: .local, to: scene.root)
                scene.drag(value.entity, by: to - from, store: store)
            }
            .onEnded { _ in scene.endDrag(store: store) }
    }
}

/// 選択中の家具の上に出るボタン
private struct PieceTools: View {
    let store: RoomStore

    var body: some View {
        if let piece = store.piece(store.selection) {
            HStack {
                if case .floor = piece.spot {
                    Button("回転", systemImage: "rotate.right") { store.turn(piece.id) }
                }
                Button("しまう", systemImage: "shippingbox") { store.remove(piece.id) }
                Button("とじる", systemImage: "xmark") { store.selection = nil }
            }
            .labelStyle(.iconOnly)
            .padding(10)
            .glassBackgroundEffect()
        }
    }
}
