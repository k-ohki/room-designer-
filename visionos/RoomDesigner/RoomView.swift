import RealityKit
import SwiftUI

/// 机の上に置くミニチュアの部屋(ボリューム)
struct MiniatureView: View {
    let store: RoomStore
    @State private var scene = RoomScene(mode: .miniature)
    @State private var hiddenSides: Set<Spot.Side> = [.front, .right]

    var body: some View {
        GeometryReader3D { proxy in
            RoomRealityView(store: store, scene: scene, proxy: proxy, hiddenSides: hiddenSides)
        }
        .onVolumeViewpointChange { _, viewpoint in
            // 部屋は45度回して置いてあるので、どの向きから見ても手前の壁は2枚
            switch viewpoint.squareAzimuth {
            case .front: hiddenSides = [.front, .right]
            case .right: hiddenSides = [.right, .back]
            case .back: hiddenSides = [.back, .left]
            case .left: hiddenSides = [.left, .front]
            @unknown default: break
            }
        }
        .ornament(attachmentAnchor: .scene(.bottomFront), contentAlignment: .top) {
            CatalogPanel(store: store)
        }
    }
}

/// 等倍の部屋の中(イマーシブ空間)。歩ける範囲で歩き、床をタップするとそこへ移動する
struct InsideView: View {
    let store: RoomStore
    @State private var scene = RoomScene(mode: .inside)
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        RoomRealityView(store: store, scene: scene, proxy: nil, hiddenSides: [])
            .onAppear { scene.stand(near: 0, store.room.half - 0.8, room: store.room) }
            .onDisappear {
                store.selection = nil
                openWindow(id: RoomDesignerApp.miniatureID)
            }
    }
}

/// 部屋の表示と操作。ミニチュアと等倍で共通
private struct RoomRealityView: View {
    let store: RoomStore
    let scene: RoomScene
    let proxy: GeometryProxy3D?
    let hiddenSides: Set<Spot.Side>
    @State private var isReady = false
    @State private var loadError: String?
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace

    var body: some View {
        RealityView { content, attachments in
            content.add(scene.root)
            if let tools = attachments.entity(for: "tools") {
                tools.isEnabled = false
                tools.components.set(BillboardComponent())
                content.add(tools)
            }
            if let exit = attachments.entity(for: "exit"), scene.mode == .inside {
                // 視界のじゃまにならない左手前の低い位置
                exit.position = [-0.45, 0.95, -0.75]
                exit.components.set(BillboardComponent())
                content.add(exit)
            }
        } update: { content, attachments in
            guard isReady else { return }
            if let proxy {
                scene.fit(to: content.convert(proxy.frame(in: .local), from: .local, to: .scene), room: store.room)
            }
            scene.hiddenSides = hiddenSides
            scene.sync(store)
            if let tools = attachments.entity(for: "tools") {
                let position = scene.toolPosition(for: store.selection, store: store)
                tools.isEnabled = position != nil
                if let position { tools.position = position }
            }
        } attachments: {
            Attachment(id: "tools") { PieceTools(store: store) }
            Attachment(id: "exit") {
                Button("そとに出る", systemImage: "house") { Task { await dismissImmersiveSpace() } }
                    .padding(10)
                    .glassBackgroundEffect()
            }
        }
        .gesture(drag)
        .gesture(tap)
        .overlay {
            if let loadError { Text(loadError).padding().glassBackgroundEffect() }
            else if !isReady { ProgressView("おへやを準備中…") }
        }
        .task {
            do {
                try await RoomScene.load()
                isReady = true
            } catch {
                loadError = "素材を読み込めませんでした: \(error.localizedDescription)"
            }
        }
    }

    private var tap: some Gesture {
        SpatialTapGesture().targetedToAnyEntity().onEnded { value in
            let id = scene.pieceID(of: value.entity)
            if id == nil, scene.mode == .inside, store.selection == nil {
                let p = value.convert(value.location3D, from: .local, to: scene.root)
                if p.y < 0.1 { scene.stand(near: p.x, p.z, room: store.room) }
            }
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
