import SwiftUI

struct ReviewView: View {
    @EnvironmentObject private var library: Library
    @State private var viewing: MediaItem?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        let trash = library.trash
        VStack(alignment: .leading, spacing: 12) {
            Text("Por borrar").font(.title.weight(.heavy))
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
                Text("Toca uno para rescatarlo. Mantén presionado para verlo completo.")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(trash) { item in
                            Thumb(item: item)
                                .onTapGesture { library.clear([item]) }
                                .onLongPressGesture(minimumDuration: 0.4) {
                                    if library.isLocked(item) {
                                        Task { await library.unlockHidden() }
                                    } else {
                                        viewing = item
                                    }
                                }
                                .accessibilityAddTraits(.isButton)
                                .accessibilityHint("Rescatar")
                        }
                    }
                }
                Button("Borrar \(trash.count) de una sola vez") {
                    Task { await library.deleteTrash() }
                }
                .buttonStyle(PillButtonStyle(fill: .drop))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.screen)
        .fullScreenCover(item: $viewing) { FullScreenView(item: $0) }
    }
}
