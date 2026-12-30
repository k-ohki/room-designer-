import SwiftUI

/// ボリュームの手前に出るカタログ
struct CatalogPanel: View {
    private enum Tab: String, CaseIterable {
        case furniture = "かぐ", pet = "ペット", wall = "かざり", wallpaper = "かべ", flooring = "ゆか", ceiling = "天井", size = "広さ"
    }

    let store: RoomStore
    @State private var tab = Tab.furniture
    @State private var isConfirmingClear = false
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 16) {
                Picker("カタログ", selection: $tab) {
                    ForEach(Tab.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                if isConfirmingClear {
                    Button("空っぽにする", role: .destructive) { store.clear(); isConfirmingClear = false }
                    Button("やめる") { isConfirmingClear = false }
                } else {
                    Button("やり直す") { isConfirmingClear = true }
                    Button("なかに入る", systemImage: "door.left.hand.open") { enter() }
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) { cards }
            }
            .frame(height: 118)
            if let message = store.message {
                Text(message).font(.callout)
            }
        }
        .padding(18)
        .frame(width: 960)
        .glassBackgroundEffect()
    }

    /// 等倍の部屋へ。ミニチュアは中に入っているあいだ閉じ、出たときに InsideView が開き直す
    private func enter() {
        store.selection = nil
        Task {
            if case .opened = await openImmersiveSpace(id: RoomDesignerApp.insideID) {
                dismissWindow(id: RoomDesignerApp.miniatureID)
            } else {
                store.message = "部屋に入れなかったよ。もう一度ためしてね"
            }
        }
    }

    @ViewBuilder private var cards: some View {
        switch tab {
        case .furniture: items(.furniture)
        case .pet: items(.pet)
        case .wall: items(.wall)
        case .wallpaper: swatches(Catalog.shared.walls, "walls", store.room.wallpaper, store.setWallpaper)
        case .flooring: swatches(Catalog.shared.floors, "floors", store.room.flooring, store.setFlooring)
        case .ceiling: swatches(Catalog.shared.ceilings, "ceilings", store.room.ceiling, store.setCeiling)
        case .size:
            ForEach(Catalog.shared.sizes, id: \.meters) { size in
                Button(size.name) { store.setSize(size.meters) }
                    .tint(size.meters == store.room.size ? .green : nil)
            }
        }
    }

    private func items(_ kind: Item.Kind) -> some View {
        ForEach(Catalog.shared.items(of: kind)) { item in
            card(item.name, image: "thumb_\(item.id).png", isOn: false) { store.add(item) }
        }
    }

    private func swatches(_ list: [Surface], _ prefix: String, _ current: Int, _ pick: @escaping @MainActor (Int) -> Void) -> some View {
        ForEach(list.indices, id: \.self) { i in
            card(list[i].name, image: "\(prefix)_\(i).jpg", isOn: i == current) { pick(i) }
        }
    }

    private func card(_ name: String, image: String, isOn: Bool, action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(uiImage: UIImage(named: image) ?? UIImage())
                    .resizable().scaledToFit()
                    .frame(width: 88, height: 70)
                    .clipShape(.rect(cornerRadius: 8))
                Text(name).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(width: 100, height: 104)
            .background(.white.opacity(isOn ? 0.35 : 0.08), in: .rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .buttonBorderShape(.roundedRectangle(radius: 16))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
