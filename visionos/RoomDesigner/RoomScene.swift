import RealityKit
import UIKit

/// `RoomStore` の内容を RealityKit のエンティティに反映する。
/// root … ボリュームに合わせて拡大縮小・回転 / 子の座標は実寸(m)で、`Room` の座標と同じ
@MainActor
final class RoomScene {
    let root = Entity()

    private var prototypes: [String: Entity] = [:]
    private var textures: [String: TextureResource] = [:]
    private var pieces: [UUID: Entity] = [:]
    private var backWall = ModelEntity(), leftWall = ModelEntity(), floor = ModelEntity()
    private var marker = ModelEntity()
    private var shown: (wallpaper: Int, flooring: Int)?
    private var activeDrag: (id: UUID, start: SIMD3<Float>, spot: Spot)?
    private var clockTask: Task<Void, Never>?

    // MARK: 準備

    func load() async throws {
        let catalog = Catalog.shared
        for item in catalog.items {
            prototypes[item.id] = try await Entity(named: item.id, in: .main)
        }
        for name in catalog.walls.indices.map({ "wall_\($0)" }) + catalog.floors.indices.map({ "floor_\($0)" }) {
            let url = Bundle.main.url(forResource: name, withExtension: "jpg")!
            textures[name] = try await TextureResource(contentsOf: url, options: .init(semantic: .color))
        }
        buildShell()
        clockTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.updateClocks()
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    private func buildShell() {
        let n = Float(Room.size), h: Float = 3, t: Float = 0.25, half = Room.half
        let white = SimpleMaterial(color: .init(red: 1, green: 0.98, blue: 0.94, alpha: 1), roughness: 0.8, isMetallic: false)
        let wood = SimpleMaterial(color: .init(red: 0.72, green: 0.52, blue: 0.32, alpha: 1), roughness: 0.7, isMetallic: false)
        func box(_ size: SIMD3<Float>, _ at: SIMD3<Float>, _ m: SimpleMaterial, radius: Float = 0) {
            let e = ModelEntity(mesh: .generateBox(size: size, cornerRadius: radius), materials: [m])
            e.position = at
            root.addChild(e)
        }
        box([n, 0.3, n], [0, -0.17, 0], wood)
        box([n + t, h + 0.3, t], [-t / 2, h / 2 - 0.15, -half - t / 2 - 0.02], white)
        box([t, h + 0.3, n], [-half - t / 2 - 0.02, h / 2 - 0.15, 0], white)
        box([n, 0.24, 0.08], [0, 0.12, -half + 0.04], white, radius: 0.02)
        box([0.08, 0.24, n], [-half + 0.04, 0.12, 0], white, radius: 0.02)

        // 模様を貼る面。画像の左と下が部屋のすみの陰なので、左の壁は左右を反転する
        floor = Self.quad([-half, 0, half], [n, 0, 0], [0, 0, -n])
        backWall = Self.quad([-half, 0, -half], [n, 0, 0], [0, h, 0])
        leftWall = Self.quad([-half, 0, half], [0, 0, -n], [0, h, 0], mirrored: true)
        floor.components.set(GroundingShadowComponent(castsShadow: false, receivesShadow: true))
        marker = ModelEntity(mesh: .generatePlane(width: 1, depth: 1, cornerRadius: 0.12))
        marker.isEnabled = false
        for e in [floor, backWall, leftWall, marker] { root.addChild(e) }

        // なにもない所のタップで選択を外すための当たり判定
        for e in [floor, backWall, leftWall] {
            e.components.set(InputTargetComponent())
            e.collision = CollisionComponent(shapes: [.generateBox(size: e.model!.mesh.bounds.extents + 0.01)
                .offsetBy(translation: e.model!.mesh.bounds.center)])
        }
    }

    private static func quad(_ o: SIMD3<Float>, _ u: SIMD3<Float>, _ v: SIMD3<Float>, mirrored: Bool = false) -> ModelEntity {
        var d = MeshDescriptor()
        d.positions = .init([o, o + u, o + u + v, o + v])
        d.normals = .init(Array(repeating: normalize(cross(u, v)), count: 4))
        let (l, r): (Float, Float) = mirrored ? (1, 0) : (0, 1)
        d.textureCoordinates = .init([[l, 0], [r, 0], [r, 1], [l, 1]])
        d.primitives = .triangles([0, 1, 2, 0, 2, 3])
        return ModelEntity(mesh: try! .generate(from: [d]))
    }

    /// 部屋のかどを奥にして、ボリュームの底に収める
    func fit(to bounds: BoundingBox) {
        let e = bounds.extents
        guard e.min() > 0 else { return }
        let diagonal = (Float(Room.size) + 0.3) * Float(2).squareRoot()
        let scale = min(e.x / diagonal, e.z / diagonal, e.y / 3.5) * 0.97
        root.scale = .init(repeating: scale)
        root.orientation = .init(angle: -.pi / 4, axis: [0, 1, 0])
        root.position = [bounds.center.x, bounds.min.y + 0.32 * scale, bounds.center.z]
    }

    // MARK: 状態の反映

    func sync(_ store: RoomStore) {
        guard !prototypes.isEmpty, floor.parent != nil else { return }
        let room = store.room
        if shown?.wallpaper != room.wallpaper || shown?.flooring != room.flooring {
            shown = (room.wallpaper, room.flooring)
            let paper = surface("wall_\(room.wallpaper)", roughness: 0.95)
            backWall.model?.materials = [paper]
            leftWall.model?.materials = [paper]
            floor.model?.materials = [surface("floor_\(room.flooring)", roughness: 0.5)]
        }

        let ids = Set(room.pieces.map(\.id))
        for (id, e) in pieces where !ids.contains(id) {
            e.removeFromParent()
            pieces[id] = nil
        }
        for p in room.pieces where p.id != activeDrag?.id {
            guard let item = Catalog.shared.item(p.itemID) else { continue }
            let target = Transform(rotation: .init(angle: Room.angle(at: p.spot), axis: [0, 1, 0]),
                                   translation: Room.position(of: item, at: p.spot))
            if let e = pieces[p.id] {
                if distance(e.position, target.translation) > 0.001 || abs(dot(e.orientation.vector, target.rotation.vector)) < 0.9999 {
                    e.move(to: target, relativeTo: root, duration: 0.25, timingFunction: .easeOut)
                }
            } else {
                spawn(p, item, at: target)
            }
        }
        updateMarker(store)
    }

    private func surface(_ name: String, roughness: Float) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        if let t = textures[name] { m.baseColor = .init(texture: .init(t)) }
        m.roughness = .init(floatLiteral: roughness)
        m.metallic = 0
        return m
    }

