import SwiftUI

struct FullScreenView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    let item: MediaItem

    @StateObject private var video = PlayerModel()
    @State private var zoom: CGFloat = 1
    @State private var baseZoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var basePan: CGSize = .zero

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading) {
                    Text(item.kind).font(.subheadline.weight(.heavy))
                    Text("\(Fmt.date(item.asset.creationDate)) · \(Fmt.size(item.bytes))").font(.caption)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.heavy))
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.18), in: Circle())
                }
                .accessibilityLabel("Cerrar")
            }
            .padding(.horizontal, 16)
            ZStack {
                if item.isVideo {
                    if video.ready { PlayerLayer(player: video.player, fill: false) } else { ProgressView() }
                } else {
                    AssetImage(asset: item.asset, side: 3000, fill: false)
                        .scaleEffect(zoom)
                        .offset(pan)
                        .gesture(
                            MagnifyGesture()
                                .onChanged { zoom = max(1, min(6, baseZoom * $0.magnification)) }
                                .onEnded { _ in
                                    baseZoom = zoom
                                    if zoom == 1 { pan = .zero; basePan = .zero }
                                }
                        )
                        .simultaneousGesture(
                            DragGesture()
                                .onChanged { value in
                                    guard zoom > 1 else { return }
                                    pan = CGSize(width: basePan.width + value.translation.width,
                                                 height: basePan.height + value.translation.height)
                                }
                                .onEnded { _ in basePan = pan }
                        )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            if item.isVideo {
                VideoControls(model: video).padding(.horizontal, 16)
            }
        }
        .foregroundStyle(.white)
        .tint(.white)
        .background(Color.black.ignoresSafeArea())
        .onAppear { if item.isVideo { video.load(item.asset, autoplay: library.autoplay) } }
        .onDisappear { video.stop() }
        .onChange(of: library.hiddenUnlocked) { _, unlocked in
            if !unlocked && item.isHidden { dismiss() }
        }
    }
}
