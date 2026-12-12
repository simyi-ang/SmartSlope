"""Serve the SmartSlope web resources locally without installing dependencies."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import argparse

parser = argparse.ArgumentParser()
parser.add_argument("--port", type=int, default=8080)
args = parser.parse_args()

class SmartSlopeHandler(SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/":
            self.send_response(302)
            self.send_header("Location", "/operations/")
            self.end_headers()
            return
        super().do_GET()

web = Path(__file__).resolve().parent / "web"
handler = partial(SmartSlopeHandler, directory=str(web))
with ThreadingHTTPServer(("127.0.0.1", args.port), handler) as server:
    print(f"SmartSlope console: http://127.0.0.1:{args.port}/operations/", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
