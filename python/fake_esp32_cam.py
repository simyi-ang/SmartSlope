"""Fake ESP32-CAM for testing the real camera pipeline without hardware.

It serves a JPEG at http://127.0.0.1:8090/capture exactly like the ESP32-CAM snapshot URL,
so python/live_camera_bridge.py can capture it, upload it to Supabase Storage, insert the
camera_frames row and ask Gemini to judge it – the same path a real photo takes.

Usage (from the project root):
    python python/fake_esp32_cam.py path\\to\\photo.jpg        # always this photo
    python python/fake_esp32_cam.py path\\to\\folder           # the NEWEST .jpg in the folder

With a folder you can change what the "camera sees" while everything runs: copy another
JPG into the folder and the next capture uses it. Every capture is re-encoded as a fresh,
complete JPEG under 2 MB with the time stamped in the corner (like a real camera overlay).
"""
import io
import sys
import time
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from PIL import Image, ImageDraw

SOURCE = Path(sys.argv[1] if len(sys.argv) > 1 else '.').resolve()
PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 8090


def current_photo():
    if SOURCE.is_file():
        return SOURCE
    photos = [p for p in SOURCE.glob('*') if p.suffix.lower() in ('.jpg', '.jpeg', '.png', '.webp')]
    if not photos:
        raise FileNotFoundError(f'No .jpg/.png/.webp photos in {SOURCE}')
    return max(photos, key=lambda p: p.stat().st_mtime)


def snapshot():
    path = current_photo()
    img = Image.open(path).convert('RGB')
    img.thumbnail((1280, 960))
    draw = ImageDraw.Draw(img)
    text = 'ESP32-CAM (simulated)  ' + datetime.now().strftime('%Y-%m-%d %H:%M:%S')
    draw.rectangle([0, img.height - 22, img.width, img.height], fill=(0, 0, 0))
    draw.text((8, img.height - 18), text, fill=(255, 255, 255))
    for quality in (85, 75, 65, 55):
        buf = io.BytesIO()
        img.save(buf, 'JPEG', quality=quality)
        if buf.tell() < 1_900_000:
            return buf.getvalue(), path.name
    raise ValueError('Photo too large even after compression')


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.split('?')[0] not in ('/capture', '/'):
            self.send_error(404)
            return
        try:
            data, name = snapshot()
        except Exception as error:  # report clearly instead of crashing the bridge
            self.send_error(500, str(error))
            return
        self.send_response(200)
        self.send_header('Content-Type', 'image/jpeg')
        self.send_header('Content-Length', str(len(data)))
        self.send_header('Cache-Control', 'no-store')
        self.end_headers()
        self.wfile.write(data)
        print(time.strftime('%H:%M:%S'), 'served', name, f'{len(data) // 1024} KB', flush=True)

    def log_message(self, *args):
        pass


if __name__ == '__main__':
    print(f'Fake ESP32-CAM serving {SOURCE}')
    print(f'Snapshot URL: http://127.0.0.1:{PORT}/capture   (Ctrl+C to stop)')
    ThreadingHTTPServer(('127.0.0.1', PORT), Handler).serve_forever()
