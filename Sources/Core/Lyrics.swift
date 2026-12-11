// Mochy iOS — unofficial iOS port of Mochy Music (github.com/realidkroo/mochy-music), GPL-3.0.
// Lyrics: LRCLIB (lrclib.net, by tranxuanthang) first, YouTube Music as fallback, like Mochy.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

actor LyricsService {
    static let shared = LyricsService()

    private var cache: [String: LyricsResult] = [:]
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()

    func lyrics(for song: Song) async -> LyricsResult? {
        if let cached = cache[song.id] { return cached }
        var result = await fromLrclib(song)
        if result == nil || result?.synced.isEmpty == true {
            if let youtube = try? await InnerTube.shared.lyricsFromYouTube(videoId: song.id) {
                if result == nil || !youtube.synced.isEmpty { result = youtube }
            }
        }
        if let result { cache[song.id] = result }
        return result
    }

    private func fromLrclib(_ song: Song) async -> LyricsResult? {
        let title = Self.cleanTitle(song.title)
        let artist = song.artists.first?.name ?? ""
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        var query = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist),
        ]
        if let album = song.album?.name { query.append(URLQueryItem(name: "album_name", value: album)) }
        if let duration = song.duration { query.append(URLQueryItem(name: "duration", value: String(duration))) }
        components.queryItems = query
        if let exact = await fetch(components.url!), let parsed = Self.parseRecord(exact) {
            return parsed
        }

        var search = URLComponents(string: "https://lrclib.net/api/search")!
        search.queryItems = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist),
        ]
        guard let list = await fetch(search.url!)?.array else { return nil }
        // Prefer synced lyrics whose duration is close to the song's.
        let candidates = list.sorted { lhs, rhs in
            let lhsSynced = lhs.s("syncedLyrics") != nil ? 0 : 1
            let rhsSynced = rhs.s("syncedLyrics") != nil ? 0 : 1
            if lhsSynced != rhsSynced { return lhsSynced < rhsSynced }
            guard let duration = song.duration else { return false }
            let lhsDelta = abs((lhs["duration"].double ?? 0) - Double(duration))
            let rhsDelta = abs((rhs["duration"].double ?? 0) - Double(duration))
            return lhsDelta < rhsDelta
        }
        for candidate in candidates {
            if let duration = song.duration, let other = candidate["duration"].double, abs(other - Double(duration)) > 8 {
                continue
            }
            if let parsed = Self.parseRecord(candidate) { return parsed }
        }
        return nil
    }

    private func fetch(_ url: URL) async -> J? {
        var request = URLRequest(url: url)
        request.setValue("Mochy-iOS (unofficial port; https://github.com/realidkroo/mochy-music)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let value = try? JSONParser.parse(data) else { return nil }
        return J(value)
    }

    private static func parseRecord(_ record: J) -> LyricsResult? {
        if record["instrumental"].bool == true {
            return LyricsResult(synced: [], plain: "♪ Instrumental ♪", source: "LRCLIB")
        }
        let synced = record.s("syncedLyrics").map(parseLRC) ?? []
        let plain = record.s("plainLyrics")
        let result = LyricsResult(synced: synced, plain: plain, source: "LRCLIB")
        return result.isEmpty ? nil : result
    }

    /// "[mm:ss.xx] text" lines; a line may carry several timestamps.
    static func parseLRC(_ text: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        let pattern = try! NSRegularExpression(pattern: "\\[(\\d{1,3}):(\\d{1,2})(?:[.:](\\d{1,3}))?\\]")
        for rawLine in text.components(separatedBy: .newlines) {
            let nsLine = rawLine as NSString
            let matches = pattern.matches(in: rawLine, range: NSRange(location: 0, length: nsLine.length))
            guard let last = matches.last else { continue }
            let lyric = nsLine.substring(from: last.range.location + last.range.length).trimmingCharacters(in: .whitespaces)
            for match in matches {
                let minutes = Double(nsLine.substring(with: match.range(at: 1))) ?? 0
                let seconds = Double(nsLine.substring(with: match.range(at: 2))) ?? 0
                var fraction = 0.0
                if match.range(at: 3).location != NSNotFound {
                    let digits = nsLine.substring(with: match.range(at: 3))
                    fraction = (Double(digits) ?? 0) / pow(10, Double(digits.count))
                }
                lines.append(LyricLine(time: minutes * 60 + seconds + fraction, text: lyric))
            }
        }
        return lines.sorted { $0.time < $1.time }
    }

    /// Strips "(Official Video)", "[Lyrics]", "feat." noise that hurts lyric matching.
    static func cleanTitle(_ title: String) -> String {
        var text = title
        let noise = [
            "\\s*[\\(\\[][^\\)\\]]*(official|video|lyric|audio|visualizer|remaster|hd|4k|mv)[^\\)\\]]*[\\)\\]]",
        ]
        for pattern in noise {
            text = text.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        return text.trimmingCharacters(in: .whitespaces)
    }
}
