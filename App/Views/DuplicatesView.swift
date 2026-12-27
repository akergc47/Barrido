import SwiftUI

/// Qué grupos abrir en la comparación.
struct CompareRequest: Identifiable {
    let id = UUID()
    let groups: [DupGroup]
}

/// Lista con la mejor de cada grupo ya elegida.
struct DuplicatesView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var finder: DuplicateFinder
    @State private var switches: [String: Bool] = [:]
    @State private var comparing: CompareRequest?

    private let green = Color(hex: 0x0E5C36)

    var body: some View {
        let groups = finder.visibleGroups(library)
        let chosen = groups.filter { isOn($0) }.flatMap(\.extras)

        VStack(spacing: 0) {
            header(chosen)
            if finder.analyzing {
                Spacer()
                ProgressView("Buscando parecidas…", value: finder.progress)
                    .padding(30)
                Text("La primera vez tarda más. Deja la app abierta.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
            } else if groups.isEmpty {
                ContentUnavailableView("Sin duplicadas", systemImage: "checkmark.circle",
                                       description: Text("No encontré fotos repetidas ni muy parecidas."))
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(groups) { group in
                            row(group)
                            Divider()
                        }
                    }
                    .padding(.horizontal, 20)
                }
                VStack(spacing: 4) {
                    Button(chosen.isEmpty ? "Nada seleccionado" : "Limpiar \(chosen.count) elementos") {
                        apply(groups.filter { isOn($0) })
                    }
                    .buttonStyle(PillButtonStyle(fill: green))
                    .disabled(chosen.isEmpty)
                    Button("Revisar una por una") { comparing = CompareRequest(groups: groups) }
                        .font(.subheadline.weight(.bold))
                        .frame(minHeight: 44)
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
            }
        }
        .background(Color.screen)
        .task { await finder.analyze(library.items) }
        .fullScreenCover(item: $comparing) { CompareView(groups: $0.groups, finder: finder) }
    }

    private func isOn(_ group: DupGroup) -> Bool {
        switches[group.id] ?? (group.sure && !group.extras.isEmpty)
    }

    private func header(_ chosen: [MediaItem]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Ya elegí por ti").font(.headline)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.heavy))
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.18), in: Circle())
                }
                .accessibilityLabel("Cerrar")
            }
            Text(Fmt.size(library.bytes(chosen)))
                .font(.system(size: 50, weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("\(chosen.count) copias sobrantes · se conserva la mejor de cada grupo")
                .font(.footnote.weight(.semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22)
        .padding(.bottom, 18)
        .background(green.ignoresSafeArea(edges: .top))
    }

    private func row(_ group: DupGroup) -> some View {
        HStack(spacing: 12) {
            Button { comparing = CompareRequest(groups: [group]) } label: {
                HStack(spacing: 12) {
                    ZStack(alignment: .bottomTrailing) {
                        thumb(group.items[0], 66)
                        thumb(group.items[1], 40)
                            .brightness(-0.25)
                            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.screen, lineWidth: 3))
                            .offset(x: 12, y: 8)
                    }
                    .padding(.trailing, 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Fmt.date(group.items[0].asset.creationDate)).font(.body.weight(.bold))
                        Text(detail(group))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Comparar")
            Toggle("Limpiar este grupo", isOn: Binding(get: { isOn(group) }, set: { switches[group.id] = $0 }))
                .labelsHidden()
                .tint(Color.keep)
                .disabled(group.extras.isEmpty)
        }
        .frame(height: 100)
    }

    private func thumb(_ item: MediaItem, _ side: CGFloat) -> some View {
        AssetImage(asset: item.asset, side: 200)
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: side > 50 ? 12 : 9))
    }

    private func detail(_ group: DupGroup) -> String {
        let kind = group.exact ? (group.items[0].isVideo ? "idénticos" : "idénticas") : "parecidas"
        let action: String
        if group.extras.isEmpty { action = "favoritas" }
        else if isOn(group) { action = "quito \(group.extras.count)" }
        else { action = "revisa tú" }
        return "\(group.items.count) \(kind) · \(action)"
    }

    private func apply(_ groups: [DupGroup]) {
        for group in groups {
            let extras = group.extras
            let ids = Set(extras.map(\.id))
            library.mark(extras, .drop)
            library.mark(group.items.filter { !ids.contains($0.id) }, .keep)
            library.resolvedGroups.insert(group.id)
        }
        library.tab = .review
        dismiss()
    }
}
