import SwiftUI

/// Anillo de avance hacia la meta del mes.
struct GoalRing: View {
    let value: Double
    let color: Color
    var line: CGFloat = 7

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: line)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, value)))
                .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

/// Tarjeta de Inicio: racha, meta del mes y total.
struct GoalsCard: View {
    @EnvironmentObject private var library: Library
    @State private var open = false

    var body: some View {
        let stats = library.stats
        let progress = Double(stats.monthBytes) / Double(max(1, library.goalBytes))
        Button { open = true } label: {
            HStack(spacing: 14) {
                ZStack {
                    GoalRing(value: progress, color: library.accent.color)
                    Text("\(Int(min(999, progress * 100)))%").font(.caption2.weight(.heavy))
                }
                .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Meta del mes").font(.subheadline.weight(.heavy))
                    Text("\(Fmt.size(stats.monthBytes)) de \(library.goalGB) GB liberados")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(spacing: 0) {
                    Image(systemName: "flame.fill")
                        .font(.title3)
                        .foregroundStyle(stats.streak > 0 ? Color.orange : .secondary)
                    Text("\(stats.streak) \(stats.streak == 1 ? "día" : "días")")
                        .font(.caption.weight(.heavy))
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Racha de \(stats.streak) días")
            }
            .padding(14)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $open) { GoalsView() }
    }
}

struct GoalsView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss

    static let choices = [1, 2, 5, 10, 20, 50]

    var body: some View {
        let stats = library.stats
        let progress = Double(stats.monthBytes) / Double(max(1, library.goalBytes))
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ZStack {
                        GoalRing(value: progress, color: library.accent.color, line: 16)
                        VStack(spacing: 2) {
                            Text(Fmt.size(stats.monthBytes)).font(.title.weight(.heavy))
                            Text("de \(library.goalGB) GB este mes").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 200, height: 200)
                    .padding(.top, 10)
                    HStack(spacing: 10) {
                        stat("flame.fill", "\(stats.streak)", "racha actual", .orange)
                        stat("trophy.fill", "\(stats.bestStreak)", "mejor racha", .yellow)
                        stat("externaldrive.fill", Fmt.size(stats.totalBytes), "liberado en total", library.accent.color)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Meta mensual").font(.subheadline.weight(.heavy))
                        Picker("Meta mensual", selection: $library.goalGB) {
                            ForEach(Self.choices, id: \.self) { Text("\($0) GB").tag($0) }
                        }
                        .pickerStyle(.segmented)
                        Text("La racha sube cada día que barres algo. Si un día no barres, vuelve a empezar.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(16)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 22))
                    SessionSummaryBlock()
                }
                .padding(20)
            }
            .background(Color.screen)
            .navigationTitle("Metas y racha")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } }
            }
        }
    }

    private func stat(_ symbol: String, _ value: String, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.title3).foregroundStyle(color)
            Text(value).font(.headline.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 96)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 20))
    }
}

/// Resumen de lo hecho desde que abriste la app.
struct SessionSummaryBlock: View {
    @EnvironmentObject private var library: Library
    var title = "Esta sesión"

    var body: some View {
        let stats = library.stats
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.heavy))
            line("hand.draw.fill", "Revisados", "\(library.session.count)")
            line("checkmark.circle.fill", "Guardados", "\(library.sessionKept)")
            line("xmark.circle.fill", "A «Por borrar»", "\(library.sessionDropped) · \(Fmt.size(library.sessionDropBytes))")
            line("trash.fill", "Liberado", Fmt.size(library.sessionFreed))
            line("flame.fill", "Racha", "\(stats.streak) \(stats.streak == 1 ? "día" : "días")")
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: min(1, Double(stats.monthBytes) / Double(max(1, library.goalBytes))))
                Text("Meta del mes: \(Fmt.size(stats.monthBytes)) de \(library.goalGB) GB")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 22))
    }

    private func line(_ symbol: String, _ label: String, _ value: String) -> some View {
        HStack {
            Label(label, systemImage: symbol).font(.subheadline)
            Spacer()
            Text(value).font(.subheadline.weight(.bold))
        }
    }
}

/// Hoja con el resumen, para cuando quieres terminar la sesión.
struct SessionSheet: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    SessionSummaryBlock(title: "Lo que llevas")
                    if !library.trash.isEmpty {
                        Button("Revisar y borrar \(library.trash.count)") {
                            library.tab = .review
                            dismiss()
                        }
                        .buttonStyle(PillButtonStyle(fill: .drop))
                    }
                }
                .padding(20)
            }
            .background(Color.screen)
            .navigationTitle("Resumen de la sesión")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Aviso breve después de deslizar, con «Deshacer».
struct UndoToast: View {
    @EnvironmentObject private var library: Library
    let action: Library.LastAction

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: action.decision == .drop ? "trash.fill" : "checkmark")
                .foregroundStyle(action.decision == .drop ? Color.drop : Color.keep)
            Text(action.decision == .drop ? "A «Por borrar» · \(Fmt.size(action.bytes))" : "Guardado")
                .font(.subheadline.weight(.bold))
            Spacer()
            Button("Deshacer") {
                withAnimation(.snappy) { library.undo() }
            }
            .font(.subheadline.weight(.heavy))
            .frame(minHeight: 44)
        }
        .padding(.horizontal, 16)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
    }
}

/// Opciones extra de los filtros «Capturas viejas» y «Borrosas u oscuras».
struct FilterOptionsBar: View {
    @EnvironmentObject private var library: Library

    var body: some View {
        if library.batch == nil {
            switch library.activeKind {
            case .oldScreenshots:
                Picker("Antigüedad", selection: $library.screenshotAgeRaw) {
                    ForEach(ScreenshotAge.allCases) { Text($0.short).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
            case .blurry:
                VStack(alignment: .leading, spacing: 6) {
                    Picker("Sensibilidad", selection: $library.sensitivityRaw) {
                        ForEach(Sensitivity.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    if library.analyzingQuality {
                        ProgressView("Analizando tus fotos… \(Int(library.qualityProgress * 100)) %",
                                     value: library.qualityProgress)
                            .font(.caption)
                    } else {
                        Text("Movidas, muy oscuras o tomadas sin querer. El cielo o la niebla pueden aparecer; revísalas.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            default:
                EmptyView()
            }
        }
    }
}
