import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var library: Library
    @State private var current: MediaFilter? = .all
    @StateObject private var finder = DuplicateFinder()
    @State private var showingDuplicates = false

    private var focus: MediaFilter { current ?? .all }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Barrido").font(.system(size: 34, weight: .heavy))
                Text(summary)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                if library.loading && library.items.isEmpty {
                    ProgressView("Revisando tu fototeca…", value: library.progress)
                        .padding(.top, 40)
                } else {
                    carousel
                    panel
                    duplicatesRow
                }
            }
            .padding(20)
        }
        .background(Color.screen)
        .fullScreenCover(isPresented: $showingDuplicates) { DuplicatesView(finder: finder) }
    }

    private var duplicatesRow: some View {
        let groups = finder.visibleGroups(library)
        return Button { showingDuplicates = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "square.on.square")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(Color(hex: 0x0E5C36), in: RoundedRectangle(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Duplicadas y parecidas").font(.subheadline.weight(.heavy))
                    Text(groups.isEmpty ? "Toca para buscarlas" : "\(groups.count) grupos por revisar")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .padding(14)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.plain)
    }

    private var summary: String {
        let list = library.pending(.all)
        return "\(Fmt.size(library.bytes(list))) por revisar · \(list.count) elementos"
    }

    private var carousel: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 14) {
                ForEach(MediaFilter.allCases) { filter in
                    Button {
                        if focus == filter {
                            open(.swipe)
                        } else {
                            withAnimation(.snappy) { current = filter }
                        }
                    } label: {
                        DeckCard(filter: filter, list: library.shown(filter),
                                 previews: filter != .hidden || library.hiddenUnlocked)
                    }
                    .buttonStyle(.plain)
                    .scrollTransition { content, phase in
                        content
                            .scaleEffect(phase.isIdentity ? 1 : 0.84)
                            .rotationEffect(.degrees(phase.value * 4))
                            .opacity(phase.isIdentity ? 1 : 0.6)
                    }
                    .id(filter)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $current)
        .contentMargins(.horizontal, 55, for: .scrollContent)
        .scrollIndicators(.hidden)
        .frame(height: 340)
        .padding(.horizontal, -20)
        .sensoryFeedback(.selection, trigger: current)
    }

    private var panel: some View {
        let list = library.shown(focus)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(focus == .saved ? "PROTEGIDOS" : "PUEDES LIBERAR HASTA")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                    Text(Fmt.size(library.bytes(list)))
                        .font(.system(size: 34, weight: .heavy))
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                }
                Spacer()
                Button("Ver todas") { open(.browse) }
                    .font(.footnote.weight(.bold))
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
            }
            Button(focus == .saved ? "Ver protegidos" : "Barrer \(focus == .all ? "todo" : "«\(focus.label)»")") { open(.swipe) }
                .buttonStyle(PillButtonStyle(fill: Color(light: 0x111114, dark: 0xF4F4F7),
                                             text: Color(light: 0xFFFFFF, dark: 0x111114)))
        }
        .padding(18)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 28))
    }

    private func open(_ tab: Library.Tab) {
        library.filter = focus
        library.tab = focus == .saved ? .browse : tab
    }
}

struct DeckCard: View {
    let filter: MediaFilter
    let list: [MediaItem]
    var previews = true

    var body: some View {
        let (top, bottom) = filter.colors
        ZStack {
            LinearGradient(colors: [Color(hex: top), Color(hex: bottom)], startPoint: .topLeading, endPoint: .bottomTrailing)
            photo(1).rotationEffect(.degrees(-13)).offset(x: -34, y: -38)
            photo(2).rotationEffect(.degrees(11)).offset(x: 34, y: -42)
            photo(0).offset(y: -46)
            VStack(spacing: 3) {
                Spacer()
                VStack(spacing: 3) {
                    Label(filter.label, systemImage: filter.symbol)
                        .font(.title3.weight(.heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("\(list.count) \(filter == .saved ? "protegidos" : "por revisar") · \(Fmt.size(list.reduce(0) { $0 + $1.bytes }))")
                        .font(.footnote.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .padding(.horizontal, 10)
                .background(.black.opacity(0.28))
            }
        }
        .foregroundStyle(.white)
        .frame(width: max(200, UIScreen.main.bounds.width - 110 - 28), height: 320)
        .clipShape(RoundedRectangle(cornerRadius: 32))
    }

    @ViewBuilder
    private func photo(_ index: Int) -> some View {
        Group {
            if previews && index < list.count {
                AssetImage(asset: list[index].asset, side: 320)
            } else {
                Color.white.opacity(0.18)
            }
        }
        .frame(width: 124, height: 164)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white, lineWidth: 4))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 6)
    }
}
