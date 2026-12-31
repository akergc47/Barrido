import SwiftUI
import Photos

/// Encabezado de color para las pantallas de herramientas.
struct ToolHeader: View {
    let title: String
    let big: String
    let detail: String
    let color: Color
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.body.weight(.heavy))
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.18), in: Circle())
                }
                .accessibilityLabel("Cerrar")
            }
            Text(big)
                .font(.system(size: 46, weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(detail).font(.footnote.weight(.semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22)
        .padding(.bottom, 18)
        .background(color.ignoresSafeArea(edges: .top))
    }
}

/// Fila de herramienta en Inicio.
struct ToolRow: View {
    let symbol: String
    let color: Color
    let title: String
    let detail: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(color, in: RoundedRectangle(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.heavy))
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .padding(14)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.plain)
    }
}

/// Aviso con el resultado de comprimir o quitar el movimiento.
func shrinkMessage(_ outcome: Shrinker.Outcome, noun: String) -> String {
    if outcome.cancelled { return "No se cambió nada." }
    var text = outcome.done == 0
        ? "No cambié ningún \(noun)."
        : "Listo: \(outcome.done) \(noun)\(outcome.done == 1 ? "" : "s"), ahorraste \(Fmt.size(outcome.saved)). Los originales están en Eliminados recientemente."
    if outcome.skipped > 0 {
        text += " \(outcome.skipped) no se cambiaron porque casi no bajaban de peso o no se pudieron leer."
    }
    return text
}

// MARK: - Videos pesados

