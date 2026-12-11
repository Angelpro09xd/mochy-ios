// Mochy iOS — unofficial iOS port of Mochy Music (github.com/realidkroo/mochy-music), GPL-3.0.

import SwiftUI

/// Loads one async value with loading/error states.
@MainActor
final class Loader<Value>: ObservableObject {
    @Published var value: Value?
    @Published var error: String?

    func load(force: Bool = false, _ fetch: @escaping () async throws -> Value) async {
        if value != nil, !force { return }
        error = nil
        do {
            value = try await fetch()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: Album

struct AlbumView: View {
    let browseId: String
    @StateObject private var loader = Loader<AlbumPage>()
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var router: Router

    var body: some View {
        ScrollView {
            if let page = loader.value {
                LazyVStack(alignment: .leading, spacing: 18) {
                    CollectionHeader(
                        title: page.album.title,
                        subtitle: page.album.artists.map(\.name).joined(separator: ", "),
                        detail: [page.type, page.album.year.map { String($0) }, "\(page.songs.count) canciones"]
                            .compactMap { $0 }.joined(separator: " • "),
                        thumbnail: page.album.thumbnail,
                        onPlay: { player.play(page.songs) },
                        onShuffle: { player.play(page.songs, shuffled: true) },
                        extraButtons: AnyView(actions(page))
                    )
                    VStack(spacing: 0) {
                        ForEach(Array(page.songs.enumerated()), id: \.element.id) { offset, song in
                            SongRow(song: song, index: offset + 1, showArtwork: false) {
                                player.play(page.songs, startAt: offset)
                            }
                            .padding(.horizontal)
                        }
                    }
                    if let description = page.description {
                        DescriptionText(text: description).padding(.horizontal)
                    }
                    ForEach(page.sections) { section in
                        SectionView(section: section)
                    }
                }
                .padding(.bottom, 24)
            } else if let error = loader.error {
                ErrorStateView(message: error) { Task { await load(force: true) } }
            } else {
                LoadingView()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load(force: Bool = false) async {
        let id = browseId
        await loader.load(force: force) {
            var browse = id
            if !id.hasPrefix("MPREb"), let resolved = try await InnerTube.shared.albumBrowseId(forPlaylist: id) {
                browse = resolved
            }
            return try await InnerTube.shared.album(browse)
        }
    }

    private func actions(_ page: AlbumPage) -> some View {
        HStack(spacing: 28) {
            Button { library.toggleSave(album: page.album) } label: {
                Image(systemName: library.isSaved(album: page.album) ? "checkmark.circle.fill" : "plus.circle")
            }
            Button { downloads.download(page.songs) } label: { Image(systemName: "arrow.down.circle") }
            Button { router.addToPlaylist = SongBatch(songs: page.songs) } label: { Image(systemName: "text.badge.plus") }
            Button { player.addToQueue(page.songs) } label: { Image(systemName: "text.append") }
        }
        .font(.title2)
        .foregroundStyle(.white.opacity(0.85))
    }
}

struct DescriptionText: View {
    let text: String
    @State private var expanded = false

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Theme.secondaryText)
            .lineLimit(expanded ? nil : 4)
            .onTapGesture { withAnimation { expanded.toggle() } }
    }
}

// MARK: Artist

struct ArtistView: View {
    let browseId: String
    @StateObject private var loader = Loader<ArtistPage>()
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        ScrollView {
            if let page = loader.value {
                LazyVStack(alignment: .leading, spacing: 24) {
                    header(page)
                    if let description = page.description {
                        DescriptionText(text: description).padding(.horizontal)
                    }
                    ForEach(page.sections) { section in
                        if section.isSongShelf {
                            songList(section)
                        } else {
                            SectionView(section: section)
                        }
                    }
                }
                .padding(.bottom, 24)
            } else if let error = loader.error {
                ErrorStateView(message: error) { Task { await load(force: true) } }
            } else {
                LoadingView()
            }
        }
        .ignoresSafeArea(edges: .top)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load(force: Bool = false) async {
        let id = browseId
        await loader.load(force: force) { try await InnerTube.shared.artist(id) }
    }

    private func header(_ page: ArtistPage) -> some View {
        ZStack(alignment: .bottomLeading) {
            ArtworkImage(url: page.artist.thumbnail, size: 1080, cornerRadius: 0)
                .frame(height: 340)
                .frame(maxWidth: .infinity)
                .clipped()
                .overlay(LinearGradient(colors: [.clear, Theme.background], startPoint: .center, endPoint: .bottom))
            VStack(alignment: .leading, spacing: 8) {
                Text(page.artist.title)
                    .font(.system(size: 36, weight: .heavy))
                if let subscribers = page.subscriberCountText {
                    Text(subscribers).font(.subheadline).foregroundStyle(Theme.secondaryText)
                }
                HStack(spacing: 12) {
                    let songs = page.sections.first(where: \.isSongShelf)?.items.compactMap(\.song) ?? []
                    Button {
                        if let first = songs.first { player.startRadio(from: first) }
                    } label: {
                        Label("Radio", systemImage: "dot.radiowaves.left.and.right")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .background(Theme.accent, in: Capsule())
                            .foregroundStyle(.black)
                    }
                    .disabled(songs.isEmpty)
                    Button {
                        library.toggleSave(artist: page.artist)
                    } label: {
                        Text(library.isSaved(artist: page.artist) ? "Siguiendo" : "Seguir")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .background(Color.white.opacity(0.12), in: Capsule())
                    }
                }
            }
            .padding()
        }
    }

    private func songList(_ section: Shelf) -> some View {
        let songs = section.items.compactMap(\.song)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(section.title ?? "Canciones").font(.system(size: 21, weight: .bold))
                Spacer()
                if let more = section.more {
                    NavigationLink(value: Route.browse(more)) { Text("Más").font(.subheadline.weight(.semibold)) }
                        .foregroundStyle(Theme.accent)
                }
            }
            ForEach(Array(songs.prefix(5).enumerated()), id: \.element.id) { offset, song in
                SongRow(song: song) { player.play(songs, startAt: offset) }
            }
        }
        .padding(.horizontal)
    }
}

// MARK: Playlist

@MainActor
final class PlaylistModel: ObservableObject {
    @Published var page: PlaylistPage?
    @Published var items: [YTItem] = []
    @Published var error: String?
    private var continuation: String?
    private var loadingMore = false

    var songs: [Song] { items.compactMap(\.song) }
    var hasMore: Bool { continuation != nil }

    func load(_ playlist: Playlist) async {
        guard page == nil else { return }
        error = nil
        do {
            let result = try await InnerTube.shared.playlist(playlist.browseId)
            page = result
            items = result.items
            continuation = result.continuation
        } catch {
            self.error = error.localizedDescription
        }
    }

    func loadMore() async {
        guard let token = continuation, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        guard let more = try? await InnerTube.shared.moreItems(token) else {
            continuation = nil
            return
        }
        items.append(contentsOf: more.items)
        continuation = more.continuation
    }

    /// Before playing everything, fetch the remaining pages (capped) so the queue is complete.
    func loadAll(limit: Int = 500) async {
        while hasMore, items.count < limit {
            await loadMore()
        }
    }
}

struct PlaylistView: View {
    let playlist: Playlist
    @StateObject private var model = PlaylistModel()
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var router: Router

    var body: some View {
        ScrollView {
            if let page = model.page {
                LazyVStack(alignment: .leading, spacing: 18) {
                    CollectionHeader(
                        title: page.playlist.title,
                        subtitle: page.playlist.author?.name,
                        detail: [page.playlist.subtitle, page.countText].compactMap { $0 }.joined(separator: " • "),
                        thumbnail: page.playlist.thumbnail ?? playlist.thumbnail,
                        onPlay: { playAll(shuffled: false) },
                        onShuffle: { playAll(shuffled: true) },
                        extraButtons: AnyView(actions(page))
                    )
                    VStack(spacing: 0) {
                        ForEach(Array(model.items.enumerated()), id: \.element.id) { offset, item in
                            if let song = item.song {
                                SongRow(song: song) {
                                    let songs = model.songs
                                    player.play(songs, startAt: songs.firstIndex(of: song) ?? offset)
                                }
                                .padding(.horizontal)
                            }
                        }
                        if model.hasMore {
                            LoadingView().frame(height: 60).onAppear { Task { await model.loadMore() } }
                        }
                    }
                    if let description = page.description {
                        DescriptionText(text: description).padding(.horizontal)
                    }
                    ForEach(page.sections) { section in
                        SectionView(section: section)
                    }
                }
                .padding(.bottom, 24)
            } else if let error = model.error {
                ErrorStateView(message: error) {
                    model.error = nil
                    Task { await model.load(playlist) }
                }
            } else {
                LoadingView()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load(playlist) }
    }

    private func playAll(shuffled: Bool) {
        Task {
            await model.loadAll()
            player.play(model.songs, shuffled: shuffled)
        }
    }

    private func actions(_ page: PlaylistPage) -> some View {
        let saved = Playlist(
            id: playlist.id, title: page.playlist.title,
            thumbnail: page.playlist.thumbnail ?? playlist.thumbnail,
            author: page.playlist.author, subtitle: page.countText
        )
        return HStack(spacing: 28) {
            Button { library.toggleSave(playlist: saved) } label: {
                Image(systemName: library.isSaved(playlist: saved) ? "checkmark.circle.fill" : "plus.circle")
            }
            Button {
                Task {
                    await model.loadAll()
                    downloads.download(model.songs)
                }
            } label: { Image(systemName: "arrow.down.circle") }
            Button {
                Task {
                    await model.loadAll()
                    let copy = library.createPlaylist(named: page.playlist.title, songs: model.songs)
                    router.open(.localPlaylist(copy.id))
                }
            } label: { Image(systemName: "square.and.arrow.down.on.square") }
        }
        .font(.title2)
        .foregroundStyle(.white.opacity(0.85))
    }
}

// MARK: Generic browse (moods, genres, "more" pages, charts, new releases)

struct BrowseView: View {
    let link: BrowseLink
    @StateObject private var loader = Loader<BrowsePage>()

    var body: some View {
        ScrollView {
            if let page = loader.value {
                LazyVStack(alignment: .leading, spacing: 26) {
                    if page.sections.count == 1, let only = page.sections.first, !only.isSongShelf {
                        grid(only)
                    } else {
                        ForEach(page.sections) { section in
                            if section.isSongShelf, page.sections.count == 1 {
                                VStack(spacing: 0) {
                                    ForEach(section.items) { item in
                                        if let song = item.song { SongRow(song: song).padding(.horizontal) }
                                    }
                                }
                            } else {
                                SectionView(section: section)
                            }
                        }
                    }
                    if page.sections.isEmpty {
                        EmptyStateView(icon: "square.dashed", title: "Nada por aquí")
                    }
                }
                .padding(.vertical)
            } else if let error = loader.error {
                ErrorStateView(message: error) { Task { await load(force: true) } }
            } else {
                LoadingView()
            }
        }
        .navigationTitle(loader.value?.title ?? link.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load(force: Bool = false) async {
        let link = self.link
        await loader.load(force: force) { try await InnerTube.shared.browsePage(link) }
    }

    private func grid(_ section: Shelf) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 18) {
            ForEach(section.items) { item in
                if case let .link(link) = item, link.thumbnail == nil {
                    BrowseLinkChip(link: link)
                } else {
                    ItemCard(item: item, width: 160)
                }
            }
        }
        .padding(.horizontal)
    }
}
