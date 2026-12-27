import SwiftUI

struct SwipeView: View {
    @EnvironmentObject private var library: Library
    @State private var picking = false

    var body: some View {
        let deck = library.currentPending
        VStack(spacing: 12) {
            HStack {
                Text("Deslizar").font(.title2.weight(.heavy))
                Spacer()
                counter("\(library.trash.count) por borrar", .drop)
                counter("\(library.keptCount) guardados", .keep)
            }
            FilterBar(picking: $picking)
            if library.filter == .hidden && library.hiddenUnlocked {
                HiddenKindBar()
            }
            if library.filter == .hidden && !library.hiddenUnlocked {
                LockedHiddenView()
            } else if library.filter == .hidden && !library.loading && library.matching(.hidden).isEmpty {
                NoHiddenView()
            } else if library.filter == .saved || (library.filter == .hidden && library.hiddenKind == .saved) {
                Spacer()
                ContentUnavailableView("Protegidos", systemImage: "lock.shield.fill",
                                       description: Text("No se barren. Velos o quítales la protección en Explorar."))
                Button("Abrir Explorar") { library.tab = .browse }
                    .buttonStyle(PillButtonStyle(fill: library.accent.color))
                Spacer()
            } else if let item = deck.first {
                SwipeCard(item: item)
                    .id(item.id)
            } else if library.loading {
                Spacer()
                ProgressView("Revisando tu fototeca…", value: library.progress)
                Spacer()
            } else {
                finished
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Color.screen)
        .sheet(isPresented: $picking) { FilterSheet() }
    }

    private func counter(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.caption.weight(.heavy))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: Capsule())
    }

    private var finished: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 90))
                .foregroundStyle(Color.keep)
            Text("Ya revisaste todo").font(.title.weight(.heavy))
            Text("No queda nada por decidir en «\(library.currentLabel)».")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Volver a revisar «\(library.currentLabel)»") {
                library.clear(library.currentMatching)
            }
            .buttonStyle(PillButtonStyle(fill: library.accent.color))
            Button("Reiniciar todo el historial") { library.resetHistory() }
                .font(.subheadline.weight(.bold))
                .frame(minHeight: 44)
            Spacer()
        }
    }
}

struct SwipeCard: View {
    @EnvironmentObject private var library: Library
    let item: MediaItem

    @StateObject private var video = PlayerModel()
    @State private var offset: CGFloat = 0
    @State private var viewing = false
    @State private var leaving = false

