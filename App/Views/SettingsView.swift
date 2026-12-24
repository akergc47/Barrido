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
                    Toggle("Proteger favoritos en «Todo»", isOn: $library.protectFavorites)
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
