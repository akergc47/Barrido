import Foundation
import Photos
import AVFoundation

/// Calidad para comprimir un video.
enum VideoQuality: Int, CaseIterable, Identifiable {
    case high, medium, light
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .high: return "Alta · 1080p"
        case .medium: return "Media · 720p"
        case .light: return "Ligera · 540p"
        }
    }
    var preset: String {
        switch self {
        case .high: return AVAssetExportPresetHEVC1920x1080
        case .medium: return AVAssetExportPreset1280x720
        case .light: return AVAssetExportPreset960x540
        }
    }
}

/// Reemplaza videos por una copia comprimida y Live Photos por su foto fija.
/// La copia nueva conserva fecha, ubicación, favorito y oculto. El original va a Eliminados.
@MainActor
final class Shrinker: ObservableObject {
    struct Outcome: Identifiable {
        let id = UUID()
        let done: Int
        let skipped: Int
        let saved: Int64
        let cancelled: Bool
    }

    @Published var running = false
    @Published var progress: Double = 0
    @Published var status = ""
    @Published var outcome: Outcome?

    private struct Ready {
        let item: MediaItem
        let url: URL
        let type: PHAssetResourceType
        let saved: Int64
    }

    private var tempFolder: URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Barrido", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func fileSize(_ url: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.int64Value ?? 0
    }

    // MARK: - Videos

    func compress(_ items: [MediaItem], quality: VideoQuality) async -> Outcome? {
        guard !running, !items.isEmpty else { return nil }
        running = true
        progress = 0
        defer { running = false }
        var ready: [Ready] = []
        var skipped = 0
        for (n, item) in items.enumerated() {
            status = "Comprimiendo \(n + 1) de \(items.count)…"
            guard let video = await avAsset(item.asset),
                  let session = AVAssetExportSession(asset: video, presetName: quality.preset) else {
                skipped += 1
                continue
            }
            let url = tempFolder.appendingPathComponent(UUID().uuidString + ".mp4")
            session.outputURL = url
            session.outputFileType = .mp4
            session.shouldOptimizeForNetworkUse = false
            session.exportAsynchronously {}
            var waited = 0
            while session.status == .waiting || session.status == .exporting
                    || (session.status == .unknown && waited < 40) {
                waited += 1
                progress = (Double(n) + Double(session.progress)) / Double(items.count)
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            let size = fileSize(url)
            // Si no ahorra al menos 15 %, no vale la pena cambiarlo.
            guard session.status == .completed, size > 0, Double(size) < Double(item.bytes) * 0.85 else {
                try? FileManager.default.removeItem(at: url)
                skipped += 1
                continue
            }
            ready.append(Ready(item: item, url: url, type: .video, saved: item.bytes - size))
        }
        progress = 1
        return await replace(ready, skipped: skipped)
    }

    private func avAsset(_ asset: PHAsset) async -> AVAsset? {
        await withCheckedContinuation { continuation in
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .highQualityFormat
            options.version = .current
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { video, _, _ in
                continuation.resume(returning: video)
            }
        }
    }

    // MARK: - Live Photos

    func flatten(_ items: [MediaItem]) async -> Outcome? {
        guard !running, !items.isEmpty else { return nil }
        running = true
        progress = 0
        defer { running = false }
        var ready: [Ready] = []
        var skipped = 0
        for (n, item) in items.enumerated() {
            status = "Preparando \(n + 1) de \(items.count)…"
            progress = Double(n) / Double(items.count)
            let resources = PHAssetResource.assetResources(for: item.asset)
            guard let photo = resources.first(where: { $0.type == .fullSizePhoto })
                    ?? resources.first(where: { $0.type == .photo }) else {
                skipped += 1
                continue
            }
            let ext = (photo.originalFilename as NSString).pathExtension
            let url = tempFolder.appendingPathComponent(UUID().uuidString + "." + (ext.isEmpty ? "heic" : ext))
            let ok = await write(photo, to: url)
            let size = fileSize(url)
            guard ok, size > 0, size < item.bytes else {
                try? FileManager.default.removeItem(at: url)
                skipped += 1
                continue
            }
            ready.append(Ready(item: item, url: url, type: .photo, saved: item.bytes - size))
        }
        progress = 1
        return await replace(ready, skipped: skipped)
    }

    private func write(_ resource: PHAssetResource, to url: URL) async -> Bool {
        await withCheckedContinuation { continuation in
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = true
            PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: options) { error in
                continuation.resume(returning: error == nil)
            }
        }
    }

    // MARK: - Cambio en la fototeca

    /// Un solo cambio: crea las copias y manda los originales a Eliminados.
    /// iOS pide una confirmación; si la persona cancela, no cambia nada.
    private func replace(_ ready: [Ready], skipped: Int) async -> Outcome {
        guard !ready.isEmpty else {
            let result = Outcome(done: 0, skipped: skipped, saved: 0, cancelled: false)
            outcome = result
            return result
        }
        status = "Esperando tu confirmación…"
        let list = ready
        do {
            try await PHPhotoLibrary.shared().performChanges {
                for entry in list {
                    let request = PHAssetCreationRequest.forAsset()
                    let options = PHAssetResourceCreationOptions()
                    options.shouldMoveFile = true
                    request.addResource(with: entry.type, fileURL: entry.url, options: options)
                    request.creationDate = entry.item.asset.creationDate
                    request.location = entry.item.asset.location
                    request.isFavorite = entry.item.asset.isFavorite
                    request.isHidden = entry.item.asset.isHidden
                }
                PHAssetChangeRequest.deleteAssets(list.map(\.item.asset) as NSArray)
            }
        } catch {
            for entry in list { try? FileManager.default.removeItem(at: entry.url) }
            let result = Outcome(done: 0, skipped: skipped, saved: 0, cancelled: true)
            outcome = result
            return result
        }
        let result = Outcome(done: list.count, skipped: skipped,
                             saved: list.reduce(0) { $0 + $1.saved }, cancelled: false)
        outcome = result
        return result
    }
}
