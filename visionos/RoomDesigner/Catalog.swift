import Foundation

/// 置けるもの1種類。モデルは `<id>.usdz`、絵は `thumb_<id>.png`
struct Item: Codable, Identifiable {
    enum Kind: String, Codable { case furniture, pet, wall }
    let id: String
    let name: String
    let kind: Kind
    let width: Int      // 床で占めるマス数(1マス = 1m)
    let depth: Int
    let isRug: Bool     // ラグはほかの家具と重ねられる
    let wallHeight: Float
}

/// 壁紙・床・天井の模様。画像1枚が実寸で何メートル分かを持つ
struct Surface: Codable {
    let name: String
    let width: Float
    let height: Float
}

struct RoomSize: Codable {
    let meters: Int
    let name: String
}

/// `tools/export_assets.py` が Web 版から書き出した一覧
struct Catalog: Codable {
    let items: [Item]
    let walls: [Surface]        // 画像は walls_<番号>.jpg
    let floors: [Surface]       // 画像は floors_<番号>.jpg
    let ceilings: [Surface]     // 画像は ceilings_<番号>.jpg
    let sizes: [RoomSize]

    static let shared: Catalog = {
        let url = Bundle.main.url(forResource: "catalog", withExtension: "json")!
        return try! JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
    }()

    func item(_ id: String) -> Item? { items.first { $0.id == id } }
    func items(of kind: Item.Kind) -> [Item] { items.filter { $0.kind == kind } }
}
