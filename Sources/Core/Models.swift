// Mochy iOS — unofficial iOS port of Mochy Music (github.com/realidkroo/mochy-music), GPL-3.0.
// Data models, mirroring InnerTubeX PageModels (MetrolistGroup/innertubex).

import Foundation

struct ArtistRef: Codable, Hashable {
    var name: String
    var id: String?
}

struct AlbumRef: Codable, Hashable {
    var name: String
    var id: String
}

struct Song: Codable, Hashable, Identifiable {
    /// YouTube video id.
    var id: String
    var title: String
    var thumbnail: String?
    var artists: [ArtistRef]
    var album: AlbumRef?
    var duration: Int?
    var explicit: Bool = false
    var isVideo: Bool = false

    var artistNames: String {
        let names = artists.map(\.name).filter { !$0.isEmpty }
        return names.isEmpty ? "" : names.joined(separator: ", ")
    }

    var subtitle: String {
        var parts: [String] = []
        if !artistNames.isEmpty { parts.append(artistNames) }
        if let album { parts.append(album.name) }
        return parts.joined(separator: " • ")
    }

    var durationText: String? { duration.map(formatClock) }
}

struct Album: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var thumbnail: String?
    var artists: [ArtistRef]
    var year: Int?
    var playlistId: String?
    var explicit: Bool = false

    var subtitle: String {
        var parts = [artists.map(\.name).joined(separator: ", ")]
        if let year { parts.append(String(year)) }
        return parts.filter { !$0.isEmpty }.joined(separator: " • ")
    }
}

struct Artist: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var thumbnail: String?
    var subtitle: String?
}

struct Playlist: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var thumbnail: String?
    var author: ArtistRef?
    var subtitle: String?

    /// Playlist id without the browse "VL" prefix.
    var playlistId: String { id.hasPrefix("VL") ? String(id.dropFirst(2)) : id }
    /// Browse id with the "VL" prefix where YouTube Music expects one.
    var browseId: String {
        if id.hasPrefix("VL") || id.hasPrefix("MPSP") || id.hasPrefix("FE") { return id }
        return "VL" + id
    }
}

struct BrowseLink: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var thumbnail: String?
    var params: String?
    var color: Int64?
}

enum YTItem: Hashable, Identifiable {
    case song(Song)
    case album(Album)
    case artist(Artist)
    case playlist(Playlist)
    case link(BrowseLink)

    var id: String {
        switch self {
        case let .song(song): return "song:" + song.id
        case let .album(album): return "album:" + album.id
        case let .artist(artist): return "artist:" + artist.id
        case let .playlist(playlist): return "playlist:" + playlist.id
        case let .link(link): return "link:" + link.id + (link.params ?? "")
        }
    }

    var title: String {
        switch self {
        case let .song(song): return song.title
        case let .album(album): return album.title
        case let .artist(artist): return artist.title
        case let .playlist(playlist): return playlist.title
        case let .link(link): return link.title
        }
    }

    var thumbnail: String? {
        switch self {
        case let .song(song): return song.thumbnail
        case let .album(album): return album.thumbnail
        case let .artist(artist): return artist.thumbnail
        case let .playlist(playlist): return playlist.thumbnail
        case let .link(link): return link.thumbnail
        }
    }

    var subtitle: String? {
        switch self {
        case let .song(song): return song.subtitle
        case let .album(album): return album.subtitle
        case let .artist(artist): return artist.subtitle
        case let .playlist(playlist): return playlist.subtitle ?? playlist.author?.name
        case .link: return nil
        }
    }

    var song: Song? {
        if case let .song(song) = self { return song }
        return nil
    }
}

struct Shelf: Identifiable {
    let id = UUID()
    var title: String?
    var items: [YTItem]
    var more: BrowseLink?
    var continuation: String?

    /// Shelves made only of songs are shown as lists; everything else as cards.
    var isSongShelf: Bool {
        !items.isEmpty && items.allSatisfy { $0.song != nil }
    }
}

