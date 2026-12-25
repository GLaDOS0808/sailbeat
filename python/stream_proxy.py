"""Local loopback HTTP Range proxy & background offline cacher for SailBeat.

YouTube's IOS DASH CDN requires bounded byte-range requests (e.g. 512 KB chunks)
and rejects HEAD or unbounded GET / `bytes=0-` with HTTP 403. This local proxy
presents a clean, standard HTTP/1.1 Range-capable audio/mp4 endpoint to
QtMultimedia/GStreamer while fetching remote audio in bounded chunks (or serving
instantaneously from local cache/offline .m4a files).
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

CHUNK_BYTES = 512 * 1024  # 512 KB bounded Range requests (avoids YouTube 403)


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
        """Fetch an exact inclusive byte range [start, end] from GoogleVideo."""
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
        # Probe total length via a tiny bounded Range request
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
                self._serve(head_only=True)

            def do_GET(self):
                self._serve(head_only=False)

            def _serve(self, head_only=False):
                m = re.match(r"^/stream/([A-Za-z0-9_-]{11})(?:\?.*)?$", self.path)
                if not m:
                    self.send_error(404, "Not found")
                    return
                video_id = m.group(1)

                # 1. Serve immediately from local offline or cache file if present
                local_path = proxy.storage.find_local_audio(video_id)
                if local_path is not None:
                    self._serve_file(local_path, head_only=head_only)
                    return

                # 2. Resolve InnerTube stream metadata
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
                self.send_response(status)
                self.send_header("Content-Type", "audio/mp4")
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
                retried = False
                try:
                    while pos <= end:
                        chunk_end = min(pos + CHUNK_BYTES - 1, end)
                        try:
                            resp = proxy._fetch_bounded_chunk(info, pos, chunk_end)
                        except urllib.error.HTTPError as e:
                            if e.code == 403 and not retried:
                                retried = True
                                proxy.client._stream_cache.pop((video_id, quality), None)
                                info = proxy.client.resolve_audio_stream(video_id, quality=quality)
                                continue
                            break
                        try:
                            while True:
                                buf = resp.read(65536)
                                if not buf:
                                    break
                                self.wfile.write(buf)
                                pos += len(buf)
                        finally:
                            resp.close()
                        if pos <= chunk_end:
                            break
                except (BrokenPipeError, ConnectionResetError):
                    pass

        self._server = _ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self._port = self._server.server_address[1]
        self._thread = threading.Thread(target=self._server.serve_forever, daemon=True)
        self._thread.start()
        return self._port

    def stream_url(self, video_id):
        if self._port == 0:
            self.start()
        return f"http://127.0.0.1:{self._port}/stream/{video_id}"

    def cache_in_background(self, video_id, to_offline=False):
        dest = self.storage.offline_path(video_id) if to_offline else self.storage.cache_path(video_id)
        if dest.exists() and dest.stat().st_size > 1024:
            if to_offline and self.on_download_event:
                self.on_download_event(video_id, "done")
            return

        if to_offline:
            cached = self.storage.cache_path(video_id)
            if cached.exists() and cached.stat().st_size > 1024:
                try:
                    shutil.copy2(cached, dest)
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
            tmp = dest.with_suffix(".part")
            try:
                if to_offline and self.on_download_event:
                    self.on_download_event(video_id, "downloading")
                quality = self.storage.get_setting("quality", "high")
                info = self.client.resolve_audio_stream(video_id, quality=quality)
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

                if tmp.exists() and tmp.stat().st_size >= total:
                    tmp.replace(dest)
                    if not to_offline:
                        self.storage.enforce_cache_limit()
                    if to_offline and self.on_download_event:
                        self.on_download_event(video_id, "done")
                else:
                    raise RuntimeError("Incomplete audio download")
            except Exception:
                if tmp.exists():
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
