# Mochy para iOS (port no oficial)

> Port para iPhone/iPad de **[Mochy Music](https://github.com/realidkroo/mochy-music)**, de realidkroo.
> No es la app oficial: Mochy es una app de Android y este es un port independiente, escrito desde cero en SwiftUI.

Reproductor de música de YouTube Music, sin cuenta, sin anuncios y sin recoger datos. Gratis y libre (GPL-3.0), como el original.

## Qué incluye

- **Inicio** con las recomendaciones de YouTube Music (moods, quick picks, carruseles), con scroll infinito
- **Explorar**: novedades, listas, moods y géneros
- **Búsqueda** con sugerencias, historial y filtros (canciones, videos, álbumes, artistas, playlists)
- Páginas de **álbum, artista y playlist** (guardar, descargar, reproducir o en aleatorio)
- **Reproductor** a pantalla completa con color dinámico según la portada, aleatorio, repetir y gestos
- Audio en **segundo plano**, controles en pantalla bloqueada y Centro de Control, **AirPlay**
- **Letras sincronizadas** (LRCLIB, y YouTube Music como respaldo). Toca una línea para saltar a ese momento
- **Cola** editable y **radio automática** con canciones parecidas
- **Biblioteca local**: Me gusta, playlists propias, historial, más escuchadas, álbumes y artistas guardados
- **Descargas** para escuchar sin conexión
- Temporizador para dormir; región e idioma del contenido

## Qué NO incluye (todavía) respecto a la app de Android

Iniciar sesión en YouTube Music y sincronizar, importar desde Spotify o Apple Music, ecualizador o Audio Lab,
Discord, Last.fm, Shazam, módulos BYOS (Navidrome, JioSaavn…), estilos de reproductor (iPod, etc.), Recap,
Android Auto o TV y los widgets.

## Cómo se obtiene el audio

La app de Android usa InnertubeX, que descifra el reproductor JavaScript de YouTube y genera tokens PO.
Este port solo usa clientes de YouTube **que no necesitan nada de eso** (visionOS, Android Kids,
iOS con HLS, iOS Producer) y busca AAC/MP4, que AVPlayer reproduce de forma nativa. Si YouTube cambia algo,
es lo primero que puede romperse. En el reproductor, la línea pequeña bajo "REPRODUCIENDO" indica el cliente
y el formato que se usó.

## Compilar el IPA

**Con GitHub Actions (sin Mac):** sube esta carpeta a un repositorio de GitHub. El workflow
`.github/workflows/build-ipa.yml` compila en un runner macOS y deja `Mochy-iOS-unsigned.ipa` en
*Actions → (ejecución) → Artifacts*. Si subes una etiqueta `v1.0.0`, lo adjunta también a una Release.

**Con Codemagic:** conecta el repositorio en codemagic.io; `codemagic.yaml` compila el IPA sin firmar y lo deja como artefacto.

**En un Mac:** `./build_ipa.sh` (necesita Xcode 15 o posterior y Homebrew).

El IPA va **sin firmar**. Instálalo con AltStore, SideStore, Sideloadly o TrollStore, que lo firman con tu Apple ID.
Necesita iOS o iPadOS 16 o posterior.

## Créditos

- **Mochy Music** de [realidkroo](https://github.com/realidkroo/mochy-music): la app original, su diseño y sus funciones. Este proyecto parte de ella.
- **InnertubeX** de [MetrolistGroup / nyxiereal](https://github.com/MetrolistGroup/innertubex): el parser de YouTube Music está traducido a Swift desde aquí.
- **ViviMusic** de [vivizzz007](https://github.com/vivizzz007/vivi-music) y **Metrolist** de [Mostafa Alagamy](https://github.com/mostafaalagamy/Metrolist): la base de Mochy.
- **RiMusic / InnerTube** de [fast4x](https://github.com/fast4x/RiMusic).
- **LRCLIB** de [tranxuanthang](https://lrclib.net): las letras.

<!-- mochy-credit:start · f208ad37 -->
## Forking Mochy

Forks are welcome, that's what open source is for! Just two asks:

- **Keep the credit.** If you rename it, please keep credits of this app, the other project that helped mochy possible.
- **Keep it free.** Mochy is not monetized and never will be. Please don't put features behind a paywall. A donation page is fine.

<!-- mochy-credit:end -->

## Aviso

No está afiliado, respaldado ni patrocinado por YouTube, Google, Apple ni ningún otro servicio.
Todos los nombres y marcas pertenecen a sus dueños. Apoya a los artistas que escuchas.