struct BrowsePage {
    var title: String?
    var chips: [BrowseLink]
    var sections: [Shelf]
    var continuation: String?
}

struct ArtistPage {
    var artist: Artist
    var description: String?
    var subscriberCountText: String?
    var sections: [Shelf]
}

struct AlbumPage {
    var album: Album
    var type: String?
    var description: String?
    var songs: [Song]
    var sections: [Shelf]
}

struct PlaylistPage {
    var playlist: Playlist
    var description: String?
    var countText: String?
    var items: [YTItem]
    var continuation: String?
    var sections: [Shelf]

    var songs: [Song] { items.compactMap(\.song) }
}

struct SearchPage {
    var sections: [Shelf]
    var continuation: String?
}

struct ItemsPage {
    var items: [YTItem]
    var continuation: String?
}

struct WatchQueue {
    var songs: [Song]
    var currentIndex: Int?
    var lyricsBrowseId: String?
    var continuation: String?
}

struct LyricLine: Hashable, Identifiable {
    var id: Int { Int(time * 1000) ^ text.hashValue }
    var time: Double
    var text: String
}

struct LyricsResult: Hashable {
    var synced: [LyricLine]
    var plain: String?
    var source: String

    var isEmpty: Bool { synced.isEmpty && (plain?.isEmpty ?? true) }
}

enum SearchFilter: String, CaseIterable, Identifiable {
    case all, songs, videos, albums, artists, playlists, communityPlaylists

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "Todo"
        case .songs: return "Canciones"
        case .videos: return "Videos"
        case .albums: return "Álbumes"
        case .artists: return "Artistas"
        case .playlists: return "Playlists"
        case .communityPlaylists: return "Comunidad"
        }
    }

    /// Same params as InnerTubeX SearchFilter.
    var params: String? {
        switch self {
        case .all: return nil
        case .songs: return "EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D"
        case .videos: return "EgWKAQIQAWoKEAkQChAFEAMQBA%3D%3D"
        case .albums: return "EgWKAQIYAWoKEAkQChAFEAMQBA%3D%3D"
        case .artists: return "EgWKAQIgAWoKEAkQChAFEAMQBA%3D%3D"
        case .playlists: return "EgeKAQQoADgBagwQDhAKEAMQBRAJEAQ%3D"
        case .communityPlaylists: return "EgeKAQQoAEABagoQAxAEEAoQCRAF"
        }
    }
}

func formatClock(_ seconds: Int) -> String {
    let safe = max(0, seconds)
    let hours = safe / 3600
    let minutes = (safe % 3600) / 60
    let secs = safe % 60
    if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, secs) }
    return String(format: "%d:%02d", minutes, secs)
}

func formatClock(_ seconds: Double) -> String {
    guard seconds.isFinite else { return "0:00" }
    return formatClock(Int(seconds))
}

/// Asks the image CDN for a bigger version of a thumbnail.
func upscaledThumbnail(_ url: String?, size: Int = 544) -> URL? {
    guard var text = url, !text.isEmpty else { return nil }
    if text.hasPrefix("//") { text = "https:" + text }
    if text.contains("googleusercontent.com") || text.contains("ggpht.com") {
        if let range = text.range(of: "=w[0-9]+-h[0-9]+", options: .regularExpression) {
            text.replaceSubrange(range, with: "=w\(size)-h\(size)")
        } else if let range = text.range(of: "=s[0-9]+", options: .regularExpression) {
            text.replaceSubrange(range, with: "=s\(size)")
        }
    } else if text.contains("i.ytimg.com") {
        // Video thumbnails: prefer the high quality square-ish variant.
        if let range = text.range(of: "/(default|mqdefault|hqdefault|sddefault)\\.jpg", options: .regularExpression) {
            text.replaceSubrange(range, with: "/hqdefault.jpg")
        }
    }
    return URL(string: text)
}
