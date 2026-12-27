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

/// Segundo filtro: qué parte de lo oculto quieres barrer.
struct HiddenKindBar: View {
    @EnvironmentObject private var library: Library
    @State private var picking = false

    var body: some View {
        Button { picking = true } label: {
            HStack(spacing: 10) {
                Image(systemName: library.hiddenKind.symbol)
                    .frame(width: 24)
                    .foregroundStyle(library.accent.color)
                Text("Dentro de ocultos: \(library.hiddenKind.label)")
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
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
        .sheet(isPresented: $picking) { HiddenKindSheet() }
    }
}

struct HiddenKindSheet: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @StateObject private var finder = DuplicateFinder()
    @State private var duplicates = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Salvar favoritos", isOn: $library.protectFavorites)
                } footer: {
                    Text("No aparecen en «Todo», así no se borran por accidente.")
                }
                Section {
                    Button { duplicates = true } label: {
                        Label("Duplicadas y parecidas ocultas", systemImage: "square.on.square")
                            .font(.subheadline.weight(.bold))
                    }
                }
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
            .fullScreenCover(isPresented: $duplicates) { DuplicatesView(finder: finder, startHidden: true) }
            .navigationTitle("Filtrar ocultos")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}
