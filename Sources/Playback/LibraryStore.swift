// Mochy iOS — unofficial iOS port of Mochy Music (github.com/realidkroo/mochy-music), GPL-3.0.
// Local library: liked songs, playlists, saved albums/artists, history and downloads.
// Everything stays on the device, no account needed (same promise as Mochy).

import Foundation
import SwiftUI

struct LocalPlaylist: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var songs: [Song] = []
    var createdAt = Date()

    var thumbnail: String? { songs.first?.thumbnail }
}

struct DownloadedSong: Codable, Hashable {
    var song: Song
    var fileName: String
    var bytes: Int64
    var date = Date()
}

@MainActor
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published var likedSongs: [Song] = [] { didSet { scheduleSave() } }
    @Published var playlists: [LocalPlaylist] = [] { didSet { scheduleSave() } }
    @Published var savedAlbums: [Album] = [] { didSet { scheduleSave() } }
    @Published var savedArtists: [Artist] = [] { didSet { scheduleSave() } }
    @Published var savedPlaylists: [Playlist] = [] { didSet { scheduleSave() } }
    @Published var history: [Song] = [] { didSet { scheduleSave() } }
    @Published var searchHistory: [String] = [] { didSet { scheduleSave() } }
    @Published var downloads: [String: DownloadedSong] = [:] { didSet { scheduleSave() } }
    @Published var playCounts: [String: Int] = [:] { didSet { scheduleSave() } }

    private var saveTask: Task<Void, Never>?
    private var loading = false

    private struct Snapshot: Codable {
        var likedSongs: [Song]
        var playlists: [LocalPlaylist]
        var savedAlbums: [Album]
        var savedArtists: [Artist]
        var savedPlaylists: [Playlist]
        var history: [Song]
        var searchHistory: [String]
        var downloads: [String: DownloadedSong]
        var playCounts: [String: Int]?
    }

    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("Mochy", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static var downloadsDirectory: URL {
        let folder = directory.appendingPathComponent("Downloads", isDirectory: true)
        if !FileManager.default.fileExists(atPath: folder.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutable = folder
            try? mutable.setResourceValues(values)
        }
        return folder
    }

    private var fileURL: URL { Self.directory.appendingPathComponent("library.json") }

    init() {
        load()
    }

    private func load() {
        loading = true
        defer { loading = false }
        guard let data = try? Data(contentsOf: fileURL),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else { return }
        likedSongs = snapshot.likedSongs
        playlists = snapshot.playlists
        savedAlbums = snapshot.savedAlbums
        savedArtists = snapshot.savedArtists
        savedPlaylists = snapshot.savedPlaylists
        history = snapshot.history
        searchHistory = snapshot.searchHistory
        // Drop downloads whose files are gone.
        downloads = snapshot.downloads.filter { FileManager.default.fileExists(atPath: Self.downloadsDirectory.appendingPathComponent($0.value.fileName).path) }
        playCounts = snapshot.playCounts ?? [:]
    }

    private func scheduleSave() {
        guard !loading else { return }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        let snapshot = Snapshot(
            likedSongs: likedSongs, playlists: playlists, savedAlbums: savedAlbums, savedArtists: savedArtists,
            savedPlaylists: savedPlaylists, history: history, searchHistory: searchHistory, downloads: downloads,
            playCounts: playCounts
        )
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    // MARK: Likes

    func isLiked(_ song: Song) -> Bool {
        likedSongs.contains { $0.id == song.id }
    }

    func toggleLike(_ song: Song) {
        if let index = likedSongs.firstIndex(where: { $0.id == song.id }) {
            likedSongs.remove(at: index)
        } else {
            likedSongs.insert(song, at: 0)
        }
    }

    // MARK: History

    func recordPlay(_ song: Song) {
        history.removeAll { $0.id == song.id }
        history.insert(song, at: 0)
        if history.count > 300 { history.removeLast(history.count - 300) }
        playCounts[song.id, default: 0] += 1
    }

    var mostPlayed: [Song] {
        var seen = Set<String>()
        let pool = (history + likedSongs).filter { seen.insert($0.id).inserted }
        return pool.sorted { (playCounts[$0.id] ?? 0) > (playCounts[$1.id] ?? 0) }.prefix(50).map { $0 }
    }

    func recordSearch(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        searchHistory.removeAll { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        searchHistory.insert(trimmed, at: 0)
        if searchHistory.count > 30 { searchHistory.removeLast(searchHistory.count - 30) }
    }

    // MARK: Playlists

    @discardableResult
    func createPlaylist(named name: String, songs: [Song] = []) -> LocalPlaylist {
        let playlist = LocalPlaylist(name: name.isEmpty ? "Nueva playlist" : name, songs: songs)
        playlists.insert(playlist, at: 0)
        return playlist
    }

    func add(_ song: Song, to playlistId: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistId }) else { return }
        if !playlists[index].songs.contains(where: { $0.id == song.id }) {
            playlists[index].songs.append(song)
        }
    }

    func add(_ songs: [Song], to playlistId: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistId }) else { return }
        let existing = Set(playlists[index].songs.map(\.id))
        playlists[index].songs.append(contentsOf: songs.filter { !existing.contains($0.id) })
    }

    func remove(at offsets: IndexSet, from playlistId: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistId }) else { return }
        playlists[index].songs.remove(atOffsets: offsets)
    }

    func move(from source: IndexSet, to destination: Int, in playlistId: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistId }) else { return }
        playlists[index].songs.move(fromOffsets: source, toOffset: destination)
    }

    func rename(_ playlistId: UUID, to name: String) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistId }) else { return }
        playlists[index].name = name
    }

    func deletePlaylist(_ playlistId: UUID) {
        playlists.removeAll { $0.id == playlistId }
    }

    func playlist(_ id: UUID) -> LocalPlaylist? {
        playlists.first { $0.id == id }
    }

    // MARK: Saved items

    func isSaved(album: Album) -> Bool { savedAlbums.contains { $0.id == album.id } }
    func toggleSave(album: Album) {
        if isSaved(album: album) { savedAlbums.removeAll { $0.id == album.id } } else { savedAlbums.insert(album, at: 0) }
    }

    func isSaved(artist: Artist) -> Bool { savedArtists.contains { $0.id == artist.id } }
    func toggleSave(artist: Artist) {
        if isSaved(artist: artist) { savedArtists.removeAll { $0.id == artist.id } } else { savedArtists.insert(artist, at: 0) }
    }

    func isSaved(playlist: Playlist) -> Bool { savedPlaylists.contains { $0.id == playlist.id } }
    func toggleSave(playlist: Playlist) {
        if isSaved(playlist: playlist) {
            savedPlaylists.removeAll { $0.id == playlist.id }
        } else {
            savedPlaylists.insert(playlist, at: 0)
        }
    }

    // MARK: Downloads

    func localFile(for songId: String) -> URL? {
        guard let entry = downloads[songId] else { return nil }
        let url = Self.downloadsDirectory.appendingPathComponent(entry.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    var downloadedSongs: [Song] {
        downloads.values.sorted { $0.date > $1.date }.map(\.song)
    }

    var downloadsSize: Int64 {
        downloads.values.reduce(0) { $0 + $1.bytes }
    }

    func deleteDownload(_ songId: String) {
        if let entry = downloads[songId] {
            try? FileManager.default.removeItem(at: Self.downloadsDirectory.appendingPathComponent(entry.fileName))
        }
        downloads[songId] = nil
    }

    func deleteAllDownloads() {
        for id in downloads.keys { deleteDownload(id) }
    }

    func clearHistory() {
        history = []
        playCounts = [:]
    }
}
