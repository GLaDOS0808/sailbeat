"""Pure-stdlib YouTube Music InnerTube API client for SailBeat.

Supports:
- Home & Explore feeds (FEmusic_home, FEmusic_explore)
- Search suggestions & filtered search (All, Songs, Albums, Artists, Playlists)
- Album, Playlist, and Artist detail browsing
- Up Next / Auto-Radio queue generation
- Track lyrics fetching
- Direct audio/mp4 stream URL resolution (IOS -> ANDROID_VR -> ANDROID_MUSIC)
"""
import http.cookiejar
import json
import re
import time
import urllib.error
import urllib.parse
import urllib.request

WEB_REMIX_VERSION = "1.20261201.01.00"
WEB_USER_AGENT = (
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)

PLAYER_CLIENTS = [
    (
        "VISIONOS",
        "1.02",
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15",
        {
            "deviceMake": "Apple",
            "deviceModel": "RealityDevice17,1",
            "osName": "visionOS",
            "osVersion": "26.5.23O471",
        },
        {"X-YouTube-Client-Name": "101", "X-YouTube-Client-Version": "1.02"},
    ),
    (
        "IOS",
        "20.10.4",
        "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
        {"deviceMake": "Apple", "deviceModel": "iPhone16,2", "osName": "iPhone", "osVersion": "18.3.2.22D82"},
        {"X-YouTube-Client-Name": "5", "X-YouTube-Client-Version": "20.10.4"},
    ),
    (
        "ANDROID_VR",
        "1.65.10",
        "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
        {"androidSdkVersion": 32, "osName": "Android", "osVersion": "12L"},
        {"X-YouTube-Client-Name": "28", "X-YouTube-Client-Version": "1.65.10"},
    ),
    (
        "ANDROID_MUSIC",
        "8.10.52",
        "com.google.android.apps.youtube.music/8.10.52 (Linux; U; Android 14; en_US) gzip",
        {"androidSdkVersion": 34, "osName": "Android", "osVersion": "14"},
        {"X-YouTube-Client-Name": "21", "X-YouTube-Client-Version": "8.10.52"},
    ),
]

SEARCH_PARAMS = {
    "all": None,
    "songs": "EgWKAQIIAWoMEAMQBBAJEAoQBRAV",
    "albums": "EgWKAQIYAWoMEAMQBBAJEAoQBRAV",
    "artists": "EgWKAQIgAWoMEAMQBBAJEAoQBRAV",
    "playlists": "EgeKAQQoAEABagwQAxAEEAkQChAFEBU%3D",
}


def _runs_text(obj):
    if not isinstance(obj, dict):
        return ""
    if "simpleText" in obj:
        return obj["simpleText"]
    return "".join(r.get("text", "") for r in obj.get("runs", []) if isinstance(r, dict))


def upgrade_thumb_url(url, target_size=720):
    if not url:
        return ""
    if url.startswith("//"):
        url = "https:" + url
    if "googleusercontent.com" in url or "ggpht.com" in url:
        if "=w" in url:
            url = re.sub(r"=w\d+-h\d+[^&]*", f"=w{target_size}-h{target_size}-l90-rj", url)
        elif re.search(r"=s\d+", url):
            url = re.sub(r"=s\d+[^&]*", f"=w{target_size}-h{target_size}-l90-rj", url)
    elif "i.ytimg.com/vi/" in url:
        url = re.sub(r"/(default|mqdefault|hqdefault)\.jpg", "/sddefault.jpg", url)
    return url


def _best_thumb(obj, target_size=720):
    thumbs = None
    if isinstance(obj, list):
        thumbs = obj
    elif isinstance(obj, dict):
        if "thumbnails" in obj:
            thumbs = obj["thumbnails"]
        elif "musicThumbnailRenderer" in obj:
            thumbs = obj["musicThumbnailRenderer"].get("thumbnail", {}).get("thumbnails")
        elif "thumbnail" in obj:
            thumbs = obj["thumbnail"].get("thumbnails")
    if not thumbs:
        return ""
    # Pick the largest thumbnail available before upgrading size params
    best = max(thumbs, key=lambda t: int(t.get("width") or 0) * int(t.get("height") or 0))
    return upgrade_thumb_url(best.get("url", ""), target_size=target_size)


def _parse_duration_sec(text):
    if not text:
        return 0
    m = re.match(r"^(?:(\d+):)?(\d+):(\d+)$", text.strip())
    if not m:
        return 0
    h = int(m.group(1) or 0)
    mi = int(m.group(2))
    s = int(m.group(3))
    return h * 3600 + mi * 60 + s


def _format_duration(seconds):
    try:
        sec = max(0, int(seconds))
    except Exception:
        return ""
    if sec <= 0:
        return ""
    h, rem = divmod(sec, 3600)
    m, s = divmod(rem, 60)
    if h:
        return f"{h}:{m:02d}:{s:02d}"
    return f"{m}:{s:02d}"


def _walk(node, key):
    """Yield every dict value stored under `key` recursively."""
    if isinstance(node, dict):
        if key in node:
            yield node[key]
        for v in node.values():
            yield from _walk(v, key)
    elif isinstance(node, list):
        for item in node:
            yield from _walk(item, key)


def _has_explicit_badge(obj):
    """Return True if the item's own badge fields include MUSIC_EXPLICIT_BADGE."""
    if not isinstance(obj, dict):
        return False
    for field in ("badges", "badge", "subtitleBadges", "subtitleBadge"):
        for badge in _walk(obj.get(field, []), "musicInlineBadgeRenderer"):
            if badge.get("icon", {}).get("iconType") == "MUSIC_EXPLICIT_BADGE":
                return True
    return False


