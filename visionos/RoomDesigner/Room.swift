import Foundation

/// 置き場所。床は左奥のマス番号と90度単位の向き、壁は左右どちらの面の何番目か
enum Spot: Codable, Equatable {
    enum Side: String, Codable { case back, left }
    case floor(x: Int, z: Int, turns: Int)
    case wall(Side, slot: Int)
}

struct Piece: Codable, Identifiable, Equatable {
    var id = UUID()
    let itemID: String
    var spot: Spot
}

/// 部屋の中身と配置ルール。表示には依存しない。
/// 座標は部屋の中心が原点、単位は m。x- が左の壁、z- が奥の壁(Web 版と同じ)
struct Room: Codable, Equatable {
    static let size = 8
    static let half = Float(size) / 2

    var pieces: [Piece] = []
    var wallpaper = 0
    var flooring = 0

    static let starter = Room(pieces: [
        Piece(itemID: "rug", spot: .floor(x: 3, z: 3, turns: 0)),
        Piece(itemID: "bed", spot: .floor(x: 0, z: 0, turns: 0)),
        Piece(itemID: "plant", spot: .floor(x: 7, z: 0, turns: 0)),
        Piece(itemID: "cat", spot: .floor(x: 4, z: 4, turns: 0)),
        Piece(itemID: "window", spot: .wall(.back, slot: 2)),
    ])

    /// 向きを考えた、床で占めるマス数
    static func footprint(_ item: Item, turns: Int) -> (w: Int, d: Int) {
        turns % 2 == 0 ? (item.width, item.depth) : (item.depth, item.width)
    }

    private static func cells(_ item: Item, _ x: Int, _ z: Int, _ turns: Int) -> Set<Int> {
        let f = footprint(item, turns: turns)
        return Set((x..<x + f.w).flatMap { cx in (z..<z + f.d).map { cx * size + $0 } })
    }

    /// `ignoring` は移動中の自分自身
    func canPlace(_ item: Item, at spot: Spot, ignoring: UUID? = nil) -> Bool {
        let others = pieces.filter { $0.id != ignoring }
        switch spot {
        case let .wall(_, slot):
            return item.kind == .wall && (0..<Self.size).contains(slot) && !others.contains { $0.spot == spot }
        case let .floor(x, z, turns):
            let f = Self.footprint(item, turns: turns)
            guard item.kind != .wall, x >= 0, z >= 0, x + f.w <= Self.size, z + f.d <= Self.size else { return false }
            if item.isRug { return true }
            let mine = Self.cells(item, x, z, turns)
            return !others.contains {
                guard case let .floor(ox, oz, ot) = $0.spot, let o = Catalog.shared.item($0.itemID), !o.isRug else { return false }
                return !mine.isDisjoint(with: Self.cells(o, ox, oz, ot))
            }
        }
    }

    /// 空いている場所のうち、いちばん部屋の中央に近いところ
    func freeSpot(for item: Item) -> Spot? {
        let all: [Spot]
        if item.kind == .wall {
            all = [Spot.Side.back, .left].flatMap { side in (0..<Self.size).map { .wall(side, slot: $0) } }
        } else {
            all = (0..<Self.size).flatMap { x in (0..<Self.size).map { .floor(x: x, z: $0, turns: 0) } }
        }
        func distance(_ s: Spot) -> Float {
            let p = Self.position(of: item, at: s)
            return p.x * p.x + p.z * p.z
        }
        return all.filter { canPlace(item, at: $0) }.min { distance($0) < distance($1) }
    }

    static func position(of item: Item, at spot: Spot) -> SIMD3<Float> {
        switch spot {
        case let .floor(x, z, turns):
            let f = footprint(item, turns: turns)
            return [Float(x) + Float(f.w) / 2 - half, 0, Float(z) + Float(f.d) / 2 - half]
        case let .wall(side, slot):
            let along = Float(slot) + 0.5 - half, face = 0.09 - half
            return side == .back ? [along, item.wallHeight, face] : [face, item.wallHeight, along]
        }
    }

    /// 縦軸まわりの向き(ラジアン)
    static func angle(at spot: Spot) -> Float {
        switch spot {
        case let .floor(_, _, turns): Float(turns) * .pi / 2
        case let .wall(side, _): side == .back ? 0 : .pi / 2
        }
    }

    /// ドラッグ中の位置から、いちばん近い置き場所を求める(ふさがっているかは見ない)
    static func nearestSpot(for item: Item, to p: SIMD3<Float>, turns: Int) -> Spot {
        func clamp(_ v: Float, _ upper: Int) -> Int { max(0, min(upper, Int(v.rounded()))) }
        if item.kind == .wall {
            return p.z <= p.x ? .wall(.back, slot: clamp(p.x + half - 0.5, size - 1))
                              : .wall(.left, slot: clamp(p.z + half - 0.5, size - 1))
        }
        let f = footprint(item, turns: turns)
        return .floor(x: clamp(p.x + half - Float(f.w) / 2, size - f.w),
                      z: clamp(p.z + half - Float(f.d) / 2, size - f.d), turns: turns)
    }
}
