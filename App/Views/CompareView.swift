import SwiftUI

/// Dos fotos encimadas con una línea que se mueve para compararlas.
struct CompareView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    let groups: [DupGroup]
    @ObservedObject var finder: DuplicateFinder

    @State private var index = 0
    /// Las que faltan por decidir del grupo; se ven de dos en dos.
    @State private var queue: [MediaItem] = []
    /// Las elegidas en esta ronda; si quedan dos o más, vuelven a competir.
    @State private var winners: [MediaItem] = []
    @State private var round = 1
    @State private var split: Double = 0.5
    @State private var viewing: MediaItem?

    private let blue = Color(hex: 0x1D4ED8)
    private let ink = Color(hex: 0x0F172A)

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.heavy))
                        .frame(width: 44, height: 44)
                        .background(Color.card, in: Circle())
                }
                .accessibilityLabel("Cerrar")
                Text("Comparar").font(.title2.weight(.heavy))
                Spacer()
                if groups.indices.contains(index) {
                    Text(groups[index].items[0].isVideo ? (groups[index].exact ? "Idénticos" : "Parecidos")
                         : (groups[index].exact ? "Idénticas" : "Parecidas"))
                        .font(.footnote.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(blue.opacity(0.18), in: Capsule())
                }
            }
            if queue.count > 1 {
                let a = queue[0]
                let b = queue[1]
                comparator(a, b)
                Slider(value: $split, in: 0...1)
                    .tint(blue)
                    .accessibilityLabel("Mover la línea para comparar")
                if a.isVideo {
                    Text("Toca A o B para reproducir cada video.")
                        .font(.footnote.weight(.semibold))
                }
                details(a, b)
                HStack {
                    protectButton("A", a)
                    Spacer()
                    protectButton("B", b)
                }
                HStack(spacing: 10) {
                    Button("Quedarme A") { choose(dropA: false, dropB: true) }
                        .buttonStyle(PillButtonStyle(fill: blue))
                        .disabled(library.isProtected(b))
                        .opacity(library.isProtected(b) ? 0.4 : 1)
                    Button("Quedarme B") { choose(dropA: true, dropB: false) }
                        .buttonStyle(PillButtonStyle(fill: ink))
                        .disabled(library.isProtected(a))
                        .opacity(library.isProtected(a) ? 0.4 : 1)
                }
                HStack(spacing: 10) {
                    Button("Guardar ambas") { choose(dropA: false, dropB: false) }
                        .buttonStyle(PillButtonStyle(fill: .keep))
                    Button("Eliminar ambas") { choose(dropA: true, dropB: true) }
                        .buttonStyle(PillButtonStyle(fill: .drop))
                        .disabled(library.isProtected(a) || library.isProtected(b))
                        .opacity(library.isProtected(a) || library.isProtected(b) ? 0.4 : 1)
                }
                position
            } else if let last = queue.first {
                single(last)
                position
            } else {
                Spacer()
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Color.screen)
        .onAppear { if queue.isEmpty { load() } }
        .fullScreenCover(item: $viewing) { FullScreenView(item: $0) }
    }

    private var position: some View {
        Text("Grupo \(index + 1) de \(groups.count)" + (round > 1 ? " · ronda de ganadoras" : "") + (queue.count > 2 ? " · faltan \(queue.count)" : ""))
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    /// La que sobra cuando el grupo tiene un número impar.
    @ViewBuilder
    private func single(_ item: MediaItem) -> some View {
        Text("Falta esta. ¿Te la quedas?")
            .font(.headline)
        GeometryReader { space in
            ZStack {
                Color.black
                picture(item, space.size)
            }
            .contentShape(Rectangle())
            .onTapGesture { viewing = item }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Ver en grande")
        Text("\(Fmt.size(item.bytes)) · \(item.asset.pixelWidth)×\(item.asset.pixelHeight) · \(Fmt.date(item.asset.creationDate))")
            .font(.footnote.weight(.semibold))
        protectButton("foto", item)
        HStack(spacing: 10) {
            Button("Quedármela") { chooseLast(drop: false) }
                .buttonStyle(PillButtonStyle(fill: .keep))
            Button("Eliminarla") { chooseLast(drop: true) }
                .buttonStyle(PillButtonStyle(fill: .drop))
                .disabled(library.isProtected(item))
                .opacity(library.isProtected(item) ? 0.4 : 1)
        }
    }

    private func comparator(_ a: MediaItem, _ b: MediaItem) -> some View {
        GeometryReader { space in
            let width = space.size.width
            ZStack(alignment: .topLeading) {
                Color.black
                picture(b, space.size)
                picture(a, space.size)
                    .background(Color.black)
                    .mask(alignment: .leading) { Rectangle().frame(width: width * split) }
                Rectangle()
                    .fill(.white)
                    .frame(width: 3)
                    .offset(x: width * split - 1.5)
                HStack {
                    tag("A", blue, video: a.isVideo) { viewing = a }
                    Spacer()
                    tag("B", ink, video: b.isVideo) { viewing = b }
                }
                .padding(10)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                split = min(1, max(0, value.location.x / max(1, width)))
            })
        }
        .clipShape(RoundedRectangle(cornerRadius: 22))
    }

    private func picture(_ item: MediaItem, _ size: CGSize) -> some View {
        AssetImage(asset: item.asset, side: 1200, fill: false)
            .frame(width: size.width, height: size.height)
    }

    /// Toca la letra para ver esa foto en grande.
    private func tag(_ letter: String, _ color: Color, video: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(letter, systemImage: video ? "play.fill" : "arrow.up.left.and.arrow.down.right")
                .font(.footnote.weight(.heavy))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(color, in: Capsule())
        }
        .accessibilityLabel("Ver \(letter) en grande")
    }

    private func details(_ a: MediaItem, _ b: MediaItem) -> some View {
        let sa = finder.sharpness[a.id] ?? 0
        let sb = finder.sharpness[b.id] ?? 0
        func focus(_ mine: Float, _ other: Float) -> String {
            if mine == 0 || other == 0 { return "—" }
            return mine < other * 0.8 ? "Menos nítida" : "Nítida"
        }
        func time(_ item: MediaItem) -> String {
            item.asset.creationDate?.formatted(date: .numeric, time: .standard) ?? "—"
        }
        return VStack(spacing: 6) {
            line(Fmt.size(a.bytes), "Peso", Fmt.size(b.bytes))
            line("\(a.asset.pixelWidth)×\(a.asset.pixelHeight)", "Tamaño", "\(b.asset.pixelWidth)×\(b.asset.pixelHeight)")
            if a.isVideo {
                line(Fmt.clock(a.asset.duration), "Duración", Fmt.clock(b.asset.duration))
            } else {
                line(focus(sa, sb), "Enfoque", focus(sb, sa))
            }
            line(time(a), "Fecha", time(b))
        }
        .padding(14)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 18))
    }

    private func line(_ left: String, _ name: String, _ right: String) -> some View {
        HStack(spacing: 4) {
            Text(left).fontWeight(.bold).frame(maxWidth: .infinity, alignment: .leading)
            Text(name).foregroundStyle(.secondary).frame(width: 60)
            Text(right).fontWeight(.bold).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.footnote)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    private func protectButton(_ letter: String, _ item: MediaItem) -> some View {
        let on = library.isProtected(item)
        return Button {
            if on { library.unprotect([item]) } else { library.protect([item]) }
        } label: {
            Label(on ? "\(letter.capitalized) protegida" : "Proteger \(letter)", systemImage: on ? "lock.shield.fill" : "lock.shield")
                .font(.footnote.weight(.bold))
                .frame(minHeight: 44)
        }
        .tint(Color.keep)
    }

    private func load() {
        guard groups.indices.contains(index) else {
            dismiss()
            return
        }
        queue = groups[index].items
        winners = []
        round = 1
        split = 0.5
    }

    private func choose(dropA: Bool, dropB: Bool) {
        guard queue.count > 1 else { return }
        library.mark([queue[0]], dropA ? .drop : .keep)
        library.mark([queue[1]], dropB ? .drop : .keep)
        // Solo compite la que ganó a otra; «Guardar ambas» las deja fuera.
        if dropA != dropB { winners.append(dropA ? queue[1] : queue[0]) }
        queue.removeFirst(2)
        split = 0.5
        if queue.isEmpty { finishRound() }
    }

    private func chooseLast(drop: Bool) {
        guard let last = queue.first else { return }
        library.mark([last], drop ? .drop : .keep)
        if !drop { winners.append(last) }
        queue = []
        finishRound()
    }

    private func finishRound() {
        if winners.count > 1 {
            queue = winners
            winners = []
            round += 1
        } else {
            finishGroup()
        }
    }

    private func finishGroup() {
        library.resolvedGroups.insert(groups[index].id)
        index += 1
        load()
    }
}
