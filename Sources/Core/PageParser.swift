// Mochy iOS — unofficial iOS port of Mochy Music (github.com/realidkroo/mochy-music), GPL-3.0.
//
// Swift translation of InnerTubeX's PageParser (github.com/MetrolistGroup/innertubex, GPL-3.0).
// Shelves are looked up by renderer name anywhere in the response, so a shelf moving
// to another tab or column doesn't break parsing.

import Foundation

enum PageParser {
    // MARK: Pages

    static func browsePage(_ root: J) -> BrowsePage {
        let sectionList = root.o("continuationContents")?.o("sectionListContinuation")
            ?? root.findObject("sectionListRenderer")
        return BrowsePage(
            title: header(root)?["title"].text,
            chips: root.findObjects("chipCloudChipRenderer").compactMap(browseLink),
            sections: sections(root),
            continuation: continuationIn(sectionList)
        )
    }

    static func artistPage(_ root: J, browseId: String) -> ArtistPage? {
        guard let header = header(root), let title = header["title"].text else { return nil }
        let selfRef = [ArtistRef(name: title, id: browseId)]
        let fixedSections = sections(root).map { section -> Shelf in
            var copy = section
            copy.items = section.items.map { item in
                if case var .album(album) = item, album.artists.isEmpty {
                    album.artists = selfRef
                    return .album(album)
                }
                return item
            }
            return copy
        }
        return ArtistPage(
            artist: Artist(id: browseId, title: title, thumbnail: thumbnailOf(header), subtitle: nil),
            description: descriptionOf(header) ?? root.findObject("musicDescriptionShelfRenderer")?["description"].text,
            subscriberCountText: header.findObject("subscribeButtonRenderer")?["subscriberCountText"].text
                ?? header["monthlyListenerCount"].text,
            sections: fixedSections
        )
    }

    static func albumPage(_ root: J, browseId: String) -> AlbumPage? {
        guard let header = header(root), let title = header["title"].text else { return nil }
        let artists = metadata(header["straplineTextOne"].runs, artistFallback: true).artists
        let subtitle = header["subtitle"].runs
        var playlistId = header.findObject("playNavigationEndpoint")?.findString("playlistId")
            ?? header.findObject("watchPlaylistEndpoint")?.s("playlistId")
        if playlistId == nil, let canonical = root["microformat"].findString("urlCanonical"),
           let range = canonical.range(of: "list=") {
            let value = String(canonical[range.upperBound...])
            if !value.isEmpty { playlistId = value }
        }
        let album = Album(
            id: browseId,
            title: title,
            thumbnail: thumbnailOf(header),
            artists: artists,
            year: metadata(subtitle).year,
            playlistId: playlistId,
            explicit: hasExplicitBadge(header)
        )
        let allShelves = shelves(root)
        let mainIndex = allShelves.firstIndex { listShelves.contains($0.0) }
        let mainSection = mainIndex.map { section(allShelves[$0]) }
        let songs: [Song] = (mainSection?.items ?? []).compactMap(\.song).map { song in
            var copy = song
            if copy.thumbnail == nil { copy.thumbnail = album.thumbnail }
            if copy.artists.isEmpty { copy.artists = artists }
            if copy.album == nil { copy.album = AlbumRef(name: title, id: browseId) }
            return copy
        }
        let others = allShelves.enumerated()
            .filter { $0.offset != mainIndex }
            .map { section($0.element) }
            .filter { !$0.items.isEmpty || $0.continuation != nil }
        return AlbumPage(
            album: album,
            type: subtitle.first?.s("text")?.trimmingCharacters(in: .whitespaces),
            description: descriptionOf(header),
            songs: songs,
            sections: others
        )
    }

