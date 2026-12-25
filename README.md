<p align="center">
  <img src="icons/hicolor/256x256/apps/harbour-sailbeat.png" width="128" alt="SailBeat icon" />
</p>

<h1 align="center">SailBeat</h1>

<p align="center">
  <b>An unofficial, native YouTube Music client for Sailfish OS</b><br>
  Pure Sailfish Silica QML + zero-dependency Python 3 backend (<code>noarch</code> RPM for <code>armv7hl</code>, <code>aarch64</code>, and <code>i486</code>).
</p>

> **Note:** SailBeat is an independent, unofficial client and is not affiliated with or endorsed by YouTube or Google.

---

## Features

### Browse & Discover
* **Home & Explore Feeds:** Horizontal shelves straight from YouTube Music plus a **Recently Played** strip
* **Search:** Live auto-suggestions with category filtering (**All, Songs, Albums, Artists, Playlists**) — swipe left from Home or pull down to search
* **Detail Pages:** Full Album, Playlist, and Artist views with artwork headers, **Play All**, **Shuffle**, track lists, and artist discography carousels

### Playback & Queue
* **Direct Audio Streaming:** Pure Python stdlib InnerTube resolver + local loopback HTTP Range proxy for smooth seeking and uninterrupted full-track AAC (`128 kbps` / `48 kbps` Data Saver) playback—no external JS runtime or `yt-dlp` required
* **Auto-Radio & Queue:** Tapping any track automatically builds a YouTube Music **Up Next / Radio** queue; supports **Play Next**, **Add to Queue**, **Start Radio**, **Shuffle**, and **Repeat (Off / All / One)**
* **Lyrics:** Built-in track lyrics viewer right inside **Now Playing**
* **Persistent State:** Queue, play history, favorites, and settings are stored locally in SQLite inside Sailjail's persistent app directory

### Offline & Sailfish OS Integration
* **Offline Favorites:** Favoriting a track saves it to your Library and optionally downloads the `.aac` audio locally for instant offline playback (plus an LRU stream cache with configurable cleanup)
* **Adaptive Tablet & Phone UI:** Responsive side-by-side landscape layout and portrait layout with a persistent bottom **Mini-Player**
* **Live Cover:** Displays album art, track title/artist, and **Play/Pause** + **Next** cover actions
* **Lockscreen & Bluetooth Controls:** Native **MPRIS (`Amber.Mpris`)** integration for Sailfish lockscreen controls, headset buttons, and Bluetooth AVRCP

---

## Installation

Download the latest universal `noarch` RPM from [**GitHub Releases**](https://github.com/GLaDOS0808/sailbeat/releases):

```bash
devel-su zypper in harbour-sailbeat-1.1.2-1.noarch.rpm
```

Or via `pkcon`:

```bash
pkcon install-local harbour-sailbeat-1.1.2-1.noarch.rpm
```

### Requirements
* **Sailfish OS 4.x / 5.x** (`armv7hl`, `aarch64`, or `i486`)
* Standard Jolla repo dependencies (pulled automatically by `zypper`/`pkcon`):
  * `sailfishsilica-qt5`
  * `libsailfishapp-launcher`
  * `pyotherside-qml-plugin-python3-qt5`
  * `qt5-qtdeclarative-import-multimedia`
  * `amber-qml-plugin-mpris`
  * `python3-sqlite`

---

## How It Works

```text
┌────────────────────────────────────┐        ┌──────────────────────────────────────┐
│  Silica QML UI (sailfish-qml)      │        │  Python 3 Backend (pyotherside)      │
│  • Main / Search / Detail / Lyrics │◄──────►│  • innertube.py (YouTube Music API)  │
│  • QtMultimedia Audio + MPRIS      │        │  • storage.py   (SQLite + offline)   │
│  • Live Cover + MiniPlayer         │◄──────►│  • stream_proxy.py (127.0.0.1 HTTP)  │
└────────────────────────────────────┘  HTTP  └──────────────────────────────────────┘
```

* **`python/innertube.py`** talks directly to `music.youtube.com` (`WEB_REMIX`) for browsing, search, radio, and lyrics, and resolves full-track `audio/mp4` streams via InnerTube (`VISIONOS` with session cookies + fallbacks).
* **`python/stream_proxy.py`** runs a lightweight loopback `ThreadingHTTPServer` (`127.0.0.1:<port>/stream/<videoId>`) that serves cached/offline `.m4a` files instantaneously and fetches live remote streams in bounded 512 KB byte-range chunks with full `HTTP 206` seeking for GStreamer.
* **`python/storage.py`** persists favorites, offline audio, play history, saved queues, and settings inside Sailjail's `~/.local/share/io.github.glados0808/harbour-sailbeat/`.

---

## Building the RPM

On a Sailfish OS device (or Sailfish SDK) with `rpm-build` installed:

```bash
mkdir -p ~/rpmbuild/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cp -r qml python icons harbour-sailbeat.desktop ~/rpmbuild/SOURCES/
cp rpm/harbour-sailbeat.spec ~/rpmbuild/SPECS/
rpmbuild -bb ~/rpmbuild/SPECS/harbour-sailbeat.spec
```

The built package will be in `~/rpmbuild/RPMS/noarch/harbour-sailbeat-*.noarch.rpm`.

---

## Roadmap

* [ ] Optional YouTube Music account sign-in (device-code OAuth for personal playlists, liked songs, and library sync)
* [ ] Local custom playlists
* [ ] Time-synced lyrics highlighting
* [ ] Audio equalizer presets

## License

Licensed under the **GNU General Public License v3.0** — see [`LICENSE`](LICENSE).
