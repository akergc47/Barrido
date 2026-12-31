import SwiftUI

/// Se muestra en lugar de lo oculto hasta que la persona se identifica.
struct LockedHiddenView: View {
    @EnvironmentObject private var library: Library

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "lock.fill")
                .font(.system(size: 64))
                .foregroundStyle(library.accent.color)
            Text("Ocultos bloqueados").font(.title2.weight(.heavy))
            Text("Usa Face ID o tu código para verlos.")
                .foregroundStyle(.secondary)
            Button("Desbloquear") { Task { await library.unlockHidden() } }
                .buttonStyle(PillButtonStyle(fill: library.accent.color))
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

/// iOS no entrega el álbum oculto mientras esté protegido con Face ID en Fotos.
struct NoHiddenView: View {
    @EnvironmentObject private var library: Library

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Image(systemName: "eye.slash.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(library.accent.color)
                    .padding(.top, 30)
                Text("No veo fotos ocultas").font(.title2.weight(.heavy))
                Text("Si tienes fotos ocultas, el iPhone las está protegiendo. Para barrerlas:")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Text("1. Abre Configuración.\n2. Entra a Apps → Fotos.\n3. Desactiva «Usar Face ID».\n4. Vuelve a Barrido.")
                    .font(.body.weight(.semibold))
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 20))
                Text("Barrido te seguirá pidiendo Face ID. Cuando termines puedes volver a activarlo en Fotos.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Button("Volver a buscar") { Task { await library.reload() } }
                    .buttonStyle(PillButtonStyle(fill: library.accent.color))
                    .disabled(library.loading)
            }
        }
    }
}

/// Herramientas que también trabajan con lo oculto.
enum HiddenTool: String, Identifiable {
    case duplicates, videos, bursts, live, batches
    var id: String { rawValue }
}

/// Segundo filtro: qué parte de lo oculto quieres barrer, y en qué orden.
struct HiddenKindBar: View {
    @EnvironmentObject private var library: Library
    @State private var picking = false
    @State private var chosenTool: HiddenTool?
    @State private var tool: HiddenTool?
    @StateObject private var finder = DuplicateFinder()

    var body: some View {
        let order = library.sortOrder(hidden: true)
        Button { picking = true } label: {
            HStack(spacing: 10) {
                Image(systemName: library.hiddenKind.symbol)
                    .frame(width: 24)
                    .foregroundStyle(library.accent.color)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Dentro de ocultos: \(library.hiddenKind.label)")
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                    if order != .auto {
                        Text("Orden: \(order.label.lowercased())")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if library.protectFavorites && library.hiddenKind == .all {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(library.accent.color)
                        .accessibilityLabel("Favoritos salvados")
                }
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.body.weight(.bold))
                    .foregroundStyle(library.accent.color)
            }
            .padding(.horizontal, 14)
            .frame(height: 46)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $picking, onDismiss: {
            // La herramienta se abre cuando la hoja ya se cerró.
            tool = chosenTool
            chosenTool = nil
        }) {
            HiddenKindSheet(tool: $chosenTool)
        }
        .fullScreenCover(item: $tool) { tool in
            switch tool {
            case .duplicates: DuplicatesView(finder: finder, startHidden: true)
            case .videos: HeavyVideosView(startHidden: true)
            case .bursts: BurstsView(startHidden: true)
            case .live: LivePhotosView(startHidden: true)
            case .batches: BatchesView(startHidden: true)
            }
        }
    }
}

struct HiddenKindSheet: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @Binding var tool: HiddenTool?

    var body: some View {
        let hiddenItems = library.items.filter { $0.isHidden && library.decisions[$0.id] != .drop }
        let videos = hiddenItems.filter(\.isVideo)
        let lives = hiddenItems.filter(\.isLive)
        let bursts = library.openBurstList(hidden: true)
        NavigationStack {
            List {
                Section {
                    Picker(selection: Binding(get: { library.sortOrder(hidden: true) },
                                              set: { library.setSort($0, hidden: true) })) {
                        ForEach(SortOrder.allCases) { option in
                            Label(option.label, systemImage: option.symbol).tag(option)
                        }
                    } label: {
                        Label("Ordenar", systemImage: "arrow.up.arrow.down")
                            .font(.subheadline.weight(.bold))
                    }
                    .pickerStyle(.menu)
                    Toggle("Salvar favoritos", isOn: $library.protectFavorites)
                } footer: {
                    Text("\(library.sortOrder(hidden: true).detail) Con «Salvar favoritos», los favoritos no aparecen en «Todo».")
                }
                Section("Herramientas para ocultos") {
                    toolRow(.duplicates, "square.on.square", 0x0E5C36, "Duplicadas y parecidas", "Busca repetidas entre lo oculto")
                    toolRow(.videos, "video.badge.waveform", 0xC0266F, "Videos pesados",
                            videos.isEmpty ? "Sin videos ocultos" : "\(videos.count) videos · \(Fmt.size(library.bytes(videos))) · borra o comprime")
                    toolRow(.bursts, "square.stack.3d.down.right.fill", 0x1D4ED8, "Ráfagas",
                            bursts.isEmpty ? "Sin ráfagas ocultas" : "\(bursts.count) ráfagas · quédate con la mejor toma")
                    toolRow(.live, "livephoto", 0xB0361B, "Live Photos a foto fija",
                            lives.isEmpty ? "Sin Live Photos ocultas" : "\(lives.count) Live Photos · quita el video")
                    toolRow(.batches, "calendar", 0x0F766E, "Por mes o por lugar", "Barre un mes o un viaje de lo oculto")
                }
                Section("Filtrar por tipo") {
                    ForEach(MediaFilter.allCases.filter { $0 != .hidden }) { kind in
                        Button {
                            library.hiddenKind = kind
                            dismiss()
                        } label: {
                            let list = library.shown(.hidden, within: kind)
                            HStack(spacing: 12) {
                                FilterIcon(filter: kind)
                                VStack(alignment: .leading) {
                                    Text(kind.label).font(.subheadline.weight(.bold))
                                    Text("\(list.count) \(kind == .saved ? "protegidos" : "por revisar") · \(Fmt.size(library.bytes(list)))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if kind == library.hiddenKind {
                                    Image(systemName: "checkmark").font(.body.weight(.heavy))
                                }
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
            .navigationTitle("Filtrar y ordenar ocultos")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }

    private func toolRow(_ kind: HiddenTool, _ symbol: String, _ hex: UInt, _ title: String, _ detail: String) -> some View {
        Button {
            tool = kind
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Color(hex: hex), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading) {
                    Text(title).font(.subheadline.weight(.bold))
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.primary)
    }
}
