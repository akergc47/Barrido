import SwiftUI
import Photos
import Vision
import AVFoundation

/// Grupo encontrado al analizar, todavía sin mirar las decisiones de la persona.
struct RawGroup: Sendable {
    let ids: [String]
    let exact: Bool
    let sure: Bool
}

/// Grupo listo para mostrar: la primera es la que conviene conservar.
struct DupGroup: Identifiable {
    let id: String
    let items: [MediaItem]
    let exact: Bool
    let sure: Bool
    /// Las sobrantes. Nunca incluye favoritos ni protegidos.
    let extras: [MediaItem]
}

/// Huella de una foto para compararla sin volver a leerla.
struct PhotoPrint: Codable {
    var modified: Double
    var hash: UInt64
    var sharp: Float
    var gray: Data
    var feature: Data
}

/// Huellas de varios momentos de un video.
struct VideoPrint: Codable {
    var modified: Double
    var frames: [Data]
}

@MainActor
final class DuplicateFinder: ObservableObject {
    @Published var groups: [RawGroup] = []
    @Published var sharpness: [String: Float] = [:]
    @Published var progress: Double = 0
    @Published var analyzing = false

    func analyze(_ items: [MediaItem]) async {
        guard !analyzing else { return }
        analyzing = true
        progress = 0
        let visible = items
        let report: @Sendable (Double) -> Void = { value in
            Task { @MainActor [weak self] in self?.progress = value }
        }
        let result = await Task.detached(priority: .userInitiated) {
            DuplicateFinder.work(visible, progress: report)
        }.value
        groups = result.groups
        sharpness = result.sharpness
        analyzing = false
    }

