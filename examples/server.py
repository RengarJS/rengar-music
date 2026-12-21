"""Run with python3 examples/server.py on the same computer as the app."""
import io
import json
import math
import struct
import wave
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

manifest = Path(__file__).with_name("plugin.json").read_bytes()
audio = io.BytesIO()
with wave.open(audio, "wb") as wav:
    wav.setparams((1, 2, 16000, 0, "NONE", "NONE"))
    wav.writeframes(b"".join(struct.pack("<h", int(1000 * math.sin(2 * math.pi * 440 * i / 16000)))
                             for i in range(16000 * 5)))

song = {"id": "a4", "title": "440 Hz", "artists": ["测试音"], "durationMs": 5000}
playlist = {"id": "demo", "title": "音高练习", "trackCount": 1}
pages = {
    "search": [song], "playlist.search": [playlist], "playlist.categories": [],
    "playlist.list": [playlist], "playlist.detail": [song],
    "rank.list": [{"id": "top", "title": "测试榜"}], "rank.detail": [song],
}


class Handler(BaseHTTPRequestHandler):
    def send(self, data, mime="application/json", status=200, span=None):
        self.send_response(status)
        if span:
            self.send_header("Content-Range", span)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/plugin.json":
            return self.send(manifest)
        if self.path != "/tone.wav":
            return self.send_error(404)
        data = audio.getvalue()
        if "Range" in self.headers:
            import re
            match = re.fullmatch(r"bytes=(\d+)-(\d*)", self.headers["Range"])
            if not match:
                return self.send_error(416)
            start = int(match[1])
            end = min(int(match[2] or len(data)), len(data) - 1)
            if start > end:
                return self.send_error(416)
            return self.send(data[start:end+1], "audio/wav", 206,
                             f"bytes {start}-{end}/{len(data)}")
        self.send(data, "audio/wav")

    def do_POST(self):
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if self.path != "/api" or not 0 < length <= 65536:
                return self.send_error(400)
            request = json.loads(self.rfile.read(length))
            if request["apiVersion"] != 1 or request["provider"] != "tone":
                return self.send_error(400)
            action = request["action"]
            if action == "music.resolve":
                result = {"url": "http://127.0.0.1:8765/tone.wav"}
            elif action == "lyrics.get":
                result = {"lines": [{"startTimeMs": 0, "text": "A4"},
                                    {"startTimeMs": 2500, "text": "440 Hz"}]}
            else:
                result = {"items": pages[action]}
        except (KeyError, TypeError, ValueError):
            return self.send_error(400)
        self.send(json.dumps(result).encode())


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 8765), Handler).serve_forever()
