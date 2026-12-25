"""Local loopback HTTP HLS & Range proxy + background offline cacher for SailBeat.

Endpoints served on 127.0.0.1:<port>:
- GET /hls/<videoId>.m3u8        -> Rewritten VOD HLS playlist pointing to /seg/<videoId>/<idx>.aac
- GET /seg/<videoId>/<idx>.aac   -> Proxies individual 7-second ADTS AAC HLS segment (HTTP 200, zero 1MB cap)
- GET /stream/<videoId>          -> Serves cached/offline local .aac/.m4a with HTTP 206 Range seeking,
                                    or proxies DASH audio in bounded 512 KB chunks as fallback.
"""
import http.server
import os
import re
import shutil
import socketserver
import threading
import urllib.error
import urllib.request
from pathlib import Path

CHUNK_BYTES = 512 * 1024


def _strip_id3v2(data: bytes) -> bytes:
    """Strip leading ID3v2 header (e.g. HLS PRIV timestamp tag) to leave clean ADTS AAC frames."""
    if len(data) >= 10 and data[:3] == b"ID3":
        size = (
            ((data[6] & 0x7F) << 21)
            | ((data[7] & 0x7F) << 14)
            | ((data[8] & 0x7F) << 7)
            | (data[9] & 0x7F)
        )
        end = 10 + size
        if end < len(data):
            return data[end:]
    return data


class _ThreadingHTTPServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