    private func spawn(_ p: Piece, _ item: Item, at target: Transform) {
        guard let model = prototypes[item.id]?.clone(recursive: true) else { return }
        let bounds = model.visualBounds(relativeTo: nil)
        let e = Entity()
        e.name = p.id.uuidString
        e.addChild(model)
        e.components.set(InputTargetComponent())
        e.components.set(HoverEffectComponent())
        e.components.set(CollisionComponent(shapes: [.generateBox(size: max(bounds.extents, .init(repeating: 0.05)))
            .offsetBy(translation: bounds.center)]))
        if item.kind != .wall && !item.isRug { Self.castShadow(model) }
        root.addChild(e)
        pieces[p.id] = e

        // ぽよんと登場
        var small = target
        small.scale = .init(repeating: 0.01)
        e.transform = small
        e.move(to: target, relativeTo: root, duration: 0.3, timingFunction: .easeOut)

        if let motion = model.availableAnimations.first {
            // 同じ種類のペットが同時に同じ動きをしないよう、開始をずらす
            let c = model.playAnimation(motion.repeat())
            c.time = .random(in: 0..<20)
        }
        if item.id == "clock" { updateClocks() }
    }

    private static func castShadow(_ e: Entity) {
        if e.components.has(ModelComponent.self) { e.components.set(GroundingShadowComponent(castsShadow: true)) }
        e.children.forEach(castShadow)
    }

