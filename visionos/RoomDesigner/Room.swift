import Foundation

/// 置き場所。床は左奥のかどの位置(マス)と90度単位の向き、壁はどの面の何番目か
enum Spot: Codable, Equatable {
    enum Side: String, Codable, CaseIterable {
        case back, left, front, right

        /// 部屋の中心から見た壁の方向
        var outward: SIMD2<Float> {
            switch self {
            case .back: [0, -1]
            case .left: [-1, 0]
            case .front: [0, 1]
            case .right: [1, 0]
            }
        }

        /// 部屋の内側を向く角度(縦軸まわり、ラジアン)
        var angle: Float {
            switch self {
            case .back: 0
            case .left: .pi / 2
            case .front: .pi
            case .right: -.pi / 2
            }
        }
    }
    case floor(x: Float, z: Float, turns: Int)
    case wall(Side, slot: Int)
}

struct Piece: Codable, Identifiable, Equatable {
    var id = UUID()
    let itemID: String
    var spot: Spot
}

/// 部屋の中身と配置ルール。表示には依存しない。
/// 座標は部屋の中心が原点、単位は実寸の m。x- が左の壁、z- が奥の壁(Web 版と同じ)
struct Room: Codable, Equatable {
    static let height: Float = 2.5  // 天井の高さ
    static let step: Float = 0.25   // 家具を置ける細かさ(マス)

    var size = 6                    // 1辺の長さ(m)
    var pieces: [Piece] = []
    var wallpaper = 0
    var flooring = 0
    var ceiling = 0

    var half: Float { Float(size) / 2 }

    static let starter = Room(pieces: [
        Piece(itemID: "rug", spot: .floor(x: 2, z: 2, turns: 0)),
        Piece(itemID: "bed", spot: .floor(x: 0, z: 0, turns: 0)),
        Piece(itemID: "plant", spot: .floor(x: 5, z: 0, turns: 0)),
        Piece(itemID: "cat", spot: .floor(x: 3, z: 3, turns: 0)),
        Piece(itemID: "window", spot: .wall(.back, slot: 2)),
        Piece(itemID: "window", spot: .wall(.left, slot: 3)),
        Piece(itemID: "door", spot: .wall(.right, slot: 4)),
        Piece(itemID: "art", spot: .wall(.front, slot: 2)),
    ])

    /// 向きを考えた、床で占めるマス数
    static func footprint(_ item: Item, turns: Int) -> (w: Float, d: Float) {
        let w = Float(item.width), d = Float(item.depth)
        return turns % 2 == 0 ? (w, d) : (d, w)
    }

    /// `ignoring` は移動中の自分自身
    func canPlace(_ item: Item, at spot: Spot, ignoring: UUID? = nil) -> Bool {
        let others = pieces.filter { $0.id != ignoring }
        switch spot {
        case let .wall(_, slot):
            return item.kind == .wall && (0..<size).contains(slot) && !others.contains { $0.spot == spot }
        case let .floor(x, z, turns):
            let f = Self.footprint(item, turns: turns)
            guard item.kind != .wall, x >= 0, z >= 0, x + f.w <= Float(size), z + f.d <= Float(size) else { return false }
            if item.isRug { return true }
            return !others.contains {
                guard case let .floor(ox, oz, ot) = $0.spot, let o = Catalog.shared.item($0.itemID), !o.isRug else { return false }
                let g = Self.footprint(o, turns: ot)
                return x < ox + g.w && ox < x + f.w && z < oz + g.d && oz < z + f.d
            }
        }
    }

    /// 空いている場所のうち、いちばん部屋の中央に近いところ
    func freeSpot(for item: Item) -> Spot? {
        let all: [Spot]
        if item.kind == .wall {
            all = Spot.Side.allCases.flatMap { side in (0..<size).map { .wall(side, slot: $0) } }
        } else {
            all = (0..<size).flatMap { x in (0..<size).map { .floor(x: Float(x), z: Float($0), turns: 0) } }
        }
        func distance(_ s: Spot) -> Float {
            let p = position(of: item, at: s)
            return p.x * p.x + p.z * p.z
        }
        return all.filter { canPlace(item, at: $0) }.min { distance($0) < distance($1) }
    }

