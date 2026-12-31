import SwiftUI

struct DoneView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    let result: Library.Celebration
    @State private var start = Date()

    var body: some View {
        ZStack {
            Color.screen.ignoresSafeArea()
            VStack(spacing: 16) {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark").font(.system(size: 50, weight: .heavy))
                    Text("¡Barrido completo!").font(.title2.weight(.heavy))
                    Text(Fmt.size(result.bytes))
                        .font(.system(size: 50, weight: .heavy))
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text("\(result.count) enviados a Eliminados recientemente")
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.white)
                .padding(28)
                .frame(maxWidth: .infinity)
                .background(library.accent.gradient, in: RoundedRectangle(cornerRadius: 32))
                VStack(alignment: .leading, spacing: 6) {
                    Text("Falta un paso para liberar el espacio").font(.subheadline.weight(.heavy))
                    Text("Abre Fotos → Eliminados recientemente → Eliminar todo. Si no, iOS lo borra solo en 30 días.")
                        .font(.footnote)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 24))
                ScrollView {
                    SessionSummaryBlock(title: "Resumen de la sesión")
                }
                Button("Seguir barriendo") {
                    library.tab = .swipe
                    dismiss()
                }
                .buttonStyle(PillButtonStyle(fill: library.accent.color))
                Button("Repetir celebración") { start = Date() }
                    .font(.subheadline.weight(.bold))
                    .frame(minHeight: 44)
            }
            .padding(24)
            Confetti(start: start).id(start).ignoresSafeArea()
        }
        .sensoryFeedback(.success, trigger: start)
        .onAppear { start = Date() }
    }
}

struct Confetti: View {
    let start: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let colors: [UInt] = [0x6D48F0, 0xFF4F7B, 0xFFC857, 0x22C58B, 0x2EA8FF, 0xFF8A3D]

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation) { timeline in
                Canvas { context, size in
                    let width = Double(size.width)
                    let height = Double(size.height)
                    let elapsed = timeline.date.timeIntervalSince(start)
                    for i in 0..<120 {
                        let delay = Double((i * 29) % 22) / 10
                        let life = 2.4 + Double((i * 13) % 16) / 10
                        let t = (elapsed - delay) / life
                        guard t > 0, t < 1 else { continue }
                        let column = Double((i * 37) % 100) / 100
                        let x: Double = width * column + sin(t * 6 + Double(i)) * 30
                        let fall: Double = 0.4 * t * t + 0.6 * t
                        let y: Double = (height + 40) * fall - 20
                        var piece = context
                        piece.translateBy(x: x, y: y)
                        piece.rotate(by: .degrees(t * 720 + Double(i * 47)))
                        piece.scaleBy(x: cos(t * 14 + Double(i)), y: 1)
                        let rect = CGRect(x: -4, y: -7, width: Double(7 + (i * 7) % 6), height: Double(12 + (i * 5) % 8))
                        piece.fill(Path(roundedRect: rect, cornerRadius: 2),
                                   with: .color(Color(hex: colors[i % colors.count]).opacity(t > 0.85 ? (1 - t) / 0.15 : 1)))
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }
}
