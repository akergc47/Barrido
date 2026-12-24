import SwiftUI
import Photos
import AVFoundation

/// Miniatura o imagen grande de un elemento de la fototeca.
struct AssetImage: View {
    let asset: PHAsset
    var side: CGFloat = 400
    var fill = true

    @State private var image: UIImage?
    @State private var request: PHImageRequestID?

    var body: some View {
        Color.gray.opacity(0.18)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: fill ? .fill : .fit)
                }
            }
            .clipped()
            .onAppear(perform: load)
            .onChange(of: asset.localIdentifier) { _, _ in
                image = nil
                load()
            }
            .onDisappear {
                if let request { PHImageManager.default().cancelImageRequest(request) }
            }
    }

    private func load() {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .opportunistic
        request = PHImageManager.default().requestImage(
            for: asset,
            targetSize: CGSize(width: side, height: side),
            contentMode: fill ? .aspectFill : .aspectFit,
            options: options
        ) { result, _ in
            if let result { image = result }
        }
    }
}

@MainActor
final class PlayerModel: ObservableObject {
    let player = AVPlayer()
    @Published var time: Double = 0
    @Published var playing = false
    @Published var ready = false
    private(set) var duration: Double = 0
    var scrubbing = false
    private var observer: Any?
    private var endObserver: NSObjectProtocol?

    func load(_ asset: PHAsset, autoplay: Bool) {
        duration = asset.duration
        player.isMuted = true
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                guard let self, let item else { return }
                self.player.replaceCurrentItem(with: item)
                self.observe(item)
                self.ready = true
                if autoplay { self.play() }
            }
        }
    }

    private func observe(_ item: AVPlayerItem) {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        observer = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] now in
            Task { @MainActor [weak self] in
                guard let self, !self.scrubbing else { return }
                self.time = now.seconds
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.playing = false }
        }
    }

    func play() {
        if duration > 0, time >= duration - 0.3 { seek(0) }
        player.play()
        playing = true
    }

    func pause() {
        player.pause()
        playing = false
    }

    func toggle() {
        if playing {
            pause()
        } else {
            player.isMuted = false
            play()
        }
    }

    func seek(_ seconds: Double) {
        time = max(0, min(duration, seconds))
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func stop() {
        player.pause()
        playing = false
        if let observer { player.removeTimeObserver(observer) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        observer = nil
        endObserver = nil
    }
}

struct PlayerLayer: UIViewRepresentable {
    let player: AVPlayer
    var fill = true

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {}
}

struct VideoControls: View {
    @ObservedObject var model: PlayerModel

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 8) {
                Text(Fmt.clock(model.time))
                Slider(
                    value: Binding(get: { model.time }, set: { model.seek($0) }),
                    in: 0...max(1, model.duration),
                    onEditingChanged: { model.scrubbing = $0 }
                )
                .accessibilityLabel("Posición del video")
                Text(Fmt.clock(model.duration))
            }
            .font(.caption.weight(.bold).monospacedDigit())
            HStack(spacing: 26) {
                Button { model.seek(model.time - 10) } label: {
                    Image(systemName: "gobackward.10").font(.title2).frame(width: 52, height: 44)
                }
                .accessibilityLabel("Atrasar 10 segundos")
                Button { model.toggle() } label: {
                    Image(systemName: model.playing ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .frame(width: 52, height: 44)
                }
                .accessibilityLabel(model.playing ? "Pausar" : "Reproducir")
                Button { model.seek(model.time + 10) } label: {
                    Image(systemName: "goforward.10").font(.title2).frame(width: 52, height: 44)
                }
                .accessibilityLabel("Adelantar 10 segundos")
            }
        }
    }
}
