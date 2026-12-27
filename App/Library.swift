import SwiftUI
import Photos
import LocalAuthentication
import ImageIO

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
    @Published var hiddenKind: MediaFilter = .all
    private var classifying = false
    /// Protegidos: nunca llegan a «Por borrar», aunque se reinicie el historial.
    @Published var protectedIDs = Set(UserDefaults.standard.stringArray(forKey: "protected") ?? []) {
        didSet { UserDefaults.standard.set(Array(protectedIDs), forKey: "protected") }
    }
    /// Grupos de duplicadas que ya se resolvieron.
    @Published var resolvedGroups = Set(UserDefaults.standard.stringArray(forKey: "dupResolved") ?? []) {
        didSet { UserDefaults.standard.set(Array(resolvedGroups), forKey: "dupResolved") }
    }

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
        Task { await classify() }
    }

    /// Separa las fotos tomadas de las imágenes guardadas, poco a poco y sin frenar la app.
    private func classify() async {
        guard !classifying else { return }
        classifying = true
        defer { classifying = false }
        let waiting = items.filter { !$0.isVideo && !$0.isScreenshot && $0.camera == nil }.map(\.asset)
        for start in stride(from: 0, to: waiting.count, by: 150) {
            let batch = Array(waiting[start..<min(start + 150, waiting.count)])
            let found = await Task.detached(priority: .utility) {
                Library.readCameras(batch)
            }.value
            var copy = items
            for index in copy.indices {
                if let camera = found[copy[index].id] { copy[index].camera = camera }
            }
            items = copy
        }
    }

    nonisolated static var cameraURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("camera.json")
    }

    nonisolated static func cameraCache() -> [String: Bool] {
        (try? JSONDecoder().decode([String: Bool].self, from: Data(contentsOf: cameraURL))) ?? [:]
    }

    /// Una foto de cámara guarda la marca o el modelo del equipo; una imagen descargada no.
    nonisolated static func readCameras(_ assets: [PHAsset]) -> [String: Bool] {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.isNetworkAccessAllowed = false
        options.version = .original
        var found: [String: Bool] = [:]
        for asset in assets {
            autoreleasepool {
                PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                    guard let data,
                          let source = CGImageSourceCreateWithData(data as CFData, nil),
                          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
                    else { return }
                    let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
                    found[asset.localIdentifier] =
                        tiff?[kCGImagePropertyTIFFMake] != nil || tiff?[kCGImagePropertyTIFFModel] != nil
                }
            }
        }
        var cache = cameraCache()
        cache.merge(found) { _, new in new }
        try? JSONEncoder().encode(cache).write(to: cameraURL)
        return found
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
        let cameras = cameraCache()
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
            list.append(MediaItem(asset: asset, bytes: info.bytes, edited: info.edited,
                                  camera: cameras[asset.localIdentifier]))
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

    /// `within` solo se usa dentro de Ocultos.
    func matching(_ filter: MediaFilter, within kind: MediaFilter = .all) -> [MediaItem] {
        items.filter { item in
            if filter == .hidden { return item.isHidden && passes(kind, item) }
            return !item.isHidden && passes(filter, item)
        }
    }

    private func passes(_ kind: MediaFilter, _ item: MediaItem) -> Bool {
        kind == .saved ? isProtected(item) : kind.matchesKind(item, protectFavorites: protectFavorites)
    }

    func pending(_ filter: MediaFilter, within kind: MediaFilter = .all) -> [MediaItem] {
        matching(filter, within: kind).filter { decisions[$0.id] == nil && !isProtected($0) }
    }

    /// Lo que se cuenta en cada tarjeta: por revisar o, en Protegidos, todos.
    func shown(_ filter: MediaFilter, within kind: MediaFilter = .all) -> [MediaItem] {
        let saved = filter == .saved || (filter == .hidden && kind == .saved)
        return saved ? matching(filter, within: kind) : pending(filter, within: kind)
    }

    // MARK: - Protección

    func isProtected(_ item: MediaItem) -> Bool { protectedIDs.contains(item.id) }

    func protect(_ list: [MediaItem]) {
        clear(list)
        protectedIDs.formUnion(list.map(\.id))
    }

    func unprotect(_ list: [MediaItem]) {
        protectedIDs.subtract(list.map(\.id))
    }

    // Lo que se está barriendo ahora, con el filtro de Ocultos aplicado.
    var currentMatching: [MediaItem] { matching(filter, within: hiddenKind) }
    var currentPending: [MediaItem] { pending(filter, within: hiddenKind) }
    var currentLabel: String {
        filter == .hidden && hiddenKind != .all ? "\(filter.label) · \(hiddenKind.label)" : filter.label
    }

    var trash: [MediaItem] { items.filter { decisions[$0.id] == .drop && !isProtected($0) } }
    var keptCount: Int { items.filter { decisions[$0.id] == .keep }.count }

    func bytes(_ list: [MediaItem]) -> Int64 { list.reduce(0) { $0 + $1.bytes } }

    // MARK: - Decisiones

    func decide(_ item: MediaItem, _ decision: Decision) {
        if decision == .drop && isProtected(item) { return }
        decisions[item.id] = decision
        history.append(item.id)
    }

    func undo() {
        guard let last = history.popLast() else { return }
        decisions[last] = nil
    }

    func mark(_ list: [MediaItem], _ decision: Decision) {
        var copy = decisions
        for item in list where decision != .drop || !isProtected(item) { copy[item.id] = decision }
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
        resolvedGroups = []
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