    static func playlistPage(_ root: J, browseId: String) -> PlaylistPage? {
        guard let header = header(root), let title = header["title"].text else { return nil }
        let allShelves = shelves(root)
        let mainIndex = allShelves.firstIndex { listShelves.contains($0.0) }
        let main = mainIndex.map { section(allShelves[$0]) }
        let thumbnail = thumbnailOf(header)
        let items: [YTItem] = (main?.items ?? []).map { item in
            if case var .song(song) = item, song.thumbnail == nil {
                song.thumbnail = thumbnail
                return .song(song)
            }
            return item
        }
        return PlaylistPage(
            playlist: Playlist(
                id: browseId,
                title: title,
                thumbnail: thumbnail,
                author: metadata(header["straplineTextOne"].runs, artistFallback: true).artists.first,
                subtitle: header["subtitle"].text
            ),
            description: descriptionOf(header),
            countText: header["secondSubtitle"].text,
            items: items,
            continuation: main?.continuation,
            sections: allShelves.enumerated()
                .filter { $0.offset != mainIndex }
                .map { section($0.element) }
                .filter { !$0.items.isEmpty || $0.continuation != nil }
        )
    }

    static func searchPage(_ root: J) -> SearchPage {
        let shelfSections = shelves(root).map { shelf -> Shelf in
            let parsed = section(shelf)
            return shelf.0 == "musicCardShelfRenderer" ? linkedArtistsOnly(parsed) : parsed
        }
        // Unfiltered results come as one itemSectionRenderer per row.
        let rows = root.findObjects("itemSectionRenderer").flatMap { renderer in
            renderer["contents"].arrayOrEmpty.compactMap { item($0) }
        }
        let all = (shelfSections + [linkedArtistsOnly(Shelf(title: nil, items: rows))]).filter { !$0.items.isEmpty }
        let continuation = rows.isEmpty && shelfSections.count == 1 ? shelfSections[0].continuation : nil
        return SearchPage(sections: all, continuation: continuation)
    }

    private static func linkedArtistsOnly(_ section: Shelf) -> Shelf {
        var copy = section
        copy.items = section.items.map { item in
            if case var .song(song) = item, song.artists.allSatisfy({ $0.id == nil }) {
                song.artists = []
                return .song(song)
            }
            return item
        }
        return copy
    }

    static func itemsPage(_ root: J) -> ItemsPage {
        if let items = root["onResponseReceivedActions"].findObject("appendContinuationItemsAction")?["continuationItems"].array {
            return ItemsPage(items: items.compactMap { item($0) }, continuation: continuationAtEnd(items))
        }
        guard let first = shelves(root).first else { return ItemsPage(items: [], continuation: nil) }
        let parsed = section(first)
        return ItemsPage(items: parsed.items, continuation: parsed.continuation)
    }

    static func watchQueue(_ root: J) -> WatchQueue {
        let panel = root.o("continuationContents")?.o("playlistPanelContinuation")
            ?? root.findObject("playlistPanelRenderer")
        let contents = panel?["contents"].arrayOrEmpty ?? []
        var currentIndex: Int?
        var songs: [Song] = []
        for raw in contents {
            guard case let .song(song)? = item(raw) else { continue }
            if currentIndex == nil, raw.findObject("playlistPanelVideoRenderer")?["selected"].bool == true {
                currentIndex = songs.count
            }
            songs.append(song)
        }
        return WatchQueue(
            songs: songs,
            currentIndex: currentIndex,
            lyricsBrowseId: tabBrowseId(root, prefix: "MPLY"),
            continuation: continuationIn(panel)
        )
    }

    static func lyrics(_ root: J) -> String? {
        root.findObject("musicDescriptionShelfRenderer")?["description"].text
    }

    static func syncedLyrics(_ root: J) -> [LyricLine] {
        guard let data = root.findObject("timedLyricsModel")?.o("lyricsData") else { return [] }
        return data["timedLyricsData"].arrayOrEmpty.compactMap { line in
            guard let text = line.s("lyricLine"),
                  let start = line["cueRange"].s("startTimeMilliseconds").flatMap(Double.init) else { return nil }
            return LyricLine(time: start / 1000, text: text)
        }
    }

    static func searchSuggestions(_ root: J) -> [String] {
        root.findObjects("searchSuggestionRenderer").compactMap { $0["suggestion"].text }
    }

