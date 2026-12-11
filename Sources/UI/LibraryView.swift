// Mochy iOS — unofficial iOS port of Mochy Music (github.com/realidkroo/mochy-music), GPL-3.0.

import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var router: Router
    @State private var showNewPlaylist = false
    @State private var newPlaylistName = ""

    var body: some View {
        List {
            Section {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    tile("Me gusta", icon: "heart.fill", count: library.likedSongs.count, route: .songs(.liked))
                    tile("Descargas", icon: "arrow.down.circle.fill", count: library.downloads.count, route: .songs(.downloads))
                    tile("Historial", icon: "clock.fill", count: library.history.count, route: .songs(.history))
                    tile("Más escuchadas", icon: "flame.fill", count: nil, route: .songs(.mostPlayed))
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowBackground(Color.clear)
            }

            Section {
                Button {
                    newPlaylistName = ""
                    showNewPlaylist = true
                } label: {
                    Label("Nueva playlist", systemImage: "plus")
                        .foregroundStyle(Theme.accent)
                }
                .listRowBackground(Color.clear)
                ForEach(library.playlists) { playlist in
                    NavigationLink(value: Route.localPlaylist(playlist.id)) {
                        libraryRow(title: playlist.name, subtitle: "\(playlist.songs.count) canciones", thumbnail: playlist.thumbnail)
                    }
                    .listRowBackground(Color.clear)
                }
                .onDelete { offsets in
                    for offset in offsets { library.deletePlaylist(library.playlists[offset].id) }
                }
            } header: {
                Text("Tus playlists")
            }

            if !library.savedPlaylists.isEmpty {
                Section("Playlists guardadas") {
                    ForEach(library.savedPlaylists) { playlist in
                        NavigationLink(value: Route.playlist(playlist)) {
                            libraryRow(title: playlist.title, subtitle: playlist.author?.name ?? playlist.subtitle, thumbnail: playlist.thumbnail)
                        }
                        .listRowBackground(Color.clear)
                    }
                    .onDelete { library.savedPlaylists.remove(atOffsets: $0) }
                }
            }

            if !library.savedAlbums.isEmpty {
                Section("Álbumes") {
                    ForEach(library.savedAlbums) { album in
                        NavigationLink(value: Route.album(album.id)) {
                            libraryRow(title: album.title, subtitle: album.subtitle, thumbnail: album.thumbnail)
                        }
                        .listRowBackground(Color.clear)
                    }
                    .onDelete { library.savedAlbums.remove(atOffsets: $0) }
                }
            }

            if !library.savedArtists.isEmpty {
                Section("Artistas") {
                    ForEach(library.savedArtists) { artist in
                        NavigationLink(value: Route.artist(artist.id)) {
                            libraryRow(title: artist.title, subtitle: artist.subtitle, thumbnail: artist.thumbnail, circle: true)
                        }
                        .listRowBackground(Color.clear)
                    }
                    .onDelete { library.savedArtists.remove(atOffsets: $0) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .navigationTitle("Biblioteca")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { router.open(.settings) } label: { Image(systemName: "gearshape") }
            }
        }
        .alert("Nueva playlist", isPresented: $showNewPlaylist) {
            TextField("Nombre", text: $newPlaylistName)
            Button("Cancelar", role: .cancel) {}
            Button("Crear") { library.createPlaylist(named: newPlaylistName) }
        }
    }

    private func tile(_ title: String, icon: String, count: Int?, route: Route) -> some View {
        Button { router.open(route) } label: {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(Theme.accent)
                Text(title).font(.headline).foregroundStyle(.white)
                Text(count.map { "\($0) canciones" } ?? "Tus favoritas")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .cardBackground()
        }
        .buttonStyle(.plain)
    }

    private func libraryRow(title: String, subtitle: String?, thumbnail: String?, circle: Bool = false) -> some View {
        HStack(spacing: 12) {
            ArtworkImage(url: thumbnail, size: 120, cornerRadius: 8, circle: circle)
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 15, weight: .medium)).lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1)
                }
            }
        }
    }
}

// MARK: Built-in song lists

struct SongListView: View {
    let kind: SongListKind
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var downloads: DownloadManager
    @State private var confirmClear = false

    private var songs: [Song] {
        switch kind {
        case .liked: return library.likedSongs
        case .history: return library.history
        case .downloads: return library.downloadedSongs
        case .mostPlayed: return library.mostPlayed
        }
    }

