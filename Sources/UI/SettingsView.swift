// Mochy iOS — unofficial iOS port of Mochy Music (github.com/realidkroo/mochy-music), GPL-3.0.

import SwiftUI

struct SettingsView: View {
    @AppStorage("streamQuality") private var streamQuality = AudioQuality.high.rawValue
    @AppStorage("downloadQuality") private var downloadQuality = AudioQuality.high.rawValue
    @AppStorage("autoplay") private var autoplay = true
    @AppStorage("contentRegion") private var region = ""
    @AppStorage("contentLanguage") private var language = ""
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var router: Router
    @State private var confirmHistory = false
    @State private var confirmDownloads = false
    @State private var cacheCleared = false

    private let regions = ["", "ES", "MX", "AR", "CO", "CL", "PE", "VE", "US", "GB", "BR", "FR", "DE", "IT", "JP", "KR", "IN"]
    private let languages = ["", "es", "en", "pt", "fr", "de", "it", "ja", "ko"]

    var body: some View {
        Form {
            Section("Reproducción") {
                Picker("Calidad de streaming", selection: $streamQuality) {
                    ForEach(AudioQuality.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Picker("Calidad de descarga", selection: $downloadQuality) {
                    ForEach(AudioQuality.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Toggle("Reproducción automática (radio)", isOn: $autoplay)
            }

            Section {
                Picker("Región", selection: $region) {
                    ForEach(regions, id: \.self) { Text($0.isEmpty ? "Automática" : $0).tag($0) }
                }
                Picker("Idioma", selection: $language) {
                    ForEach(languages, id: \.self) { Text($0.isEmpty ? "Automático" : $0).tag($0) }
                }
            } header: {
                Text("Contenido")
            } footer: {
                Text("Cambia las recomendaciones y listas de Inicio y Explorar.")
            }
            .onChange(of: region) { value in Task { await InnerTube.shared.setLocale(hl: nil, gl: value.isEmpty ? Locale.current.regionCode : value) } }
            .onChange(of: language) { value in Task { await InnerTube.shared.setLocale(hl: value.isEmpty ? Locale.current.languageCode : value, gl: nil) } }

            Section("Almacenamiento") {
                LabeledContent("Descargas", value: "\(library.downloads.count) • \(ByteCountFormatter.string(fromByteCount: library.downloadsSize, countStyle: .file))")
                Button("Borrar todas las descargas", role: .destructive) { confirmDownloads = true }
                Button("Borrar historial", role: .destructive) { confirmHistory = true }
                Button(cacheCleared ? "Caché borrada ✓" : "Borrar caché de imágenes") {
                    URLCache.shared.removeAllCachedResponses()
                    cacheCleared = true
                }
                Button("Reiniciar sesión de YouTube") {
                    Task {
                        await InnerTube.shared.resetVisitorData()
                        _ = await InnerTube.shared.ensureVisitorData()
                    }
                }
            }

            Section("Acerca de") {
                NavigationLink(value: Route.about) {
                    Label("Mochy para iOS", systemImage: "info.circle")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Ajustes")
        .confirmationDialog("¿Borrar historial?", isPresented: $confirmHistory) {
            Button("Borrar", role: .destructive) { library.clearHistory() }
        }
        .confirmationDialog("¿Borrar todas las descargas?", isPresented: $confirmDownloads) {
            Button("Borrar", role: .destructive) { library.deleteAllDownloads() }
        }
    }
}

struct AboutView: View {
    private struct Credit: Identifiable {
        let id = UUID()
        let name: String
        let detail: String
        let url: String
    }

    private let credits: [Credit] = [
        Credit(name: "Mochy Music — realidkroo", detail: "La app original de Android de la que nace este port: diseño, funciones e idea.", url: "https://github.com/realidkroo/mochy-music"),
        Credit(name: "InnertubeX — MetrolistGroup / nyxiereal", detail: "Cliente de YouTube Music; el parser y los clientes de este port están traducidos de aquí.", url: "https://github.com/MetrolistGroup/innertubex"),
        Credit(name: "ViviMusic — vivizzz007", detail: "Base de la que se bifurcó Mochy.", url: "https://github.com/vivizzz007/vivi-music"),
        Credit(name: "Metrolist — Mostafa Alagamy", detail: "Framework base de Mochy.", url: "https://github.com/mostafaalagamy/Metrolist"),
        Credit(name: "RiMusic / InnerTube — fast4x", detail: "Wrapper original de InnerTube.", url: "https://github.com/fast4x/RiMusic"),
        Credit(name: "LRCLIB — tranxuanthang", detail: "Letras sincronizadas.", url: "https://lrclib.net"),
    ]

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "music.note.house.fill")
                        .font(.system(size: 54))
                        .foregroundStyle(Theme.accent)
                    Text("Mochy para iOS").font(.title2.bold())
                    Text("Port no oficial • versión \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                    Text("Basado en Mochy Music de realidkroo (github.com/realidkroo/mochy-music). Esta versión para iPhone y iPad es un port independiente: no es la app oficial y su autor no da soporte de ella.")
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
            .listRowBackground(Color.clear)

            Section("Créditos") {
                ForEach(credits) { credit in
                    Link(destination: URL(string: credit.url)!) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(credit.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            Text(credit.detail).font(.caption).foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
            }

            Section("Licencia") {
                Text("Software libre bajo GPL-3.0, igual que Mochy. Gratis para siempre: sin anuncios, sin suscripciones y sin recoger tus datos. Tu biblioteca se guarda solo en este dispositivo.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }

            Section("Aviso") {
                Text("No está afiliado, respaldado ni patrocinado por YouTube, Google, Apple ni ningún otro servicio. Apoya a los artistas que escuchas.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Acerca de")
        .navigationBarTitleDisplayMode(.inline)
    }
}
