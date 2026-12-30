import Foundation
import RealityKit
import Testing
@testable import RoomDesigner

@MainActor
struct RoomTests {
    let catalog = Catalog.shared
    func item(_ id: String) -> Item { catalog.item(id)! }

    @Test func 素材がすべてそろっている() async throws {
        #expect(catalog.items.count == 34)
        for i in catalog.items {
            #expect(Bundle.main.url(forResource: "thumb_\(i.id)", withExtension: "png") != nil)
            let e = try await Entity(named: i.id, in: .main)
            #expect(e.visualBounds(relativeTo: nil).extents.max() > 0.1, "\(i.id)")
            #expect((i.kind == .pet) == !e.availableAnimations.isEmpty, "\(i.id)")
        }
    }

    @Test func 重なりと範囲外には置けずラグには重ねられる() {
        let room = Room.starter     // 6m四方。ベッドが (0,0)-(1,0)、ラグが (2,2)-(3,3)
        #expect(!room.canPlace(item("chair"), at: .floor(x: 1, z: 0, turns: 0)))
        #expect(room.canPlace(item("chair"), at: .floor(x: 2, z: 2, turns: 0)))
        #expect(!room.canPlace(item("sofa"), at: .floor(x: 5, z: 4, turns: 0)))
        #expect(room.canPlace(item("sofa"), at: .floor(x: 5, z: 4, turns: 1)))
        #expect(!room.canPlace(item("clock"), at: .wall(.back, slot: 2)))
        #expect(!room.canPlace(item("chair"), at: .wall(.back, slot: 3)))
    }

    @Test func 位置と置き場所を行き来できる() {
        let room = Room()
        for i in catalog.items {
            let spots: [Spot] = i.kind == .wall ? Spot.Side.allCases.flatMap { [.wall($0, slot: 0), .wall($0, slot: 5)] }
                                                : [.floor(x: 0, z: 0, turns: 0), .floor(x: 3.25, z: 3.5, turns: 1)]
            for s in spots {
                var turns = 0
                if case let .floor(_, _, t) = s { turns = t }
                #expect(room.nearestSpot(for: i, to: room.position(of: i, at: s), turns: turns) == s, "\(i.id) \(s)")
            }
        }
    }

    @Test func ラグの中央にテーブルを置ける() {
        let table = item("table"), rug = item("rug"), center = Room().position(of: rug, at: .floor(x: 3, z: 3, turns: 0))
        let spot = Room().nearestSpot(for: table, to: center, turns: 0)
        #expect(spot == .floor(x: 3.5, z: 3.5, turns: 0))
        #expect(Room().position(of: table, at: spot) == center)
        var room = Room()
        room.pieces = [Piece(itemID: "rug", spot: .floor(x: 3, z: 3, turns: 0)), Piece(itemID: "table", spot: spot)]
        #expect(!room.canPlace(item("chair"), at: .floor(x: 4.25, z: 3.5, turns: 0)))
        #expect(room.canPlace(item("chair"), at: .floor(x: 4.5, z: 3.5, turns: 0)))
    }

    @Test func 満室になるまで置ける() {
        var room = Room()
        while let s = room.freeSpot(for: item("chair")) { room.pieces.append(Piece(itemID: "chair", spot: s)) }
        #expect(room.pieces.count == 36)
    }

    @Test func 操作が保存されて復元される() {
        let d = UserDefaults(suiteName: "test-\(UUID())")!
        let a = RoomStore(defaults: d)
        a.clear()
        a.add(item("bed"))
        let id = a.selection!
        #expect(a.move(id, to: .floor(x: 4, z: 5, turns: 0)))
        a.turn(id)      // 中心を保って回り、はみ出す分だけ奥へずれる
        #expect(a.piece(id)?.spot == .floor(x: 4.5, z: 4, turns: 1))
        #expect(!a.move(id, to: .floor(x: 8, z: 0, turns: 0)))
        a.setWallpaper(3)
        #expect(RoomStore(defaults: d).room == a.room)
    }

    @Test func 広さを変えても中心からの位置が保たれる() {
        var room = Room(size: 8)
        room.pieces = [Piece(itemID: "table", spot: .floor(x: 3.5, z: 3.5, turns: 0)), Piece(itemID: "plant", spot: .floor(x: 7, z: 0, turns: 0)),
                       Piece(itemID: "art", spot: .wall(.left, slot: 7))]
        let small = room.resized(to: 6)
        #expect(small?.pieces.map(\.spot) == [.floor(x: 2.5, z: 2.5, turns: 0), .floor(x: 5, z: 0, turns: 0), .wall(.left, slot: 5)])
        room.pieces = []
        while let s = room.freeSpot(for: item("chair")) { room.pieces.append(Piece(itemID: "chair", spot: s)) }
        #expect(room.resized(to: 4) == nil)
    }

    @Test func 家具を避けて立つ() {
        var room = Room()
        #expect(room.standingPoint(near: 0, 0) == .zero)
        room.pieces = [Piece(itemID: "table", spot: .floor(x: 2.5, z: 2.5, turns: 0))]
        let p = room.standingPoint(near: 0, 0)
        #expect(max(abs(p.x), abs(p.z)) >= 1)
    }

    /// VR で違和感が出ないよう、代表的なものの実寸を固定する
    @Test func 実寸になっている() async throws {
        let heights: [String: ClosedRange<Float>] = ["door": 1.95...2.15, "chair": 0.8...1.1, "table": 0.7...1.1, "shelf": 1.5...2, "cat": 0.35...0.6, "hamster": 0.1...0.25]
        for (id, range) in heights {
            let e = try await Entity(named: id, in: .main)
            #expect(range.contains(e.visualBounds(relativeTo: nil).extents.y), "\(id)")
        }
    }
}