    // MARK: Internals

    private static func tabBrowseId(_ root: J, prefix: String) -> String? {
        for tab in root.findObjects("tabRenderer") {
            if let id = browseId(tab.o("endpoint")), id.hasPrefix(prefix), tab["unselectable"].bool != true {
                return id
            }
        }
        return nil
    }

    private static let shelfKeys: Set<String> = [
        "musicCarouselShelfRenderer",
        "musicImmersiveCarouselShelfRenderer",
        "musicShelfRenderer",
        "musicPlaylistShelfRenderer",
        "musicCardShelfRenderer",
        "gridRenderer",
        "musicShelfContinuation",
        "musicPlaylistShelfContinuation",
        "gridContinuation",
    ]
    private static let listShelves: Set<String> = ["musicPlaylistShelfRenderer", "musicShelfRenderer"]
    private static let skippedKeys: Set<String> = ["responseContext", "frameworkUpdates", "microformat", "menu", "trackingParams"]

    private static func sections(_ root: J) -> [Shelf] {
        shelves(root).map(section).filter { !$0.items.isEmpty || $0.continuation != nil }
    }

    private static func shelves(_ root: J) -> [(String, J)] {
        root.findObjects(keys: shelfKeys, skipped: skippedKeys)
    }

    private static func section(_ shelf: (String, J)) -> Shelf {
        let (key, renderer) = shelf
        let header = renderer.o("header")
        // A top result card has its own title, so check the header first.
        let titleElement = header?.findElement("title") ?? renderer["title"]
        let title = titleElement.text
        let moreEndpoint = header?.findObject("moreContentButton")?.findObject("navigationEndpoint")
            ?? renderer.o("bottomEndpoint")
            ?? titleElement.runs.first?.o("navigationEndpoint")
        let more = browseId(moreEndpoint).map {
            BrowseLink(id: $0, title: title ?? "", thumbnail: nil, params: browseParams(moreEndpoint), color: nil)
        }
        let contentsNode = renderer["contents"].exists ? renderer["contents"] : renderer["items"]
        var items = contentsNode.arrayOrEmpty.compactMap { item($0) }
        if key == "musicCardShelfRenderer", let top = listItem(renderer) {
            items.insert(top, at: 0)
        }
        return Shelf(title: title, items: items, more: more, continuation: continuationIn(renderer))
    }

    private static func continuationIn(_ container: J?) -> String? {
        guard let container else { return nil }
        for entry in container["continuations"].arrayOrEmpty {
            let data = entry.o("nextContinuationData") ?? entry.o("nextRadioContinuationData")
            if let token = data?.s("continuation"), !token.isEmpty { return token }
        }
        let contents = container["contents"].exists ? container["contents"] : container["items"]
        return continuationAtEnd(contents.array)
    }

    private static func continuationAtEnd(_ items: [J]?) -> String? {
        guard let last = items?.last, let renderer = last.o("continuationItemRenderer") else { return nil }
        let token = renderer.findString("token")
        return (token?.isEmpty ?? true) ? nil : token
    }

    private static func item(_ raw: J) -> YTItem? {
        guard raw.isObject else { return nil }
        if let button = raw.o("musicNavigationButtonRenderer") {
            return browseLink(button).map(YTItem.link)
        }
        if let episodeRenderer = raw.o("musicMultiRowListItemRenderer") {
            return episode(episodeRenderer).map(YTItem.song)
        }
        if let panel = raw.o("playlistPanelVideoRenderer") {
            return listItem(panel, queue: true)
        }
        if let panel = raw.o("playlistPanelVideoWrapperRenderer")?.o("primaryRenderer")?.o("playlistPanelVideoRenderer") {
            return listItem(panel, queue: true)
        }
        guard let renderer = raw.o("musicResponsiveListItemRenderer") ?? raw.o("musicTwoRowItemRenderer") else { return nil }
        return listItem(renderer)
    }

    private static let separatorRun: J = {
        var object = JSONObject()
        object.keys = ["text"]
        object.values = [.string(" • ")]
        return J(.object(object))
    }()

