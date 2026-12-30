import RealityKit
import UIKit

/// `RoomStore` の内容を RealityKit のエンティティに反映する。
/// root の子の座標は実寸(m)で、`Room` の座標と同じ。
/// ミニチュア表示では root を縮小し、中に入るときは等倍のまま立ち位置だけ動かす。
@MainActor
final class RoomScene {
    enum Mode { case miniature, inside }

    let root = Entity()
    let mode: Mode

    private static var prototypes: [String: Entity] = [:]
    private static var textures: [String: TextureResource] = [:]
    private var pieces: [UUID: Entity] = [:]
    private var shell = Entity()
    private var sides: [Spot.Side: Entity] = [:]
    private var walls: [ModelEntity] = []
    private var floor = ModelEntity(), ceiling = ModelEntity()
    private var marker = ModelEntity()
    private var shown: (size: Int, wallpaper: Int, flooring: Int, ceiling: Int)?
    private var activeDrag: (id: UUID, start: SIMD3<Float>, spot: Spot)?
    private var clockTask: Task<Void, Never>?

    /// ミニチュアを見ている向き。手前の壁を隠してのぞきこめるようにする
    var hiddenSides: Set<Spot.Side> = [.front, .right]

    init(mode: Mode) {
        self.mode = mode
        marker = ModelEntity(mesh: .generatePlane(width: 1, depth: 1, cornerRadius: 0.12))
        marker.isEnabled = false
        root.addChild(shell)
        root.addChild(marker)
        if mode == .miniature { root.orientation = .init(angle: -.pi / 4, axis: [0, 1, 0]) }   // 部屋のかどを奥に
        clockTask = Task { [weak self] in
            while !Task.isCancelled, self != nil {
                self?.updateClocks()
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    // MARK: 準備

    /// 素材の読み込み。2回目からは何もしない
    static func load() async throws {
        guard textures.isEmpty else { return }
        let catalog = Catalog.shared
        for item in catalog.items {
            prototypes[item.id] = try await Entity(named: item.id, in: .main)
        }
        var loaded: [String: TextureResource] = [:]
        let names = catalog.walls.indices.map { "walls_\($0).jpg" } + catalog.floors.indices.map { "floors_\($0).jpg" }
            + catalog.ceilings.indices.map { "ceilings_\($0).jpg" } + ["edge.png"]
        for name in names {
            let url = Bundle.main.url(forResource: name, withExtension: nil)!
            loaded[name] = try await TextureResource(contentsOf: url, options: .init(semantic: .color))
        }
        textures = loaded
    }

    private func buildShell(_ room: Room) {
        shell.removeFromParent()
        shell = Entity()
        root.addChild(shell)
        let n = Float(room.size), half = room.half, h = Room.height, t: Float = 0.15
        let trim = SimpleMaterial(color: .init(red: 1, green: 0.98, blue: 0.95, alpha: 1), roughness: 0.7, isMetallic: false)
        let wood = SimpleMaterial(color: .init(red: 0.72, green: 0.52, blue: 0.32, alpha: 1), roughness: 0.7, isMetallic: false)
        func box(_ size: SIMD3<Float>, _ at: SIMD3<Float>, _ m: SimpleMaterial, in parent: Entity) {
            let e = ModelEntity(mesh: .generateBox(size: size), materials: [m])
            e.position = at
            parent.addChild(e)
        }

        // 模様の面は内側から 1cm 浮かせ、うしろに厚みの箱を置く
        box([n + t * 2, 0.3, n + t * 2], [0, -0.16, 0], wood, in: shell)
        floor = surface([-half, 0, half], [n, 0, 0], [0, 0, -n], in: shell)
        floor.components.set(GroundingShadowComponent(castsShadow: false, receivesShadow: true))

        walls = []
        for side in Spot.Side.allCases {
            let e = Entity()
            e.orientation = .init(angle: side.angle, axis: [0, 1, 0])
            shell.addChild(e)
            sides[side] = e
            box([n + (side.outward.x == 0 ? t * 2 : 0), h, t], [0, h / 2, -half - t / 2 - 0.01], trim, in: e)
            walls.append(surface([-half, 0, -half], [n, 0, 0], [0, h, 0], in: e))
            box([n, 0.09, 0.02], [0, 0.045, -half + 0.012], trim, in: e)            // 巾木
            box([n, 0.06, 0.05], [0, h - 0.03, -half + 0.027], trim, in: e)         // 廻り縁
        }

        if mode == .inside {
            ceiling = surface([-half, h, -half], [n, 0, 0], [0, 0, n], in: shell)
            let base = ModelEntity(mesh: .generateCylinder(height: 0.03, radius: 0.32), materials: [trim])
            base.position = [0, h - 0.015, 0]
            var glow = PhysicallyBasedMaterial()
            glow.baseColor = .init(tint: .white)
            glow.emissiveColor = .init(color: .init(red: 1, green: 0.92, blue: 0.76, alpha: 1))
            glow.emissiveIntensity = 1
            let lamp = ModelEntity(mesh: .generateCylinder(height: 0.08, radius: 0.28), materials: [glow])
            lamp.position = [0, h - 0.07, 0]
            let light = Entity()
            light.components.set(PointLightComponent(color: .init(red: 1, green: 0.91, blue: 0.78, alpha: 1), intensity: 12_000, attenuationRadius: 12))
            light.position = [0, h - 0.4, 0]
            for e in [base, lamp, light] { shell.addChild(e) }
        }
    }

    /// 模様を貼る長方形。UV は実寸(m)なので、部屋の広さが変わっても模様の大きさは変わらない。
    /// ふちの陰と、なにもない所のタップを受ける当たり判定もつける
    private func surface(_ o: SIMD3<Float>, _ u: SIMD3<Float>, _ v: SIMD3<Float>, in parent: Entity) -> ModelEntity {
        func quad(_ o: SIMD3<Float>, uv: SIMD2<Float>) -> ModelEntity {
            var d = MeshDescriptor()
            d.positions = .init([o, o + u, o + u + v, o + v])
            d.normals = .init(Array(repeating: normalize(cross(u, v)), count: 4))
            d.textureCoordinates = .init([[0, 0], [uv.x, 0], [uv.x, uv.y], [0, uv.y]])
            d.primitives = .triangles([0, 1, 2, 0, 2, 3])
            return ModelEntity(mesh: try! .generate(from: [d]))
        }
        let e = quad(o, uv: [length(u), length(v)])
        e.components.set(InputTargetComponent())
        let b = e.model!.mesh.bounds
        e.components.set(CollisionComponent(shapes: [.generateBox(size: b.extents + 0.01).offsetBy(translation: b.center)]))

        let shade = quad(o + normalize(cross(u, v)) * 0.006, uv: [1, 1])
        if let edge = Self.textures["edge.png"] {
            var m = UnlitMaterial(texture: edge)
            m.blending = .transparent(opacity: 1)
            shade.model?.materials = [m]
            e.addChild(shade)
        }
        parent.addChild(e)
        return e
    }

    /// ミニチュアをボリュームの底に収める
    func fit(to bounds: BoundingBox, room: Room) {
        let e = bounds.extents
        guard mode == .miniature, e.min() > 0 else { return }
        let diagonal = (Float(room.size) + 0.3) * Float(2).squareRoot()
        let scale = min(e.x / diagonal, e.z / diagonal, e.y / 3) * 0.97
        root.scale = .init(repeating: scale)
        root.position = [bounds.center.x, bounds.min.y + 0.32 * scale, bounds.center.z]
    }

    /// 部屋の中で (x, z) の近くに立つ。空間の原点が自分の足もとなので、部屋のほうを動かす
    func stand(near x: Float, _ z: Float, room: Room) {
        root.position = -room.standingPoint(near: x, z)
    }

    // MARK: 状態の反映

    func sync(_ store: RoomStore) {
        guard !Self.textures.isEmpty else { return }
        let room = store.room, catalog = Catalog.shared
        if shown == nil || shown! != (room.size, room.wallpaper, room.flooring, room.ceiling) {
            if shown?.size != room.size { buildShell(room) }
            shown = (room.size, room.wallpaper, room.flooring, room.ceiling)
            let paper = pattern("walls_\(room.wallpaper).jpg", catalog.walls[room.wallpaper], roughness: 0.95)
            for w in walls { w.model?.materials = [paper] }
            floor.model?.materials = [pattern("floors_\(room.flooring).jpg", catalog.floors[room.flooring], roughness: 0.5)]
            ceiling.model?.materials = [pattern("ceilings_\(room.ceiling).jpg", catalog.ceilings[room.ceiling], roughness: 0.95, glow: 0.35)]
        }

        let ids = Set(room.pieces.map(\.id))
        for (id, e) in pieces where !ids.contains(id) {
            e.removeFromParent()
            pieces[id] = nil
        }
        for p in room.pieces where p.id != activeDrag?.id {
            guard let item = Catalog.shared.item(p.itemID) else { continue }
            let target = Transform(rotation: .init(angle: Room.angle(at: p.spot), axis: [0, 1, 0]),
                                   translation: room.position(of: item, at: p.spot))
            if let e = pieces[p.id] {
                if distance(e.position, target.translation) > 0.001 || abs(dot(e.orientation.vector, target.rotation.vector)) < 0.9999 {
                    e.move(to: target, relativeTo: root, duration: 0.25, timingFunction: .easeOut)
                }
            } else {
                spawn(p, item, at: target)
            }
        }
        for (side, e) in sides { e.isEnabled = isVisible(side) }
        for p in room.pieces {
            if case let .wall(side, _) = p.spot { pieces[p.id]?.isEnabled = p.id == activeDrag?.id || isVisible(side) }
        }
        updateMarker(store)
    }

    private func isVisible(_ side: Spot.Side) -> Bool { mode == .inside || !hiddenSides.contains(side) }

    private func pattern(_ name: String, _ size: Surface, roughness: Float, glow: Float = 0) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        if let t = Self.textures[name] {
            m.baseColor = .init(texture: .init(t))
            if glow > 0 {
                m.emissiveColor = .init(texture: .init(t))
                m.emissiveIntensity = glow
            }
        }
        m.textureCoordinateTransform = .init(scale: [1 / size.width, 1 / size.height])
        m.roughness = .init(floatLiteral: roughness)
        m.metallic = 0
        return m
    }

    private func spawn(_ p: Piece, _ item: Item, at target: Transform) {
        guard let model = Self.prototypes[item.id]?.clone(recursive: true) else { return }
        let bounds = model.visualBounds(relativeTo: nil)
        let e = Entity()
        e.name = p.id.uuidString
        e.addChild(model)
        e.components.set(InputTargetComponent())
        e.components.set(HoverEffectComponent())
        e.components.set(CollisionComponent(shapes: [.generateBox(size: max(bounds.extents, .init(repeating: 0.3)))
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
        marker.scale = [f.w, 1, f.d]
        marker.position = store.room.position(of: item, at: spot) + [0, 0.03, 0]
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
            activeDrag = (id, store.room.position(of: item, at: p.spot), p.spot)
            store.selection = id
        }
        guard let start = activeDrag?.start else { return }
        var turns = 0
        if case let .floor(_, _, t) = p.spot { turns = t }
        var pos = start + translation
        let spot = store.room.nearestSpot(for: item, to: pos, turns: turns)
        activeDrag?.spot = spot
        if item.kind == .wall {
            // 壁にそわせて動かす
            pos = store.room.position(of: item, at: spot)
            entity.orientation = .init(angle: Room.angle(at: spot), axis: [0, 1, 0])
        } else {
            let limit = store.room.half - 0.3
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
        return root.convert(position: store.room.position(of: item, at: p.spot) + [0, top + (mode == .inside ? 0.2 : 0.45), 0], to: root.parent)
    }
}
