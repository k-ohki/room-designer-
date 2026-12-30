import SwiftUI

/// ボリュームの手前に出るカタログ
struct CatalogPanel: View {
    private enum Tab: String, CaseIterable {
        case furniture = "かぐ", pet = "ペット", wall = "かざり", wallpaper = "かべ", flooring = "ゆか"
    }

    let store: RoomStore
    @State private var tab = Tab.furniture
    @State private var isConfirmingClear = false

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
        .frame(width: 760)
        .glassBackgroundEffect()
    }

    @ViewBuilder private var cards: some View {
        switch tab {
        case .furniture: items(.furniture)
        case .pet: items(.pet)
        case .wall: items(.wall)
        case .wallpaper: swatches(Catalog.shared.walls, "wall", store.room.wallpaper, store.setWallpaper)
        case .flooring: swatches(Catalog.shared.floors, "floor", store.room.flooring, store.setFlooring)
        }
    }

    private func items(_ kind: Item.Kind) -> some View {
        ForEach(Catalog.shared.items(of: kind)) { item in
            card(item.name, image: "thumb_\(item.id).png", isOn: false) { store.add(item) }
        }
    }

    private func swatches(_ names: [String], _ prefix: String, _ current: Int, _ pick: @escaping @MainActor (Int) -> Void) -> some View {
        ForEach(names.indices, id: \.self) { i in
            card(names[i], image: "\(prefix)_\(i).jpg", isOn: i == current) { pick(i) }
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
