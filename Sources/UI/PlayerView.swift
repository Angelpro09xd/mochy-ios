// Mochy iOS — unofficial iOS port of Mochy Music (github.com/realidkroo/mochy-music), GPL-3.0.

import AVKit
import SwiftUI

// MARK: Mini player

struct MiniPlayerView: View {
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        if let song = player.current {
            VStack(spacing: 0) {
                GeometryReader { proxy in
                    let progress = player.duration > 0 ? player.currentTime / player.duration : 0
                    Rectangle()
                        .fill(Theme.accent)
                        .frame(width: proxy.size.width * min(1, max(0, progress)), height: 2)
                }
                .frame(height: 2)
                HStack(spacing: 12) {
                    ArtworkImage(url: song.thumbnail, size: 120, cornerRadius: 8)
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        Text(player.errorMessage != nil ? "Error de reproducción" : song.artistNames)
                            .font(.system(size: 12))
                            .foregroundStyle(player.errorMessage != nil ? .red : Theme.secondaryText)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button { library.toggleLike(song) } label: {
                        Image(systemName: library.isLiked(song) ? "heart.fill" : "heart")
                            .foregroundStyle(library.isLiked(song) ? Theme.accent : .white)
                    }
                    .font(.system(size: 18))
                    Group {
                        if player.isBuffering && !player.isPlaying {
                            ProgressView().tint(.white)
                        } else {
                            Button { player.togglePlayPause() } label: {
                                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            }
                        }
                    }
                    .font(.system(size: 22))
                    .frame(width: 34)
                    Button { player.next() } label: { Image(systemName: "forward.fill") }
                        .font(.system(size: 18))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
            .contentShape(Rectangle())
            .onTapGesture { player.isPlayerPresented = true }
            .gesture(DragGesture(minimumDistance: 20).onEnded { value in
                if value.translation.height < -30 {
                    player.isPlayerPresented = true
                } else if value.translation.width < -60 {
                    player.next()
                } else if value.translation.width > 60 {
                    player.previous()
                }
            })
        }
    }
}

// MARK: Full player

enum PlayerPanel: String {
    case artwork, lyrics, queue
}

struct PlayerView: View {
    @EnvironmentObject private var player: PlayerService
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var router: Router
    @Environment(\.dismiss) private var dismiss

    @State private var panel: PlayerPanel = .artwork
    @State private var tint: Color = Theme.background
    @State private var scrubValue: Double = 0
    @State private var isScrubbing = false
    @State private var dragOffset: CGFloat = 0

    var body: some View {
        ZStack {
            background
            if let song = player.current {
                VStack(spacing: 0) {
                    topBar(song)
                    Group {
                        switch panel {
                        case .artwork: artwork(song)
                        case .lyrics: LyricsView(song: song)
                        case .queue: QueueView()
                        }
                    }
                    .frame(maxHeight: .infinity)
                    controls(song)
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 8)
            } else {
                Color.clear.onAppear { dismiss() }
            }
        }
        .offset(y: dragOffset)
        .gesture(
            DragGesture()
                .onChanged { value in
                    if panel == .artwork, value.translation.height > 0 { dragOffset = value.translation.height }
                }
                .onEnded { value in
                    if panel == .artwork, value.translation.height > 140 { dismiss() }
                    withAnimation(.spring()) { dragOffset = 0 }
                }
        )
        .task(id: player.current?.id) {
            let color = await ArtworkColor.load(player.current?.thumbnail)
            withAnimation(.easeInOut(duration: 0.6)) { tint = color ?? Theme.background }
        }
        .preferredColorScheme(.dark)
    }

    private var background: some View {
        ZStack {
            Theme.background
            LinearGradient(colors: [tint.opacity(0.95), tint.opacity(0.55), Theme.background], startPoint: .top, endPoint: .bottom)
            if let thumbnail = player.current?.thumbnail {
                ArtworkImage(url: thumbnail, size: 120, cornerRadius: 0)
                    .blur(radius: 80)
                    .opacity(0.35)
                    .scaleEffect(1.4)
            }
        }
        .ignoresSafeArea()
    }

