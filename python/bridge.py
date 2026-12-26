"""PyOtherSide bridge module imported by SailBeat QML."""
import sys
from pathlib import Path

# Ensure sibling modules resolve cleanly regardless of CWD
_THIS_DIR = str(Path(__file__).resolve().parent)
if _THIS_DIR not in sys.path:
    sys.path.insert(0, _THIS_DIR)

try:
    import pyotherside
except ImportError:
    pyotherside = None

from innertube import InnerTubeClient
from storage import SailBeatStorage
from stream_proxy import StreamProxyServer

_storage = None
_client = None
_proxy = None


def _emit(event_name, *args):
    if pyotherside is not None:
        pyotherside.send(event_name, *args)


def init_backend():
    global _storage, _client, _proxy
    if _proxy is not None:
        return {
            "port": _proxy.port,
            "settings": _storage.get_all_settings(),
            "favorites": _storage.favorite_ids(),
            "queueState": _storage.load_queue_state(),
            "cacheStats": _storage.cache_stats(),
        }
    _storage = SailBeatStorage()
    country = _storage.get_setting("country", "US")
    _client = InnerTubeClient(gl=country, hl="en")
    _proxy = StreamProxyServer(
        _client,
        _storage,
        on_download_event=lambda vid, state: _emit("offlineStatus", vid, state),
    )
    port = _proxy.start()
    return {
        "port": port,
        "settings": _storage.get_all_settings(),
        "favorites": _storage.favorite_ids(),
        "queueState": _storage.load_queue_state(),
        "cacheStats": _storage.cache_stats(),
    }


def _ensure():
    if _proxy is None:
        init_backend()


def get_home():
    _ensure()
    return _client.get_home()


def get_suggestions(query):
    _ensure()
    return _client.get_suggestions(query)


def search(query, category="all"):
    _ensure()
    results = _client.search(query, category=category)
    for r in results:
        if r.get("videoId"):
            r["isOffline"] = _storage.is_offline(r["videoId"])
    return results


def get_browse_detail(browse_id):
    _ensure()
    detail = _client.get_browse_detail(browse_id)
    for t in detail.get("tracks", []):
        if t.get("videoId"):
            t["isOffline"] = _storage.is_offline(t["videoId"])
    return detail


def find_artist(artist_name):
    _ensure()
    return _client.find_artist(artist_name)


def prepare_playback(track):
    """Record play history, resolve stream URL via loopback proxy, return stream info."""
    _ensure()
    vid = track["videoId"]
    _storage.record_play(track)
    is_local = _storage.find_local_audio(vid) is not None
    duration_sec = int(track.get("durationSec") or 0)
    use_hls = False
    if not is_local:
        quality = _storage.get_setting("quality", "high")
        info = _client.resolve_audio_stream(vid, quality=quality)
        if not duration_sec and info.get("durationSec"):
            duration_sec = info["durationSec"]
        use_hls = info.get("mode") == "hls"
    return {
        "streamUrl": _proxy.stream_url(vid, use_hls=use_hls),
        "videoId": vid,
        "durationSec": duration_sec,
        "isLocal": is_local,
    }


def get_radio(video_id):
    _ensure()
    data = _client.get_radio_and_lyrics_id(video_id)
    tracks = data.get("tracks", [])
    for t in tracks:
        t["isOffline"] = _storage.is_offline(t["videoId"])
    return tracks


def get_lyrics(video_id, title="", artist="", duration_sec=0):
    _ensure()
    return _client.get_lyrics(video_id, title=title, artist=artist, duration_sec=duration_sec)


def toggle_favorite(track):
    _ensure()
    vid = track["videoId"]
    if _storage.is_favorite(vid):
        _storage.remove_favorite(vid)
        return {"isFavorite": False, "favorites": _storage.favorite_ids()}
    _storage.add_favorite(track)
    if _storage.get_setting("auto_offline_favorites", "1") == "1":
        _proxy.cache_in_background(vid, to_offline=True)
    return {"isFavorite": True, "favorites": _storage.favorite_ids()}


def download_offline(track):
    _ensure()
    _storage.add_favorite(track)
    _proxy.cache_in_background(track["videoId"], to_offline=True)
    return {"favorites": _storage.favorite_ids()}


def get_library():
    _ensure()
    return {
        "favorites": _storage.get_favorites(),
        "history": _storage.get_history(30),
        "cacheStats": _storage.cache_stats(),
    }


def save_queue(queue_list, current_index):
    _ensure()
    _storage.save_queue_state(queue_list, current_index)
    return True


def update_setting(key, value):
    _ensure()
    _storage.set_setting(key, value)
    if key == "country":
        _client.gl = str(value)
    return _storage.get_all_settings()


def clear_cache():
    _ensure()
    return _storage.clear_cache()