    private static func listItem(_ renderer: J, queue: Bool = false) -> YTItem? {
        let columns: [J] = renderer["flexColumns"].arrayOrEmpty.map {
            $0["musicResponsiveListItemFlexColumnRenderer"]["text"]
        }
        let titleElement = columns.first ?? renderer["title"]
        guard let title = titleElement.text else { return nil }
        let titleEndpoint = titleElement.runs.first?.o("navigationEndpoint")
        let endpoint = renderer.o("navigationEndpoint") ?? renderer.o("onTap") ?? titleEndpoint
        let overlay = renderer["overlay"].exists ? renderer["overlay"] : renderer["thumbnailOverlay"]
        let playEndpoint = overlay.findObject("playNavigationEndpoint")

        var metadataRuns: [J] = []
        if columns.count > 1 {
            for (index, column) in columns.dropFirst().enumerated() {
                if index > 0 { metadataRuns.append(separatorRun) }
                metadataRuns.append(contentsOf: column.runs)
            }
        } else {
            metadataRuns = renderer["longBylineText"].runs
            if metadataRuns.isEmpty { metadataRuns = renderer["shortBylineText"].runs }
            if metadataRuns.isEmpty { metadataRuns = renderer["subtitle"].runs }
        }

        let thumbnail = thumbnailOf(renderer)
        let browse = browseId(endpoint)
        let type = pageType(endpoint)
        let musicVideoType = [endpoint, titleEndpoint, playEndpoint].compactMap { $0?.findString("musicVideoType") }.first
        let videoId = renderer.s("videoId")
            ?? renderer["playlistItemData"].s("videoId")
            ?? endpoint?["watchEndpoint"].s("videoId")
            ?? titleEndpoint?["watchEndpoint"].s("videoId")
            ?? playEndpoint?["watchEndpoint"].s("videoId")

        if let videoId, queue || !isAlbum(browse, type) {
            let meta = metadata(metadataRuns, artistFallback: true)
            let duration = renderer["lengthText"].text.flatMap(parseClock) ?? meta.duration ?? fixedColumnDuration(renderer)
            return .song(Song(
                id: videoId,
                title: title,
                thumbnail: thumbnail,
                artists: meta.podcast.map { [$0] } ?? meta.artists,
                album: meta.album,
                duration: duration,
                explicit: hasExplicitBadge(renderer),
                isVideo: musicVideoType != nil && musicVideoType != "MUSIC_VIDEO_TYPE_ATV"
                    && musicVideoType != "MUSIC_VIDEO_TYPE_PODCAST_EPISODE"
            ))
        }

        guard let browse else { return nil }
        let meta = metadata(metadataRuns)
        let subtitleText = metadataRuns.map { $0.s("text") ?? "" }.joined()
        let subtitle = subtitleText.trimmingCharacters(in: .whitespaces).isEmpty ? nil : subtitleText

        if isEpisode(browse, type) {
            return .song(Song(
                id: browse.hasPrefix("MPED") ? String(browse.dropFirst(4)) : browse,
                title: title,
                thumbnail: thumbnail,
                artists: meta.podcast.map { [$0] } ?? meta.artists,
                album: nil,
                duration: nil
            ))
        }
        if isPodcastShow(browse, type) {
            return .playlist(Playlist(id: browse, title: title, thumbnail: thumbnail, author: meta.artists.first, subtitle: subtitle))
        }
        if isArtist(browse, type) {
            return .artist(Artist(id: browse, title: title, thumbnail: thumbnail, subtitle: subtitle))
        }
        if isAlbum(browse, type) {
            return .album(Album(
                id: browse,
                title: title,
                thumbnail: thumbnail,
                artists: meta.artists,
                year: meta.year,
                playlistId: playEndpoint?.findString("playlistId"),
                explicit: hasExplicitBadge(renderer)
            ))
        }
        if isPlaylist(browse, type) {
            return .playlist(Playlist(id: browse, title: title, thumbnail: thumbnail, author: meta.artists.first, subtitle: subtitle))
        }
        return .link(BrowseLink(id: browse, title: title, thumbnail: thumbnail, params: browseParams(endpoint), color: nil))
    }

