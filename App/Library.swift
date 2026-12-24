import SwiftUI
import Photos
import LocalAuthentication

@MainActor
final class Library: ObservableObject {
    enum Tab: Hashable { case home, swipe, browse, review, settings }

    @Published var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published var items: [MediaItem] = []
    @Published var decisions: [String: Decision] = [:] { didSet { saveDecisions() } }
    @Published var history: [String] = []
    @Published var loading = false
    @Published var progress: Double = 0
    @Published var tab: Tab = .home
    @Published var filter: MediaFilter = .all
    @Published var celebration: Celebration?
    @Published var hiddenUnlocked = false

    @AppStorage("accent") var accentIndex = 0
    @AppStorage("appearance") var appearanceRaw = Appearance.system.rawValue
    @AppStorage("autoplay") var autoplay = true
    @AppStorage("protectFavorites") var protectFavorites = false

    struct Celebration: Identifiable {
        let id = UUID()
        let count: Int
        let bytes: Int64
    }

    var accent: Accent { Accent(rawValue: accentIndex) ?? .purple }
    var appearance: Appearance { Appearance(rawValue: appearanceRaw) ?? .system }

    init() {
        if let data = UserDefaults.standard.data(forKey: "decisions"),
           let saved = try? JSONDecoder().decode([String: Decision].self, from: data) {
            decisions = saved
        }
    }

    // MARK: - Fototeca

    var authorized: Bool { status == .authorized || status == .limited }

    func requestAccess() async {
        status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        await reload()
    }

    func reload() async {
        status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard authorized, !loading else { return }
        loading = true
        progress = 0
        let report: @Sendable (Double) -> Void = { value in
            Task { @MainActor [weak self] in self?.progress = value }
        }
        let result = await Task.detached(priority: .userInitiated) {
            Library.scan(progress: report)
        }.value
        items = result
        loading = false
    }

    /// Recorre la fototeca. El tamaño de cada elemento se guarda para no volver a calcularlo.
    nonisolated static func scan(progress: @escaping (Double) -> Void) -> [MediaItem] {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("assets.json")
        var cache = (try? JSONDecoder().decode([String: AssetInfo].self, from: Data(contentsOf: url))) ?? [:]

        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.includeHiddenAssets = true
        let fetch = PHAsset.fetchAssets(with: options)
        var list: [MediaItem] = []
        list.reserveCapacity(fetch.count)

        for index in 0..<fetch.count {
            let asset = fetch.object(at: index)
            guard asset.mediaType == .image || asset.mediaType == .video else { continue }
            let modified = asset.modificationDate?.timeIntervalSince1970 ?? 0
            let info: AssetInfo
            if let cached = cache[asset.localIdentifier], cached.modified == modified {
                info = cached
            } else {
                let resources = PHAssetResource.assetResources(for: asset)
                let bytes = resources.reduce(Int64(0)) { total, resource in
                    total + ((resource.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0)
                }
                let edited = resources.contains { $0.type == .adjustmentData }
                info = AssetInfo(bytes: bytes, edited: edited, modified: modified)
                cache[asset.localIdentifier] = info
            }
            list.append(MediaItem(asset: asset, bytes: info.bytes, edited: info.edited))
            if index % 100 == 0 { progress(Double(index) / Double(max(1, fetch.count))) }
        }
        try? JSONEncoder().encode(cache).write(to: url)
        return list
    }

    // MARK: - Ocultos

    /// Pide Face ID (o el código del iPhone) antes de mostrar lo oculto.
    func unlockHidden() async {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // Solo se abre sin preguntar si el iPhone no tiene código.
            hiddenUnlocked = error?.code == LAError.passcodeNotSet.rawValue
            return
        }
        let ok = try? await context.evaluatePolicy(.deviceOwnerAuthentication,
                                                   localizedReason: "Ver tus fotos y videos ocultos")
        hiddenUnlocked = ok == true
    }

    func isLocked(_ item: MediaItem) -> Bool { item.isHidden && !hiddenUnlocked }

    // MARK: - Consultas

    func matching(_ filter: MediaFilter) -> [MediaItem] {
        items.filter { filter.matches($0, protectFavorites: protectFavorites) }
    }

    func pending(_ filter: MediaFilter) -> [MediaItem] {
        matching(filter).filter { decisions[$0.id] == nil }
    }

    var trash: [MediaItem] { items.filter { decisions[$0.id] == .drop } }
    var keptCount: Int { items.filter { decisions[$0.id] == .keep }.count }

    func bytes(_ list: [MediaItem]) -> Int64 { list.reduce(0) { $0 + $1.bytes } }

    // MARK: - Decisiones

    func decide(_ item: MediaItem, _ decision: Decision) {
        decisions[item.id] = decision
        history.append(item.id)
    }

    func undo() {
        guard let last = history.popLast() else { return }
        decisions[last] = nil
    }

    func mark(_ list: [MediaItem], _ decision: Decision) {
        var copy = decisions
        for item in list { copy[item.id] = decision }
        decisions = copy
    }

    func clear(_ list: [MediaItem]) {
        var copy = decisions
        for item in list { copy[item.id] = nil }
        decisions = copy
        let ids = Set(list.map(\.id))
        history.removeAll { ids.contains($0) }
    }

    func resetHistory() {
        decisions = [:]
        history = []
    }

    private func saveDecisions() {
        UserDefaults.standard.set(try? JSONEncoder().encode(decisions), forKey: "decisions")
    }

    // MARK: - Borrado

    /// iOS pide una sola confirmación para todo el lote. Si la persona cancela, no cambia nada.
    func deleteTrash() async {
        let list = trash
        guard !list.isEmpty else { return }
        let assets = list.map(\.asset)
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets as NSArray)
            }
        } catch {
            return
        }
        let ids = Set(list.map(\.id))
        items.removeAll { ids.contains($0.id) }
        clear(list)
        celebration = Celebration(count: list.count, bytes: bytes(list))
    }
}
