// Mochy iOS — unofficial iOS port of Mochy Music (github.com/realidkroo/mochy-music), GPL-3.0.

import SwiftUI

enum AppTab: Int, CaseIterable {
    case home, explore, search, library

    var title: String {
        switch self {
        case .home: return "Inicio"
        case .explore: return "Explorar"
        case .search: return "Buscar"
        case .library: return "Biblioteca"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .explore: return "safari.fill"
        case .search: return "magnifyingglass"
        case .library: return "books.vertical.fill"
        }
    }
}

enum SongListKind: String, Hashable {
    case liked, history, downloads, mostPlayed

    var title: String {
        switch self {
        case .liked: return "Me gusta"
        case .history: return "Historial"
        case .downloads: return "Descargas"
        case .mostPlayed: return "Más escuchadas"
        }
    }
}

enum Route: Hashable {
    case album(String)
    case artist(String)
    case playlist(Playlist)
    case browse(BrowseLink)
    case localPlaylist(UUID)
    case songs(SongListKind)
    case settings
    case about
}

@MainActor
final class Router: ObservableObject {
    static let shared = Router()

    @Published var tab: AppTab = .home
    @Published var addToPlaylist: SongBatch?
    @Published var paths: [NavigationPath] = Array(repeating: NavigationPath(), count: AppTab.allCases.count)

    func open(_ route: Route) {
        PlayerService.shared.isPlayerPresented = false
        paths[tab.rawValue].append(route)
    }

    func openItem(_ item: YTItem) {
        switch item {
        case let .song(song): PlayerService.shared.play(song)
        case let .album(album): open(.album(album.id))
        case let .artist(artist): open(.artist(artist.id))
        case let .playlist(playlist): open(.playlist(playlist))
        case let .link(link): open(.browse(link))
        }
    }

    func select(_ newTab: AppTab) {
        if newTab == tab {
            // Tapping the current tab pops to its root.
            paths[newTab.rawValue] = NavigationPath()
        }
        tab = newTab
    }
}

struct RouteDestinations: ViewModifier {
    func body(content: Content) -> some View {
        content.navigationDestination(for: Route.self) { route in
            switch route {
            case let .album(id): AlbumView(browseId: id)
            case let .artist(id): ArtistView(browseId: id)
            case let .playlist(playlist): PlaylistView(playlist: playlist)
            case let .browse(link): BrowseView(link: link)
            case let .localPlaylist(id): LocalPlaylistView(playlistId: id)
            case let .songs(kind): SongListView(kind: kind)
            case .settings: SettingsView()
            case .about: AboutView()
            }
        }
    }
}

extension View {
    func withRoutes() -> some View { modifier(RouteDestinations()) }
}

struct RootView: View {
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                ForEach(AppTab.allCases, id: \.self) { tab in
                    NavigationStack(path: $router.paths[tab.rawValue]) {
                        screen(for: tab)
                            .withRoutes()
                    }
                    .opacity(router.tab == tab ? 1 : 0)
                    .allowsHitTesting(router.tab == tab)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(spacing: 0) {
                if player.current != nil {
                    MiniPlayerView()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                TabBarView()
            }
            .background(.ultraThinMaterial)
            .overlay(alignment: .top) { Divider().opacity(0.4) }
        }
        .background(Theme.background.ignoresSafeArea())
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: player.current?.id)
        .fullScreenCover(isPresented: $player.isPlayerPresented) {
            PlayerView()
                .sheet(item: $router.addToPlaylist) { batch in
                    AddToPlaylistSheet(batch: batch).injectingStores(player, library, downloads, router)
                }
                .injectingStores(player, library, downloads, router)
        }
        .sheet(item: Binding(
            get: { player.isPlayerPresented ? nil : router.addToPlaylist },
            set: { router.addToPlaylist = $0 }
        )) { batch in
            AddToPlaylistSheet(batch: batch).injectingStores(player, library, downloads, router)
        }
        .alert("Descarga fallida", isPresented: Binding(
            get: { downloads.lastError != nil },
            set: { if !$0 { downloads.lastError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(downloads.lastError ?? "")
        }
    }

    @ViewBuilder
    private func screen(for tab: AppTab) -> some View {
        switch tab {
        case .home: HomeView()
        case .explore: ExploreView()
        case .search: SearchView()
        case .library: LibraryView()
        }
    }
}

struct TabBarView: View {
    @EnvironmentObject private var router: Router

    var body: some View {
        HStack {
            ForEach(AppTab.allCases, id: \.self) { tab in
                Button {
                    router.select(tab)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 19, weight: .semibold))
                        Text(tab.title)
                            .font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(router.tab == tab ? Theme.accent : Color.white.opacity(0.55))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

extension View {
    /// Sheets and full screen covers get the shared stores explicitly.
    func injectingStores(_ player: PlayerService, _ library: LibraryStore, _ downloads: DownloadManager, _ router: Router) -> some View {
        environmentObject(player)
            .environmentObject(library)
            .environmentObject(downloads)
            .environmentObject(router)
    }
}
