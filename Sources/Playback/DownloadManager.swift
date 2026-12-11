// Mochy iOS — unofficial iOS port of Mochy Music (github.com/realidkroo/mochy-music), GPL-3.0.
// Offline downloads of direct audio files into the app's private storage.

import Foundation

@MainActor
final class DownloadManager: ObservableObject {
    static let shared = DownloadManager()

    /// videoId -> progress 0...1
    @Published var active: [String: Double] = [:]
    @Published var lastError: String?

    private var tasks: [String: Task<Void, Never>] = [:]

    func isDownloading(_ songId: String) -> Bool { active[songId] != nil }

    func download(_ song: Song) {
        guard LibraryStore.shared.localFile(for: song.id) == nil, tasks[song.id] == nil else { return }
        active[song.id] = 0
        tasks[song.id] = Task { [weak self] in
            await self?.run(song)
        }
    }

    func download(_ songs: [Song]) {
        for song in songs { download(song) }
    }

    func cancel(_ songId: String) {
        tasks[songId]?.cancel()
        tasks[songId] = nil
        active[songId] = nil
    }

    private func run(_ song: Song) async {
        defer {
            tasks[song.id] = nil
            active[song.id] = nil
        }
        do {
            let quality = AudioQuality(rawValue: UserDefaults.standard.string(forKey: "downloadQuality") ?? "high") ?? .high
            var stream = try await StreamResolver.shared.resolve(song.id, quality: quality)
            if stream.isHLS {
                // Try again without the HLS client: plain files only.
                await StreamResolver.shared.invalidate(song.id, failedClient: stream.clientName)
                stream = try await StreamResolver.shared.resolve(song.id, quality: quality)
                guard !stream.isHLS else { throw InnerTubeError.unplayable("Esta canción solo está disponible en streaming (HLS).") }
            }
            let destination = LibraryStore.downloadsDirectory.appendingPathComponent("\(song.id).\(stream.fileExtension)")
            let bytes = try await fetchInChunks(stream: stream, songId: song.id, destination: destination)
            LibraryStore.shared.downloads[song.id] = DownloadedSong(song: song, fileName: destination.lastPathComponent, bytes: bytes)
        } catch is CancellationError {
            return
        } catch {
            lastError = "\(song.title): \(error.localizedDescription)"
        }
    }

    /// googlevideo throttles single long requests, so download in 1 MiB ranges.
    private func fetchInChunks(stream: StreamInfo, songId: String, destination: URL) async throws -> Int64 {
        let chunk: Int64 = 1 << 20
        let temp = destination.appendingPathExtension("part")
        FileManager.default.createFile(atPath: temp.path, contents: nil)
        let handle = try FileHandle(forWritingTo: temp)
        defer { try? handle.close() }
        var offset: Int64 = 0
        var total = stream.contentLength
        while total == nil || offset < total! {
            try Task.checkCancellation()
            var request = URLRequest(url: stream.url)
            request.setValue(stream.userAgent, forHTTPHeaderField: "User-Agent")
            let end = total.map { min(offset + chunk, $0) - 1 } ?? (offset + chunk - 1)
            request.setValue("bytes=\(offset)-\(end)", forHTTPHeaderField: "Range")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
                throw InnerTubeError.http((response as? HTTPURLResponse)?.statusCode ?? 0, "descarga")
            }
            if total == nil {
                if let range = http.value(forHTTPHeaderField: "Content-Range"), let slash = range.lastIndex(of: "/") {
                    total = Int64(range[range.index(after: slash)...])
                }
                if total == nil, http.statusCode == 200 { total = Int64(data.count) }
            }
            try handle.write(contentsOf: data)
            offset += Int64(data.count)
            if data.isEmpty { break }
            if let total, total > 0 { active[songId] = Double(offset) / Double(total) }
        }
        try handle.close()
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temp, to: destination)
        return offset
    }
}
