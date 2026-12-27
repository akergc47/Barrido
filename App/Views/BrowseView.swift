import SwiftUI

struct BrowseView: View {
    @EnvironmentObject private var library: Library
    @State private var selected: Set<String> = []
    @State private var picking = false
    @State private var viewing: MediaItem?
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
                .modifier(DragSelecting(list: list, selected: $selected, spacing: 6))
            }
            }
            if !chosen.isEmpty {
                let free = chosen.filter { !library.isProtected($0) }
                if free.isEmpty {
                    Button("Quitar protección a \(chosen.count)") {
                        library.unprotect(chosen)
                        selected = []
                    }
                    .buttonStyle(PillButtonStyle(fill: library.accent.color))
                } else {
                    HStack(spacing: 10) {
                        Button("Proteger \(free.count)") {
                            library.protect(free)
                            selected = []
                        }
                        .buttonStyle(PillButtonStyle(fill: .keep))
                        Button("Borrar \(free.count)") {
                            library.mark(free, .drop)
                            selected = []
                            library.tab = .review
                        }
                        .buttonStyle(PillButtonStyle(fill: .drop))
                    }
                    Text("\(Fmt.size(library.bytes(free))) · «Borrar» los manda primero a «Por borrar»")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Color.screen)
        .onChange(of: library.filter) { _, _ in selected = [] }
        .onChange(of: library.hiddenKind) { _, _ in selected = [] }
        .onChange(of: library.protectFavorites) { _, _ in selected = [] }
        .onChange(of: library.hiddenUnlocked) { _, _ in selected = [] }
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
            .overlay(alignment: .topLeading) {
                if library.isProtected(item) {
                    Image(systemName: "lock.shield.fill")
                        .font(.footnote)
                        .foregroundStyle(.white)
                        .padding(5)
                        .background(Color.keep, in: Circle())
                        .padding(4)
                        .accessibilityLabel("Protegido")
                }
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
