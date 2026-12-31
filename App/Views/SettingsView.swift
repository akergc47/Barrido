import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var library: Library
    @State private var confirming = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Apariencia") {
                    Picker("Tema", selection: $library.appearanceRaw) {
                        ForEach(Appearance.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        ForEach(Accent.allCases) { accent in
                            Button { library.accentIndex = accent.rawValue } label: {
                                Circle()
                                    .fill(accent.color)
                                    .frame(width: 44, height: 44)
                                    .overlay {
                                        if library.accent == accent {
                                            Image(systemName: "checkmark").font(.body.weight(.heavy)).foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(accent.name)
                            if accent != .pink { Spacer() }
                        }
                    }
                }
                Section("Barrido") {
                    Toggle("Reproducir videos solos", isOn: $library.autoplay)
                    Toggle("Salvar favoritos en «Todo»", isOn: $library.protectFavorites)
                    Picker("Capturas viejas", selection: $library.screenshotAgeRaw) {
                        ForEach(ScreenshotAge.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    Picker("Fotos borrosas", selection: $library.sensitivityRaw) {
                        ForEach(Sensitivity.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                }
                Section {
                    Picker("Meta mensual", selection: $library.goalGB) {
                        ForEach(GoalsView.choices, id: \.self) { Text("\($0) GB").tag($0) }
                    }
                    LabeledContent("Racha", value: "\(library.stats.streak) días · mejor \(library.stats.bestStreak)")
                    LabeledContent("Liberado en total", value: Fmt.size(library.stats.totalBytes))
                } header: {
                    Text("Metas")
                }
                Section {
                    Button("Reiniciar historial", role: .destructive) { confirming = true }
                } header: {
                    Text("Historial")
                } footer: {
                    Text("Llevas \(library.decisions.count) decisiones guardadas. Al reiniciar vuelves a decidir sobre todo lo que sigue en tu teléfono.")
                }
            }
            .navigationTitle("Ajustes")
            .confirmationDialog("¿Reiniciar el historial?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Reiniciar", role: .destructive) { library.resetHistory() }
            }
        }
    }
}
