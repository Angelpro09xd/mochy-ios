// Mochy iOS — unofficial iOS port of Mochy Music (github.com/realidkroo/mochy-music), GPL-3.0.

import SwiftUI

@MainActor
final class HomeModel: ObservableObject {
    @Published var page: BrowsePage?
    @Published var sections: [Shelf] = []
    @Published var error: String?
    @Published var loadingMore = false
    @Published var selectedChip: BrowseLink?
    private var continuation: String?

    func load(force: Bool = false) async {
        if page != nil, !force { return }
        error = nil
        do {
            let result = try await InnerTube.shared.home(params: selectedChip?.params)
            page = result
            sections = result.sections
            continuation = result.continuation
            // The first page is short: pull one more right away.
            await loadMore()
        } catch {
            if page == nil { self.error = error.localizedDescription }
        }
    }

    func select(_ chip: BrowseLink?) async {
        selectedChip = selectedChip == chip ? nil : chip
        page = nil
        sections = []
        await load(force: true)
    }

    func loadMore() async {
        guard let token = continuation, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        if let more = try? await InnerTube.shared.home(continuation: token) {
            sections.append(contentsOf: more.sections)
            continuation = more.continuation
        } else {
            continuation = nil
        }
    }
}

struct HomeView: View {
    @StateObject private var model = HomeModel()
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var router: Router

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5 ..< 12: return "Buenos días"
        case 12 ..< 20: return "Buenas tardes"
        default: return "Buenas noches"
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                if let chips = model.page?.chips ?? (model.selectedChip.map { [$0] }), !chips.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(chips) { chip in
                                let selected = model.selectedChip == chip
                                Button {
                                    Task { await model.select(chip) }
                                } label: {
                                    Text(chip.title)
                                        .font(.system(size: 14, weight: .semibold))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(selected ? Theme.accent : Color.white.opacity(0.08), in: Capsule())
                                        .foregroundStyle(selected ? .black : .white)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal)
                    }
                }

                if !library.history.isEmpty, model.selectedChip == nil {
                    recentlyPlayed
                }

                if let error = model.error {
                    ErrorStateView(message: error) { Task { await model.load(force: true) } }
                } else if model.sections.isEmpty {
                    LoadingView()
                } else {
                    ForEach(model.sections) { section in
                        SectionView(section: section)
                    }
                    if model.loadingMore {
                        LoadingView().frame(height: 80)
                    } else {
                        Color.clear.frame(height: 1).onAppear { Task { await model.loadMore() } }
                    }
                }
            }
            .padding(.vertical)
        }
        .refreshable { await model.load(force: true) }
        .navigationTitle(greeting)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { router.open(.settings) } label: { Image(systemName: "gearshape") }
            }
        }
        .task { await model.load() }
    }

    private var recentlyPlayed: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Escuchado recientemente").font(.system(size: 21, weight: .bold))
                Spacer()
                Button("Ver todo") { router.open(.songs(.history)) }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }
            .padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(Array(library.history.prefix(15))) { song in
                        ItemCard(item: .song(song), width: 130)
                    }
                }
                .padding(.horizontal)
            }
        }
    }
}

// MARK: Explore

@MainActor
final class ExploreModel: ObservableObject {
    @Published var explore: BrowsePage?
    @Published var moods: BrowsePage?
    @Published var error: String?

    func load() async {
        guard explore == nil else { return }
        error = nil
        let exploreTask = Task { try? await InnerTube.shared.explore() }
        let moodsTask = Task { try? await InnerTube.shared.moodsAndGenres() }
        let exploreResult = await exploreTask.value
        let moodsResult = await moodsTask.value
        explore = exploreResult
        moods = moodsResult
        if exploreResult == nil, moodsResult == nil { error = "No se pudo cargar Explorar." }
    }
}

struct ExploreView: View {
    @StateObject private var model = ExploreModel()
    @EnvironmentObject private var router: Router

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 10) {
                    shortcut("Novedades", icon: "sparkles", link: BrowseLink(id: "FEmusic_new_releases", title: "Novedades"))
                    shortcut("Listas", icon: "chart.line.uptrend.xyaxis", link: BrowseLink(id: "FEmusic_charts", title: "Listas"))
                }
                .padding(.horizontal)

                if let error = model.error {
                    ErrorStateView(message: error) {
                        model.error = nil
                        Task { await model.load() }
                    }
                } else if model.explore == nil, model.moods == nil {
                    LoadingView()
                }
                ForEach(model.explore?.sections ?? []) { section in
                    SectionView(section: section)
                }
                ForEach(model.moods?.sections ?? []) { section in
                    VStack(alignment: .leading, spacing: 10) {
                        if let title = section.title {
                            Text(title).font(.system(size: 21, weight: .bold)).padding(.horizontal)
                        }
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(section.items) { item in
                                if case let .link(link) = item {
                                    BrowseLinkChip(link: link)
                                }
                            }
                        }
                        .padding(.horizontal)
                    }
                }
            }
            .padding(.vertical)
        }
        .navigationTitle("Explorar")
        .task { await model.load() }
    }

    private func shortcut(_ title: String, icon: String, link: BrowseLink) -> some View {
        Button { router.open(.browse(link)) } label: {
            HStack {
                Image(systemName: icon).foregroundStyle(Theme.accent)
                Text(title).font(.headline)
                Spacer()
            }
            .padding()
            .cardBackground()
        }
        .buttonStyle(.plain)
    }
}
