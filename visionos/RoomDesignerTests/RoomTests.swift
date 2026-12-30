import Foundation
import RealityKit
import Testing
@testable import RoomDesigner

@MainActor
struct RoomTests {
    let catalog = Catalog.shared
    func item(_ id: String) -> Item { catalog.item(id)! }

    @Test func 素材がすべてそろっている() async throws {
        #expect(catalog.items.count == 33)
        for i in catalog.items {
            #expect(Bundle.main.url(forResource: "thumb_\(i.id)", withExtension: "png") != nil)
            let e = try await Entity(named: i.id, in: .main)
            #expect(e.visualBounds(relativeTo: nil).extents.max() > 0.2, "\(i.id)")
            #expect((i.kind == .pet) == !e.availableAnimations.isEmpty, "\(i.id)")
        }
    }

    @Test func 重なりと範囲外には置けずラグには重ねられる() {
        let room = Room.starter     // ベッドが (0,0)-(1,0)、ラグが (3,3)-(4,4)
        #expect(!room.canPlace(item("chair"), at: .floor(x: 1, z: 0, turns: 0)))
        #expect(room.canPlace(item("chair"), at: .floor(x: 3, z: 3, turns: 0)))
        #expect(!room.canPlace(item("sofa"), at: .floor(x: 7, z: 5, turns: 0)))
        #expect(room.canPlace(item("sofa"), at: .floor(x: 7, z: 5, turns: 1)))
        #expect(!room.canPlace(item("clock"), at: .wall(.back, slot: 2)))
        #expect(!room.canPlace(item("chair"), at: .wall(.back, slot: 3)))
    }

    @Test func 位置と置き場所を行き来できる() {
        for i in catalog.items {
            let spots: [Spot] = i.kind == .wall ? [.wall(.back, slot: 0), .wall(.back, slot: 7), .wall(.left, slot: 1), .wall(.left, slot: 7)]
                                                : [.floor(x: 0, z: 0, turns: 0), .floor(x: 5.25, z: 5.5, turns: 1)]
            for s in spots {
                var turns = 0
                if case let .floor(_, _, t) = s { turns = t }
                #expect(Room.nearestSpot(for: i, to: Room.position(of: i, at: s), turns: turns) == s, "\(i.id) \(s)")
            }
        }
    }

    @Test func ラグの中央にテーブルを置ける() {
        let table = item("table"), rug = item("rug"), center = Room.position(of: rug, at: .floor(x: 3, z: 3, turns: 0))
        let spot = Room.nearestSpot(for: table, to: center, turns: 0)
        #expect(spot == .floor(x: 3.5, z: 3.5, turns: 0))
        #expect(Room.position(of: table, at: spot) == center)
        var room = Room()
        room.pieces = [Piece(itemID: "rug", spot: .floor(x: 3, z: 3, turns: 0)), Piece(itemID: "table", spot: spot)]
        #expect(!room.canPlace(item("chair"), at: .floor(x: 4.25, z: 3.5, turns: 0)))
        #expect(room.canPlace(item("chair"), at: .floor(x: 4.5, z: 3.5, turns: 0)))
    }

    @Test func 満室になるまで置ける() {
        var room = Room()
        while let s = room.freeSpot(for: item("chair")) { room.pieces.append(Piece(itemID: "chair", spot: s)) }
        #expect(room.pieces.count == 64)
    }

    @Test func 操作が保存されて復元される() {
        let d = UserDefaults(suiteName: "test-\(UUID())")!
        let a = RoomStore(defaults: d)
        a.clear()
        a.add(item("bed"))
        let id = a.selection!
        #expect(a.move(id, to: .floor(x: 6, z: 7, turns: 0)))
        a.turn(id)      // はみ出さないよう奥へずらして回る
        #expect(a.piece(id)?.spot == .floor(x: 6, z: 6, turns: 1))
        #expect(!a.move(id, to: .floor(x: 8, z: 0, turns: 0)))
        a.setWallpaper(3)
        #expect(RoomStore(defaults: d).room == a.room)
    }
}