    private static func episode(_ renderer: J) -> Song? {
        guard let title = renderer["title"].text else { return nil }
        let endpoint = renderer.o("onTap") ?? renderer.o("navigationEndpoint")
        guard let videoId = endpoint?["watchEndpoint"].s("videoId")
            ?? renderer["overlay"].findObject("playNavigationEndpoint")?["watchEndpoint"].s("videoId") else { return nil }
        let showRuns = renderer["secondTitle"].runs + renderer["subtitle"].runs
        let podcast = linkedRefs(showRuns).first { $0.id?.hasPrefix("MPSP") == true }
        let durationText = renderer["playbackProgress"]["musicPlaybackProgressRenderer"]["durationText"].text?
            .trimmingCharacters(in: CharacterSet(charactersIn: " •·"))
        let author = podcast ?? renderer["secondTitle"].text.map { ArtistRef(name: $0, id: nil) }
        return Song(
            id: videoId,
            title: title,
            thumbnail: thumbnailOf(renderer),
            artists: author.map { [$0] } ?? [],
            album: nil,
            duration: durationText.flatMap(parseClock)
        )
    }

    private static func browseLink(_ renderer: J) -> BrowseLink? {
        let titleNode = renderer["buttonText"].exists ? renderer["buttonText"] : renderer["text"]
        guard let title = titleNode.text else { return nil }
        let endpoint = renderer.o("clickCommand") ?? renderer.o("navigationEndpoint")
        guard let id = browseId(endpoint) else { return nil }
        let color = renderer["solid"]["leftStripeColor"].int64
        return BrowseLink(id: id, title: title, thumbnail: nil, params: browseParams(endpoint), color: color)
    }

    private struct Metadata {
        var artists: [ArtistRef] = []
        var album: AlbumRef?
        var podcast: ArtistRef?
        var year: Int?
        var duration: Int?
    }

    // "Artist • Album • 2020 • 3:45". Plain text is never matched against words, since it's localized.
    private static func metadata(_ runs: [J], artistFallback: Bool = false) -> Metadata {
        var meta = Metadata()
        var unlinked: [String] = []
        for part in splitBySeparator(runs) {
            var linked = false
            for run in part {
                guard let endpoint = run.o("navigationEndpoint"), let id = browseId(endpoint) else { continue }
                guard let name = run.s("text")?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { continue }
                let type = pageType(endpoint)
                if isAlbum(id, type) {
                    meta.album = AlbumRef(name: name, id: id)
                } else if isPodcastShow(id, type) {
                    meta.podcast = ArtistRef(name: name, id: id)
                } else if isArtist(id, type) {
                    meta.artists.append(ArtistRef(name: name, id: id))
                } else {
                    continue
                }
                linked = true
            }
            if linked { continue }
            let text = part.map { $0.s("text") ?? "" }.joined().trimmingCharacters(in: .whitespaces)
            if text.isEmpty { continue }
            if let clock = parseClock(text) {
                if meta.duration == nil { meta.duration = clock }
            } else if text.count == 4, let year = Int(text) {
                if meta.year == nil { meta.year = year }
            } else {
                unlinked.append(text)
            }
        }
        // Can pick up a type label like "Song" in unfiltered search rows.
        if artistFallback, meta.artists.isEmpty, let first = unlinked.first {
            meta.artists.append(ArtistRef(name: first, id: nil))
        }
        return meta
    }

    private static func splitBySeparator(_ runs: [J]) -> [[J]] {
        var parts: [[J]] = [[]]
        for run in runs {
            if run.s("text")?.trimmingCharacters(in: .whitespaces) == "•" {
                parts.append([])
            } else {
                parts[parts.count - 1].append(run)
            }
        }
        return parts
    }

