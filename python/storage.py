"""SQLite persistence layer for SailBeat (favorites, offline paths, history, queue, settings)."""
import json
import os
import re
import sqlite3
import threading
import time
from pathlib import Path


def _upgrade_thumb(url):
    if not url:
        return ""
    if "googleusercontent.com" in url or "ggpht.com" in url:
        if "=w" in url:
            return re.sub(r"=w\d+-h\d+[^&]*", "=w720-h720-l90-rj", url)
        if re.search(r"=s\d+", url):
            return re.sub(r"=s\d+[^&]*", "=w720-h720-l90-rj", url)
    return url


def _data_dir():
    base = Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share"))
    d = base / "io.github.glados0808" / "harbour-sailbeat"
    d.mkdir(parents=True, exist_ok=True)
    return d


def _cache_dir():
    base = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache"))
    d = base / "io.github.glados0808" / "harbour-sailbeat"
    d.mkdir(parents=True, exist_ok=True)
    return d


class SailBeatStorage:
    def __init__(self, data_dir=None, cache_dir=None):
        self.data_dir = Path(data_dir) if data_dir else _data_dir()
        self.cache_dir = Path(cache_dir) if cache_dir else _cache_dir()
        self.offline_dir = self.data_dir / "offline"
        self.audio_cache_dir = self.cache_dir / "audio"
        self.offline_dir.mkdir(parents=True, exist_ok=True)
        self.audio_cache_dir.mkdir(parents=True, exist_ok=True)

        self.db_path = self.data_dir / "sailbeat.db"
        self._lock = threading.RLock()
        self._conn = sqlite3.connect(str(self.db_path), check_same_thread=False)
        self._conn.row_factory = sqlite3.Row
        self._init_schema()

    def _init_schema(self):
        with self._lock:
            cur = self._conn.cursor()
            cur.executescript(
                """
                CREATE TABLE IF NOT EXISTS favorites (
                    video_id TEXT PRIMARY KEY,
                    title TEXT NOT NULL,
                    artist TEXT NOT NULL,
                    album TEXT DEFAULT '',
                    album_id TEXT DEFAULT '',
                    duration TEXT DEFAULT '',
                    duration_sec INTEGER DEFAULT 0,
                    thumb TEXT DEFAULT '',
                    added_at INTEGER NOT NULL
                );

                CREATE TABLE IF NOT EXISTS history (
                    video_id TEXT PRIMARY KEY,
                    title TEXT NOT NULL,
                    artist TEXT NOT NULL,
                    album TEXT DEFAULT '',
                    album_id TEXT DEFAULT '',
                    duration TEXT DEFAULT '',
                    duration_sec INTEGER DEFAULT 0,
                    thumb TEXT DEFAULT '',
                    played_at INTEGER NOT NULL
                );

                CREATE TABLE IF NOT EXISTS settings (
                    key TEXT PRIMARY KEY,
                    value TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS saved_state (
                    key TEXT PRIMARY KEY,
                    value TEXT NOT NULL
                );
                """
            )
            # Non-destructive schema migration for explicit & artist_id metadata
            for tbl in ("favorites", "history"):
                for col_sql in ("is_explicit INTEGER DEFAULT 0", "artist_id TEXT DEFAULT ''"):
                    try:
                        cur.execute(f"ALTER TABLE {tbl} ADD COLUMN {col_sql}")
                    except sqlite3.OperationalError:
                        pass
            self._conn.commit()

    def _row_to_track(self, row):
        vid = row["video_id"]
        keys = row.keys()
        return {
            "kind": "song",
            "videoId": vid,
            "browseId": "",
            "title": row["title"],
            "artist": row["artist"],
            "artistId": row["artist_id"] if "artist_id" in keys else "",
            "album": row["album"],
            "albumId": row["album_id"],
            "subtitle": " • ".join(p for p in (row["artist"], row["album"]) if p),
            "duration": row["duration"],
            "durationSec": row["duration_sec"],
            "thumb": _upgrade_thumb(row["thumb"]),
            "isExplicit": bool(row["is_explicit"]) if "is_explicit" in keys else False,
            "isOffline": self.is_offline(vid),
        }

    # --- Offline / Cache file paths ---

    def offline_path(self, video_id, ext=".aac"):
        safe = "".join(c for c in video_id if c.isalnum() or c in "-_")
        return self.offline_dir / f"{safe}{ext}"

    def cache_path(self, video_id, ext=".aac"):
        safe = "".join(c for c in video_id if c.isalnum() or c in "-_")
        return self.audio_cache_dir / f"{safe}{ext}"

    def find_local_audio(self, video_id):
        for d in (self.offline_dir, self.audio_cache_dir):
            for ext in (".aac", ".m4a"):
                safe = "".join(c for c in video_id if c.isalnum() or c in "-_")
                p = d / f"{safe}{ext}"
                if p.exists() and p.stat().st_size > 1024:
                    try:
                        os.utime(p, None)
                    except OSError:
                        pass
                    return p
        return None

    def is_offline(self, video_id):
        safe = "".join(c for c in video_id if c.isalnum() or c in "-_")
        for ext in (".aac", ".m4a"):
            p = self.offline_dir / f"{safe}{ext}"
            if p.exists() and p.stat().st_size > 1024:
                return True
        return False

    def enforce_cache_limit(self):
        limit_mb = int(self.get_setting("cache_limit_mb", "250"))
        limit_bytes = max(20, limit_mb) * 1024 * 1024
        files = []
        total = 0
        for p in list(self.audio_cache_dir.glob("*.aac")) + list(self.audio_cache_dir.glob("*.m4a")):
            try:
                st = p.stat()
                files.append((st.st_mtime, st.st_size, p))
                total += st.st_size
            except OSError:
                pass
        files.sort(key=lambda x: x[0])
        while total > limit_bytes and files:
            _, sz, p = files.pop(0)
            try:
                p.unlink()
                total -= sz
            except OSError:
                pass

    def cache_stats(self):
        cache_files = list(self.audio_cache_dir.glob("*.aac")) + list(self.audio_cache_dir.glob("*.m4a"))
        cache_bytes = sum(p.stat().st_size for p in cache_files if p.is_file())
        offline_files = [
            p for p in (list(self.offline_dir.glob("*.aac")) + list(self.offline_dir.glob("*.m4a")))
            if p.is_file() and p.stat().st_size > 1024
        ]
        offline_bytes = sum(p.stat().st_size for p in offline_files)
        return {
            "cacheMB": round(cache_bytes / (1024 * 1024), 1),
            "offlineMB": round(offline_bytes / (1024 * 1024), 1),
            "offlineCount": len(offline_files),
        }

    def clear_cache(self):
        for p in list(self.audio_cache_dir.glob("*.aac")) + list(self.audio_cache_dir.glob("*.m4a")):
            try:
                p.unlink()
            except OSError:
                pass
        return self.cache_stats()

    # --- Favorites ---

    def is_favorite(self, video_id):
        with self._lock:
            row = self._conn.execute("SELECT 1 FROM favorites WHERE video_id = ?", (video_id,)).fetchone()
            return row is not None

    def favorite_ids(self):
        with self._lock:
            return [r[0] for r in self._conn.execute("SELECT video_id FROM favorites").fetchall()]

    def add_favorite(self, track):
        with self._lock:
            self._conn.execute(
                """
                INSERT OR REPLACE INTO favorites
                (video_id, title, artist, artist_id, album, album_id, duration, duration_sec, thumb, is_explicit, added_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    track["videoId"],
                    track.get("title", "Untitled"),
                    track.get("artist", "Unknown Artist"),
                    track.get("artistId", ""),
                    track.get("album", ""),
                    track.get("albumId", ""),
                    track.get("duration", ""),
                    int(track.get("durationSec") or 0),
                    track.get("thumb", ""),
                    1 if track.get("isExplicit") else 0,
                    int(time.time()),
                ),
            )
            self._conn.commit()

    def remove_favorite(self, video_id):
        with self._lock:
            self._conn.execute("DELETE FROM favorites WHERE video_id = ?", (video_id,))
            self._conn.commit()
        for ext in (".aac", ".m4a"):
            p = self.offline_path(video_id, ext=ext)
            if p.exists():
                try:
                    p.unlink()
                except OSError:
                    pass

    def get_favorites(self):
        with self._lock:
            rows = self._conn.execute("SELECT * FROM favorites ORDER BY added_at DESC").fetchall()
            return [self._row_to_track(r) for r in rows]

    # --- History ---

    def record_play(self, track):
        if not track or not track.get("videoId"):
            return
        with self._lock:
            self._conn.execute(
                """
                INSERT OR REPLACE INTO history
                (video_id, title, artist, artist_id, album, album_id, duration, duration_sec, thumb, is_explicit, played_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    track["videoId"],
                    track.get("title", "Untitled"),
                    track.get("artist", "Unknown Artist"),
                    track.get("artistId", ""),
                    track.get("album", ""),
                    track.get("albumId", ""),
                    track.get("duration", ""),
                    int(track.get("durationSec") or 0),
                    track.get("thumb", ""),
                    1 if track.get("isExplicit") else 0,
                    int(time.time()),
                ),
            )
            self._conn.execute(
                "DELETE FROM history WHERE video_id NOT IN (SELECT video_id FROM history ORDER BY played_at DESC LIMIT 60)"
            )
            self._conn.commit()

    def get_history(self, limit=30):
        with self._lock:
            rows = self._conn.execute("SELECT * FROM history ORDER BY played_at DESC LIMIT ?", (limit,)).fetchall()
            return [self._row_to_track(r) for r in rows]

    # --- Settings & Saved Queue ---

    def get_setting(self, key, default=""):
        with self._lock:
            row = self._conn.execute("SELECT value FROM settings WHERE key = ?", (key,)).fetchone()
            return row["value"] if row else default

    def set_setting(self, key, value):
        with self._lock:
            self._conn.execute("INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)", (key, str(value)))
            self._conn.commit()

    def get_all_settings(self):
        return {
            "quality": self.get_setting("quality", "high"),
            "country": self.get_setting("country", "US"),
            "cache_limit_mb": int(self.get_setting("cache_limit_mb", "250")),
            "auto_offline_favorites": self.get_setting("auto_offline_favorites", "1") == "1",
        }

    def save_queue_state(self, queue_list, current_index):
        with self._lock:
            self._conn.execute(
                "INSERT OR REPLACE INTO saved_state (key, value) VALUES ('queue', ?)",
                (json.dumps({"queue": queue_list[:100], "index": int(current_index)}),),
            )
            self._conn.commit()

    def load_queue_state(self):
        with self._lock:
            row = self._conn.execute("SELECT value FROM saved_state WHERE key = 'queue'").fetchone()
            if not row:
                return {"queue": [], "index": -1}
            try:
                data = json.loads(row["value"])
                for item in data.get("queue", []):
                    if isinstance(item, dict) and item.get("thumb"):
                        item["thumb"] = _upgrade_thumb(item["thumb"])
                return data
            except Exception:
                return {"queue": [], "index": -1}
