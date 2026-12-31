import SwiftUI

struct ReviewView: View {
    @EnvironmentObject private var library: Library
    @State private var viewing: MediaItem?
    @State private var selected: Set<String> = []
    @State private var finalReview = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        let trash = library.trash
        let chosen = trash.filter { selected.contains($0.id) }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Por borrar").font(.title.weight(.heavy))
                Spacer()
                if !trash.isEmpty {
                    Button(chosen.count == trash.count ? "Quitar selección" : "Seleccionar todo") {
                        selected = chosen.count == trash.count ? [] : Set(trash.map(\.id))
                    }
                    .font(.subheadline.weight(.bold))
                    .frame(minHeight: 44)
                }
            }
            HStack {
                Text(Fmt.size(library.bytes(trash))).font(.title.weight(.heavy))
                Spacer()
                Text("\(trash.count) elementos").font(.subheadline.weight(.bold)).foregroundStyle(.secondary)
            }
            .padding(18)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 24))
            if trash.isEmpty {
                ContentUnavailableView("Nada por borrar", systemImage: "trash",
                                       description: Text("Desliza a la izquierda lo que ya no quieras."))
            } else {
                Text("Toca o desliza de lado para elegir los que no quieres borrar.")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(trash) { item in
                            Thumb(item: item, marked: selected.contains(item.id))
                                .onTapGesture {
                                    if selected.contains(item.id) { selected.remove(item.id) }
                                    else { selected.insert(item.id) }
                                }
                                .onLongPressGesture(minimumDuration: 0.4) {
                                    if library.isLocked(item) {
                                        Task { await library.unlockHidden() }
                                    } else {
                                        viewing = item
                                    }
                                }
                                .accessibilityAddTraits(selected.contains(item.id) ? [.isButton, .isSelected] : .isButton)
                        }
                    }
                    .modifier(DragSelecting(list: trash, selected: $selected, spacing: 8))
                }
                if chosen.isEmpty {
                    Button("Revisar y borrar \(trash.count)") { finalReview = true }
                        .buttonStyle(PillButtonStyle(fill: .drop))
                } else {
                    HStack(spacing: 10) {
                        Button("Rescatar \(chosen.count)") {
                            library.clear(chosen)
                            selected = []
                        }
                        .buttonStyle(PillButtonStyle(fill: library.accent.color))
                        Button("Proteger \(chosen.count)") {
                            library.protect(chosen)
                            selected = []
                        }
                        .buttonStyle(PillButtonStyle(fill: .keep))
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.screen)
        .fullScreenCover(item: $viewing) { FullScreenView(item: $0) }
        .fullScreenCover(isPresented: $finalReview) { FinalReviewView() }
    }
}