struct HeavyVideosView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @StateObject private var shrinker = Shrinker()
    @State private var selected: Set<String> = []
    @State private var quality = VideoQuality.medium
    @State private var viewing: MediaItem?
    @State private var message: String?

    private let color = Color(hex: 0xC0266F)

    var body: some View {
        let list = library.items
            .filter { $0.isVideo && !$0.isHidden && library.decisions[$0.id] != .drop }
            .sorted { $0.bytes > $1.bytes }
        let chosen = list.filter { selected.contains($0.id) }

        VStack(spacing: 0) {
            ToolHeader(title: "Videos pesados", big: Fmt.size(library.bytes(list)),
                       detail: "\(list.count) videos, del más pesado al más ligero", color: color) { dismiss() }
            if shrinker.running {
                Spacer()
                ProgressView(shrinker.status, value: shrinker.progress).padding(30)
                Text("Deja la app abierta mientras termina.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
            } else if list.isEmpty {
                ContentUnavailableView("Sin videos", systemImage: "video.slash",
                                       description: Text("No hay videos por revisar."))
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(list.prefix(400)) { item in
                            row(item, on: selected.contains(item.id))
                            Divider()
                        }
                    }
                    .padding(.horizontal, 20)
                }
                if !chosen.isEmpty { actions(chosen) }
            }
        }
        .background(Color.screen)
        .fullScreenCover(item: $viewing) { FullScreenView(item: $0) }
        .alert("Videos", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func row(_ item: MediaItem, on: Bool) -> some View {
        HStack(spacing: 12) {
            AssetImage(asset: item.asset, side: 200)
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .topLeading) {
                    if library.isProtected(item) {
                        Image(systemName: "lock.shield.fill")
                            .font(.caption2)
                            .foregroundStyle(.white)
                            .padding(4)
                            .background(Color.keep, in: Circle())
                            .padding(3)
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(Fmt.date(item.asset.creationDate)).font(.body.weight(.bold))
                Text("\(Fmt.clock(item.asset.duration)) · \(item.asset.pixelWidth)×\(item.asset.pixelHeight)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Text(Fmt.size(item.bytes)).font(.headline.weight(.heavy))
            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(on ? library.accent.color : .secondary)
        }
        .frame(height: 84)
        .contentShape(Rectangle())
        .onTapGesture {
            if on { selected.remove(item.id) } else { selected.insert(item.id) }
        }
        .onLongPressGesture(minimumDuration: 0.4) { viewing = item }
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private func actions(_ chosen: [MediaItem]) -> some View {
        let free = chosen.filter { !library.isProtected($0) }
        return VStack(spacing: 8) {
            Picker("Calidad", selection: $quality) {
                ForEach(VideoQuality.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            HStack(spacing: 10) {
                Button("Comprimir \(chosen.count)") {
                    Task {
                        guard let outcome = await shrinker.compress(chosen, quality: quality) else { return }
                        if outcome.done > 0 {
                            library.recordFreed(outcome.saved, items: 0)
                            selected = []
                            await library.reload()
                        }
                        message = shrinkMessage(outcome, noun: "video")
                    }
                }
                .buttonStyle(PillButtonStyle(fill: library.accent.color))
                if !free.isEmpty {
                    Button("Borrar \(free.count)") {
                        library.mark(free, .drop)
                        selected = []
                    }
                    .buttonStyle(PillButtonStyle(fill: .drop))
                }
            }
            Text("Comprimir guarda una copia más ligera con la misma fecha y lugar, y manda el original a Eliminados. Si un video casi no baja de peso, se deja igual.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
    }
}

// MARK: - Live Photos

struct LivePhotosView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @StateObject private var shrinker = Shrinker()
    @State private var selected: Set<String> = []
    @State private var viewing: MediaItem?
    @State private var message: String?

    private let color = Color(hex: 0xB0361B)
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)
    private let limit = 300

    var body: some View {
        let list = library.items
            .filter { $0.isLive && !$0.isHidden && library.decisions[$0.id] != .drop }
            .sorted { $0.bytes > $1.bytes }
        let chosen = list.filter { selected.contains($0.id) }

        VStack(spacing: 0) {
            ToolHeader(title: "Live Photos a foto fija", big: "\(list.count)",
                       detail: "Live Photos · \(Fmt.size(library.bytes(list))) en total", color: color) { dismiss() }
            if shrinker.running {
                Spacer()
                ProgressView(shrinker.status, value: shrinker.progress).padding(30)
                Spacer()
            } else if list.isEmpty {
                ContentUnavailableView("Sin Live Photos", systemImage: "livephoto.slash",
                                       description: Text("No hay Live Photos por convertir."))
            } else {
                HStack {
                    Text("Se quita el video corto y se queda la foto.")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(chosen.count == min(limit, list.count) ? "Quitar selección" : "Seleccionar") {
                        selected = chosen.count == min(limit, list.count) ? [] : Set(list.prefix(limit).map(\.id))
                    }
                    .font(.subheadline.weight(.bold))
                    .frame(minHeight: 44)
                }
                .padding(.horizontal, 20)
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(list) { item in
                            Thumb(item: item, marked: selected.contains(item.id))
                                .onTapGesture {
                                    if selected.contains(item.id) { selected.remove(item.id) }
                                    else { selected.insert(item.id) }
                                }
                                .onLongPressGesture(minimumDuration: 0.4) { viewing = item }
                        }
                    }
                    .modifier(DragSelecting(list: list, selected: $selected, spacing: 6))
                    .padding(.horizontal, 20)
                }
                if !chosen.isEmpty {
                    VStack(spacing: 6) {
                        Button(chosen.count > limit ? "Elige hasta \(limit) a la vez" : "Convertir \(chosen.count) en foto fija") {
                            Task {
                                guard let outcome = await shrinker.flatten(chosen) else { return }
                                if outcome.done > 0 {
                                    library.recordFreed(outcome.saved, items: 0)
                                    selected = []
                                    await library.reload()
                                }
                                message = shrinkMessage(outcome, noun: "Live Photo")
                            }
                        }
                        .buttonStyle(PillButtonStyle(fill: library.accent.color))
                        .disabled(chosen.count > limit)
                        Text("La foto nueva conserva fecha, lugar y favorito, pero sale de los álbumes donde estaba.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                }
            }
        }
        .background(Color.screen)
        .fullScreenCover(item: $viewing) { FullScreenView(item: $0) }
        .alert("Live Photos", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }
}

// MARK: - Ráfagas

extension Library {
    /// Ráfagas con al menos dos tomas sin borrar ni resolver.
    var openBursts: [Burst] {
        bursts.compactMap { burst in
            guard !resolvedGroups.contains("burst:" + burst.id) else { return nil }
            let left = burst.frames.filter { !$0.isHidden && decisions[$0.id] != .drop }
            return left.count > 1 ? Burst(id: burst.id, frames: left) : nil
        }
    }

    /// La que tú elegiste en Fotos, la que sugiere el iPhone o la principal.
    func bestFrame(_ burst: Burst) -> MediaItem {
        burst.frames.first { $0.asset.burstSelectionTypes.contains(.userPick) }
            ?? burst.frames.first { $0.asset.burstSelectionTypes.contains(.autoPick) }
            ?? burst.frames.first { $0.asset.representsBurst }
            ?? burst.frames[0]
    }

    func keepOnly(_ keepers: Set<String>, in burst: Burst) {
        mark(burst.frames.filter { keepers.contains($0.id) }, .keep)
        mark(burst.frames.filter { !keepers.contains($0.id) }, .drop)
        resolvedGroups.insert("burst:" + burst.id)
    }
}

struct BurstsView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var picking: Library.Burst?

    private let color = Color(hex: 0x1D4ED8)

    var body: some View {
        let list = library.openBursts
        let extra = list.reduce(Int64(0)) { total, burst in
            let best = library.bestFrame(burst).id
            return total + burst.frames.filter { $0.id != best }.reduce(0) { $0 + $1.bytes }
        }
        VStack(spacing: 0) {
            ToolHeader(title: "Ráfagas", big: Fmt.size(extra),
                       detail: "\(list.count) ráfagas · te quedas con la mejor toma", color: color) { dismiss() }
            if list.isEmpty {
                ContentUnavailableView("Sin ráfagas", systemImage: "square.stack.3d.down.right",
                                       description: Text("No hay ráfagas por revisar."))
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(list) { burst in
                            Button { picking = burst } label: { row(burst) }
                                .buttonStyle(.plain)
                            Divider()
                        }
                    }
                    .padding(.horizontal, 20)
                }
                VStack(spacing: 4) {
                    Button("Quedarme con la mejor de cada una") {
                        for burst in list { library.keepOnly([library.bestFrame(burst).id], in: burst) }
                        library.tab = .review
                        dismiss()
                    }
                    .buttonStyle(PillButtonStyle(fill: color))
                    Text("La mejor es la que marcaste en Fotos o la que sugiere el iPhone. Las demás van a «Por borrar».")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
            }
        }
        .background(Color.screen)
        .fullScreenCover(item: $picking) { BurstPickerView(burst: $0) }
    }

    private func row(_ burst: Library.Burst) -> some View {
        let best = library.bestFrame(burst)
        return HStack(spacing: 12) {
            AssetImage(asset: best.asset, side: 200)
                .frame(width: 66, height: 66)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text(Fmt.date(best.asset.creationDate)).font(.body.weight(.bold))
                Text("\(burst.frames.count) tomas · \(Fmt.size(library.bytes(burst.frames)))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.secondary)
        }
        .frame(height: 90)
        .contentShape(Rectangle())
    }
}

struct BurstPickerView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    let burst: Library.Burst
    @State private var current: String = ""
    @State private var keepers: Set<String> = []

    var body: some View {
        let best = library.bestFrame(burst)
        let shown = burst.frames.first { $0.id == current } ?? best
        VStack(spacing: 12) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.heavy))
                        .frame(width: 44, height: 44)
                        .background(Color.card, in: Circle())
                }
                .accessibilityLabel("Cerrar")
                Text("Elige la mejor").font(.title2.weight(.heavy))
                Spacer()
                Text("\(burst.frames.count) tomas").font(.footnote.weight(.bold)).foregroundStyle(.secondary)
            }
            AssetImage(asset: shown.asset, side: 1600, fill: false)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.card)
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .overlay(alignment: .topLeading) {
                    if shown.id == best.id {
                        Text("Sugerida")
                            .font(.caption.weight(.heavy))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.keep, in: Capsule())
                            .padding(12)
                    }
                }
            Button(keepers.contains(shown.id) ? "Conservar esta ✓" : "Conservar esta") {
                if keepers.contains(shown.id) { keepers.remove(shown.id) } else { keepers.insert(shown.id) }
            }
            .font(.subheadline.weight(.heavy))
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .tint(keepers.contains(shown.id) ? Color.keep : library.accent.color)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    ForEach(burst.frames) { frame in
                        AssetImage(asset: frame.asset, side: 200)
                            .frame(width: 64, height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(frame.id == shown.id ? library.accent.color : .clear, lineWidth: 3))
                            .overlay(alignment: .topTrailing) {
                                if keepers.contains(frame.id) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.white, Color.keep)
                                        .padding(4)
                                }
                            }
                            .onTapGesture { current = frame.id }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .frame(height: 88)
            Button("Conservar \(keepers.count) y borrar \(burst.frames.count - keepers.count)") {
                library.keepOnly(keepers, in: burst)
                dismiss()
            }
            .buttonStyle(PillButtonStyle(fill: .drop))
            .disabled(keepers.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Color.screen)
        .onAppear {
            current = best.id
            keepers = [best.id]
        }
    }
}

