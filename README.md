<div align="center">

<img src="linux/packaging/heli.png" width="96" alt="" />

# Heli

**Music, internet radio and audiobooks in one player.**

*Heli* is Estonian for "sound".

[![License](https://img.shields.io/badge/license-GPL--3.0-8FE3C0?style=flat-square)](./LICENSE)

</div>

## What is this

Heli is a personal desktop media player for Linux, based on [YesPlayMusic](https://github.com/qier222/YesPlayMusic) by qier222 and built with Flutter. It keeps YesPlayMusic's interface and plugin system, and builds in three sources that can each be turned off in Settings → Plugins:

- **Plex**: music from your Plex Media Server.
- **Internet Radio**: live stations from the [Radio Browser](https://www.radio-browser.info) directory, with favorites, genre cleanup and per-station edits (your own artwork and genres). See [builtin/radio](builtin/radio/README.md).
- **Audiobookshelf**: audiobooks from your own [Audiobookshelf](https://www.audiobookshelf.org) server. A book plays as one item with chapters, remembers its playback speed, and syncs progress both ways. See [builtin/audiobookshelf](builtin/audiobookshelf/README.md).

Local music plays out of the box. The sections below describe the features Heli inherits from YesPlayMusic.

## Features

- **A record-shelf library**: albums stand on a shelf like book spines, sorted by title or release date; songs are grouped by the month they were added, and artists are shown as bubbles.
- **3D Coverflow**: flip through albums, playlists, songs and artists by dragging, scrolling or using the arrow keys, and click to play. Open it at the right end of the Library tab row.
- **Colors from cover art**: the album and Now Playing pages take their background from the cover's dominant color; choose from 6 accent colors (Lilac, Sky, Mint, Sun, Rose, Flame).
- **Now Playing**: lyrics with translations, the play queue, similar songs and song comments, all on one page.
- **Playback**: gapless playback, ReplayGain volume normalization, a 10-band equalizer with presets, and a sleep timer with fade-out.
- **Local music**: scans your music folders — with progress and a cancel option — and reads tags, embedded cover art and `.lrc` lyrics; supports FLAC, MP3, M4A, WAV, AIFF, OGG, OPUS, APE and more.
- **Multiple music sources**: local music and plugins that provide search or a library are separate music sources; click or right-click the avatar in the bottom-left corner to switch. Home, Explore, Search, albums, artists and playlists all come from the current source.
- **System integration**: media controls and Now Playing in the macOS Control Center, lock screen and Dynamic Island mini player, Windows system media controls with taskbar thumbnail buttons and a tray icon, and Linux MPRIS; follows the system proxy.
- **Keyboard control**: common actions have shortcuts, which won't fire while you're typing.

## Installing plugins

**Official plugins**

| Plugin   | For                                                                  |
| -------- | -------------------------------------------------------------------- |
| [Emby](https://github.com/qier222/ypm-plugin-emby) | Emby servers                                                         |
| [Jellyfin](https://github.com/qier222/ypm-plugin-jellyfin) | Jellyfin servers                                                     |
| [Plex](https://github.com/qier222/ypm-plugin-plex) | Plex servers                                                         |
| [Subsonic](https://github.com/qier222/ypm-plugin-subsonic) | Navidrome, Gonic, Airsonic, Ampache and other Subsonic-compatible servers |
| [WebDAV](https://github.com/qier222/ypm-plugin-webdav)   | WebDAV servers: a NAS, Nextcloud, OpenList / AList and more |
| [Last.fm](https://github.com/qier222/ypm-plugin-lastfm) | Scrobbling to Last.fm with your own API key |
| [ListenBrainz](https://github.com/qier222/ypm-plugin-listenbrainz) | Scrobbling to ListenBrainz and compatible servers |
| [Discord](https://github.com/qier222/ypm-plugin-discord) | Show what you're listening to on your Discord profile |

**Third-party plugins**: search GitHub for the [`yesplaymusic-plugin`](https://github.com/topics/yesplaymusic-plugin) topic. Please add this topic to your repository when you publish a plugin.

**How to install**: Settings → Plugins → Install Plugin. Official plugins install with one click; for third-party plugins, paste a GitHub repository, Release or .zip link, or install from a local folder. If the plugin provides a music source, click or right-click the avatar in the bottom-left corner to switch to it.

**Security**: installing a plugin means running someone else's code on your computer, so only install plugins you trust. The restrictions the app places on plugins are described in [SECURITY.md](SECURITY.md); the main ones are:

- each plugin runs in its own QuickJS sandbox, cannot read or write files or start processes directly, and has memory and time limits;
- it can only access the websites declared in `permissions.network`;
- it can only connect to local app channels declared in `permissions.ipc`;
- launching a program on your computer (such as `yt-dlp`) must be declared in the manifest and separately allowed by you in Settings.

## Writing plugins

A plugin is a `plugin.json` plus a JavaScript module; the app shows whatever features the exported functions provide.

Plugins lay out their own Home and Explore pages: the app has several built-in components (special-mode cards, horizontal card shelves, paged song grids, charts, card grids) that plugins can combine freely. 

See the [plugin development guide](docs/plugins.md) for the full API.

## AI assistants (MCP)

The app has a built-in MCP server that lets AI agents such as Claude and Cursor search for songs, play music, and manage the queue and playlists for you. Turn it on in Settings → MCP. By default it only listens on `127.0.0.1:18888`, and you can enable token authentication and read-only mode.

```json
{
  "mcpServers": {
    "heli": { "url": "http://127.0.0.1:18888/mcp" }
  }
}
```

Clients that only support stdio can use the `bin/ypm_mcp_bridge.dart` bridge in this repository; the settings page can copy the configuration for you.

## Building from source

Requires Flutter 3.50.1 or later (Dart 3.14, which uses Build Hooks to compile the bundled QuickJS).

```sh
git clone https://github.com/mrjohnnycake/YesPlayMusic.git heli
cd heli
flutter pub get
flutter run -d linux
flutter test
```

Additional requirements per platform:

- **macOS**: Xcode and CocoaPods. See [Releasing](docs/releasing.md#build-packages-locally) to build a package for a specific architecture.
- **Windows**: Visual Studio 2022 with the "Desktop development with C++" workload
- **Linux**: `sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libwebkit2gtk-4.1-dev liblzma-dev libmpv-dev`

On Linux arm64, install Flutter from its Git tag as [CI does](.github/workflows/ci.yml).

## License

[GPL-3.0](LICENSE), like YesPlayMusic, which Heli is based on. Third-party components and their licenses are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md); see [CHANGELOG.md](CHANGELOG.md) for version history (in Chinese).
