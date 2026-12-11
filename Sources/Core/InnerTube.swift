// Mochy iOS — unofficial iOS port of Mochy Music (github.com/realidkroo/mochy-music), GPL-3.0.
//
// Minimal YouTube Music InnerTube client. Client identities and request shapes follow
// InnerTubeX (github.com/MetrolistGroup/innertubex), the library the Android app uses.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct YTClient: Hashable {
    var name: String
    var version: String
    var id: String
    var userAgent: String
    var osName: String?
    var osVersion: String?
    var deviceMake: String?
    var deviceModel: String?
    var androidSdkVersion: String?
    var platform: String?
    var includeUserAgentInContext = false
    var useMusicPlayerEndpoint = false
    var friendlyName: String

    func context(hl: String, gl: String, visitorData: String?) -> [String: Any] {
        var client: [String: Any] = [
            "clientName": name,
            "clientVersion": version,
            "hl": hl,
            "gl": gl,
        ]
        if includeUserAgentInContext { client["userAgent"] = userAgent }
        if let osName { client["osName"] = osName }
        if let osVersion { client["osVersion"] = osVersion }
        if let deviceMake { client["deviceMake"] = deviceMake }
        if let deviceModel { client["deviceModel"] = deviceModel }
        if let androidSdkVersion { client["androidSdkVersion"] = Int(androidSdkVersion) ?? androidSdkVersion }
        if let platform { client["platform"] = platform }
        if let visitorData { client["visitorData"] = visitorData }
        return ["client": client, "user": [String: Any]()]
    }

    static let userAgentWeb = "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0"

    /// Browse, search and next. Not used for playback here (needs cipher + PO tokens).
    static let webRemix = YTClient(
        name: "WEB_REMIX", version: "1.20260707.12.00", id: "67", userAgent: userAgentWeb,
        friendlyName: "Web Remix"
    )

    /// Fastest tokenless client in the Android benchmark when it gets visitorData.
    static let visionOS01 = YTClient(
        name: "VISIONOS", version: "0.1", id: "101",
        userAgent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_6) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15",
        osName: "VISION_OS", osVersion: "1.3", deviceMake: "Apple", deviceModel: "RealityDevice14,1",
        platform: "MOBILE", useMusicPlayerEndpoint: true, friendlyName: "visionOS 0.1"
    )

    static let visionOS = YTClient(
        name: "VISIONOS", version: "1.02", id: "101",
        userAgent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15",
        osName: "visionOS", osVersion: "26.5.23O471", deviceMake: "Apple", deviceModel: "RealityDevice17,1",
        useMusicPlayerEndpoint: true, friendlyName: "visionOS 1.02"
    )

    /// Made-for-kids content only, no tokens or cipher.
    static let androidKids = YTClient(
        name: "ANDROID_KIDS", version: "7.36.1", id: "18",
        userAgent: "com.google.android.apps.youtube.kids/7.36.1 (Linux; U; Android 11) gzip",
        osName: "Android", osVersion: "11", androidSdkVersion: "30",
        includeUserAgentInContext: true, friendlyName: "Android Kids"
    )

    /// Native iOS identity: may return an HLS manifest AVPlayer can play natively.
    static let ios = YTClient(
        name: "IOS", version: "21.26.4", id: "5",
        userAgent: "com.google.ios.youtube/21.26.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
        osName: "iPhone", osVersion: "18.3.2.22D82", deviceMake: "Apple", deviceModel: "iPhone16,2",
        includeUserAgentInContext: true, friendlyName: "iOS (HLS)"
    )

    /// Last resort: unciphered progressive itag 18 (360p video + low quality AAC).
    static let iosProducer = YTClient(
        name: "IOS_PRODUCER", version: "0.10", id: "92",
        userAgent: "com.google.ios.youtubeproducer/0.10 (iPhone16,2; U; CPU iOS 18_6_2 like Mac OS X;)",
        osName: "iPhone", osVersion: "18.6.2.22G100", deviceMake: "Apple", deviceModel: "iPhone16,2",
        friendlyName: "iOS Producer (calidad baja)"
    )

    static let playbackClients: [YTClient] = [visionOS01, visionOS, androidKids, ios, iosProducer]
}

enum InnerTubeError: LocalizedError {
    case http(Int, String)
    case badResponse(String)
    case unplayable(String)

    var errorDescription: String? {
        switch self {
        case let .http(code, operation): return "\(operation) falló con HTTP \(code)"
        case let .badResponse(operation): return "Respuesta inválida de \(operation)"
        case let .unplayable(reason): return reason
        }
    }
}

