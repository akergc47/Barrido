import Foundation
import CoreLocation

/// Un lote listo para deslizar: un mes o un lugar.
struct SweepBatch: Identifiable {
    enum Kind { case month, place }
    let id: String
    let kind: Kind
    let title: String
    let ids: Set<String>
    let date: Date
    /// true: el lote es de fotos ocultas.
    var hidden = false

    var symbol: String { kind == .month ? "calendar" : "mappin.and.ellipse" }
    /// Nombre para mostrar mientras se barre.
    var label: String { hidden ? "Ocultos · \(title)" : title }
}

/// Arma los lotes y pone nombre a los lugares. Los nombres se guardan para no volver a pedirlos.
@MainActor
final class BatchMaker: ObservableObject {
    @Published var names: [String: String] =
        (UserDefaults.standard.dictionary(forKey: "placeNames") as? [String: String]) ?? [:] {
        didSet { UserDefaults.standard.set(names, forKey: "placeNames") }
    }
    @Published var naming = false

    private static let monthTitle: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_MX")
        f.dateFormat = "LLLL yyyy"
        return f
    }()

    func months(_ items: [MediaItem], hidden: Bool = false) -> [SweepBatch] {
        var groups: [String: (Date, Set<String>)] = [:]
        let calendar = Calendar(identifier: .gregorian)
        for item in items where item.isHidden == hidden {
            guard let date = item.asset.creationDate else { continue }
            let parts = calendar.dateComponents([.year, .month], from: date)
            guard let year = parts.year, let month = parts.month else { continue }
            let key = String(format: "%04d-%02d", year, month)
            let start = calendar.date(from: parts) ?? date
            groups[key, default: (start, [])].1.insert(item.id)
        }
        return groups.map { key, value in
            let title = Self.monthTitle.string(from: value.0)
            return SweepBatch(id: (hidden ? "hm-" : "m-") + key, kind: .month,
                              title: title.prefix(1).uppercased() + title.dropFirst(),
                              ids: value.1, date: value.0, hidden: hidden)
        }
        .sorted { $0.date > $1.date }
    }

    /// Celda de unos 11 km. Las fotos sin ubicación no entran.
    nonisolated static func cell(_ location: CLLocation) -> String {
        let lat = Int(floor(location.coordinate.latitude * 10))
        let lon = Int(floor(location.coordinate.longitude * 10))
        return "\(lat)_\(lon)"
    }

    func places(_ items: [MediaItem], hidden: Bool = false) -> [SweepBatch] {
        var cells: [String: (Date, Set<String>)] = [:]
        for item in items where item.isHidden == hidden {
            guard let location = item.asset.location else { continue }
            let key = Self.cell(location)
            let date = item.asset.creationDate ?? .distantPast
            var entry = cells[key] ?? (date, [])
            entry.0 = max(entry.0, date)
            entry.1.insert(item.id)
            cells[key] = entry
        }
        // Celdas con el mismo nombre (una ciudad grande) se juntan.
        var byName: [String: (Date, Set<String>)] = [:]
        for (key, value) in cells {
            let name = names[key] ?? "Lugar sin nombre"
            let group = name == "Lugar sin nombre" ? "\(name)#\(key)" : name
            var entry = byName[group] ?? (value.0, [])
            entry.0 = max(entry.0, value.0)
            entry.1.formUnion(value.1)
            byName[group] = entry
        }
        return byName.map { group, value in
            let title = group.components(separatedBy: "#").first ?? group
            return SweepBatch(id: (hidden ? "hp-" : "p-") + group, kind: .place, title: title,
                              ids: value.1, date: value.0, hidden: hidden)
        }
        .sorted { $0.ids.count > $1.ids.count }
    }

    /// Pone nombre a los lugares con más fotos. Apple limita las consultas, así que van de una en una.
    func nameMissing(_ items: [MediaItem], hidden: Bool = false) async {
        guard !naming else { return }
        var counts: [String: (Int, CLLocation)] = [:]
        for item in items where item.isHidden == hidden {
            guard let location = item.asset.location else { continue }
            let key = Self.cell(location)
            counts[key] = ((counts[key]?.0 ?? 0) + 1, counts[key]?.1 ?? location)
        }
        let missing = counts.filter { names[$0.key] == nil }
            .sorted { $0.value.0 > $1.value.0 }
            .prefix(40)
        guard !missing.isEmpty else { return }
        naming = true
        defer { naming = false }
        let geocoder = CLGeocoder()
        for (key, value) in missing {
            guard let mark = try? await geocoder.reverseGeocodeLocation(value.1, preferredLocale: Locale(identifier: "es_MX")).first
            else { break }
            let city = mark.locality ?? mark.subAdministrativeArea ?? mark.name
            let region = mark.administrativeArea ?? mark.country
            let parts = [city, region].compactMap { $0 }.filter { !$0.isEmpty }
            var unique: [String] = []
            for part in parts where !unique.contains(part) { unique.append(part) }
            names[key] = unique.isEmpty ? "Lugar sin nombre" : unique.joined(separator: ", ")
            try? await Task.sleep(nanoseconds: 700_000_000)
        }
    }
}
