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
    /// Medidas de nitidez y brillo de cada foto.
    @Published var quality: [String: QualityInfo] = [:]
    @Published var analyzingQuality = false
    @Published var qualityProgress: Double = 0
    /// Ráfagas con todas sus tomas, y las tomas que no aparecen sueltas en la fototeca.
    @Published var bursts: [Burst] = []
    @Published var burstExtras: [MediaItem] = []
    /// Lote por mes o por lugar que se está barriendo. Si hay uno, manda sobre el filtro.
    @Published var batch: SweepBatch?
    @Published var stats = Stats.load() { didSet { stats.save() } }
    /// Lo decidido desde que abriste la app (para el resumen de la sesión).
    @Published var session: [String: Decision] = [:]
    @Published var sessionFreed: Int64 = 0
    @Published var sessionDeleted = 0
    @Published var sessionStart = Date()
    /// Último deslizado, para el aviso con «Deshacer».
    @Published var lastAction: LastAction?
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
    @AppStorage("screenshotAge") var screenshotAgeRaw = ScreenshotAge.month.rawValue
    @AppStorage("sensitivity") var sensitivityRaw = Sensitivity.normal.rawValue
    @AppStorage("goalGB") var goalGB = 5
    @AppStorage("sortOrder") var sortRaw = SortOrder.auto.rawValue
    @AppStorage("hiddenSortOrder") var hiddenSortRaw = SortOrder.auto.rawValue

    var screenshotAge: ScreenshotAge { ScreenshotAge(rawValue: screenshotAgeRaw) ?? .month }
    var sensitivity: Sensitivity { Sensitivity(rawValue: sensitivityRaw) ?? .normal }
    var goalBytes: Int64 { Int64(goalGB) * 1_000_000_000 }

    struct LastAction: Identifiable {
        let id = UUID()
        let decision: Decision
        let bytes: Int64
    }

    struct Burst: Identifiable {
        let id: String
        let frames: [MediaItem]
    }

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
        items = result.items
        burstExtras = result.extras
        bursts = result.bursts
        loading = false
        Task {
            await classify()
            await analyzeQuality()
        }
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

    /// Mide nitidez y brillo de las fotos, poco a poco. Lo ya medido se guarda.
    func analyzeQuality() async {
        guard !analyzingQuality else { return }
        let cache = await Task.detached(priority: .utility) { Quality.load() }.value
        var known: [String: QualityInfo] = [:]
        var waiting: [PHAsset] = []
        for item in items where !item.isVideo && !item.isScreenshot {
            let modified = item.asset.modificationDate?.timeIntervalSince1970 ?? 0
            if let saved = cache[item.id], saved.modified == modified {
                known[item.id] = saved
            } else {
                waiting.append(item.asset)
            }
        }
        quality = known
        guard !waiting.isEmpty else { return }
        analyzingQuality = true
        qualityProgress = 0
        defer { analyzingQuality = false }
        var all = cache
        for start in stride(from: 0, to: waiting.count, by: 120) {
            let chunk = Array(waiting[start..<min(start + 120, waiting.count)])
            let found = await Task.detached(priority: .utility) { Quality.measure(chunk) }.value
            quality.merge(found) { _, new in new }
            all.merge(found) { _, new in new }
            qualityProgress = Double(min(start + 120, waiting.count)) / Double(waiting.count)
            let snapshot = all
            await Task.detached(priority: .utility) { Quality.save(snapshot) }.value
        }
    }

    func issue(_ item: MediaItem) -> QualityIssue? {
        guard !item.isVideo, !item.isScreenshot, let info = quality[item.id] else { return nil }
        return QualityIssue.of(info, sensitivity)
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
    nonisolated static func scan(progress: @escaping (Double) -> Void)
        -> (items: [MediaItem], extras: [MediaItem], bursts: [Burst]) {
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

        // Ráfagas: la fototeca solo muestra la toma principal; aquí se juntan todas.
        let known = Set(list.map(\.id))
        var extras: [MediaItem] = []
        var bursts: [Burst] = []
        let burstOptions = PHFetchOptions()
        burstOptions.includeAllBurstAssets = true
        burstOptions.includeHiddenAssets = true
        burstOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        var seen = Set<String>()
        for item in list where item.asset.representsBurst {
            guard let burstID = item.asset.burstIdentifier, seen.insert(burstID).inserted else { continue }
            let frames = PHAsset.fetchAssets(withBurstIdentifier: burstID, options: burstOptions)
            var members: [MediaItem] = []
            for index in 0..<frames.count {
                let asset = frames.object(at: index)
                if known.contains(asset.localIdentifier), let existing = list.first(where: { $0.id == asset.localIdentifier }) {
                    members.append(existing)
                    continue
                }
                let modified = asset.modificationDate?.timeIntervalSince1970 ?? 0
                let info: AssetInfo
                if let cached = cache[asset.localIdentifier], cached.modified == modified {
                    info = cached
                } else {
                    let resources = PHAssetResource.assetResources(for: asset)
                    let bytes = resources.reduce(Int64(0)) { total, resource in
                        total + ((resource.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0)
                    }
                    info = AssetInfo(bytes: bytes, edited: resources.contains { $0.type == .adjustmentData },
                                     modified: modified)
                    cache[asset.localIdentifier] = info
                }
                let extra = MediaItem(asset: asset, bytes: info.bytes, edited: info.edited, camera: true)
                members.append(extra)
                extras.append(extra)
            }
            if members.count > 1 { bursts.append(Burst(id: burstID, frames: members)) }
        }

        try? JSONEncoder().encode(cache).write(to: url)
        return (list, extras, bursts)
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
        switch kind {
        case .saved: return isProtected(item)
        case .blurry: return issue(item) != nil
        case .oldScreenshots:
            guard item.isScreenshot, let date = item.asset.creationDate else { return false }
            return Date().timeIntervalSince(date) > Double(screenshotAge.rawValue) * 86_400
        default: return kind.matchesKind(item, protectFavorites: protectFavorites)
        }
    }

    func pending(_ filter: MediaFilter, within kind: MediaFilter = .all) -> [MediaItem] {
        matching(filter, within: kind).filter { decisions[$0.id] == nil && !isProtected($0) }
    }

    /// Lo que se cuenta en cada tarjeta: por revisar o, en Protegidos, todos.
    func shown(_ filter: MediaFilter, within kind: MediaFilter = .all) -> [MediaItem] {
        let saved = filter == .saved || (filter == .hidden && kind == .saved)
        return saved ? matching(filter, within: kind) : pending(filter, within: kind)
    }

    // MARK: - Orden

    func sortOrder(hidden: Bool) -> SortOrder {
        SortOrder(rawValue: hidden ? hiddenSortRaw : sortRaw) ?? .auto
    }

    func setSort(_ order: SortOrder, hidden: Bool) {
        if hidden { hiddenSortRaw = order.rawValue } else { sortRaw = order.rawValue }
    }

    var currentSort: SortOrder { sortOrder(hidden: hiddenScope) }

    /// Ordena con el orden de lo que se está viendo. En «Recomendado», Deslizar va de lo nuevo a lo viejo
    /// y Explorar de lo pesado a lo ligero, como siempre.
    func sorted(_ list: [MediaItem], browse: Bool) -> [MediaItem] {
        Library.sort(list, by: currentSort, browse: browse)
    }

    nonisolated static func sort(_ list: [MediaItem], by order: SortOrder, browse: Bool) -> [MediaItem] {
        func date(_ item: MediaItem) -> Date { item.asset.creationDate ?? .distantPast }
        func newer(_ a: MediaItem, _ b: MediaItem) -> Bool { date(a) > date(b) }
        switch order {
        case .auto:
            return browse ? list.sorted { $0.bytes > $1.bytes } : list.sorted(by: newer)
        case .newest: return list.sorted(by: newer)
        case .oldest: return list.sorted { date($0) < date($1) }
        case .largest: return list.sorted { $0.bytes > $1.bytes }
        case .smallest: return list.sorted { $0.bytes < $1.bytes }
        case .longest:
            return list.sorted { a, b in
                if a.isVideo != b.isVideo { return a.isVideo }
                if a.isVideo { return a.asset.duration > b.asset.duration }
                return a.bytes > b.bytes
            }
        case .kind:
            func rank(_ item: MediaItem) -> Int {
                if item.isVideo { return 0 }
                if item.isLive { return 1 }
                if item.isScreenshot { return 4 }
                if item.isImage { return 3 }
                return 2
            }
            let ranks = Dictionary(list.map { ($0.id, rank($0)) }, uniquingKeysWith: { a, _ in a })
            return list.sorted { a, b in
                let ra = ranks[a.id] ?? 0, rb = ranks[b.id] ?? 0
                return ra != rb ? ra < rb : a.bytes > b.bytes
            }
        case .place:
            var cells: [String: String] = [:]
            var counts: [String: Int] = [:]
            for item in list {
                guard let location = item.asset.location else { continue }
                let cell = BatchMaker.cell(location)
                cells[item.id] = cell
                counts[cell, default: 0] += 1
            }
            return list.sorted { a, b in
                switch (cells[a.id], cells[b.id]) {
                case (nil, nil): return newer(a, b)
                case (nil, _): return false
                case (_, nil): return true
                case let (ca?, cb?):
                    if ca == cb { return newer(a, b) }
                    let na = counts[ca] ?? 0, nb = counts[cb] ?? 0
                    return na != nb ? na > nb : ca < cb
                }
            }
        }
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
    var currentMatching: [MediaItem] {
        if let batch { return items.filter { $0.isHidden == batch.hidden && batch.ids.contains($0.id) } }
        return matching(filter, within: hiddenKind)
    }
    var currentPending: [MediaItem] {
        currentMatching.filter { decisions[$0.id] == nil && !isProtected($0) }
    }
    var currentLabel: String {
        if let batch { return batch.label }
        return filter == .hidden && hiddenKind != .all ? "\(filter.label) · \(hiddenKind.label)" : filter.label
    }
    /// Lo que toca deslizar, en el orden elegido.
    var currentDeck: [MediaItem] { sorted(currentPending, browse: false) }

    /// true cuando se está trabajando con lo oculto (el filtro Ocultos o un lote de ocultos).
    var hiddenScope: Bool { batch?.hidden ?? (filter == .hidden) }
    /// Lo oculto está pedido pero falta Face ID.
    var hiddenLocked: Bool { hiddenScope && !hiddenUnlocked }

    /// El tipo que de verdad se está barriendo (dentro de Ocultos, el segundo filtro).
    var activeKind: MediaFilter { filter == .hidden ? hiddenKind : filter }

    var trash: [MediaItem] {
        (items + burstExtras).filter { decisions[$0.id] == .drop && !isProtected($0) }
    }
    var keptCount: Int { items.filter { decisions[$0.id] == .keep }.count }

    func bytes(_ list: [MediaItem]) -> Int64 { list.reduce(0) { $0 + $1.bytes } }

    // MARK: - Decisiones

    func decide(_ item: MediaItem, _ decision: Decision) {
        if decision == .drop && isProtected(item) { return }
        decisions[item.id] = decision
        history.append(item.id)
        session[item.id] = decision
        lastAction = LastAction(decision: decision, bytes: item.bytes)
        stats.touch()
    }

    func undo() {
        guard let last = history.popLast() else { return }
        decisions[last] = nil
        session[last] = nil
        lastAction = nil
    }

    func mark(_ list: [MediaItem], _ decision: Decision) {
        var copy = decisions
        var mine = session
        for item in list where decision != .drop || !isProtected(item) {
            copy[item.id] = decision
            mine[item.id] = decision
        }
        decisions = copy
        session = mine
        if !list.isEmpty { stats.touch() }
    }

    // MARK: - Sesión

    /// Una sesión nueva empieza si la app estuvo cerrada más de 15 minutos.
    func startSessionIfIdle(since date: Date?) {
        guard let date, Date().timeIntervalSince(date) > 15 * 60 else { return }
        session = [:]
        sessionFreed = 0
        sessionDeleted = 0
        sessionStart = Date()
    }

    func size(of id: String) -> Int64 {
        if let item = items.first(where: { $0.id == id }) ?? burstExtras.first(where: { $0.id == id }) {
            return item.bytes
        }
        return 0
    }

    var sessionKept: Int { session.values.filter { $0 == .keep }.count }
    var sessionDropped: Int { session.values.filter { $0 == .drop }.count }
    var sessionDropBytes: Int64 {
        let byID = Dictionary((items + burstExtras).map { ($0.id, $0.bytes) }, uniquingKeysWith: { a, _ in a })
        return session.filter { $0.value == .drop }.keys.reduce(0) { $0 + (byID[$1] ?? 0) }
    }

    /// Para lo que libera espacio fuera del borrado normal (comprimir, quitar Live).
    func recordFreed(_ bytes: Int64, items count: Int) {
        stats.freed(bytes, items: count)
        sessionFreed += max(0, bytes)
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
    @discardableResult
    func deleteTrash(present: Bool = true) async -> Celebration? {
        let list = trash
        guard !list.isEmpty else { return nil }
        let assets = list.map(\.asset)
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets as NSArray)
            }
        } catch {
            return nil
        }
        let ids = Set(list.map(\.id))
        items.removeAll { ids.contains($0.id) }
        burstExtras.removeAll { ids.contains($0.id) }
        bursts = bursts.compactMap { burst in
            let left = burst.frames.filter { !ids.contains($0.id) }
            return left.count > 1 ? Burst(id: burst.id, frames: left) : nil
        }
        let freed = bytes(list)
        clear(list)
        stats.freed(freed, items: list.count)
        sessionFreed += freed
        sessionDeleted += list.count
        let result = Celebration(count: list.count, bytes: freed)
        if present { celebration = result }
        return result
    }
}