    func position(of item: Item, at spot: Spot) -> SIMD3<Float> {
        switch spot {
        case let .floor(x, z, turns):
            let f = Self.footprint(item, turns: turns)
            return [x + f.w / 2 - half, 0, z + f.d / 2 - half]
        case let .wall(side, slot):
            let along = Float(slot) + 0.5 - half, face = side.outward * (half - 0.09)
            return [face.x == 0 ? along : face.x, item.wallHeight, face.y == 0 ? along : face.y]
        }
    }

    /// 縦軸まわりの向き(ラジアン)
    static func angle(at spot: Spot) -> Float {
        switch spot {
        case let .floor(_, _, turns): Float(turns) * .pi / 2
        case let .wall(side, _): side.angle
        }
    }

    /// ドラッグ中の位置から、いちばん近い置き場所を求める(ふさがっているかは見ない)
    func nearestSpot(for item: Item, to p: SIMD3<Float>, turns: Int) -> Spot {
        if item.kind == .wall {
            // いちばん近い壁
            func reach(_ s: Spot.Side) -> Float { s.outward.x * p.x + s.outward.y * p.z }
            let side = Spot.Side.allCases.max { reach($0) < reach($1) } ?? .back
            let along = side.outward.x == 0 ? p.x : p.z
            return .wall(side, slot: max(0, min(size - 1, Int((along + half - 0.5).rounded()))))
        }
        let f = Self.footprint(item, turns: turns)
        func snap(_ v: Float, _ length: Float) -> Float {
            max(0, min(Float(size) - length, ((v + half - length / 2) / Self.step).rounded() * Self.step))
        }
        return .floor(x: snap(p.x, f.w), z: snap(p.z, f.d), turns: turns)
    }

    /// 広さを変えた部屋。中心からの位置を保ち、はみ出すものは近くの空きへ移す。入りきらなければ nil
    func resized(to newSize: Int) -> Room? {
        var new = self
        new.size = newSize
        new.pieces = []
        let shift = Float(newSize - size) / 2
        for p in pieces {
            guard let item = Catalog.shared.item(p.itemID) else { continue }
            var best: Spot?
            var bestDistance = Float.infinity
            func consider(_ spot: Spot, _ distance: Float) {
                guard distance < bestDistance, new.canPlace(item, at: spot) else { return }
                best = spot
                bestDistance = distance
            }
            switch p.spot {
            case let .floor(x, z, turns):
                let tx = x + shift, tz = z + shift
                consider(.floor(x: tx, z: tz, turns: turns), 0)
                for a in stride(from: Float(0), to: Float(newSize), by: 0.5) {
                    for b in stride(from: Float(0), to: Float(newSize), by: 0.5) {
                        let dx = a - tx, dz = b - tz
                        consider(.floor(x: a, z: b, turns: turns), dx * dx + dz * dz)
                    }
                }
            case let .wall(side, slot):
                for s in Spot.Side.allCases {
                    for i in 0..<newSize {
                        let away = abs(Float(i - slot) - shift)
                        consider(.wall(s, slot: i), s == side ? away : away + 99)   // できるだけ同じ壁に
                    }
                }
            }
            guard let best else { return nil }
            new.pieces.append(Piece(id: p.id, itemID: p.itemID, spot: best))
        }
        return new
    }

    /// (x, z) にいちばん近い、家具とぶつからずに立てる場所
    func standingPoint(near x: Float, _ z: Float) -> SIMD3<Float> {
        let body = Item(id: "", name: "", kind: .furniture, width: 1, depth: 1, isRug: false, wallHeight: 0)
        var best = SIMD3<Float>(0, 0, half - 0.5)
        var bestDistance = Float.infinity
        for a in stride(from: Float(0), through: Float(size) - 1, by: 0.25) {
            for b in stride(from: Float(0), through: Float(size) - 1, by: 0.25) {
                let p = SIMD3<Float>(a + 0.5 - half, 0, b + 0.5 - half)
                let dx = p.x - x, dz = p.z - z, d = dx * dx + dz * dz
                if d < bestDistance, canPlace(body, at: .floor(x: a, z: b, turns: 0)) { best = p; bestDistance = d }
            }
        }
        return best
    }
}