    private func topBar(_ song: Song) -> some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").font(.system(size: 20, weight: .semibold))
                    .frame(width: 44, height: 44)
            }
            Spacer()
            VStack(spacing: 2) {
                Text("REPRODUCIENDO").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.secondaryText)
                if let description = player.streamDescription {
                    Text(description).font(.system(size: 10)).foregroundStyle(Theme.secondaryText).lineLimit(1)
                }
            }
            Spacer()
            Menu {
                SongMenuItems(song: song)
                Divider()
                Menu {
                    ForEach([15, 30, 45, 60, 90], id: \.self) { minutes in
                        Button("\(minutes) minutos") { player.setSleepTimer(minutes: minutes) }
                    }
                    if player.sleepTimerEnd != nil {
                        Button("Desactivar", role: .destructive) { player.setSleepTimer(minutes: nil) }
                    }
                } label: {
                    Label(sleepLabel, systemImage: "moon.zzz")
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 20, weight: .semibold))
                    .frame(width: 44, height: 44)
            }
        }
        .foregroundStyle(.white)
    }

    private var sleepLabel: String {
        guard let end = player.sleepTimerEnd else { return "Temporizador" }
        let minutes = max(1, Int(end.timeIntervalSinceNow / 60))
        return "Temporizador (\(minutes) min)"
    }

    private func artwork(_ song: Song) -> some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ArtworkImage(url: song.thumbnail, size: 1000, cornerRadius: 18)
                .frame(width: side, height: side)
                .scaleEffect(player.isPlaying ? 1 : 0.88)
                .shadow(color: .black.opacity(0.5), radius: 30, y: 16)
                .animation(.spring(response: 0.45, dampingFraction: 0.7), value: player.isPlaying)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .gesture(DragGesture(minimumDistance: 30).onEnded { value in
                    if value.translation.width < -60 { player.next() }
                    if value.translation.width > 60 { player.previous() }
                })
        }
        .padding(.vertical, 16)
    }

    private func controls(_ song: Song) -> some View {
        VStack(spacing: 18) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(song.title)
                        .font(.system(size: 22, weight: .bold))
                        .lineLimit(1)
                    Button {
                        if let id = song.artists.first(where: { $0.id != nil })?.id { router.open(.artist(id)) }
                    } label: {
                        Text(song.artistNames)
                            .font(.system(size: 16))
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Button { library.toggleLike(song) } label: {
                    Image(systemName: library.isLiked(song) ? "heart.fill" : "heart")
                        .font(.system(size: 24))
                        .foregroundStyle(library.isLiked(song) ? Theme.accent : .white)
                }
            }

            if let error = player.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red.opacity(0.9))
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(spacing: 4) {
                Slider(
                    value: Binding(
                        get: { isScrubbing ? scrubValue : player.currentTime },
                        set: { scrubValue = $0 }
                    ),
                    in: 0 ... max(player.duration, 1),
                    onEditingChanged: { editing in
                    if editing {
                        scrubValue = player.currentTime
                        isScrubbing = true
                        player.beginScrubbing()
                    } else {
                        player.endScrubbing(at: scrubValue)
                        isScrubbing = false
                    }
                })
                .tint(.white)
                HStack {
                    Text(formatClock(isScrubbing ? scrubValue : player.currentTime))
                    Spacer()
                    Text("-" + formatClock(max(0, player.duration - (isScrubbing ? scrubValue : player.currentTime))))
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.secondaryText)
            }

            HStack {
                Button { player.toggleShuffle() } label: {
                    Image(systemName: "shuffle").foregroundStyle(player.shuffle ? Theme.accent : .white.opacity(0.8))
                }
                .font(.system(size: 20))
                Spacer()
                Button { player.previous() } label: { Image(systemName: "backward.fill") }
                    .font(.system(size: 30))
                Spacer()
                Button { player.togglePlayPause() } label: {
                    ZStack {
                        Circle().fill(.white).frame(width: 74, height: 74)
                        if player.isBuffering && !player.isPlaying {
                            ProgressView().tint(.black)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 30))
                                .foregroundStyle(.black)
                        }
                    }
                }
                Spacer()
                Button { player.next() } label: { Image(systemName: "forward.fill") }
                    .font(.system(size: 30))
                Spacer()
                Button { player.cycleRepeat() } label: {
                    Image(systemName: player.repeatMode.symbol)
                        .foregroundStyle(player.repeatMode == .off ? .white.opacity(0.8) : Theme.accent)
                }
                .font(.system(size: 20))
            }
            .buttonStyle(.plain)

            HStack {
                panelButton(.lyrics, icon: "quote.bubble")
                Spacer()
                AirPlayButton().frame(width: 30, height: 30)
                Spacer()
                downloadButton(song)
                Spacer()
                panelButton(.queue, icon: "list.bullet")
            }
            .font(.system(size: 20))
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 8)
        }
        .padding(.top, 8)
    }

    private func panelButton(_ target: PlayerPanel, icon: String) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) { panel = panel == target ? .artwork : target }
        } label: {
            Image(systemName: icon)
                .foregroundStyle(panel == target ? Theme.accent : .white.opacity(0.85))
                .frame(width: 40, height: 36)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func downloadButton(_ song: Song) -> some View {
        if library.localFile(for: song.id) != nil {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
        } else if let progress = downloads.active[song.id] {
            ProgressView(value: progress).progressViewStyle(.circular).tint(Theme.accent).frame(width: 24)
        } else {
            Button { downloads.download(song) } label: { Image(systemName: "arrow.down.circle") }
                .buttonStyle(.plain)
        }
    }
}

struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = UIColor.white.withAlphaComponent(0.85)
        view.activeTintColor = UIColor(Theme.accent)
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

// MARK: Lyrics

@MainActor
final class LyricsModel: ObservableObject {
    @Published var result: LyricsResult?
    @Published var loading = false
    private var loadedId: String?

    func load(_ song: Song) async {
        guard loadedId != song.id else { return }
        loadedId = song.id
        result = nil
        loading = true
        let fetched = await LyricsService.shared.lyrics(for: song)
        guard loadedId == song.id else { return }
        result = fetched
        loading = false
    }
}

struct LyricsView: View {
    let song: Song
    @StateObject private var model = LyricsModel()
    @EnvironmentObject private var player: PlayerService

    private func activeIndex(_ lines: [LyricLine]) -> Int? {
        let time = player.currentTime + 0.3
        return lines.lastIndex { $0.time <= time }
    }

    var body: some View {
        Group {
            if model.loading {
                LoadingView()
            } else if let result = model.result, !result.synced.isEmpty {
                synced(result)
            } else if let plain = model.result?.plain {
                ScrollView {
                    Text(plain)
                        .font(.system(size: 20, weight: .semibold))
                        .lineSpacing(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 20)
                    sourceLabel
                }
            } else {
                EmptyStateView(icon: "quote.bubble", title: "Sin letra", message: "No encontramos la letra de esta canción.")
            }
        }
        .task(id: song.id) { await model.load(song) }
    }

    private var sourceLabel: some View {
        Text("Letra: \(model.result?.source ?? "")")
            .font(.caption2)
            .foregroundStyle(Theme.secondaryText)
            .padding(.bottom, 20)
    }

    private func synced(_ result: LyricsResult) -> some View {
        let lines = result.synced
        let active = activeIndex(lines)
        return ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    Color.clear.frame(height: 60)
                    ForEach(Array(lines.enumerated()), id: \.offset) { offset, line in
                        Text(line.text.isEmpty ? "♪" : line.text)
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(offset == active ? .white : .white.opacity(0.35))
                            .scaleEffect(offset == active ? 1.0 : 0.96, anchor: .leading)
                            .animation(.easeOut(duration: 0.25), value: active)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(offset)
                            .onTapGesture { player.seek(to: line.time) }
                    }
                    sourceLabel
                    Color.clear.frame(height: 200)
                }
            }
            .onChange(of: active) { newValue in
                guard let newValue else { return }
                withAnimation(.easeInOut(duration: 0.4)) { proxy.scrollTo(newValue, anchor: .center) }
            }
            .onAppear {
                if let active { proxy.scrollTo(active, anchor: .center) }
            }
        }
    }
}

// MARK: Queue

struct QueueView: View {
    @EnvironmentObject private var player: PlayerService

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("A continuación").font(.headline)
                Text("mantén pulsado para mover").font(.caption2).foregroundStyle(Theme.secondaryText)
                Spacer()
                if player.isLoadingRadio { ProgressView().tint(.white) }
                if !player.upNext.isEmpty {
                    Button("Limpiar") { player.clearUpNext() }
                        .font(.subheadline)
                        .foregroundStyle(Theme.accent)
                }
            }
            .padding(.top, 12)
            if player.upNext.isEmpty {
                EmptyStateView(icon: "list.bullet", title: "La cola está vacía", message: "Activa la reproducción automática en Ajustes para seguir con canciones similares.")
                Spacer()
            } else {
                List {
                    ForEach(Array(player.upNext.enumerated()), id: \.offset) { offset, song in
                        Button {
                            player.jump(to: player.index + 1 + offset)
                        } label: {
                            HStack(spacing: 12) {
                                ArtworkImage(url: song.thumbnail, size: 120, cornerRadius: 6)
                                    .frame(width: 44, height: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(song.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                                    Text(song.artistNames).font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    }
                    .onDelete { player.removeFromQueue(at: $0) }
                    .onMove { player.moveInQueue(from: $0, to: $1) }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }
}
