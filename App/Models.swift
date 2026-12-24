import Foundation
import Photos

struct MediaItem: Identifiable, Hashable {
    let asset: PHAsset
    var bytes: Int64
    var edited: Bool
    /// true: tomada con una cámara. false: imagen guardada o descargada. nil: aún no se sabe.
    var camera: Bool? = nil

    var id: String { asset.localIdentifier }
    var isHidden: Bool { asset.isHidden }
    var isVideo: Bool { asset.mediaType == .video }
    var isScreenshot: Bool { asset.mediaSubtypes.contains(.photoScreenshot) }
    var isImage: Bool { !isVideo && !isScreenshot && camera == false }
    var isLive: Bool { asset.mediaSubtypes.contains(.photoLive) }

    var kind: String {
        if isVideo { return "Video · " + Fmt.clock(asset.duration) }
        if isScreenshot { return "Captura" }
        if isLive { return "Live Photo" }
        return "Foto"
    }
}

struct AssetInfo: Codable {
    var bytes: Int64
    var edited: Bool
    var modified: Double
}

enum Decision: String, Codable {
    case keep, drop
}

enum MediaFilter: String, CaseIterable, Identifiable {
    case all, heavy, videos, screenshots, photos, images, edited, favorites, live, hidden

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "Todo"
        case .heavy: return "Videos pesados"
        case .videos: return "Videos"
        case .screenshots: return "Capturas"
        case .photos: return "Fotos"
        case .images: return "Imágenes"
        case .edited: return "Editadas"
        case .favorites: return "Favoritos"
        case .live: return "Live Photos"
        case .hidden: return "Ocultos"
        }
    }

    var symbol: String {
        switch self {
        case .all: return "square.grid.2x2.fill"
        case .heavy: return "video.fill"
        case .videos: return "play.rectangle.fill"
        case .screenshots: return "camera.viewfinder"
        case .photos: return "camera.fill"
        case .images: return "photo.fill"
        case .edited: return "slider.horizontal.3"
        case .favorites: return "heart.fill"
        case .live: return "livephoto"
        case .hidden: return "eye.slash.fill"
        }
    }

    var colors: (UInt, UInt) {
        switch self {
        case .all: return (0x6D48F0, 0x3B22A8)
        case .heavy: return (0xC0266F, 0x7C1650)
        case .videos: return (0x1D4ED8, 0x152E7A)
        case .screenshots: return (0xC2410C, 0x7C2408)
        case .photos: return (0x0F766E, 0x0B4A46)
        case .images: return (0x0369A1, 0x0C4A6E)
        case .edited: return (0x5B3FA8, 0x34236B)
        case .favorites: return (0x9D2497, 0x5E1460)
        case .live: return (0xB0361B, 0x6E1E0E)
        case .hidden: return (0x475569, 0x1E293B)
        }
    }

    func matches(_ item: MediaItem, protectFavorites: Bool) -> Bool {
        // Lo oculto solo aparece en su propio apartado.
        if item.isHidden != (self == .hidden) { return false }
        return matchesKind(item, protectFavorites: protectFavorites)
    }

    /// Solo el tipo, sin mirar si está oculto. Sirve para filtrar dentro de Ocultos.
    func matchesKind(_ item: MediaItem, protectFavorites: Bool) -> Bool {
        switch self {
        case .hidden: return true
        case .all: return !(protectFavorites && item.asset.isFavorite)
        case .heavy: return item.isVideo && item.bytes >= 100_000_000
        case .videos: return item.isVideo
        case .screenshots: return item.isScreenshot
        case .photos: return !item.isVideo && !item.isScreenshot && !item.isImage
        case .images: return item.isImage
        case .edited: return item.edited
        case .favorites: return item.asset.isFavorite
        case .live: return item.isLive
        }
    }
}
