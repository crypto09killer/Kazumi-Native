"""Serve only the generated HLS fixture on loopback, observe the debug simulator, then stop."""
import http.server
import pathlib
import subprocess
import sys
import threading
import time

root = pathlib.Path(".builds/hls")
files = {"/" + p.name: p for p in root.glob("*") if p.suffix in {".m4s", ".mp4", ".m3u8"}}
observed = {}
done = threading.Event()


class Fixture(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        path = files.get(self.path)
        if not path:
            self.send_error(404)
            return
        data = path.read_bytes()
        agent_ok = self.headers.get("User-Agent", "") == "KazumiNative-Fixture/1.0"
        observed[path.name] = agent_ok
        print(path.name, "custom user-agent:", agent_ok, flush=True)
        self.send_response(200)
        self.send_header("Content-Type", "application/vnd.apple.mpegurl" if path.suffix == ".m3u8" else "video/mp4")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)
        if "Dusk.m3u8" in observed and "init.mp4" in observed and len(observed) >= 5:
            done.set()


with http.server.ThreadingHTTPServer(("127.0.0.1", 18374), Fixture) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    device = sys.argv[1]
    subprocess.run(["xcrun", "simctl", "launch", "--terminate-running-process", device, "app.kazuminative.viewer",
                    "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "-diagnostics", "-fixtureHLS"], check=True)
    ok = done.wait(timeout=35)
    time.sleep(4)
    subprocess.run(["xcrun", "simctl", "io", device, "screenshot", ".builds/HLS.png"], check=True)
    server.shutdown()
    print("Seen", len(observed), "files. Header forwarded to all observed requests:", ok and all(observed.values()))
    if not ok or not all(observed.values()):
        raise SystemExit(1)
