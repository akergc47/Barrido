import SwiftUI

struct WhatsNewItem: Hashable {
    let symbol: String
    let title: String
    let detail: String
}

struct WhatsNewRelease: Identifiable {
    let id: Int
    let items: [WhatsNewItem]
}

/// Novedades que se muestran una sola vez al abrir la app después de actualizar.
/// En cada actualización con cambios visibles se agrega al FINAL un bloque con el siguiente número.
enum WhatsNew {
    static let releases: [WhatsNewRelease] = [
        WhatsNewRelease(id: 1, items: [
            WhatsNewItem(symbol: "video.fill", title: "Videos parecidos", detail: "Ahora también puedes buscar videos parecidos."),
            WhatsNewItem(symbol: "square.split.2x1", title: "Comparar mejorado", detail: "Las fotos ganadoras compiten hasta quedar una, y puedes eliminar ambas."),
            WhatsNewItem(symbol: "lock.shield.fill", title: "Proteger varios", detail: "Protege varios archivos a la vez para no borrarlos por accidente."),
            WhatsNewItem(symbol: "sparkles", title: "Pantalla de novedades", detail: "Después de cada actualización verás aquí lo que cambió.")
        ]),
        WhatsNewRelease(id: 2, items: [
            WhatsNewItem(symbol: "video.badge.waveform", title: "Videos pesados", detail: "Lista del más pesado al más ligero. Bórralos o comprímelos para que ocupen menos."),
            WhatsNewItem(symbol: "clock.arrow.circlepath", title: "Capturas viejas", detail: "Barre solo capturas de más de 30 días, 6 meses o un año."),
            WhatsNewItem(symbol: "camera.aperture", title: "Borrosas u oscuras", detail: "Encuentra fotos movidas, muy oscuras o tomadas sin querer, en un lote aparte."),
            WhatsNewItem(symbol: "square.stack.3d.down.right.fill", title: "Ráfagas y Live Photos", detail: "Quédate con la mejor toma de cada ráfaga y convierte Live Photos en foto fija."),
            WhatsNewItem(symbol: "calendar", title: "Por mes o por lugar", detail: "Barre «Diciembre 2023» o un viaje como un lote listo para deslizar."),
            WhatsNewItem(symbol: "arrow.uturn.backward", title: "Deshacer y revisión final", detail: "Deshaz el último deslizado al instante y repasa todo antes de mandarlo a Eliminados."),
            WhatsNewItem(symbol: "flame.fill", title: "Metas y racha", detail: "Lleva la cuenta de lo liberado, tu racha diaria y un resumen de cada sesión.")
        ]),
        WhatsNewRelease(id: 3, items: [
            WhatsNewItem(symbol: "eye.slash.fill", title: "Herramientas en ocultos", detail: "Videos pesados, ráfagas, Live Photos a foto fija y lotes por mes o lugar ahora también funcionan con tus fotos ocultas."),
            WhatsNewItem(symbol: "arrow.up.arrow.down", title: "Ordena como quieras", detail: "Más nuevas, más viejas, más pesadas, más ligeras, videos más largos, por tipo o por lugar. Ocultos guarda su propio orden."),
            WhatsNewItem(symbol: "line.3.horizontal.decrease", title: "Filtrar ocultos", detail: "Toca «Dentro de ocultos» para elegir tipo, orden y herramientas en un solo lugar.")
        ])
    ]

    private static let key = "whatsNew.lastSeen"

    /// Lo que todavía no se ha visto. En una instalación nueva no hay nada que anunciar.
    static func pending(isNewInstall: Bool) -> [WhatsNewRelease] {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: key) == nil && isNewInstall {
            markSeen()
            return []
        }
        let seen = defaults.integer(forKey: key)
        return releases.filter { $0.id > seen }
    }

    static func markSeen() {
        UserDefaults.standard.set(releases.map(\.id).max() ?? 0, forKey: key)
    }
}

struct WhatsNewView: View {
    let releases: [WhatsNewRelease]
    let tint: Color
    @Environment(\.dismiss) private var dismiss

    private var items: [WhatsNewItem] {
        releases.reversed().flatMap(\.items)
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 44))
                            .foregroundStyle(tint)
                        Text("Novedades")
                            .font(.largeTitle.weight(.heavy))
                        Text("Versión \(version)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 32)

                    ForEach(items, id: \.self) { item in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: item.symbol)
                                .font(.title2)
                                .foregroundStyle(tint)
                                .frame(width: 36)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title).font(.headline)
                                Text(item.detail)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }

            Button {
                dismiss()
            } label: {
                Text("Continuar")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(tint, in: Capsule())
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
        }
    }
}

/// Presenta la hoja cuando la app ya está lista (`ready`).
struct WhatsNewPresenter: View {
    let ready: Bool
    let isNewInstall: Bool
    let tint: Color
    @State private var releases: [WhatsNewRelease] = []
    @State private var show = false
    @State private var checked = false

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .onAppear(perform: check)
            .onChange(of: ready) { check() }
            .sheet(isPresented: $show, onDismiss: { WhatsNew.markSeen() }) {
                WhatsNewView(releases: releases, tint: tint)
            }
    }

    private func check() {
        guard ready, !checked else { return }
        checked = true
        releases = WhatsNew.pending(isNewInstall: isNewInstall)
        show = !releases.isEmpty
    }
}