class InnerTubeClient:
    def __init__(self, gl="US", hl="en"):
        self.gl = gl or "US"
        self.hl = hl or "en"
        self._stream_cache = {}  # (video_id, quality) -> (expires_ts, info_dict)
        self._cookie_jar = http.cookiejar.CookieJar()
        self._opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(self._cookie_jar))
        self._visitor_data = ""
        self._visitor_ts = 0.0

    def _ensure_youtube_session(self, force=False):
        """Fetch real YouTube cookies + full visitorData once per session for VISIONOS."""
        now = time.time()
        if not force and self._visitor_data and (now - self._visitor_ts) < 3600:
            return self._visitor_data
        ua = PLAYER_CLIENTS[0][2]
        req = urllib.request.Request(
            "https://www.youtube.com/?hl=en&persist_hl=1",
            headers={
                "User-Agent": ua,
                "Accept-Language": "en-US,en;q=0.9",
                "Cookie": "SOCS=CAI; PREF=hl=en&tz=UTC",
            },
        )
        try:
            with self._opener.open(req, timeout=12) as resp:
                html = resp.read().decode("utf-8", "replace")
            m = re.search(r'"VISITOR_DATA"\s*:\s*"([^"]+)"', html) or re.search(r'"visitorData"\s*:\s*"([^"]+)"', html)
            if m:
                self._visitor_data = m.group(1)
                self._visitor_ts = now
        except Exception:
            pass
        return self._visitor_data

    def _post(self, host, endpoint, payload, headers=None, timeout=12, use_opener=False):
        url = f"https://{host}/youtubei/v1/{endpoint}?prettyPrint=false"
        hdrs = {
            "Content-Type": "application/json",
            "User-Agent": WEB_USER_AGENT,
            "Origin": f"https://{host}",
            "Referer": f"https://{host}/",
            "Accept-Language": f"{self.hl}-{self.gl},{self.hl};q=0.9",
        }
        if headers:
            hdrs.update(headers)
        req = urllib.request.Request(url, data=json.dumps(payload).encode("utf-8"), headers=hdrs)
        open_fn = self._opener.open if use_opener else urllib.request.urlopen
        with open_fn(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))

    def _web_context(self):
        return {
            "client": {
                "clientName": "WEB_REMIX",
                "clientVersion": WEB_REMIX_VERSION,
                "hl": self.hl,
                "gl": self.gl,
            }
        }

    # --- Parsing helpers ---

    def _parse_list_item(self, item, default_album="", default_album_id="", default_thumb="", default_artist="", default_artist_id=""):
        flex = item.get("flexColumns", [])
        title = ""
        subtitle_parts = []
        artist = ""
        artist_id = ""
        album = default_album
        album_id = default_album_id
        duration = ""
        duration_sec = 0

        if flex:
            col0 = flex[0].get("musicResponsiveListItemFlexColumnRenderer", {}).get("text", {})
            title = _runs_text(col0).strip()

        # Inspect remaining flex columns for artist, album, duration, type
        item_type = ""
        for col in flex[1:]:
            runs = col.get("musicResponsiveListItemFlexColumnRenderer", {}).get("text", {}).get("runs", [])
            for r in runs:
                t = r.get("text", "").strip()
                if not t or t in ("•", "·", ",", "&"):
                    continue
                nav = r.get("navigationEndpoint", {})
                browse = nav.get("browseEndpoint", {})
                bid = browse.get("browseId", "")
                page_type = (
                    browse.get("browseEndpointContextSupportedConfigs", {})
                    .get("browseEndpointContextMusicConfig", {})
                    .get("pageType", "")
                )
                if page_type == "MUSIC_PAGE_TYPE_ARTIST" or bid.startswith("UC"):
                    if not artist:
                        artist = t
                        artist_id = bid
                    else:
                        artist += ", " + t
                elif page_type == "MUSIC_PAGE_TYPE_ALBUM" or bid.startswith("MPRE"):
                    if not album:
                        album = t
                        album_id = bid
                elif re.match(r"^(?:\d+:)?\d+:\d+$", t):
                    duration = t
                    duration_sec = _parse_duration_sec(t)
                elif t.lower() in ("song", "video", "album", "ep", "single", "artist", "playlist", "podcast", "episode"):
                    if not item_type:
                        item_type = t.lower()
                else:
                    subtitle_parts.append(t)

        # Fixed columns often hold duration
        for fcol in item.get("fixedColumns", []):
            ft = _runs_text(fcol.get("musicResponsiveListItemFixedColumnRenderer", {}).get("text", {})).strip()
            if re.match(r"^(?:\d+:)?\d+:\d+$", ft):
                duration = ft
                duration_sec = _parse_duration_sec(ft)

        # Video ID extraction
        video_id = item.get("playlistItemData", {}).get("videoId", "")
        if not video_id:
            for ep in _walk(item, "watchEndpoint"):
                if ep.get("videoId"):
                    video_id = ep["videoId"]
                    break

        # Browse ID extraction (for albums, artists, playlists)
        browse_id = ""
        browse_page_type = ""
        nav = item.get("navigationEndpoint", {})
        if "browseEndpoint" in nav:
            be = nav["browseEndpoint"]
            browse_id = be.get("browseId", "")
            browse_page_type = (
                be.get("browseEndpointContextSupportedConfigs", {})
                .get("browseEndpointContextMusicConfig", {})
                .get("pageType", "")
            )

        # Determine canonical kind
        kind = "song"
        if browse_page_type == "MUSIC_PAGE_TYPE_ALBUM" or browse_id.startswith("MPRE") or item_type in ("album", "ep", "single"):
            kind = "album"
        elif browse_page_type == "MUSIC_PAGE_TYPE_ARTIST" or (browse_id.startswith("UC") and not video_id) or item_type == "artist":
            kind = "artist"
        elif browse_page_type == "MUSIC_PAGE_TYPE_PLAYLIST" or browse_id.startswith(("VL", "RD", "OLAK")) or item_type == "playlist":
            kind = "playlist"
        elif video_id:
            kind = "song"

        if not artist and subtitle_parts:
            # Filter out view counts like "123M plays"
            clean_parts = [p for p in subtitle_parts if not re.search(r"\b(plays|views|subscribers|monthly)\b", p, re.I)]
            if clean_parts:
                artist = clean_parts[0]
                if not album and len(clean_parts) > 1 and kind == "song":
                    album = clean_parts[1]

        if not artist and default_artist and kind == "song":
            artist = default_artist
        if not artist_id and default_artist_id and kind == "song":
            artist_id = default_artist_id

        if kind == "artist":
            artist = title
            # Keep audience/subscriber count as clean subtitle without repeating "Artist"
            subtitle = " • ".join(p for p in subtitle_parts if p.lower() != "artist")
        else:
            subtitle = " • ".join(p for p in [artist, album] if p) or " • ".join(subtitle_parts[:2])
        thumb = _best_thumb(item.get("thumbnail", {})) or default_thumb

        if not title:
            return None
        if kind == "song" and not video_id:
            return None
        if kind != "song" and not browse_id:
            return None

        return {
            "kind": kind,
            "videoId": video_id,
            "browseId": browse_id,
            "title": title,
            "artist": artist or "Unknown Artist",
            "artistId": artist_id,
            "album": album,
            "albumId": album_id,
            "subtitle": subtitle,
            "duration": duration,
            "durationSec": duration_sec,
            "thumb": thumb,
            "isExplicit": _has_explicit_badge(item),
        }

    def _parse_two_row_item(self, item):
        title = _runs_text(item.get("title", {})).strip()
        if not title:
            return None
        subtitle = _runs_text(item.get("subtitle", {})).strip()
        thumb = _best_thumb(item.get("thumbnailRenderer", {}))

        video_id = ""
        browse_id = ""
        page_type = ""
        nav = item.get("navigationEndpoint", {})
        if "watchEndpoint" in nav:
            video_id = nav["watchEndpoint"].get("videoId", "")
        if "browseEndpoint" in nav:
            be = nav["browseEndpoint"]
            browse_id = be.get("browseId", "")
            page_type = (
                be.get("browseEndpointContextSupportedConfigs", {})
                .get("browseEndpointContextMusicConfig", {})
                .get("pageType", "")
            )

        if video_id:
            kind = "song"
        elif page_type == "MUSIC_PAGE_TYPE_ALBUM" or browse_id.startswith("MPRE"):
            kind = "album"
        elif page_type == "MUSIC_PAGE_TYPE_ARTIST" or browse_id.startswith("UC"):
            kind = "artist"
        elif browse_id:
            kind = "playlist"
        else:
            return None

        # Best-effort artist + artistId extraction from subtitle runs
        artist = ""
        artist_id = ""
        for r in item.get("subtitle", {}).get("runs", []):
            t = r.get("text", "").strip()
            if not t or t in ("•", "·", ",", "&"):
                continue
            be = r.get("navigationEndpoint", {}).get("browseEndpoint", {})
            rbid = be.get("browseId", "")
            rpt = (
                be.get("browseEndpointContextSupportedConfigs", {})
                .get("browseEndpointContextMusicConfig", {})
                .get("pageType", "")
            )
            if rpt == "MUSIC_PAGE_TYPE_ARTIST" or rbid.startswith("UC"):
                if not artist:
                    artist = t
                    artist_id = rbid
                else:
                    artist += ", " + t
        if not artist:
            parts = [p.strip() for p in re.split(r"[•·]", subtitle) if p.strip()]
            for p in parts:
                if p.lower() not in ("album", "ep", "single", "song", "playlist", "video") and not re.match(r"^\d{4}$", p):
                    artist = p
                    break

        return {
            "kind": kind,
            "videoId": video_id,
            "browseId": browse_id,
            "title": title,
            "artist": title if kind == "artist" else (artist or subtitle or "YouTube Music"),
            "artistId": browse_id if kind == "artist" else artist_id,
            "album": title if kind == "album" else "",
            "albumId": browse_id if kind == "album" else "",
            "subtitle": subtitle,
            "duration": "",
            "durationSec": 0,
            "thumb": thumb,
            "isExplicit": _has_explicit_badge(item),
        }

    # --- Public API ---

    def get_home(self):
        """Fetch YouTube Music Home shelves (Quick picks, Albums, Playlists, etc.)."""
        shelves = []
        for browse_id in ("FEmusic_home", "FEmusic_explore"):
            try:
                data = self._post(
                    "music.youtube.com",
                    "browse",
                    {"context": self._web_context(), "browseId": browse_id},
                )
            except Exception:
                continue

            for shelf in _walk(data, "musicCarouselShelfRenderer"):
                hdr = shelf.get("header", {}).get("musicCarouselShelfBasicHeaderRenderer", {})
                stitle = _runs_text(hdr.get("title", {})).strip()
                if not stitle:
                    continue
                items = []
                for content in shelf.get("contents", []):
                    parsed = None
                    if "musicTwoRowItemRenderer" in content:
                        parsed = self._parse_two_row_item(content["musicTwoRowItemRenderer"])
                    elif "musicResponsiveListItemRenderer" in content:
                        parsed = self._parse_list_item(content["musicResponsiveListItemRenderer"])
                    if parsed:
                        items.append(parsed)
                if items:
                    shelves.append({"title": stitle, "items": items[:16]})
            if len(shelves) >= 4:
                break
        return shelves

    def get_suggestions(self, query):
        if not query or not query.strip():
            return []
        data = self._post(
            "music.youtube.com",
            "music/get_search_suggestions",
            {"context": self._web_context(), "input": query.strip()},
        )
        out = []
        for sug in _walk(data, "searchSuggestionRenderer"):
            text = _runs_text(sug.get("suggestion", {})).strip()
            if text and text not in out:
                out.append(text)
        return out[:8]

    def search(self, query, category="all"):
        if not query or not query.strip():
            return []
        payload = {"context": self._web_context(), "query": query.strip()}
        param = SEARCH_PARAMS.get(category, None)
        if param:
            payload["params"] = urllib.parse.unquote(param)
        data = self._post("music.youtube.com", "search", payload)

        results = []
        seen = set()

        def _matches_category(item_kind):
            if category == "songs":
                return item_kind == "song"
            if category == "albums":
                return item_kind == "album"
            if category == "artists":
                return item_kind == "artist"
            if category == "playlists":
                return item_kind == "playlist"
            return True

        # Check top card result (and its nested highlights) if present
        for card in _walk(data, "musicCardShelfRenderer"):
            title = _runs_text(card.get("title", {})).strip()
            subtitle = _runs_text(card.get("subtitle", {})).strip()
            thumb = _best_thumb(card.get("thumbnail", {}))
            nav = card.get("title", {}).get("runs", [{}])[0].get("navigationEndpoint", {})
            vid = nav.get("watchEndpoint", {}).get("videoId", "")
            bid = nav.get("browseEndpoint", {}).get("browseId", "")
            card_default_artist = ""
            card_default_artist_id = ""
            if title and (vid or bid):
                kind = "song" if vid else ("artist" if bid.startswith("UC") else ("album" if bid.startswith("MPRE") else "playlist"))
                # Extract linked artistId from subtitle runs when present
                card_artist_id = ""
                for r in card.get("subtitle", {}).get("runs", []):
                    be = r.get("navigationEndpoint", {}).get("browseEndpoint", {})
                    rbid = be.get("browseId", "")
                    rpt = (
                        be.get("browseEndpointContextSupportedConfigs", {})
                        .get("browseEndpointContextMusicConfig", {})
                        .get("pageType", "")
                    )
                    if rpt == "MUSIC_PAGE_TYPE_ARTIST" or rbid.startswith("UC"):
                        card_artist_id = rbid
                        break
                # Parse subtitle parts cleanly (e.g. "Song • TUIDE • 2:20" or "Artist • 15M monthly audience")
                raw_parts = [p.strip() for p in re.split(r"[•·]", subtitle) if p.strip()]
                card_dur = ""
                card_artist = ""
                meta_parts = []
                for p in raw_parts:
                    if re.match(r"^(?:\d+:)?\d+:\d+$", p):
                        card_dur = p
                    elif p.lower() in ("song", "video", "album", "ep", "single", "artist", "playlist", "podcast"):
                        continue
                    elif re.search(r"\b(plays|views|subscribers|monthly)\b", p, re.I):
                        meta_parts.append(p)
                    elif not card_artist:
                        card_artist = p
                card_default_artist = title if kind == "artist" else card_artist
                card_default_artist_id = bid if kind == "artist" else card_artist_id
                if _matches_category(kind):
                    key = (kind, vid or bid)
                    if key not in seen:
                        seen.add(key)
                        clean_sub = " • ".join(meta_parts) if kind == "artist" else (card_artist or " • ".join(meta_parts))
                        results.append({
                            "kind": kind,
                            "videoId": vid,
                            "browseId": bid,
                            "title": title,
                            "artist": title if kind == "artist" else (card_artist or "Unknown Artist"),
                            "artistId": bid if kind == "artist" else card_artist_id,
                            "album": title if kind == "album" else "",
                            "albumId": bid if kind == "album" else "",
                            "subtitle": clean_sub,
                            "duration": card_dur,
                            "durationSec": _parse_duration_sec(card_dur),
                            "thumb": thumb,
                            "isExplicit": _has_explicit_badge(card),
                        })

            # Parse nested top-card items (e.g. an artist's top songs under the top card)
            for content in card.get("contents", []):
                if "musicResponsiveListItemRenderer" not in content:
                    continue
                parsed = self._parse_list_item(
                    content["musicResponsiveListItemRenderer"],
                    default_artist=card_default_artist,
                    default_artist_id=card_default_artist_id,
                )
                if not parsed or not _matches_category(parsed["kind"]):
                    continue
                key = (parsed["kind"], parsed["videoId"] or parsed["browseId"])
                if key not in seen:
                    seen.add(key)
                    results.append(parsed)

        # Walk all list items across both itemSectionRenderer ('All' mixed results)
        # and musicShelfRenderer (filtered results), preserving relevance order.
        for item in _walk(data, "musicResponsiveListItemRenderer"):
            parsed = self._parse_list_item(item)
            if not parsed or not _matches_category(parsed["kind"]):
                continue
            key = (parsed["kind"], parsed["videoId"] or parsed["browseId"])
            if key not in seen:
                seen.add(key)
                results.append(parsed)

        return results[:40]

    def get_browse_detail(self, browse_id):
        """Fetch an Album, Playlist, or Artist detail page."""
        data = self._post(
            "music.youtube.com",
            "browse",
            {"context": self._web_context(), "browseId": browse_id},
        )
        title = ""
        subtitle = ""
        description = ""
        thumb = ""
        artist = ""
        artist_id = ""
        is_explicit = False
        kind = "artist" if browse_id.startswith("UC") else ("album" if browse_id.startswith("MPRE") else "playlist")

        # Parse header across multiple possible YouTube Music header renderers
        for hdr_key in (
            "musicResponsiveHeaderRenderer",
            "musicDetailHeaderRenderer",
            "musicImmersiveHeaderRenderer",
            "musicVisualHeaderRenderer",
        ):
            for hdr in _walk(data, hdr_key):
                title = _runs_text(hdr.get("title", {})).strip() or title
                sub1 = _runs_text(hdr.get("subtitle", {})).strip()
                sub2 = _runs_text(hdr.get("secondSubtitle", {})).strip()
                strap = _runs_text(hdr.get("straplineTextOne", {})).strip()
                # Extract linked artist + artistId from strapline/subtitle runs (e.g. on Album pages)
                for field_name in ("straplineTextOne", "subtitle"):
                    for r in hdr.get(field_name, {}).get("runs", []):
                        t = r.get("text", "").strip()
                        if not t or t in ("•", "·", ",", "&"):
                            continue
                        be = r.get("navigationEndpoint", {}).get("browseEndpoint", {})
                        rbid = be.get("browseId", "")
                        rpt = (
                            be.get("browseEndpointContextSupportedConfigs", {})
                            .get("browseEndpointContextMusicConfig", {})
                            .get("pageType", "")
                        )
                        if rpt == "MUSIC_PAGE_TYPE_ARTIST" or rbid.startswith("UC"):
                            if not artist:
                                artist = t
                                artist_id = rbid
                            else:
                                artist += ", " + t
                if not artist and kind == "album" and strap:
                    artist = strap
                monthly = _runs_text(hdr.get("monthlyListenerCount", {})).strip()
                sub_cnt = _runs_text(
                    hdr.get("subscriptionButton", {})
                    .get("subscribeButtonRenderer", {})
                    .get("subscriberCountText", {})
                ).strip()
                if sub_cnt and "sub" not in sub_cnt.lower():
                    sub_cnt = sub_cnt + " subscribers"
                # On album pages where artist is shown as its own clickable chip, avoid repeating strap in subtitle
                sub_parts = (sub1, sub2, monthly, sub_cnt) if (kind == "album" and artist) else (strap, sub1, sub2, monthly, sub_cnt)
                subtitle = " • ".join(p for p in sub_parts if p) or subtitle
                desc_obj = hdr.get("description", {})
                if "musicDescriptionShelfRenderer" in desc_obj:
                    description = _runs_text(desc_obj["musicDescriptionShelfRenderer"].get("description", {})).strip()
                else:
                    description = _runs_text(desc_obj).strip() or description
                thumb = _best_thumb(hdr.get("thumbnail", {}), 720) or _best_thumb(hdr.get("foregroundThumbnail", {}), 720) or thumb
                if _has_explicit_badge(hdr):
                    is_explicit = True
                break
            if title:
                break

        if kind == "artist":
            artist = title
            artist_id = browse_id

        if not description:
            for ds in _walk(data, "musicDescriptionShelfRenderer"):
                txt = _runs_text(ds.get("description", {})).strip()
                if txt:
                    description = txt
                    break

        tracks = []
        seen_vids = set()
        for shelf_key in ("musicShelfRenderer", "musicPlaylistShelfRenderer"):
            for shelf in _walk(data, shelf_key):
                for content in shelf.get("contents", []):
                    if "musicResponsiveListItemRenderer" not in content:
                        continue
                    parsed = self._parse_list_item(
                        content["musicResponsiveListItemRenderer"],
                        default_album=title if kind == "album" else "",
                        default_album_id=browse_id if kind == "album" else "",
                        default_thumb=thumb,
                        default_artist=artist if kind in ("album", "artist") else "",
                        default_artist_id=artist_id if kind in ("album", "artist") else "",
                    )
                    if parsed and parsed["kind"] == "song" and parsed["videoId"] not in seen_vids:
                        if kind == "album" and parsed["artist"] == "Unknown Artist" and (artist or subtitle):
                            parsed["artist"] = artist or subtitle.split("•")[0].strip()
                        seen_vids.add(parsed["videoId"])
                        tracks.append(parsed)

        if kind == "album" and not is_explicit and any(t.get("isExplicit") for t in tracks):
            is_explicit = True
        if kind == "album" and is_explicit:
            for t in tracks:
                t["albumExplicit"] = True

        if kind == "album" and not artist_id:
            for t in tracks:
                if t.get("artistId"):
                    artist_id = t["artistId"]
                    if not artist:
                        artist = t.get("artist", "")
                    break

        # Related shelves (e.g., Albums / Singles on Artist pages)
        shelves = []
        for shelf in _walk(data, "musicCarouselShelfRenderer"):
            hdr = shelf.get("header", {}).get("musicCarouselShelfBasicHeaderRenderer", {})
            stitle = _runs_text(hdr.get("title", {})).strip()
            if not stitle:
                continue
            sitems = []
            for content in shelf.get("contents", []):
                if "musicTwoRowItemRenderer" in content:
                    p = self._parse_two_row_item(content["musicTwoRowItemRenderer"])
                    if p:
                        sitems.append(p)
            if sitems:
                shelves.append({"title": stitle, "items": sitems[:16]})

        return {
            "browseId": browse_id,
            "kind": kind,
            "title": title or "Details",
            "artist": artist,
            "artistId": artist_id,
            "subtitle": subtitle,
            "description": description,
            "thumb": thumb,
            "isExplicit": is_explicit,
            "tracks": tracks,
            "shelves": shelves,
        }

    def find_artist(self, artist_name):
        """Resolve an artist name to their YouTube Music artist browseId."""
        if not artist_name or not artist_name.strip():
            return None
        # Split multi-artist credits like "ILLIT, HANA" or "LE SSERAFIM feat. ..."
        primary = re.split(r",|&|\bfeat\.?\b|\bft\.?\b", artist_name, maxsplit=1, flags=re.I)[0].strip()
        if not primary:
            return None
        results = self.search(primary, category="artists")
        if not results:
            return None
        low = primary.lower()
        for r in results:
            if r.get("title", "").strip().lower() == low:
                return r
        return results[0]

    def get_radio_and_lyrics_id(self, video_id, playlist_id=None):
        """Fetch Up Next / Radio queue and lyrics browseId for a track."""
        pl_id = playlist_id or f"RDAMVM{video_id}"
        payload = {
            "context": self._web_context(),
            "videoId": video_id,
            "playlistId": pl_id,
            "isAudioOnly": True,
            "enablePersistentPlaylistPanel": True,
        }
        data = self._post("music.youtube.com", "next", payload)

        tracks = []
        seen = set()
        for item in _walk(data, "playlistPanelVideoRenderer"):
            vid = item.get("videoId", "")
            if not vid or vid in seen:
                continue
            seen.add(vid)
            title = _runs_text(item.get("title", {})).strip()
            long_by = item.get("longBylineText", {}).get("runs", [])
            artist = ""
            artist_id = ""
            album = ""
            album_id = ""
            for r in long_by:
                t = r.get("text", "").strip()
                if not t or t in ("•", "·", ",", "&"):
                    continue
                be = r.get("navigationEndpoint", {}).get("browseEndpoint", {})
                bid = be.get("browseId", "")
                pt = be.get("browseEndpointContextSupportedConfigs", {}).get("browseEndpointContextMusicConfig", {}).get("pageType", "")
                if pt == "MUSIC_PAGE_TYPE_ALBUM" or bid.startswith("MPRE"):
                    album = t
                    album_id = bid
                elif pt == "MUSIC_PAGE_TYPE_ARTIST" or bid.startswith("UC"):
                    if not artist:
                        artist = t
                        artist_id = bid
                    else:
                        artist += ", " + t
            if not artist:
                artist = _runs_text(item.get("shortBylineText", {})).strip() or "Unknown Artist"
            dur = _runs_text(item.get("lengthText", {})).strip()
            thumb = _best_thumb(item.get("thumbnail", {}))
            tracks.append({
                "kind": "song",
                "videoId": vid,
                "browseId": "",
                "title": title or "Untitled",
                "artist": artist,
                "artistId": artist_id,
                "album": album,
                "albumId": album_id,
                "subtitle": " • ".join(p for p in (artist, album) if p),
                "duration": dur,
                "durationSec": _parse_duration_sec(dur),
                "thumb": thumb,
                "isExplicit": _has_explicit_badge(item),
            })

        lyrics_id = ""
        for tab in _walk(data, "tabRenderer"):
            if tab.get("title", "").lower() == "lyrics":
                lyrics_id = tab.get("endpoint", {}).get("browseEndpoint", {}).get("browseId", "")
                if lyrics_id:
                    break

        return {"tracks": tracks, "lyricsId": lyrics_id}

    @staticmethod
    def _parse_lrc(lrc_text):
        """Parse LRC '[mm:ss.xx] line' text into sorted entries with instrumental break dots."""
        if not lrc_text:
            return []
        raw_events = []
        ts_re = re.compile(r"\[(\d+):(\d+(?:\.\d+)?)\]")
        for raw_line in lrc_text.splitlines():
            matches = list(ts_re.finditer(raw_line))
            if not matches:
                continue
            lyric = ts_re.sub("", raw_line).strip()
            for m in matches:
                mins = int(m.group(1))
                secs = float(m.group(2))
                ms = int(round((mins * 60.0 + secs) * 1000.0))
                raw_events.append((ms, lyric))
        raw_events.sort(key=lambda e: e[0])
        if not raw_events:
            return []

        # Build entries with explicit or inferred instrumental silence dots (Apple Music / YT Music style)
        entries = []
        # Find first non-empty lyric for intro silence dot check
        first_lyric_idx = next((i for i, (_, txt) in enumerate(raw_events) if txt), None)
        if first_lyric_idx is None:
            return []
        first_ms = raw_events[first_lyric_idx][0]
        if first_ms >= 5000:
            entries.append({"timeMs": 0, "endMs": first_ms, "text": "", "isBreak": True})

        pending_empty_ms = None
        last_lyric_ms = None
        for ms, txt in raw_events[first_lyric_idx:]:
            if not txt:
                if pending_empty_ms is None:
                    pending_empty_ms = ms
                continue
            # Check for explicit empty-line instrumental break (>= 4s)
            if pending_empty_ms is not None and (ms - pending_empty_ms) >= 4000:
                entries.append({"timeMs": pending_empty_ms, "endMs": ms, "text": "", "isBreak": True})
            # Or inferred long instrumental gap between two vocal lines (>= 9s)
            elif last_lyric_ms is not None and (ms - last_lyric_ms) >= 9000:
                break_start = last_lyric_ms + 3800
                if (ms - break_start) >= 4000:
                    entries.append({"timeMs": break_start, "endMs": ms, "text": "", "isBreak": True})
            pending_empty_ms = None
            entries.append({"timeMs": ms, "endMs": 0, "text": txt, "isBreak": False})
            last_lyric_ms = ms

        return entries

    @staticmethod
    def _clean_lyrics_query(title, artist):
        clean_title = re.sub(
            r"\s*[\(\[](?:official\s*(?:music\s*)?(?:video|audio|lyric\s*video|mv|m/v)|audio|lyrics?|m/v|mv|hd|4k)[\)\]]",
            "",
            title or "",
            flags=re.I,
        ).strip()
        primary_artist = re.split(r",|&|\bfeat\.?\b|\bft\.?\b", artist or "", maxsplit=1, flags=re.I)[0].strip()
        return clean_title or (title or "").strip(), primary_artist

    def _fetch_lrclib(self, title, artist="", duration_sec=0):
        """Fetch synced (or plain) lyrics from LRCLIB."""
        clean_title, primary_artist = self._clean_lyrics_query(title, artist)
        if not clean_title:
            return None
        headers = {"User-Agent": "SailBeat/1.1 (https://github.com/GLaDOS0808/sailbeat)"}

        # 1. Exact /api/get lookup (try full artist, then primary artist)
        candidates = []
        if artist and artist.strip():
            candidates.append(artist.strip())
        if primary_artist and primary_artist not in candidates:
            candidates.append(primary_artist)
        if not candidates:
            candidates.append("")

        plain_fallback = None
        for art in candidates:
            params = {"track_name": clean_title, "artist_name": art}
            if duration_sec and int(duration_sec) > 0:
                params["duration"] = int(duration_sec)
            try:
                req = urllib.request.Request(
                    f"https://lrclib.net/api/get?{urllib.parse.urlencode(params)}",
                    headers=headers,
                )
                with urllib.request.urlopen(req, timeout=7) as resp:
                    lrc = json.loads(resp.read().decode("utf-8"))
                if lrc.get("syncedLyrics"):
                    return lrc
                if lrc.get("plainLyrics") and not plain_fallback:
                    plain_fallback = lrc
            except Exception:
                # Retry without duration constraint if exact duration returned 404
                if "duration" in params:
                    params.pop("duration", None)
                    try:
                        req = urllib.request.Request(
                            f"https://lrclib.net/api/get?{urllib.parse.urlencode(params)}",
                            headers=headers,
                        )
                        with urllib.request.urlopen(req, timeout=7) as resp:
                            lrc = json.loads(resp.read().decode("utf-8"))
                        if lrc.get("syncedLyrics"):
                            return lrc
                        if lrc.get("plainLyrics") and not plain_fallback:
                            plain_fallback = lrc
                    except Exception:
                        pass

        # 2. Fuzzy /api/search fallback to find syncedLyrics if exact match missed
        try:
            q = f"{clean_title} {primary_artist}".strip()
            req = urllib.request.Request(
                f"https://lrclib.net/api/search?{urllib.parse.urlencode({'q': q})}",
                headers=headers,
            )
            with urllib.request.urlopen(req, timeout=7) as resp:
                hits = json.loads(resp.read().decode("utf-8"))
            if isinstance(hits, list) and hits:
                synced_hits = [h for h in hits if h.get("syncedLyrics")]
                if synced_hits:
                    if duration_sec and int(duration_sec) > 0:
                        synced_hits.sort(key=lambda h: abs(float(h.get("duration") or 0) - float(duration_sec)))
                    return synced_hits[0]
                if not plain_fallback:
                    for h in hits:
                        if h.get("plainLyrics"):
                            plain_fallback = h
                            break
        except Exception:
            pass

        return plain_fallback

    def get_lyrics(self, video_id, title="", artist="", duration_sec=0):
        """Fetch live time-synced lyrics (LRCLIB), falling back to YouTube Music / plain lyrics."""
        lrclib_res = None
        if title:
            lrclib_res = self._fetch_lrclib(title, artist=artist, duration_sec=duration_sec)
            if lrclib_res and lrclib_res.get("syncedLyrics"):
                lines = self._parse_lrc(lrclib_res["syncedLyrics"])
                if lines:
                    plain = (lrclib_res.get("plainLyrics") or "").strip() or "\n".join(l["text"] for l in lines)
                    return {
                        "synced": True,
                        "lines": lines,
                        "lyrics": plain,
                        "source": "Live lyrics • LRCLIB",
                        "available": True,
                    }

        # Fallback to YouTube Music plain lyrics
        try:
            info = self.get_radio_and_lyrics_id(video_id)
            lyrics_id = info.get("lyricsId", "")
            if lyrics_id:
                data = self._post(
                    "music.youtube.com",
                    "browse",
                    {"context": self._web_context(), "browseId": lyrics_id},
                )
                for shelf in _walk(data, "musicDescriptionShelfRenderer"):
                    text = _runs_text(shelf.get("description", {})).strip()
                    footer = _runs_text(shelf.get("footer", {})).strip()
                    if text:
                        return {
                            "synced": False,
                            "lines": [],
                            "lyrics": text,
                            "source": footer,
                            "available": True,
                        }
        except Exception:
            pass

        # Final fallback to LRCLIB plain lyrics
        if lrclib_res and lrclib_res.get("plainLyrics"):
            return {
                "synced": False,
                "lines": [],
                "lyrics": lrclib_res["plainLyrics"].strip(),
                "source": "Source: LRCLIB",
                "available": True,
            }

        return {"synced": False, "lines": [], "lyrics": "", "source": "", "available": False}

    def _parse_hls_audio(self, hls_url, ua, quality="high"):
        """Fetch VISIONOS HLS master playlist and return selected audio VOD playlist + segments."""
        req = urllib.request.Request(hls_url, headers={"User-Agent": ua})
        with urllib.request.urlopen(req, timeout=10) as r:
            master = r.read().decode("utf-8", "replace")
        variants = []
        for line in master.splitlines():
            if line.startswith("#EXT-X-MEDIA:") and "TYPE=AUDIO" in line:
                um = re.search(r'URI="([^"]+)"', line)
                gm = re.search(r'GROUP-ID="([^"]+)"', line)
                if um:
                    gid = gm.group(1) if gm else ""
                    # 234 = 128k AAC, 233 = 48k HE-AAC
                    rank = int(gid) if gid.isdigit() else 0
                    variants.append((rank, gid, um.group(1)))
        if not variants:
            return None
        variants.sort(key=lambda x: x[0])
        chosen = variants[0] if quality == "low" else variants[-1]
        pl_url = chosen[2]
        req2 = urllib.request.Request(pl_url, headers={"User-Agent": ua})
        with urllib.request.urlopen(req2, timeout=10) as r2:
            pl_text = r2.read().decode("utf-8", "replace")
        segments = [l.strip() for l in pl_text.splitlines() if l.strip().startswith("http")]
        if not segments:
            return None
        return {
            "hlsPlaylist": pl_text,
            "hlsSegments": segments,
            "hlsGroupId": chosen[1],
        }

    def resolve_audio_stream(self, video_id, quality="high"):
        """Resolve a playable audio stream (preferring VISIONOS VOD HLS, falling back to DASH).

        quality: 'high' prefers 128kbps AAC (HLS 234 / itag 140), 'low' prefers 48kbps HE-AAC (HLS 233 / itag 139).
        """
        cache_key = (video_id, quality)
        now = time.time()
        cached = self._stream_cache.get(cache_key)
        if cached and cached[0] > now:
            return cached[1]

        last_err = "No playable audio stream found"
        for cname, cver, ua, extra, extra_hdrs in PLAYER_CLIENTS:
            client_ctx = {"clientName": cname, "clientVersion": cver, "hl": self.hl, "gl": self.gl}
            client_ctx.update(extra)
            req_hdrs = {"User-Agent": ua}
            req_hdrs.update(extra_hdrs)
            payload = {
                "context": {"client": client_ctx},
                "videoId": video_id,
                "contentCheckOk": True,
                "racyCheckOk": True,
            }
            host = "youtubei.googleapis.com"
            use_opener = False
            if cname == "VISIONOS":
                vd = self._ensure_youtube_session()
                host = "www.youtube.com"
                use_opener = True
                client_ctx["userAgent"] = ua
                client_ctx["timeZone"] = "UTC"
                client_ctx["utcOffsetMinutes"] = 0
                if vd:
                    req_hdrs["X-Goog-Visitor-Id"] = vd
                payload["playbackContext"] = {
                    "contentPlaybackContext": {
                        "html5Preference": "HTML5_PREF_WANTS",
                        "signatureTimestamp": 20802001,
                    }
                }
            try:
                pr = self._post(
                    host,
                    "player",
                    payload,
                    headers=req_hdrs,
                    use_opener=use_opener,
                )
            except Exception as e:
                last_err = str(e)
                continue

            status = pr.get("playabilityStatus", {}).get("status", "")
            if status != "OK":
                last_err = f"{cname}: {status} ({pr.get('playabilityStatus', {}).get('reason', '')})"
                continue

            sd = pr.get("streamingData", {})
            vd_info = pr.get("videoDetails", {})
            dur_sec = int(vd_info.get("lengthSeconds") or 0)

            # 1. Prefer HLS VOD audio playlist (zero 1MB cap, native GStreamer hlsdemux seeking!)
            hls_url = sd.get("hlsManifestUrl", "")
            if hls_url:
                try:
                    hls_data = self._parse_hls_audio(hls_url, ua, quality=quality)
                    if hls_data:
                        info = {
                            "mode": "hls",
                            "hlsPlaylist": hls_data["hlsPlaylist"],
                            "hlsSegments": hls_data["hlsSegments"],
                            "hlsGroupId": hls_data["hlsGroupId"],
                            "userAgent": ua,
                            "mimeType": "audio/aac",
                            "durationSec": dur_sec,
                            "duration": _format_duration(dur_sec),
                            "title": vd_info.get("title", ""),
                            "artist": vd_info.get("author", ""),
                        }
                        self._stream_cache[cache_key] = (now + 2700, info)
                        return info
                except Exception as e:
                    last_err = f"{cname} HLS: {e}"

            # 2. Fallback to direct DASH adaptiveFormats
            fmts = sd.get("adaptiveFormats", [])
            mp4_audio = [
                f for f in fmts
                if f.get("mimeType", "").startswith("audio/mp4") and f.get("url")
            ]
            any_audio = [
                f for f in fmts
                if f.get("mimeType", "").startswith("audio/") and f.get("url")
            ]
            candidates = mp4_audio or any_audio
            if not candidates:
                last_err = f"{cname}: no direct audio URLs"
                continue

            if quality == "low":
                candidates.sort(key=lambda f: f.get("bitrate", 0))
            else:
                candidates.sort(key=lambda f: f.get("bitrate", 0), reverse=True)

            chosen = candidates[0]
            info = {
                "mode": "dash",
                "url": chosen["url"],
                "itag": chosen.get("itag", 0),
                "mimeType": chosen.get("mimeType", "audio/mp4").split(";")[0],
                "contentLength": int(chosen.get("contentLength") or 0),
                "bitrate": int(chosen.get("bitrate") or 0),
                "userAgent": ua,
                "durationSec": dur_sec,
                "duration": _format_duration(dur_sec),
                "title": vd_info.get("title", ""),
                "artist": vd_info.get("author", ""),
            }
            self._stream_cache[cache_key] = (now + 2700, info)
            return info

        raise RuntimeError(last_err)
