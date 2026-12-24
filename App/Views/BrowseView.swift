import SwiftUI

struct BrowseView: View {
    @EnvironmentObject private var library: Library
    @State private var selected: Set<String> = []
    @State private var picking = false
    @State private var viewing: MediaItem?
    // Estado mientras se arrastra el dedo.
    @State private var dragStart = 0
    @State private var dragAdds = true
    @State private var before: Set<String> = []

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)

    var body: some View {
        let list = library.currentMatching
            .filter { library.decisions[$0.id] != .drop && !library.isLocked($0) }
            .sorted { $0.bytes > $1.bytes }
        let chosen = list.filter { selected.contains($0.id) }

        VStack(spacing: 12) {
            HStack {
                Text("Explorar").font(.title.weight(.heavy))
                Spacer()
                Button(!list.isEmpty && chosen.count == list.count ? "Quitar selección" : "Seleccionar todo") {
                    selected = chosen.count == list.count ? [] : Set(list.map(\.id))
                }
                .font(.subheadline.weight(.bold))
                .frame(minHeight: 44)
            }
            FilterBar(picking: $picking)
            if library.filter == .hidden && library.hiddenUnlocked {
                HiddenKindBar()
            }
            Text("Desliza el dedo de lado para seleccionar varias. Mantén presionado para ver una.")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if library.filter == .hidden && !library.hiddenUnlocked {
                LockedHiddenView()
            } else if library.filter == .hidden && !library.loading && library.matching(.hidden).isEmpty {
                NoHiddenView()
            } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(list) { item in
                        Thumb(item: item, marked: selected.contains(item.id))
                            .onTapGesture {
                                if selected.contains(item.id) { selected.remove(item.id) }
                                else { selected.insert(item.id) }
                            }
                            .onLongPressGesture(minimumDuration: 0.4) { viewing = item }
                            .accessibilityAddTraits(selected.contains(item.id) ? [.isButton, .isSelected] : .isButton)
                    }
                }
                .background(
                    DragSelect(count: list.count, columns: 3, spacing: 6,
                               began: { index in
                                   guard list.indices.contains(index) else { return }
                                   before = selected
                                   dragStart = index
                                   dragAdds = !selected.contains(list[index].id)
                                   select(list, to: index)
                               },
                               moved: { index in select(list, to: index) })
                )
            }
            }
            if !chosen.isEmpty {
                Button("Mandar \(chosen.count) a «Por borrar» · \(Fmt.size(library.bytes(chosen)))") {
                    library.mark(chosen, .drop)
                    selected = []
                    library.tab = .review
                }
                .buttonStyle(PillButtonStyle(fill: .drop))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Color.screen)
        .onChange(of: library.filter) { _, _ in selected = [] }
        .onChange(of: library.hiddenKind) { _, _ in selected = [] }
        .onChange(of: library.protectFavorites) { _, _ in selected = [] }
        .sheet(isPresented: $picking) { FilterSheet() }
        .fullScreenCover(item: $viewing) { FullScreenView(item: $0) }
    }

    /// Todo lo que hay entre donde empezó el dedo y donde va; al regresar, se deshace.
    private func select(_ list: [MediaItem], to index: Int) {
        guard list.indices.contains(index), list.indices.contains(dragStart) else { return }
        let range = list[min(dragStart, index)...max(dragStart, index)].map(\.id)
        selected = dragAdds ? before.union(range) : before.subtracting(range)
    }
}

struct Thumb: View {
    @EnvironmentObject private var library: Library
    let item: MediaItem
    var marked = false

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if library.isLocked(item) {
                    ZStack {
                        Color.card
                        Image(systemName: "lock.fill").font(.title2).foregroundStyle(.secondary)
                    }
                } else {
                    AssetImage(asset: item.asset, side: 300)
                }
            }
            .overlay(alignment: .bottomLeading) {
                Text(item.isVideo ? "\(Fmt.size(item.bytes)) · \(Fmt.clock(item.asset.duration))" : Fmt.size(item.bytes))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 7))
                    .padding(5)
            }
            .overlay(alignment: .topTrailing) {
                if marked {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.white, library.accent.color)
                        .padding(5)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(library.accent.color, lineWidth: marked ? 4 : 0))
            .contentShape(RoundedRectangle(cornerRadius: 14))
    }
}