    var body: some View {
        List {
            if songs.isEmpty {
                EmptyStateView(icon: emptyIcon, title: "Aún no hay nada", message: emptyMessage)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else {
                HStack(spacing: 12) {
                    Button { player.play(songs) } label: {
                        Label("Reproducir", systemImage: "play.fill")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 11)
                            .background(Theme.accent, in: Capsule()).foregroundStyle(.black)
                    }
                    Button { player.play(songs, shuffled: true) } label: {
                        Label("Aleatorio", systemImage: "shuffle")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 11)
                            .background(Color.white.opacity(0.1), in: Capsule())
                    }
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                if kind == .downloads {
                    Text("\(songs.count) canciones • \(ByteCountFormatter.string(fromByteCount: library.downloadsSize, countStyle: .file))")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .listRowBackground(Color.clear)
                }

                ForEach(Array(songs.enumerated()), id: \.element.id) { offset, song in
                    SongRow(song: song) { player.play(songs, startAt: offset) }
                        .listRowBackground(Color.clear)
                }
                .onDelete(perform: delete)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .navigationTitle(kind.title)
        .toolbar {
            if kind == .history || kind == .downloads, !songs.isEmpty {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Borrar todo") { confirmClear = true }
                }
            }
            if kind == .liked, !songs.isEmpty {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { downloads.download(songs) } label: { Image(systemName: "arrow.down.circle") }
                }
            }
        }
        .confirmationDialog("¿Seguro?", isPresented: $confirmClear) {
            Button("Borrar todo", role: .destructive) {
                if kind == .history { library.clearHistory() } else { library.deleteAllDownloads() }
            }
        }
    }

    private var emptyIcon: String {
        switch kind {
        case .liked: return "heart"
        case .history: return "clock"
        case .downloads: return "arrow.down.circle"
        case .mostPlayed: return "flame"
        }
    }

    private var emptyMessage: String {
        switch kind {
        case .liked: return "Toca el corazón en el reproductor para guardar canciones aquí."
        case .history: return "Lo que escuches aparecerá aquí."
        case .downloads: return "Descarga canciones para escucharlas sin conexión."
        case .mostPlayed: return "Escucha música y aquí verás tus favoritas."
        }
    }

    private func delete(_ offsets: IndexSet) {
        let targets = offsets.map { songs[$0] }
        switch kind {
        case .liked: library.likedSongs.removeAll { song in targets.contains { $0.id == song.id } }
        case .history: library.history.removeAll { song in targets.contains { $0.id == song.id } }
        case .downloads: targets.forEach { library.deleteDownload($0.id) }
        case .mostPlayed: break
        }
    }
}

// MARK: Local playlist

struct LocalPlaylistView: View {
    let playlistId: UUID
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var downloads: DownloadManager
    @Environment(\.dismiss) private var dismiss
    @State private var renaming = false
    @State private var newName = ""
    @State private var editMode: EditMode = .inactive

    var body: some View {
        if let playlist = library.playlist(playlistId) {
            List {
                CollectionHeader(
                    title: playlist.name,
                    subtitle: nil,
                    detail: "\(playlist.songs.count) canciones",
                    thumbnail: playlist.thumbnail,
                    onPlay: playlist.songs.isEmpty ? nil : { player.play(playlist.songs) },
                    onShuffle: playlist.songs.isEmpty ? nil : { player.play(playlist.songs, shuffled: true) }
                )
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                if playlist.songs.isEmpty {
                    EmptyStateView(icon: "music.note.list", title: "Playlist vacía", message: "Usa “Añadir a playlist” en el menú de cualquier canción.")
                        .listRowBackground(Color.clear)
                }
                ForEach(Array(playlist.songs.enumerated()), id: \.element.id) { offset, song in
                    SongRow(song: song) { player.play(playlist.songs, startAt: offset) }
                        .listRowBackground(Color.clear)
                }
                .onDelete { library.remove(at: $0, from: playlistId) }
                .onMove { library.move(from: $0, to: $1, in: playlistId) }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, $editMode)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button { editMode = editMode.isEditing ? .inactive : .active } label: {
                            Label(editMode.isEditing ? "Listo" : "Reordenar", systemImage: "arrow.up.arrow.down")
                        }
                        Button {
                            newName = playlist.name
                            renaming = true
                        } label: { Label("Renombrar", systemImage: "pencil") }
                        Button { downloads.download(playlist.songs) } label: { Label("Descargar todo", systemImage: "arrow.down.circle") }
                        Button { player.addToQueue(playlist.songs) } label: { Label("Añadir a la cola", systemImage: "text.append") }
                        Button(role: .destructive) {
                            library.deletePlaylist(playlistId)
                            dismiss()
                        } label: { Label("Eliminar playlist", systemImage: "trash") }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .alert("Renombrar", isPresented: $renaming) {
                TextField("Nombre", text: $newName)
                Button("Cancelar", role: .cancel) {}
                Button("Guardar") { library.rename(playlistId, to: newName) }
            }
        } else {
            EmptyStateView(icon: "questionmark.folder", title: "Esta playlist ya no existe")
        }
    }
}
