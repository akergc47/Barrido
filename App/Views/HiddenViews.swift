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
