// Mochy iOS — an unofficial iPhone/iPad port that started life as a fork of Mochy Music
// by realidkroo (https://github.com/realidkroo/mochy-music). GPL-3.0, free forever, no ads.
// Mochy itself is a fork of ViviMusic, built on Metrolist; YouTube Music access follows
// InnertubeX (MetrolistGroup). See NOTICE and the in-app About screen for full credits.

import SwiftUI

@main
struct MochyApp: App {
    @StateObject private var player = PlayerService.shared
    @StateObject private var library = LibraryStore.shared
    @StateObject private var downloads = DownloadManager.shared
    @StateObject private var router = Router.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        URLCache.shared = URLCache(memoryCapacity: 40 * 1024 * 1024, diskCapacity: 300 * 1024 * 1024)
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterialDark)
        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().compactAppearance = appearance
        Task { _ = await InnerTube.shared.ensureVisitorData() }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(player)
                .environmentObject(library)
                .environmentObject(downloads)
                .environmentObject(router)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background { library.saveNow() }
        }
    }
}
