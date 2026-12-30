import Foundation
import Observation

/// 画面全体の状態。`room` が変わるたびに自動で保存する
@Observable
final class RoomStore {
    private static let key = "room-v1"

    private(set) var room: Room { didSet { save() } }
    var selection: UUID?
    var message: String?

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Room.self, from: $0) }
        room = saved ?? .starter
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(room), forKey: Self.key)
    }

    func piece(_ id: UUID?) -> Piece? { room.pieces.first { $0.id == id } }

    func add(_ item: Item) {
        guard let spot = room.freeSpot(for: item) else {
            message = "置ける場所がないみたい。なにかをしまってね"
            return
        }
        let piece = Piece(itemID: item.id, spot: spot)
        room.pieces.append(piece)
        selection = piece.id
        message = nil
    }

    /// 置けなければ何も変えずに false を返す
    @discardableResult
    func move(_ id: UUID, to spot: Spot) -> Bool {
        guard let i = room.pieces.firstIndex(where: { $0.id == id }),
              let item = Catalog.shared.item(room.pieces[i].itemID),
              room.canPlace(item, at: spot, ignoring: id) else {
            message = "そこには置けないよ。空いている場所にしてね"
            return false
        }
        room.pieces[i].spot = spot
        message = nil
        return true
    }

    func turn(_ id: UUID) {
        guard let p = piece(id), let item = Catalog.shared.item(p.itemID),
              case let .floor(x, z, turns) = p.spot else { return }
        // 中心を保って回す。だめなら左奥のかどを保って回す
        let next = (turns + 1) % 4, f = Room.footprint(item, turns: next), size = Float(room.size)
        let centered = room.nearestSpot(for: item, to: room.position(of: item, at: p.spot), turns: next)
        if !move(id, to: centered) {
            move(id, to: .floor(x: min(x, size - f.w), z: min(z, size - f.d), turns: next))
        }
    }

    func remove(_ id: UUID) {
        room.pieces.removeAll { $0.id == id }
        if selection == id { selection = nil }
    }

    func clear() {
        room.pieces = []
        selection = nil
        message = nil
    }

    func setWallpaper(_ i: Int) { room.wallpaper = i }
    func setFlooring(_ i: Int) { room.flooring = i }
    func setCeiling(_ i: Int) {
        room.ceiling = i
        message = "天井を変えたよ。「なかに入る」と見えるよ"
    }

    func setSize(_ meters: Int) {
        guard let resized = room.resized(to: meters) else {
            message = "家具が入りきらないみたい。いくつかしまってから変えてね"
            return
        }
        room = resized
        message = nil
    }
}