    private static func linkedRefs(_ runs: [J]) -> [ArtistRef] {
        runs.compactMap { run in
            guard let id = browseId(run.o("navigationEndpoint")),
                  let name = run.s("text")?.trimmingCharacters(in: .whitespaces) else { return nil }
            return ArtistRef(name: name, id: id)
        }
    }

    private static func fixedColumnDuration(_ renderer: J) -> Int? {
        renderer["fixedColumns"][0]["musicResponsiveListItemFixedColumnRenderer"]["text"].text.flatMap(parseClock)
    }

    private static func isAlbum(_ id: String?, _ pageType: String?) -> Bool {
        if pageType == "MUSIC_PAGE_TYPE_ALBUM" || pageType == "MUSIC_PAGE_TYPE_AUDIOBOOK" { return true }
        guard pageType == nil, let id else { return false }
        return id.hasPrefix("MPREb") || id.hasPrefix("FEmusic_release_detail")
    }

    private static func isArtist(_ id: String, _ pageType: String?) -> Bool {
        pageType == "MUSIC_PAGE_TYPE_ARTIST" || pageType == "MUSIC_PAGE_TYPE_LIBRARY_ARTIST" ||
            pageType == "MUSIC_PAGE_TYPE_USER_CHANNEL" || (pageType == nil && id.hasPrefix("UC"))
    }

    private static func isPodcastShow(_ id: String, _ pageType: String?) -> Bool {
        pageType == "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE" || id.hasPrefix("MPSP")
    }

    private static func isEpisode(_ id: String?, _ pageType: String?) -> Bool {
        id?.hasPrefix("MPED") == true || pageType == "MUSIC_PAGE_TYPE_NON_MUSIC_AUDIO_TRACK_PAGE" ||
            pageType?.contains("PODCAST_EPISODE") == true
    }

    private static func isPlaylist(_ id: String, _ pageType: String?) -> Bool {
        pageType == "MUSIC_PAGE_TYPE_PLAYLIST" ||
            (pageType == nil && ["VL", "PL", "RD", "OLAK5uy_"].contains { id.hasPrefix($0) })
    }

    static func parseClock(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.range(of: "^\\d{1,3}(:\\d{2}){1,2}$", options: .regularExpression) != nil else { return nil }
        return trimmed.split(separator: ":").reduce(0) { total, part in total * 60 + (Int(part) ?? 0) }
    }

    private static let headerKeys: Set<String> = [
        "musicImmersiveHeaderRenderer",
        "musicVisualHeaderRenderer",
        "musicDetailHeaderRenderer",
        "musicResponsiveHeaderRenderer",
        "musicHeaderRenderer",
    ]

    private static func header(_ root: J) -> J? {
        root.findObject(keys: headerKeys)
    }

    private static func descriptionOf(_ header: J) -> String? {
        let description = header["description"]
        if let shelf = description.findObject("musicDescriptionShelfRenderer") {
            return shelf["description"].text
        }
        return description.text
    }

    private static func thumbnailOf(_ renderer: J?) -> String? {
        guard let renderer else { return nil }
        let node: J
        if renderer["thumbnail"].exists {
            node = renderer["thumbnail"]
        } else if renderer["thumbnailRenderer"].exists {
            node = renderer["thumbnailRenderer"]
        } else {
            node = renderer["foregroundThumbnail"]
        }
        return node.findElement("thumbnails")?.array?.last?.s("url")
    }

    private static func hasExplicitBadge(_ renderer: J) -> Bool {
        ["badges", "subtitleBadges", "subtitleBadge"].contains { key in
            renderer[key].findString("iconType") { $0 == "MUSIC_EXPLICIT_BADGE" } != nil
        }
    }

    private static func browseId(_ endpoint: J?) -> String? {
        endpoint?["browseEndpoint"].s("browseId")
    }

    private static func browseParams(_ endpoint: J?) -> String? {
        endpoint?["browseEndpoint"].s("params")
    }

    private static func pageType(_ endpoint: J?) -> String? {
        endpoint?["browseEndpoint"].findString("pageType")
    }
}
