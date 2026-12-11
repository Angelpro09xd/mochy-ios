// Mochy iOS — unofficial iOS port of Mochy Music (github.com/realidkroo/mochy-music), GPL-3.0.

import SwiftUI

@MainActor
final class SearchModel: ObservableObject {
    @Published var query = ""
    @Published var suggestions: [String] = []
    @Published var filter: SearchFilter = .all
    @Published var sections: [Shelf] = []
    @Published var isSearching = false
    @Published var error: String?
    @Published var submitted = ""
    private var continuation: String?
    private var suggestTask: Task<Void, Never>?
    private var loadingMore = false

    func queryChanged() {
        suggestTask?.cancel()
        let text = query
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            suggestions = []
            return
        }
        suggestTask = Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            let result = (try? await InnerTube.shared.searchSuggestions(text)) ?? []
            guard !Task.isCancelled, text == query else { return }
            suggestions = result
        }
    }

    func search(_ text: String? = nil) async {
        let term = (text ?? query).trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty else { return }
        if let text { query = text }
        submitted = term
        suggestions = []
        isSearching = true
        error = nil
        LibraryStore.shared.recordSearch(term)
        defer { isSearching = false }
        do {
            let page = try await InnerTube.shared.search(term, filter: filter)
            sections = page.sections
            continuation = page.continuation
        } catch {
            sections = []
            self.error = error.localizedDescription
        }
    }

    func loadMore() async {
        guard let token = continuation, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        guard let more = try? await InnerTube.shared.moreSearchResults(token) else {
            continuation = nil
            return
        }
        if sections.isEmpty {
            sections = [Shelf(title: nil, items: more.items)]
        } else {
            sections[sections.count - 1].items.append(contentsOf: more.items)
        }
        continuation = more.continuation
    }

    var hasMore: Bool { continuation != nil }
}

struct SearchView: View {
    @StateObject private var model = SearchModel()
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var router: Router

    var body: some View {
        List {
            if model.submitted.isEmpty || !model.suggestions.isEmpty {
                suggestionsList
            } else {
                filterBar
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                if model.isSearching {
                    LoadingView().listRowBackground(Color.clear)
                } else if let error = model.error {
                    ErrorStateView(message: error) { Task { await model.search() } }
                        .listRowBackground(Color.clear)
                } else if model.sections.isEmpty {
                    EmptyStateView(icon: "magnifyingglass", title: "Sin resultados")
                        .listRowBackground(Color.clear)
                } else {
                    results
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .navigationTitle("Buscar")
        .searchable(text: $model.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Canciones, artistas, álbumes")
        .onChange(of: model.query) { _ in model.queryChanged() }
        .onSubmit(of: .search) { Task { await model.search() } }
        .onChange(of: model.filter) { _ in Task { await model.search(model.submitted) } }
    }

    @ViewBuilder
    private var suggestionsList: some View {
        let items = model.query.isEmpty ? library.searchHistory : model.suggestions
        ForEach(items, id: \.self) { text in
            Button {
                Task { await model.search(text) }
            } label: {
                HStack {
                    Image(systemName: model.query.isEmpty ? "clock.arrow.circlepath" : "magnifyingglass")
                        .foregroundStyle(Theme.secondaryText)
                    Text(text)
                    Spacer()
                    Image(systemName: "arrow.up.left").foregroundStyle(Theme.secondaryText)
                }
            }
            .listRowBackground(Color.clear)
        }
        .onDelete { offsets in
            if model.query.isEmpty { library.searchHistory.remove(atOffsets: offsets) }
        }
        if model.query.isEmpty, library.searchHistory.isEmpty {
            EmptyStateView(icon: "music.magnifyingglass", title: "Busca tu música", message: "Millones de canciones de YouTube Music, sin cuenta.")
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SearchFilter.allCases) { filter in
                    Button {
                        model.filter = filter
                    } label: {
                        Text(filter.title)
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(model.filter == filter ? Theme.accent : Color.white.opacity(0.08), in: Capsule())
                            .foregroundStyle(model.filter == filter ? .black : .white)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 6)
        }
    }

    @ViewBuilder
    private var results: some View {
        ForEach(model.sections) { section in
            if let title = section.title {
                Text(title)
                    .font(.system(size: 19, weight: .bold))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            ForEach(section.items) { item in
                resultRow(item, in: section)
                    .listRowBackground(Color.clear)
            }
        }
        if model.hasMore {
            LoadingView()
                .frame(height: 60)
                .listRowBackground(Color.clear)
                .onAppear { Task { await model.loadMore() } }
        }
    }

    @ViewBuilder
    private func resultRow(_ item: YTItem, in section: Shelf) -> some View {
        if let song = item.song {
            SongRow(song: song)
        } else {
            Button { router.openItem(item) } label: {
                HStack(spacing: 12) {
                    let isArtist: Bool = { if case .artist = item { return true } else { return false } }()
                    ArtworkImage(url: item.thumbnail, size: 120, cornerRadius: 8, circle: isArtist)
                        .frame(width: 50, height: 50)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).font(.system(size: 15, weight: .medium)).lineLimit(1)
                        if let subtitle = item.subtitle {
                            Text(subtitle).font(.system(size: 13)).foregroundStyle(Theme.secondaryText).lineLimit(1)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.secondaryText)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}