    var body: some View {
        VStack(spacing: 12) {
            card
            if item.isVideo {
                VideoControls(model: video)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 22))
            }
            HStack(spacing: 20) {
                round("xmark", "Borrar", .drop, 66) { send(.drop) }
                Button { library.undo() } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.title3.weight(.heavy))
                        .frame(width: 50, height: 50)
                        .background(Color.card, in: Circle())
                }
                .disabled(library.history.isEmpty)
                .accessibilityLabel("Deshacer")
                Button { library.protect([item]) } label: {
                    Image(systemName: "lock.shield.fill")
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(Color.keep)
                        .frame(width: 50, height: 50)
                        .background(Color.card, in: Circle())
                }
                .accessibilityLabel("Proteger para no borrarlo")
                round("checkmark", "Guardar", .keep, 66) { send(.keep) }
            }
        }
        .onAppear { if item.isVideo { video.load(item.asset, autoplay: library.autoplay) } }
        .onDisappear { video.stop() }
        .onChange(of: viewing) { _, open in if open { video.pause() } }
        .fullScreenCover(isPresented: $viewing) { FullScreenView(item: item) }
    }

    private var card: some View {
        ZStack {
            AssetImage(asset: item.asset, side: 1200, fill: false)
            if item.isVideo && video.ready {
                PlayerLayer(player: video.player, fill: false)
            }
            VStack {
                HStack {
                    Text(item.kind)
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.black.opacity(0.6), in: Capsule())
                    Spacer()
                    Button { viewing = true } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .frame(width: 44, height: 44)
                            .background(.black.opacity(0.6), in: Circle())
                    }
                    .accessibilityLabel("Ver en tamaño completo")
                }
                .padding(12)
                Spacer()
                HStack(alignment: .bottom) {
                    Text(Fmt.date(item.asset.creationDate)).font(.subheadline.weight(.bold))
                    Spacer()
                    Text(Fmt.size(item.bytes)).font(.headline.weight(.heavy))
                }
                .padding(16)
                .background(.black.opacity(0.55))
            }
            .foregroundStyle(.white)
            stamp("GUARDAR", .keep, -12).opacity(Double(max(0, min(1, offset / 90))))
            stamp("BORRAR", .drop, 12).opacity(Double(max(0, min(1, -offset / 90))))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.card)
        .clipShape(RoundedRectangle(cornerRadius: 28))
        .contentShape(RoundedRectangle(cornerRadius: 28))
        .offset(x: offset)
        .rotationEffect(.degrees(Double(offset / 18)))
        .onLongPressGesture(minimumDuration: 0.4) { viewing = true }
        .simultaneousGesture(
            DragGesture(minimumDistance: 10)
                .onChanged { offset = $0.translation.width }
                .onEnded { value in
                    if value.translation.width > 100 { send(.keep) }
                    else if value.translation.width < -100 { send(.drop) }
                    else { withAnimation(.spring) { offset = 0 } }
                }
        )
        .sensoryFeedback(.impact, trigger: leaving)
    }

    private func send(_ decision: Decision) {
        guard !leaving else { return }
        leaving = true
        withAnimation(.easeIn(duration: 0.2)) { offset = decision == .keep ? 600 : -600 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            library.decide(item, decision)
        }
    }

    private func stamp(_ text: String, _ color: Color, _ angle: Double) -> some View {
        Text(text)
            .font(.title.weight(.heavy))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(color, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white, lineWidth: 4))
            .rotationEffect(.degrees(angle))
    }

    private func round(_ symbol: String, _ label: String, _ color: Color, _ size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title.weight(.heavy))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(color, in: Circle())
        }
        .accessibilityLabel(label)
    }
}

struct FilterBar: View {
    @EnvironmentObject private var library: Library
    @Binding var picking: Bool

    var body: some View {
        let list = library.shown(library.filter, within: library.hiddenKind)
        Button { picking = true } label: {
            HStack(spacing: 12) {
                FilterIcon(filter: library.filter)
                VStack(alignment: .leading, spacing: 1) {
                    Text(library.filter.label).font(.subheadline.weight(.heavy))
                    Text("\(list.count) \(library.currentLabel.hasSuffix("Protegidos") ? "protegidos" : "por revisar") · \(Fmt.size(library.bytes(list)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Label("Cambiar", systemImage: "chevron.down")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(library.accent.color)
            }
            .padding(.horizontal, 12)
            .frame(height: 58)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }
}

struct FilterIcon: View {
    let filter: MediaFilter

    var body: some View {
        let (top, bottom) = filter.colors
        Image(systemName: filter.symbol)
            .foregroundStyle(.white)
            .frame(width: 38, height: 38)
            .background(
                LinearGradient(colors: [Color(hex: top), Color(hex: bottom)], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 12)
            )
    }
}

struct FilterSheet: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(MediaFilter.allCases) { filter in
                Button {
                    library.filter = filter
                    dismiss()
                } label: {
                    let list = library.shown(filter)
                    HStack(spacing: 12) {
                        FilterIcon(filter: filter)
                        VStack(alignment: .leading) {
                            Text(filter.label).font(.subheadline.weight(.bold))
                            Text("\(list.count) \(filter == .saved ? "protegidos" : "por revisar") · \(Fmt.size(library.bytes(list)))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if filter == library.filter {
                            Image(systemName: "checkmark").font(.body.weight(.heavy))
                        }
                    }
                }
                .foregroundStyle(.primary)
            }
            .navigationTitle("¿Qué quieres barrer?")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}