    private func updateClocks() {
        let c = Calendar.current.dateComponents([.hour, .minute], from: .now)
        let minute = Float(c.minute ?? 0) / 60, hour = (Float((c.hour ?? 0) % 12) + minute) / 12
        for e in pieces.values {
            e.findEntity(named: "hourHand")?.orientation = .init(angle: -hour * 2 * .pi, axis: [0, 0, 1])
            e.findEntity(named: "minuteHand")?.orientation = .init(angle: -minute * 2 * .pi, axis: [0, 0, 1])
        }
    }

    /// 選んでいるもの・ドラッグ先のマスを床に示す(置けない場所は赤)
    private func updateMarker(_ store: RoomStore) {
        guard let p = store.piece(activeDrag?.id ?? store.selection), let item = Catalog.shared.item(p.itemID),
              case let .floor(_, _, turns) = activeDrag?.spot ?? p.spot else { marker.isEnabled = false; return }
        let spot = activeDrag?.spot ?? p.spot, f = Room.footprint(item, turns: turns)
        let ok = store.room.canPlace(item, at: spot, ignoring: p.id)
        var m = UnlitMaterial(color: ok ? .systemGreen : .systemRed)
        m.blending = .transparent(opacity: 0.45)
        marker.model?.materials = [m]
        marker.scale = [Float(f.w), 1, Float(f.d)]
        marker.position = Room.position(of: item, at: spot) + [0, 0.03, 0]
        marker.isEnabled = true
    }

    // MARK: 操作

    /// タップされたエンティティに対応する家具。床や壁なら nil
    func pieceID(of entity: Entity) -> UUID? { UUID(uuidString: entity.name) }

    /// `translation` は root 座標での移動量
    func drag(_ entity: Entity, by translation: SIMD3<Float>, store: RoomStore) {
        guard let id = pieceID(of: entity), let p = store.piece(id), let item = Catalog.shared.item(p.itemID) else { return }
        if activeDrag?.id != id {
            entity.stopAllAnimations(recursive: false)
            activeDrag = (id, Room.position(of: item, at: p.spot), p.spot)
            store.selection = id
        }
        guard let start = activeDrag?.start else { return }
        var turns = 0
        if case let .floor(_, _, t) = p.spot { turns = t }
        var pos = start + translation
        let spot = Room.nearestSpot(for: item, to: pos, turns: turns)
        activeDrag?.spot = spot
        if item.kind == .wall {
            // 壁にそわせて動かす
            pos = Room.position(of: item, at: spot)
            entity.orientation = .init(angle: Room.angle(at: spot), axis: [0, 1, 0])
        } else {
            let limit = Room.half - 0.3
            pos = [max(-limit, min(limit, pos.x)), 0.15, max(-limit, min(limit, pos.z))]
        }
        entity.position = pos
        updateMarker(store)
    }

    func endDrag(store: RoomStore) {
        guard let d = activeDrag else { return }
        activeDrag = nil
        store.move(d.id, to: d.spot)    // 置けなければ sync で元の場所へ戻る
        sync(store)
    }

    /// 選択中のものの真上(root の親の座標)。移動アニメーション中でも行き先を返す
    func toolPosition(for id: UUID?, store: RoomStore) -> SIMD3<Float>? {
        guard activeDrag == nil, let p = store.piece(id), let item = Catalog.shared.item(p.itemID),
              let e = pieces[p.id], let model = e.children.first else { return nil }
        let top = model.visualBounds(relativeTo: e).max.y
        return root.convert(position: Room.position(of: item, at: p.spot) + [0, top + 0.45, 0], to: root.parent)
    }
}