actor InnerTube {
    static let shared = InnerTube()

    private static let originMusic = "https://music.youtube.com"
    private static let originWWW = "https://www.youtube.com"
    private static let apiMusic = "\(originMusic)/youtubei/v1"
    private static let apiWWW = "\(originWWW)/youtubei/v1"

    private let session: URLSession
    private var visitorData: String?
    private var visitorTask: Task<String?, Never>?

    var hl: String
    var gl: String

    init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 20
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        session = URLSession(configuration: configuration)
        let locale = Locale.current
        let language = locale.languageCode ?? "es"
        hl = language
        gl = locale.regionCode ?? "US"
        if let stored = UserDefaults.standard.string(forKey: "contentRegion"), !stored.isEmpty { gl = stored }
        if let stored = UserDefaults.standard.string(forKey: "contentLanguage"), !stored.isEmpty { hl = stored }
    }

    func setLocale(hl: String?, gl: String?) {
        if let hl, !hl.isEmpty { self.hl = hl }
        if let gl, !gl.isEmpty { self.gl = gl }
    }

    // MARK: Transport

    private func post(
        _ endpoint: String,
        client: YTClient,
        body: [String: Any],
        query: [String: String] = [:],
        visitorData requestVisitor: String? = nil
    ) async throws -> J {
        let usesMusicHost = client.name == "WEB_REMIX" || (endpoint == "player" && client.useMusicPlayerEndpoint)
        let base = usesMusicHost ? Self.apiMusic : Self.apiWWW
        let origin = usesMusicHost ? Self.originMusic : Self.originWWW
        var components = URLComponents(string: "\(base)/\(endpoint)")!
        var items = [URLQueryItem(name: "prettyPrint", value: "false")]
        for (key, value) in query.sorted(by: { $0.key < $1.key }) {
            items.append(URLQueryItem(name: key, value: value))
        }
        components.queryItems = items

        let visitor = requestVisitor ?? visitorData
        var payload = body
        payload["context"] = client.context(hl: hl, gl: gl, visitorData: visitor)

        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "X-Goog-Api-Format-Version")
        request.setValue(client.id, forHTTPHeaderField: "X-YouTube-Client-Name")
        request.setValue(client.version, forHTTPHeaderField: "X-YouTube-Client-Version")
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.setValue(origin, forHTTPHeaderField: "X-Origin")
        request.setValue(origin + "/", forHTTPHeaderField: "Referer")
        request.setValue("\(hl)-\(gl),\(hl);q=0.9", forHTTPHeaderField: "Accept-Language")
        request.setValue(client.userAgent, forHTTPHeaderField: "User-Agent")
        if let visitor { request.setValue(visitor, forHTTPHeaderField: "X-Goog-Visitor-Id") }

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ..< 300).contains(status) else { throw InnerTubeError.http(status, endpoint) }
        guard let value = try? JSONParser.parse(data) else { throw InnerTubeError.badResponse(endpoint) }
        let root = J(value)
        if visitorData == nil, let fresh = root["responseContext"].s("visitorData"), !fresh.isEmpty {
            visitorData = fresh
        }
        return root
    }

    // MARK: Visitor data

    /// visitorData identifies an anonymous session. Some tokenless clients only return audio with it.
    func ensureVisitorData() async -> String? {
        if let visitorData { return visitorData }
        if let visitorTask { return await visitorTask.value }
        let task = Task<String?, Never> { [session] in
            if let fromWorker = await Self.fetchServiceWorkerVisitor(session: session) { return fromWorker }
            return await Self.fetchHomepageVisitor(session: session)
        }
        visitorTask = task
        let result = await task.value
        visitorTask = nil
        if let result { visitorData = result }
        if visitorData == nil {
            // Any WEB_REMIX response carries one in responseContext.
            _ = try? await post("browse", client: .webRemix, body: ["browseId": "FEmusic_home"])
        }
        return visitorData
    }

    func resetVisitorData() {
        visitorData = nil
    }

    private static func fetchServiceWorkerVisitor(session: URLSession) async -> String? {
        var request = URLRequest(url: URL(string: "\(originWWW)/sw.js_data")!)
        request.setValue(YTClient.userAgentWeb, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json,text/plain,*/*", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              var text = String(data: data, encoding: .utf8) else { return nil }
        if let newline = text.firstIndex(of: "\n") { text = String(text[text.index(after: newline)...]) }
        guard let value = try? JSONParser.parse(text) else { return nil }
        let visitor = J(value)[0][2][0][0][13].string
        return (visitor?.isEmpty ?? true) ? nil : visitor
    }

    private static func fetchHomepageVisitor(session: URLSession) async -> String? {
        var request = URLRequest(url: URL(string: originMusic)!)
        request.setValue(YTClient.userAgentWeb, forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await session.data(for: request),
              let html = String(data: data, encoding: .utf8),
              let range = html.range(of: "\"VISITOR_DATA\":\"") else { return nil }
        let tail = html[range.upperBound...]
        guard let end = tail.firstIndex(of: "\"") else { return nil }
        let visitor = String(tail[..<end])
        return visitor.isEmpty ? nil : visitor
    }

    // MARK: Music API

    func browse(_ browseId: String, params: String? = nil) async throws -> J {
        var body: [String: Any] = ["browseId": browseId]
        if let params { body["params"] = params }
        return try await post("browse", client: .webRemix, body: body)
    }

    func browseContinuation(_ token: String) async throws -> J {
        try await post("browse", client: .webRemix, body: ["continuation": token])
    }

    func home(continuation: String? = nil, params: String? = nil) async throws -> BrowsePage {
        if let continuation {
            return PageParser.browsePage(try await browseContinuation(continuation))
        }
        return PageParser.browsePage(try await browse("FEmusic_home", params: params))
    }

    func explore() async throws -> BrowsePage {
        PageParser.browsePage(try await browse("FEmusic_explore"))
    }

    func moodsAndGenres() async throws -> BrowsePage {
        PageParser.browsePage(try await browse("FEmusic_moods_and_genres"))
    }

    func charts() async throws -> BrowsePage {
        PageParser.browsePage(try await browse("FEmusic_charts"))
    }

    func browsePage(_ link: BrowseLink) async throws -> BrowsePage {
        PageParser.browsePage(try await browse(link.id, params: link.params))
    }

    func album(_ browseId: String) async throws -> AlbumPage {
        let root = try await browse(browseId)
        guard let page = PageParser.albumPage(root, browseId: browseId) else { throw InnerTubeError.badResponse("álbum") }
        return page
    }

    /// Album ids that come as playlist ids (OLAK5uy_…) are resolved to MPREb browse ids first.
    func albumBrowseId(forPlaylist playlistId: String) async throws -> String? {
        let root = try await browse("VL" + playlistId)
        return root.findString("browseId") { $0.hasPrefix("MPREb") }
    }

    func artist(_ browseId: String) async throws -> ArtistPage {
        let root = try await browse(browseId)
        guard let page = PageParser.artistPage(root, browseId: browseId) else { throw InnerTubeError.badResponse("artista") }
        return page
    }

    func playlist(_ browseId: String) async throws -> PlaylistPage {
        let root = try await browse(browseId)
        guard let page = PageParser.playlistPage(root, browseId: browseId) else { throw InnerTubeError.badResponse("playlist") }
        return page
    }

    func moreItems(_ continuation: String) async throws -> ItemsPage {
        PageParser.itemsPage(try await browseContinuation(continuation))
    }

    func search(_ query: String, filter: SearchFilter = .all) async throws -> SearchPage {
        var body: [String: Any] = ["query": query]
        if let params = filter.params { body["params"] = params }
        return PageParser.searchPage(try await post("search", client: .webRemix, body: body))
    }

    func moreSearchResults(_ continuation: String) async throws -> ItemsPage {
        let root = try await post(
            "search", client: .webRemix, body: [:],
            query: ["continuation": continuation, "ctoken": continuation, "type": "next"]
        )
        return PageParser.itemsPage(root)
    }

    func searchSuggestions(_ input: String) async throws -> [String] {
        PageParser.searchSuggestions(try await post("music/get_search_suggestions", client: .webRemix, body: ["input": input]))
    }

    /// Up next / radio queue for a song.
    func next(videoId: String?, playlistId: String? = nil, params: String? = nil, continuation: String? = nil) async throws -> WatchQueue {
        var body: [String: Any] = ["contentCheckOk": true, "racyCheckOk": true]
        if let videoId { body["videoId"] = videoId }
        if let playlistId { body["playlistId"] = playlistId }
        if let params { body["params"] = params }
        if let continuation { body["continuation"] = continuation }
        return PageParser.watchQueue(try await post("next", client: .webRemix, body: body))
    }

    /// Radio based on a song: YouTube Music's "RDAMVM" mix.
    func radio(for videoId: String) async throws -> WatchQueue {
        try await next(videoId: videoId, playlistId: "RDAMVM" + videoId, params: "wAEB")
    }

    func lyricsFromYouTube(videoId: String) async throws -> LyricsResult? {
        let queue = try await next(videoId: videoId)
        guard let browseId = queue.lyricsBrowseId else { return nil }
        let root = try await browse(browseId)
        let synced = PageParser.syncedLyrics(root)
        let plain = PageParser.lyrics(root)
        let result = LyricsResult(synced: synced, plain: plain, source: "YouTube Music")
        return result.isEmpty ? nil : result
    }

    // MARK: Player

    func player(videoId: String, client: YTClient) async throws -> J {
        let visitor = await ensureVisitorData()
        var body: [String: Any] = [
            "videoId": videoId,
            "contentCheckOk": true,
            "racyCheckOk": true,
        ]
        if !client.useMusicPlayerEndpoint { body["videoCheckOk"] = true }
        return try await post("player", client: client, body: body, visitorData: visitor)
    }
}
