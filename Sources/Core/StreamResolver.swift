// Mochy iOS — unofficial iOS port of Mochy Music (github.com/realidkroo/mochy-music), GPL-3.0.
//
// Picks a playable audio URL for a video. AVPlayer can't decode WebM/Opus, so we look for
// AAC in MP4 (itag 140/141), then an HLS manifest, then progressive MP4 (itag 18).
// Only tokenless, cipher-free clients are used: JavaScript player deciphering and PO tokens
// (what the Android app does through InnerTubeX) are not ported.

import Foundation

struct StreamInfo {
    var url: URL
    var userAgent: String
    var mimeType: String
    var bitrate: Int
    var contentLength: Int64?
    var durationSeconds: Double?
    var clientName: String
    var isHLS: Bool
    var expiresAt: Date

    /// Direct files can be downloaded for offline use; HLS can't with a plain download.
    var isDownloadable: Bool { !isHLS }

    var fileExtension: String { mimeType.contains("audio/mp4") ? "m4a" : "mp4" }
}

enum AudioQuality: String, CaseIterable, Identifiable {
    case high, low
    var id: String { rawValue }
    var title: String { self == .high ? "Alta" : "Ahorro de datos" }
}

actor StreamResolver {
    static let shared = StreamResolver()

    private var cache: [String: StreamInfo] = [:]
    /// Clients that just failed at the CDN for a given video, so a retry skips them.
    private var failedClients: [String: Set<String>] = [:]
    private(set) var lastErrors: [String] = []

    func invalidate(_ videoId: String, failedClient: String?) {
        if let failedClient {
            failedClients[videoId, default: []].insert(failedClient)
        }
        cache[videoId] = nil
    }

    func resolve(_ videoId: String, quality: AudioQuality = .high) async throws -> StreamInfo {
        if let cached = cache[videoId], cached.expiresAt.timeIntervalSinceNow > 120 {
            return cached
        }
        var errors: [String] = []
        let skipped = failedClients[videoId] ?? []
        for client in YTClient.playbackClients where !skipped.contains(client.friendlyName) {
            do {
                let root = try await InnerTube.shared.player(videoId: videoId, client: client)
                let status = root["playabilityStatus"].s("status") ?? "UNKNOWN"
                guard status == "OK" else {
                    let reason = root["playabilityStatus"].s("reason") ?? status
                    errors.append("\(client.friendlyName): \(reason)")
                    continue
                }
                if let stream = Self.pickStream(root, client: client, quality: quality) {
                    cache[videoId] = stream
                    return stream
                }
                errors.append("\(client.friendlyName): sin formatos compatibles")
            } catch {
                errors.append("\(client.friendlyName): \(error.localizedDescription)")
            }
        }
        lastErrors = errors
        // Next time start clean: the problem may have been transient.
        failedClients[videoId] = nil
        throw InnerTubeError.unplayable("No se pudo obtener el audio.\n" + errors.joined(separator: "\n"))
    }

    static func pickStream(_ root: J, client: YTClient, quality: AudioQuality) -> StreamInfo? {
        let streaming = root["streamingData"]
        let duration = root["videoDetails"].s("lengthSeconds").flatMap(Double.init)
        let expiresIn = streaming.s("expiresInSeconds").flatMap(Double.init) ?? 6 * 3600
        let expiresAt = Date().addingTimeInterval(expiresIn)

        // 1. Direct AAC audio.
        let audio = streaming["adaptiveFormats"].arrayOrEmpty.filter { format in
            guard let mime = format.s("mimeType"), mime.hasPrefix("audio/mp4") else { return false }
            return format.s("url") != nil
        }
        let sorted = audio.sorted { ($0["bitrate"].int ?? 0) > ($1["bitrate"].int ?? 0) }
        if let chosen = quality == .high ? sorted.first : sorted.last,
           let urlText = chosen.s("url"), let url = URL(string: withPlaybackNonce(urlText)) {
            return StreamInfo(
                url: url,
                userAgent: client.userAgent,
                mimeType: chosen.s("mimeType") ?? "audio/mp4",
                bitrate: chosen["bitrate"].int ?? 0,
                contentLength: chosen["contentLength"].int64,
                durationSeconds: duration,
                clientName: client.friendlyName,
                isHLS: false,
                expiresAt: expiresAt
            )
        }

        // 2. HLS manifest (AVPlayer native).
        if let hls = streaming.s("hlsManifestUrl"), let url = URL(string: hls) {
            return StreamInfo(
                url: url, userAgent: client.userAgent, mimeType: "application/x-mpegURL", bitrate: 0,
                contentLength: nil, durationSeconds: duration, clientName: client.friendlyName,
                isHLS: true, expiresAt: expiresAt
            )
        }

        // 3. Progressive MP4 (video + AAC). AVPlayer plays just the audio when there is no layer.
        let progressive = streaming["formats"].arrayOrEmpty.filter { format in
            (format.s("mimeType")?.hasPrefix("video/mp4") ?? false) && format.s("url") != nil
        }
        if let chosen = progressive.min(by: { ($0["bitrate"].int ?? 0) < ($1["bitrate"].int ?? 0) }),
           let urlText = chosen.s("url"), let url = URL(string: withPlaybackNonce(urlText)) {
            return StreamInfo(
                url: url, userAgent: client.userAgent, mimeType: chosen.s("mimeType") ?? "video/mp4",
                bitrate: chosen["bitrate"].int ?? 0, contentLength: chosen["contentLength"].int64,
                durationSeconds: duration, clientName: client.friendlyName, isHLS: false, expiresAt: expiresAt
            )
        }
        return nil
    }

    private static let nonceAlphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")

    /// Same as InnerTubeX appendClientPlaybackNonce: a random 16-char `cpn` on googlevideo URLs.
    static func withPlaybackNonce(_ url: String) -> String {
        guard url.contains("googlevideo.com/videoplayback"), !url.contains("cpn=") else { return url }
        let nonce = String((0 ..< 16).map { _ in nonceAlphabet.randomElement()! })
        return url + (url.contains("?") ? "&" : "?") + "cpn=" + nonce
    }
}
