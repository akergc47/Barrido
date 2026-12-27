import SwiftUI

/// Dos fotos encimadas con una línea que se mueve para compararlas.
struct CompareView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    let groups: [DupGroup]
    @ObservedObject var finder: DuplicateFinder

    @State private var index = 0
    @State private var a: MediaItem?
    @State private var rest: [MediaItem] = []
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
                    Text(groups[index].exact ? "Idénticas" : "Parecidas")
                        .font(.footnote.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(blue.opacity(0.18), in: Capsule())
                }
            }
            if let a, let b = rest.first {
                comparator(a, b)
                Slider(value: $split, in: 0...1)
                    .tint(blue)
                    .accessibilityLabel("Mover la línea para comparar")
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
                Text("Grupo \(index + 1) de \(groups.count)" + (rest.count > 1 ? " · quedan \(rest.count) por comparar" : ""))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            } else {
                Spacer()
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Color.screen)
        .onAppear { if a == nil { load() } }
        .fullScreenCover(item: $viewing) { FullScreenView(item: $0) }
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
                    tag("A", blue) { viewing = a }
                    Spacer()
                    tag("B", ink) { viewing = b }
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
    private func tag(_ letter: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(letter, systemImage: "arrow.up.left.and.arrow.down.right")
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
            line(focus(sa, sb), "Enfoque", focus(sb, sa))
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
            Label(on ? "\(letter) protegida" : "Proteger \(letter)", systemImage: on ? "lock.shield.fill" : "lock.shield")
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
        a = groups[index].items.first
        rest = Array(groups[index].items.dropFirst())
        split = 0.5
    }

    private func choose(dropA: Bool, dropB: Bool) {
        guard let current = a, let other = rest.first else { return }
        rest.removeFirst()
        if dropA && dropB {
            library.mark([current, other], .drop)
            // Sigue la comparación con las que queden; una sola sin rival se conserva.
            a = rest.isEmpty ? nil : rest.removeFirst()
        } else if dropA {
            library.mark([current], .drop)
            a = other
        } else {
            library.mark([other], dropB ? .drop : .keep)
        }
        split = 0.5
        if rest.isEmpty {
            if let winner = a { library.mark([winner], .keep) }
            library.resolvedGroups.insert(groups[index].id)
            index += 1
            load()
        }
    }
}
