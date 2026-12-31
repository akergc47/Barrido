import Foundation
import Photos
import CoreGraphics

/// Medidas de una foto para saber si salió borrosa, oscura o por accidente.
struct QualityInfo: Codable {
    var modified: Double
    /// Nitidez: varianza del laplaciano en una copia de 256 × 256.
    var sharp: Float
    /// Brillo promedio, de 0 a 255.
    var mean: Float
    /// Qué tanto cambia el brillo (desviación). Casi cero es una imagen pareja: bolsillo, techo, dedo.
    var spread: Float
}

enum QualityIssue: String {
    case blurry, dark, accidental

    var label: String {
        switch self {
        case .blurry: return "Borrosa"
        case .dark: return "Oscura"
        case .accidental: return "Accidental"
        }
    }

    static func of(_ q: QualityInfo, _ level: Sensitivity) -> QualityIssue? {
        let i = level.rawValue
        let flat: [Float] = [5, 8, 12]
        let dark: [Float] = [12, 20, 30]
        let dim: [Float] = [28, 38, 50]
        let soft: [Float] = [30, 60, 110]
        let blur: [Float] = [22, 45, 90]
        if q.spread < flat[i] { return .accidental }
        if q.mean < dark[i] { return .dark }
        if q.mean < dim[i] && q.sharp < soft[i] { return .accidental }
        if q.sharp < blur[i] { return .blurry }
        return nil
    }
}

enum Quality {
    static var url: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("quality.plist")
    }

    static func load() -> [String: QualityInfo] {
        (try? PropertyListDecoder().decode([String: QualityInfo].self, from: Data(contentsOf: url))) ?? [:]
    }

    static func save(_ cache: [String: QualityInfo]) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try? encoder.encode(cache).write(to: url)
    }

    /// Mide un lote. Solo usa lo que ya está en el iPhone; lo que vive en iCloud se omite.
    static func measure(_ assets: [PHAsset]) -> [String: QualityInfo] {
        var found: [String: QualityInfo] = [:]
        for asset in assets {
            autoreleasepool {
                let modified = asset.modificationDate?.timeIntervalSince1970 ?? 0
                if let info = measure(asset, modified: modified) { found[asset.localIdentifier] = info }
            }
        }
        return found
    }

    static func measure(_ asset: PHAsset, modified: Double) -> QualityInfo? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.isNetworkAccessAllowed = false
        options.resizeMode = .fast
        var image: CGImage?
        for mode in [PHImageRequestOptionsDeliveryMode.highQualityFormat, .fastFormat] where image == nil {
            options.deliveryMode = mode
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 320, height: 320),
                                                  contentMode: .aspectFit, options: options) { result, _ in
                image = result?.cgImage
            }
        }
        guard let image, let pixels = DuplicateFinder.gray(image, 256, 256) else { return nil }
        var sum: Float = 0
        var squares: Float = 0
        for value in pixels {
            let v = Float(value)
            sum += v
            squares += v * v
        }
        let count = Float(pixels.count)
        let mean = sum / count
        let spread = max(0, squares / count - mean * mean).squareRoot()

        var lap: Float = 0
        var lapSquares: Float = 0
        for y in 1..<255 {
            for x in 1..<255 {
                let i = y * 256 + x
                let value = Float(4 * Int(pixels[i]) - Int(pixels[i - 1]) - Int(pixels[i + 1])
                                  - Int(pixels[i - 256]) - Int(pixels[i + 256]))
                lap += value
                lapSquares += value * value
            }
        }
        let n = Float(254 * 254)
        let sharp = lapSquares / n - (lap / n) * (lap / n)
        return QualityInfo(modified: modified, sharp: sharp, mean: mean, spread: spread)
    }
}
