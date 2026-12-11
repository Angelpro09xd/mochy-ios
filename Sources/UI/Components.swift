// Mochy iOS — unofficial iOS port of Mochy Music (github.com/realidkroo/mochy-music), GPL-3.0.

import SwiftUI

struct SongBatch: Identifiable {
    let id = UUID()
    var songs: [Song]
}

// MARK: Song row

struct SongRow: View {
    let song: Song
    var index: Int?
    var showArtwork = true
    var onTap: (() -> Void)?

    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager

    private var isCurrent: Bool { player.current?.id == song.id }

    var body: some View {
        Button {
            if let onTap { onTap() } else { player.play(song) }
        } label: {
            HStack(spacing: 12) {
                if let index, !showArtwork {
                    Text("\(index)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 26)
                }
                if showArtwork {
                    ArtworkImage(url: song.thumbnail, size: 120, cornerRadius: 8)
                        .frame(width: 50, height: 50)
                        .overlay {
                            if isCurrent {
                                RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.45))
                                Image(systemName: player.isPlaying ? "waveform" : "pause.fill")
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(song.title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isCurrent ? Theme.accent : .white)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        if song.explicit {
                            Image(systemName: "e.square.fill").font(.caption2)
                        }
                        if library.localFile(for: song.id) != nil {
                            Image(systemName: "arrow.down.circle.fill").font(.caption2).foregroundStyle(Theme.accent)
                        } else if let progress = downloads.active[song.id] {
                            ProgressView(value: progress).frame(width: 30).tint(Theme.accent)
                        }
                        Text(song.subtitle)
                            .lineLimit(1)
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 4)
                if let duration = song.durationText {
                    Text(duration)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.secondaryText)
                }
                Menu {
                    SongMenuItems(song: song)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 32, height: 40)
                        .contentShape(Rectangle())
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { SongMenuItems(song: song) }
    }
}

struct SongMenuItems: View {
    let song: Song
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var router: Router

    var body: some View {
        Button { player.playNext(song) } label: { Label("Reproducir a continuación", systemImage: "text.insert") }
        Button { player.addToQueue([song]) } label: { Label("Añadir a la cola", systemImage: "text.append") }
        Button { player.startRadio(from: song) } label: { Label("Iniciar radio", systemImage: "dot.radiowaves.left.and.right") }
        Divider()
        Button { library.toggleLike(song) } label: {
            library.isLiked(song)
                ? Label("Quitar de Me gusta", systemImage: "heart.slash")
                : Label("Me gusta", systemImage: "heart")
        }
        Button { router.addToPlaylist = SongBatch(songs: [song]) } label: {
            Label("Añadir a playlist", systemImage: "text.badge.plus")
        }
        if library.localFile(for: song.id) != nil {
            Button(role: .destructive) { library.deleteDownload(song.id) } label: {
                Label("Borrar descarga", systemImage: "trash")
            }
        } else if downloads.isDownloading(song.id) {
            Button { downloads.cancel(song.id) } label: { Label("Cancelar descarga", systemImage: "xmark.circle") }
        } else {
            Button { downloads.download(song) } label: { Label("Descargar", systemImage: "arrow.down.circle") }
        }
        Divider()
        if let album = song.album {
            Button { router.open(.album(album.id)) } label: { Label("Ir al álbum", systemImage: "square.stack") }
        }
        if let artist = song.artists.first(where: { $0.id != nil }), let id = artist.id {
            Button { router.open(.artist(id)) } label: { Label("Ir a \(artist.name)", systemImage: "person") }
        }
        ShareLink(item: URL(string: "https://music.youtube.com/watch?v=\(song.id)")!) {
            Label("Compartir", systemImage: "square.and.arrow.up")
        }
    }
}

// MARK: Cards

struct ItemCard: View {
    let item: YTItem
    var width: CGFloat = 150

    @EnvironmentObject private var router: Router

    private var isCircle: Bool {
        if case .artist = item { return true }
        return false
    }

    var body: some View {
        Button {
            router.openItem(item)
        } label: {
            VStack(alignment: isCircle ? .center : .leading, spacing: 6) {
                ArtworkImage(url: item.thumbnail, size: 400, cornerRadius: 12, circle: isCircle)
                    .frame(width: width, height: item.song?.isVideo == true ? width * 9 / 16 : width)
                    .overlay(alignment: .bottomTrailing) {
                        if item.song != nil {
                            Image(systemName: "play.fill")
                                .font(.system(size: 12, weight: .bold))
                                .padding(8)
                                .background(.ultraThinMaterial, in: Circle())
                                .padding(6)
                        }
                    }
                Text(item.title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(isCircle ? .center : .leading)
                if let subtitle = item.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
            }
            .frame(width: width, alignment: isCircle ? .center : .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let song = item.song { SongMenuItems(song: song) }
        }
    }
}

struct BrowseLinkChip: View {
    let link: BrowseLink
    @EnvironmentObject private var router: Router

    private var stripe: Color {
        guard let value = link.color else { return Theme.accent }
        let red = Double((value >> 16) & 0xFF) / 255
        let green = Double((value >> 8) & 0xFF) / 255
        let blue = Double(value & 0xFF) / 255
        return Color(red: red, green: green, blue: blue)
    }

    var body: some View {
        Button { router.open(.browse(link)) } label: {
            HStack(spacing: 0) {
                Rectangle().fill(stripe).frame(width: 5)
                Text(link.title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                Spacer(minLength: 0)
            }
            .frame(height: 48)
            .cardBackground()
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: Sections

struct SectionView: View {
    let section: Shelf

    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var router: Router

    private var songs: [Song] { section.items.compactMap(\.song) }
    private var links: [BrowseLink] {
        section.items.compactMap { if case let .link(link) = $0, link.thumbnail == nil { return link } else { return nil } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title = section.title {
                HStack {
                    Text(title)
                        .font(.system(size: 21, weight: .bold))
                        .lineLimit(1)
                    Spacer()
                    if let more = section.more {
                        Button("Más") { router.open(.browse(more)) }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                    } else if section.isSongShelf, songs.count > 1 {
                        Button {
                            player.play(songs)
                        } label: {
                            Image(systemName: "play.circle.fill").font(.title2)
                        }
                        .foregroundStyle(Theme.accent)
                    }
                }
                .padding(.horizontal)
            }
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        if !links.isEmpty, links.count == section.items.count {
            let rows = [GridItem(.fixed(48)), GridItem(.fixed(48)), GridItem(.fixed(48)), GridItem(.fixed(48))]
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(rows: rows, spacing: 10) {
                    ForEach(links) { link in
                        BrowseLinkChip(link: link).frame(width: 170)
                    }
                }
                .padding(.horizontal)
            }
        } else if section.isSongShelf, songs.allSatisfy({ !$0.isVideo }) {
            // Quick-picks style: columns of 4 rows that page horizontally.
            let columns = stride(from: 0, to: songs.count, by: 4).map { Array(songs[$0 ..< min($0 + 4, songs.count)]) }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                        VStack(spacing: 2) {
                            ForEach(column) { song in
                                SongRow(song: song) {
                                    let start = songs.firstIndex(of: song) ?? 0
                                    player.play(songs, startAt: start)
                                }
                            }
                        }
                        .frame(width: UIScreen.main.bounds.width - 56)
                    }
                }
                .padding(.horizontal)
            }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(section.items) { item in
                        ItemCard(item: item, width: item.song?.isVideo == true ? 220 : 150)
                    }
                }
                .padding(.horizontal)
            }
        }
    }
}

// MARK: Collection header

struct CollectionHeader: View {
    let title: String
    let subtitle: String?
    let detail: String?
    let thumbnail: String?
    var circle = false
    var onPlay: (() -> Void)?
    var onShuffle: (() -> Void)?
    var extraButtons: AnyView?

    var body: some View {
        VStack(spacing: 14) {
            ArtworkImage(url: thumbnail, size: 800, cornerRadius: 16, circle: circle)
                .frame(width: 230, height: 230)
                .shadow(color: .black.opacity(0.5), radius: 20, y: 10)
            VStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 22, weight: .bold))
                    .multilineTextAlignment(.center)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.accent)
                        .multilineTextAlignment(.center)
                }
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .padding(.horizontal)
            HStack(spacing: 12) {
                if let onPlay {
                    Button(action: onPlay) {
                        Label("Reproducir", systemImage: "play.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Theme.accent, in: Capsule())
                            .foregroundStyle(.black)
                    }
                }
                if let onShuffle {
                    Button(action: onShuffle) {
                        Label("Aleatorio", systemImage: "shuffle")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.white.opacity(0.1), in: Capsule())
                    }
                }
            }
            .padding(.horizontal)
            if let extraButtons { extraButtons }
        }
        .padding(.top, 8)
        .frame(maxWidth: .infinity)
    }
}

// MARK: Add to playlist

struct AddToPlaylistSheet: View {
    let batch: SongBatch
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                SwiftUI.Section("Nueva playlist") {
                    HStack {
                        TextField("Nombre", text: $newName)
                        Button("Crear") {
                            let playlist = library.createPlaylist(named: newName)
                            library.add(batch.songs, to: playlist.id)
                            dismiss()
                        }
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                if !library.playlists.isEmpty {
                    SwiftUI.Section("Tus playlists") {
                        ForEach(library.playlists) { playlist in
                            Button {
                                library.add(batch.songs, to: playlist.id)
                                dismiss()
                            } label: {
                                HStack {
                                    ArtworkImage(url: playlist.thumbnail, size: 120, cornerRadius: 6)
                                        .frame(width: 40, height: 40)
                                    VStack(alignment: .leading) {
                                        Text(playlist.name).foregroundStyle(.white)
                                        Text("\(playlist.songs.count) canciones").font(.caption).foregroundStyle(Theme.secondaryText)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(batch.songs.count == 1 ? "Añadir canción" : "Añadir \(batch.songs.count) canciones")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