    /// Cruza lo encontrado con lo que la persona ya decidió.
    func visibleGroups(_ library: Library, hidden: Bool = false) -> [DupGroup] {
        let byID = Dictionary(library.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return groups.compactMap { raw in
            let key = raw.ids.sorted().joined(separator: "|")
            guard !library.resolvedGroups.contains(key) else { return nil }
            let members = raw.ids.compactMap { byID[$0] }
                .filter { $0.isHidden == hidden && library.decisions[$0.id] != .drop }
            guard members.count > 1 else { return nil }
            let ordered = members.sorted { a, b in
                if library.isProtected(a) != library.isProtected(b) { return library.isProtected(a) }
                return better(a, than: b)
            }
            let extras = Array(ordered.dropFirst()).filter { !$0.asset.isFavorite && !library.isProtected($0) }
            return DupGroup(id: key, items: ordered, exact: raw.exact, sure: raw.sure, extras: extras)
        }
    }

    /// Favorita, editada, más resolución, más nítida y, al final, más pesada.
    private func better(_ a: MediaItem, than b: MediaItem) -> Bool {
        if a.asset.isFavorite != b.asset.isFavorite { return a.asset.isFavorite }
        if a.edited != b.edited { return a.edited }
        let pa = Double(a.asset.pixelWidth * a.asset.pixelHeight)
        let pb = Double(b.asset.pixelWidth * b.asset.pixelHeight)
        if abs(pa - pb) > 0.1 * max(pa, pb) { return pa > pb }
        let sa = sharpness[a.id] ?? 0
        let sb = sharpness[b.id] ?? 0
        if sa != sb { return sa > sb }
        return a.bytes > b.bytes
    }

    // MARK: - Análisis (fuera de la pantalla principal)

    nonisolated static func work(_ items: [MediaItem], progress: @escaping (Double) -> Void)
        -> (groups: [RawGroup], sharpness: [String: Float]) {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("prints.plist")
        var cache = (try? PropertyListDecoder().decode([String: PhotoPrint].self, from: Data(contentsOf: url))) ?? [:]
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary

        let photos = items.filter { !$0.isVideo }
            .sorted { ($0.asset.creationDate ?? .distantPast) < ($1.asset.creationDate ?? .distantPast) }
        var prints: [String: PhotoPrint] = [:]
        for (index, item) in photos.enumerated() {
            let modified = item.asset.modificationDate?.timeIntervalSince1970 ?? 0
            if let saved = cache[item.id], saved.modified == modified {
                prints[item.id] = saved
            } else {
                autoreleasepool {
                    if let print = makePrint(item.asset, modified: modified) {
                        prints[item.id] = print
                        cache[item.id] = print
                    }
                }
            }
            if index % 25 == 0 { progress(Double(index) / Double(max(1, photos.count))) }
            if index % 1000 == 999 { try? encoder.encode(cache).write(to: url) }
        }
        try? encoder.encode(cache).write(to: url)

        // Une las que se parecen (unión de conjuntos).
        var parent = Array(0..<photos.count)
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        var farthest: [Int: Float] = [:]
        var links: [(Int, Int, Float)] = []

        // Idénticas: pueden estar en cualquier fecha.
        var buckets: [UInt64: [Int]] = [:]
        for (i, item) in photos.enumerated() {
            if let p = prints[item.id] { buckets[p.hash, default: []].append(i) }
        }
        for bucket in buckets.values where bucket.count > 1 {
            let list = Array(bucket.prefix(200))
            for (n, i) in list.enumerated() {
                for j in list.dropFirst(n + 1) where root(i) != root(j) {
                    if same(photos[i], photos[j], prints) { links.append((i, j, 0)) ; parent[root(j)] = root(i) }
                }
            }
        }
        // Parecidas: tomadas con poca diferencia de tiempo. Las capturas solo cuentan si son idénticas.
        for i in photos.indices where !photos[i].isScreenshot {
            guard let a = prints[photos[i].id], let date = photos[i].asset.creationDate else { continue }
            for j in (i + 1)..<min(photos.count, i + 9) where !photos[j].isScreenshot {
                guard let b = prints[photos[j].id], let other = photos[j].asset.creationDate,
                      other.timeIntervalSince(date) <= 120 else { continue }
                let d = distance(a.feature, b.feature)
                if d < 0.5 {
                    links.append((i, j, d))
                    parent[root(j)] = root(i)
                }
            }
        }
        for (i, _, d) in links { farthest[root(i)] = max(farthest[root(i)] ?? 0, d) }

        var members: [Int: [Int]] = [:]
        for i in photos.indices { members[root(i), default: []].append(i) }
        var found: [(Date, RawGroup)] = []
        for (key, list) in members where list.count > 1 {
            let first = photos[list[0]]
            let exact = list.dropFirst().allSatisfy { same(first, photos[$0], prints) }
            let group = RawGroup(ids: list.map { photos[$0].id }, exact: exact,
                                 sure: exact || (farthest[key] ?? 1) < 0.3)
            found.append((first.asset.creationDate ?? .distantPast, group))
        }

        found += videoGroups(items.filter(\.isVideo)) { progress($0) }

        let groups = found.sorted { $0.0 > $1.0 }.map(\.1)
        return (groups, prints.mapValues(\.sharp))
    }

    /// Videos iguales o parecidos: copias recomprimidas y tomas de lo mismo.
    nonisolated static func videoGroups(_ items: [MediaItem], progress: (Double) -> Void)
        -> [(Date, RawGroup)] {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("videoprints.plist")
        var cache = (try? PropertyListDecoder().decode([String: VideoPrint].self, from: Data(contentsOf: url))) ?? [:]
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary

        let videos = items.sorted { $0.asset.duration < $1.asset.duration }
        var prints: [String: [Data]] = [:]
        for (index, item) in videos.enumerated() {
            progress(Double(index) / Double(max(1, videos.count)))
            let modified = item.asset.modificationDate?.timeIntervalSince1970 ?? 0
            if let saved = cache[item.id], saved.modified == modified {
                prints[item.id] = saved.frames
            } else {
                autoreleasepool {
                    if let frames = videoFrames(item.asset) {
                        prints[item.id] = frames
                        cache[item.id] = VideoPrint(modified: modified, frames: frames)
                    }
                }
                if index % 20 == 19 { try? encoder.encode(cache).write(to: url) }
            }
        }
        try? encoder.encode(cache).write(to: url)

        var parent = Array(0..<videos.count)
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        func key(_ item: MediaItem) -> String {
            "\(Int(item.asset.duration * 10))-\(item.asset.pixelWidth)x\(item.asset.pixelHeight)-\(item.bytes)"
        }
        // Idénticos: misma duración, medidas y peso (no hace falta leer el video).
        var twins: [String: Int] = [:]
        for (i, item) in videos.enumerated() where item.bytes > 0 {
            if let other = twins[key(item)] { parent[root(i)] = root(other) }
            else { twins[key(item)] = i }
        }
        // Parecidos: duran casi lo mismo, o se grabaron con pocos minutos de diferencia.
        let byDate = videos.indices.sorted {
            (videos[$0].asset.creationDate ?? .distantPast) < (videos[$1].asset.creationDate ?? .distantPast)
        }
        func compare(_ i: Int, _ j: Int, limit: Float) {
            guard root(i) != root(j),
                  let a = prints[videos[i].id], let b = prints[videos[j].id],
                  a.count == b.count, !a.isEmpty else { return }
            // Primero el cuadro de en medio, para descartar rápido.
            let middle = a.count / 2
            guard distance(a[middle], b[middle]) < 0.6 else { return }
            let all = zip(a, b).map { distance($0, $1) }
            if all.reduce(0, +) / Float(all.count) < limit { parent[root(j)] = root(i) }
        }
        func shape(_ item: MediaItem) -> Double {
            Double(item.asset.pixelWidth) / Double(max(1, item.asset.pixelHeight))
        }
        for i in videos.indices {
            let duration = videos[i].asset.duration
            var j = i + 1
            while j < videos.count, videos[j].asset.duration - duration <= max(1, duration * 0.03) {
                if abs(shape(videos[i]) - shape(videos[j])) < 0.03 { compare(i, j, limit: 0.4) }
                j += 1
            }
        }
        for (n, i) in byDate.enumerated() {
            guard let date = videos[i].asset.creationDate else { continue }
            for j in byDate.dropFirst(n + 1).prefix(6) {
                guard let other = videos[j].asset.creationDate, other.timeIntervalSince(date) <= 180 else { break }
                compare(i, j, limit: 0.45)
            }
        }

        var members: [Int: [MediaItem]] = [:]
        for i in videos.indices { members[root(i), default: []].append(videos[i]) }
        return members.values.filter { $0.count > 1 }.map { list in
            let exact = Set(list.map(key)).count == 1
            // Los parecidos nunca vienen marcados: se revisan a mano.
            return (list[0].asset.creationDate ?? .distantPast,
                    RawGroup(ids: list.map(\.id), exact: exact, sure: exact))
        }
    }

    /// Cinco cuadros repartidos a lo largo del video. Los que solo están en iCloud se omiten.
    nonisolated static func videoFrames(_ asset: PHAsset) -> [Data]? {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = false
        let wait = DispatchSemaphore(value: 0)
        var video: AVAsset?
        PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { result, _, _ in
            video = result
            wait.signal()
        }
        guard wait.wait(timeout: .now() + 10) == .success, let video else { return nil }

        let generator = AVAssetImageGenerator(asset: video)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 360, height: 360)
        let slack = CMTime(seconds: 0.2, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = slack
        generator.requestedTimeToleranceAfter = slack

        var frames: [Data] = []
        for fraction in [0.1, 0.3, 0.5, 0.7, 0.9] {
            let time = CMTime(seconds: asset.duration * fraction, preferredTimescale: 600)
            guard let image = try? generator.copyCGImage(at: time, actualTime: nil),
                  let feature = featurePrint(image) else { return nil }
            frames.append(feature)
        }
        return frames
    }

    nonisolated static func featurePrint(_ image: CGImage) -> Data? {
        let request = VNGenerateImageFeaturePrintRequest()
        request.revision = VNGenerateImageFeaturePrintRequestRevision2
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return request.results?.first?.data
    }

    nonisolated static func same(_ a: MediaItem, _ b: MediaItem, _ prints: [String: PhotoPrint]) -> Bool {
        guard let x = prints[a.id], let y = prints[b.id], x.gray.count == y.gray.count else { return false }
        let ra = Double(a.asset.pixelWidth) / Double(max(1, a.asset.pixelHeight))
        let rb = Double(b.asset.pixelWidth) / Double(max(1, b.asset.pixelHeight))
        guard abs(ra - rb) < 0.02 else { return false }
        var total = 0
        var worst = 0
        for (m, n) in zip(x.gray, y.gray) {
            let diff = abs(Int(m) - Int(n))
            total += diff
            worst = max(worst, diff)
        }
        return Double(total) / Double(max(1, x.gray.count)) < 1.5 && worst < 20
    }

    nonisolated static func distance(_ a: Data, _ b: Data) -> Float {
        guard a.count == b.count, !a.isEmpty else { return 10 }
        return a.withUnsafeBytes { x in
            b.withUnsafeBytes { y in
                let u = x.bindMemory(to: Float.self)
                let v = y.bindMemory(to: Float.self)
                var sum: Float = 0
                for i in 0..<u.count { sum += (u[i] - v[i]) * (u[i] - v[i]) }
                return sum.squareRoot()
            }
        }
    }

    nonisolated static func makePrint(_ asset: PHAsset, modified: Double) -> PhotoPrint? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.isNetworkAccessAllowed = false
        options.resizeMode = .fast
        var image: CGImage?
        for mode in [PHImageRequestOptionsDeliveryMode.highQualityFormat, .fastFormat] where image == nil {
            options.deliveryMode = mode
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 360, height: 360),
                                                  contentMode: .aspectFit, options: options) { result, _ in
                image = result?.cgImage
            }
        }
        guard let image else { return nil }

        guard let feature = featurePrint(image),
              let small = gray(image, 9, 8),
              let medium = gray(image, 32, 32),
              let large = gray(image, 256, 256) else { return nil }

        var hash: UInt64 = 0
        for row in 0..<8 {
            for column in 0..<8 {
                hash <<= 1
                if small[row * 9 + column] > small[row * 9 + column + 1] { hash |= 1 }
            }
        }
        // Nitidez: cuánto cambian los bordes (varianza del laplaciano).
        var sum: Float = 0
        var squares: Float = 0
        for y in 1..<255 {
            for x in 1..<255 {
                let i = y * 256 + x
                let value = Float(4 * Int(large[i]) - Int(large[i - 1]) - Int(large[i + 1])
                                  - Int(large[i - 256]) - Int(large[i + 256]))
                sum += value
                squares += value * value
            }
        }
        let n = Float(254 * 254)
        let sharp = squares / n - (sum / n) * (sum / n)
        return PhotoPrint(modified: modified, hash: hash, sharp: sharp, gray: Data(medium), feature: feature)
    }

    nonisolated static func gray(_ image: CGImage, _ width: Int, _ height: Int) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: width * height)
        let ok = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return ok ? pixels : nil
    }
}