// MARK: - Por mes o por lugar

struct BatchesView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @StateObject private var maker = BatchMaker()
    @State private var byPlace = false

    private let color = Color(hex: 0x0F766E)

    var body: some View {
        let open = library.items.filter { !$0.isHidden && library.decisions[$0.id] == nil && !library.isProtected($0) }
        let sizes = Dictionary(open.map { ($0.id, $0.bytes) }, uniquingKeysWith: { a, _ in a })
        let batches = (byPlace ? maker.places(library.items) : maker.months(library.items))
            .map { batch -> BatchEntry in
                let ids = batch.ids.filter { sizes[$0] != nil }
                return BatchEntry(batch: batch, count: ids.count, bytes: ids.reduce(Int64(0)) { $0 + (sizes[$1] ?? 0) })
            }
            .filter { $0.count > 0 }

        VStack(spacing: 0) {
            ToolHeader(title: "Por mes o por lugar", big: "\(batches.count)",
                       detail: byPlace ? "lugares con fotos por revisar" : "meses con fotos por revisar",
                       color: color) { dismiss() }
            Picker("Agrupar", selection: $byPlace) {
                Text("Por mes").tag(false)
                Text("Por lugar").tag(true)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            if byPlace && maker.naming {
                Label("Buscando el nombre de los lugares…", systemImage: "location.magnifyingglass")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            if batches.isEmpty {
                ContentUnavailableView(byPlace ? "Sin lugares" : "Sin meses", systemImage: byPlace ? "mappin.slash" : "calendar",
                                       description: Text(byPlace ? "No hay fotos con ubicación por revisar." : "No queda nada por revisar."))
            } else {
                List(batches) { entry in
                    Button {
                        library.batch = entry.batch
                        library.tab = .swipe
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: entry.batch.symbol)
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(color, in: RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(entry.batch.title).font(.subheadline.weight(.bold))
                                Text("\(entry.count) por revisar · \(Fmt.size(entry.bytes))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(.primary)
                }
                .listStyle(.plain)
            }
        }
        .background(Color.screen)
        .task(id: byPlace) {
            if byPlace { await maker.nameMissing(library.items) }
        }
    }
}

// MARK: - Revisión final

struct KindGroup: Identifiable {
    let name: String
    let symbol: String
    let items: [MediaItem]
    var id: String { name }
}

struct BatchEntry: Identifiable {
    let batch: SweepBatch
    let count: Int
    let bytes: Int64
    var id: String { batch.id }
}

struct FinalReviewView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var page = ""
    @State private var deleting = false

    var body: some View {
        let trash = library.trash
        let heaviest = Array(trash.sorted { $0.bytes > $1.bytes }.prefix(50))
        VStack(spacing: 0) {
            ToolHeader(title: "Revisión final", big: Fmt.size(library.bytes(trash)),
                       detail: "\(trash.count) elementos irán a Eliminados recientemente", color: .drop) { dismiss() }
            if trash.isEmpty {
                ContentUnavailableView("Nada por borrar", systemImage: "trash", description: Text("Rescataste todo."))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        breakdown(trash)
                        Text("LO MÁS PESADO").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                        TabView(selection: $page) {
                            ForEach(heaviest) { item in
                                card(item).tag(item.id)
                            }
                        }
                        .tabViewStyle(.page(indexDisplayMode: .never))
                        .frame(height: 380)
                        Text("Desliza para repasarlos. Lo que rescates vuelve a quedar sin decidir.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(20)
                }
                Button(deleting ? "Esperando confirmación…" : "Mandar \(trash.count) a Eliminados") {
                    deleting = true
                    Task {
                        let result = await library.deleteTrash(present: false)
                        deleting = false
                        guard let result else { return }
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { library.celebration = result }
                    }
                }
                .buttonStyle(PillButtonStyle(fill: .drop))
                .disabled(deleting)
                .padding(.horizontal, 20)
                .padding(.top, 8)
            }
        }
        .background(Color.screen)
    }

    private func breakdown(_ trash: [MediaItem]) -> some View {
        let groups: [KindGroup] = [
            KindGroup(name: "Videos", symbol: "video.fill", items: trash.filter { $0.isVideo }),
            KindGroup(name: "Capturas", symbol: "camera.viewfinder", items: trash.filter { $0.isScreenshot }),
            KindGroup(name: "Live Photos", symbol: "livephoto", items: trash.filter { $0.isLive && !$0.isVideo }),
            KindGroup(name: "Fotos e imágenes", symbol: "photo.fill",
                      items: trash.filter { !$0.isVideo && !$0.isScreenshot && !$0.isLive })
        ]
        return VStack(spacing: 0) {
            ForEach(groups.filter { !$0.items.isEmpty }) { group in
                HStack {
                    Label(group.name, systemImage: group.symbol).font(.subheadline.weight(.bold))
                    Spacer()
                    Text("\(group.items.count) · \(Fmt.size(library.bytes(group.items)))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 22))
    }

    private func card(_ item: MediaItem) -> some View {
        VStack(spacing: 10) {
            ZStack(alignment: .bottom) {
                if library.isLocked(item) {
                    ZStack {
                        Color.card
                        Image(systemName: "lock.fill").font(.largeTitle).foregroundStyle(.secondary)
                    }
                } else {
                    AssetImage(asset: item.asset, side: 900, fill: true)
                }
                HStack {
                    Text("\(item.kind) · \(Fmt.date(item.asset.creationDate))").font(.footnote.weight(.bold))
                    Spacer()
                    Text(Fmt.size(item.bytes)).font(.headline.weight(.heavy))
                }
                .foregroundStyle(.white)
                .padding(12)
                .background(.black.opacity(0.55))
            }
            .clipShape(RoundedRectangle(cornerRadius: 22))
            Button("Rescatar este") { library.clear([item]) }
                .font(.subheadline.weight(.heavy))
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(Color.keep)
        }
        .padding(.horizontal, 4)
    }
}