class StreamProxyServer:
    def __init__(self, client, storage, on_download_event=None):
        self.client = client
        self.storage = storage
        self.on_download_event = on_download_event
        self._server = None
        self._thread = None
        self._port = 0
        self._active_downloads = set()
        self._dl_lock = threading.Lock()

    @property
    def port(self):
        return self._port

    def _fetch_bounded_chunk(self, info, start, end):
        req = urllib.request.Request(
            info["url"],
            headers={
                "User-Agent": info["userAgent"],
                "Range": f"bytes={start}-{end}",
            },
            method="GET",
        )
        return urllib.request.urlopen(req, timeout=15)

    def _probe_content_length(self, info):
        cl = int(info.get("contentLength") or 0)
        if cl > 0:
            return cl
        with self._fetch_bounded_chunk(info, 0, 1023) as resp:
            cr = resp.headers.get("Content-Range", "")
            m = re.search(r"/(\d+)$", cr)
            if m:
                cl = int(m.group(1))
                info["contentLength"] = cl
                return cl
        return 0

    def start(self):
        if self._server is not None:
            return self._port

        proxy = self

        class Handler(http.server.BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, fmt, *args):
                pass

            def do_HEAD(self):
                self._route(head_only=True)

            def do_GET(self):
                self._route(head_only=False)

            def _route(self, head_only=False):
                # 1. Rewritten HLS playlist: /hls/<videoId>.m3u8
                m_hls = re.match(r"^/hls/([A-Za-z0-9_-]{11})\.m3u8(?:\?.*)?$", self.path)
                if m_hls:
                    self._serve_hls_playlist(m_hls.group(1), head_only=head_only)
                    return

                # 2. Individual HLS segment: /seg/<videoId>/<idx>.aac
                m_seg = re.match(r"^/seg/([A-Za-z0-9_-]{11})/(\d+)\.aac(?:\?.*)?$", self.path)
                if m_seg:
                    self._serve_hls_segment(m_seg.group(1), int(m_seg.group(2)), head_only=head_only)
                    return

                # 3. Direct local file or DASH stream: /stream/<videoId>
                m_st = re.match(r"^/stream/([A-Za-z0-9_-]{11})(?:\?.*)?$", self.path)
                if m_st:
                    self._serve_stream(m_st.group(1), head_only=head_only)
                    return

                self.send_error(404, "Not found")

            def _serve_hls_playlist(self, video_id, head_only=False):
                quality = proxy.storage.get_setting("quality", "high")
                try:
                    info = proxy.client.resolve_audio_stream(video_id, quality=quality)
                except Exception as e:
                    self.send_error(502, f"Resolve failed: {e}")
                    return

                if info.get("mode") != "hls" or not info.get("hlsPlaylist"):
                    self.send_error(404, "No HLS playlist for track")
                    return

                if not head_only:
                    proxy.cache_in_background(video_id, to_offline=False)

                # Rewrite remote segment URLs to clean local loopback URLs
                out_lines = []
                seg_idx = 0
                for line in info["hlsPlaylist"].splitlines():
                    s = line.strip()
                    if s.startswith("http"):
                        out_lines.append(f"http://127.0.0.1:{proxy.port}/seg/{video_id}/{seg_idx}.aac")
                        seg_idx += 1
                    else:
                        out_lines.append(line)
                body = ("\n".join(out_lines) + "\n").encode("utf-8")

                self.send_response(200)
                self.send_header("Content-Type", "application/vnd.apple.mpegurl")
                self.send_header("Content-Length", str(len(body)))
                self.send_header("Connection", "close")
                self.end_headers()
                if not head_only:
                    try:
                        self.wfile.write(body)
                    except (BrokenPipeError, ConnectionResetError):
                        pass

            def _serve_hls_segment(self, video_id, seg_idx, head_only=False):
                quality = proxy.storage.get_setting("quality", "high")
                try:
                    info = proxy.client.resolve_audio_stream(video_id, quality=quality)
                except Exception as e:
                    self.send_error(502, str(e))
                    return

                segs = info.get("hlsSegments", [])
                if seg_idx < 0 or seg_idx >= len(segs):
                    self.send_error(404, "Segment out of range")
                    return

                req = urllib.request.Request(
                    segs[seg_idx],
                    headers={"User-Agent": info["userAgent"]},
                    method="HEAD" if head_only else "GET",
                )
                try:
                    with urllib.request.urlopen(req, timeout=15) as resp:
                        data = b"" if head_only else resp.read()
                        self.send_response(200)
                        self.send_header("Content-Type", "audio/aac")
                        self.send_header("Content-Length", str(len(data)) if not head_only else resp.headers.get("Content-Length", "0"))
                        self.send_header("Connection", "close")
                        self.end_headers()
                        if not head_only:
                            self.wfile.write(data)
                except (BrokenPipeError, ConnectionResetError):
                    pass
                except urllib.error.HTTPError as e:
                    self.send_error(e.code, str(e.reason))
                except Exception as e:
                    self.send_error(502, str(e))

            def _serve_stream(self, video_id, head_only=False):
                local_path = proxy.storage.find_local_audio(video_id)
                if local_path is not None:
                    self._serve_file(local_path, head_only=head_only)
                    return

                quality = proxy.storage.get_setting("quality", "high")
                try:
                    info = proxy.client.resolve_audio_stream(video_id, quality=quality)
                    total = proxy._probe_content_length(info)
                except Exception as e:
                    self.send_error(502, f"Stream resolve failed: {e}")
                    return

                if total <= 0:
                    self.send_error(502, "Unknown stream length")
                    return

                if not head_only:
                    proxy.cache_in_background(video_id, to_offline=False)

                self._serve_remote_chunked(video_id, quality, info, total, head_only=head_only)

            def _parse_range(self, total):
                range_hdr = self.headers.get("Range")
                if not range_hdr:
                    return 200, 0, total - 1
                rm = re.match(r"bytes=(\d*)-(\d*)", range_hdr)
                if not rm:
                    return 200, 0, total - 1
                s_str, e_str = rm.group(1), rm.group(2)
                if s_str and e_str:
                    start, end = int(s_str), min(int(e_str), total - 1)
                elif s_str:
                    start, end = int(s_str), total - 1
                elif e_str:
                    suffix = int(e_str)
                    start, end = max(0, total - suffix), total - 1
                else:
                    return 200, 0, total - 1
                if start >= total or start > end:
                    return 416, start, end
                return 206, start, end

            def _serve_file(self, path: Path, head_only=False):
                total = path.stat().st_size
                status, start, end = self._parse_range(total)
                if status == 416:
                    self.send_response(416)
                    self.send_header("Content-Range", f"bytes */{total}")
                    self.end_headers()
                    return

                length = end - start + 1
                ctype = "audio/aac" if path.suffix.lower() == ".aac" else "audio/mp4"
                self.send_response(status)
                self.send_header("Content-Type", ctype)
                self.send_header("Accept-Ranges", "bytes")
                self.send_header("Content-Length", str(length))
                if status == 206:
                    self.send_header("Content-Range", f"bytes {start}-{end}/{total}")
                self.send_header("Connection", "close")
                self.end_headers()
                if head_only:
                    return

                try:
                    with open(path, "rb") as f:
                        f.seek(start)
                        remaining = length
                        while remaining > 0:
                            chunk = f.read(min(65536, remaining))
                            if not chunk:
                                break
                            self.wfile.write(chunk)
                            remaining -= len(chunk)
                except (BrokenPipeError, ConnectionResetError):
                    pass

            def _serve_remote_chunked(self, video_id, quality, info, total, head_only=False):
                status, start, end = self._parse_range(total)
                if status == 416:
                    self.send_response(416)
                    self.send_header("Content-Range", f"bytes */{total}")
                    self.end_headers()
                    return

                length = end - start + 1
                self.send_response(status)
                self.send_header("Content-Type", info.get("mimeType", "audio/mp4"))
                self.send_header("Accept-Ranges", "bytes")
                self.send_header("Content-Length", str(length))
                if status == 206:
                    self.send_header("Content-Range", f"bytes {start}-{end}/{total}")
                self.send_header("Connection", "close")
                self.end_headers()
                if head_only:
                    return

                pos = start
                try:
                    while pos <= end:
                        chunk_end = min(pos + CHUNK_BYTES - 1, end)
                        with proxy._fetch_bounded_chunk(info, pos, chunk_end) as resp:
                            while True:
                                buf = resp.read(65536)
                                if not buf:
                                    break
                                self.wfile.write(buf)
                                pos += len(buf)
                        if pos <= chunk_end:
                            break
                except (BrokenPipeError, ConnectionResetError, urllib.error.HTTPError):
                    pass

        self._server = _ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self._port = self._server.server_address[1]
        self._thread = threading.Thread(target=self._server.serve_forever, daemon=True)
        self._thread.start()
        return self._port

    def stream_url(self, video_id, use_hls=False):
        if self._port == 0:
            self.start()
        if use_hls:
            return f"http://127.0.0.1:{self._port}/hls/{video_id}.m3u8"
        return f"http://127.0.0.1:{self._port}/stream/{video_id}"

    def cache_in_background(self, video_id, to_offline=False):
        if to_offline and self.storage.is_offline(video_id):
            if self.on_download_event:
                self.on_download_event(video_id, "done")
            return
        if not to_offline and self.storage.find_local_audio(video_id) is not None:
            return

        if to_offline:
            existing = self.storage.find_local_audio(video_id)
            if existing is not None:
                dest = self.storage.offline_path(video_id, ext=existing.suffix)
                try:
                    shutil.copy2(existing, dest)
                    if self.on_download_event:
                        self.on_download_event(video_id, "done")
                    return
                except OSError:
                    pass

        key = (video_id, to_offline)
        with self._dl_lock:
            if key in self._active_downloads:
                return
            self._active_downloads.add(key)

        def _worker():
            tmp = None
            try:
                if to_offline and self.on_download_event:
                    self.on_download_event(video_id, "downloading")
                quality = self.storage.get_setting("quality", "high")
                info = self.client.resolve_audio_stream(video_id, quality=quality)

                if info.get("mode") == "hls":
                    dest = self.storage.offline_path(video_id, ".aac") if to_offline else self.storage.cache_path(video_id, ".aac")
                    tmp = dest.with_suffix(".part")
                    ua = info["userAgent"]
                    with open(tmp, "wb") as out:
                        for seg_url in info["hlsSegments"]:
                            req = urllib.request.Request(seg_url, headers={"User-Agent": ua})
                            with urllib.request.urlopen(req, timeout=15) as r:
                                out.write(_strip_id3v2(r.read()))
                else:
                    dest = self.storage.offline_path(video_id, ".m4a") if to_offline else self.storage.cache_path(video_id, ".m4a")
                    tmp = dest.with_suffix(".part")
                    total = self._probe_content_length(info)
                    if total <= 0:
                        raise RuntimeError("Unknown stream length")
                    pos = 0
                    with open(tmp, "wb") as out:
                        while pos < total:
                            chunk_end = min(pos + CHUNK_BYTES - 1, total - 1)
                            with self._fetch_bounded_chunk(info, pos, chunk_end) as resp:
                                while True:
                                    buf = resp.read(65536)
                                    if not buf:
                                        break
                                    out.write(buf)
                                    pos += len(buf)

                if tmp and tmp.exists() and tmp.stat().st_size > 4096:
                    tmp.replace(dest)
                    if not to_offline:
                        self.storage.enforce_cache_limit()
                    if to_offline and self.on_download_event:
                        self.on_download_event(video_id, "done")
                else:
                    raise RuntimeError("Empty audio download")
            except Exception:
                if tmp and tmp.exists():
                    try:
                        tmp.unlink()
                    except OSError:
                        pass
                if to_offline and self.on_download_event:
                    self.on_download_event(video_id, "error")
            finally:
                with self._dl_lock:
                    self._active_downloads.discard(key)

        threading.Thread(target=_worker, daemon=True).start()
