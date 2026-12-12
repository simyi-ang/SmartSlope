#!/usr/bin/env python3
"""Fake ESP32-CAM – test the live AI CCTV and the photo bridge with no hardware.

Behaves like firmware/CameraStream/CameraStream.ino:
    http://localhost:8090/capture   one JPEG          (python/live_camera_bridge.py → CAMERA_CAPTURE_URL)
    http://localhost:8090/stream    MJPEG live video  (CCTV panel → ESP32-CAM stream)
    http://localhost:8090/health    "ok"
    http://localhost:8090/          control page: rain, landslide, freeze, camera off
Same multipart MJPEG format and the same Access-Control-Allow-Origin header as the real camera, so the app
cannot tell the difference. (The real camera uses port 80 + 81; here one port serves everything.)

Picture sources (--source):
    photo    a real photo with people and motorbikes (web/photo_examples/crossing.webp) – the REAL AI detects them.
             Slight camera shake + sensor noise make every frame different, like a real camera.   [default]
    webcam   your laptop webcam through the fake camera (needs: pip install opencv-python)
    video    a video file, looped:  --source video --file traffic.mp4      (needs opencv-python)
    url      RELAY ANY OTHER CAMERA (phone camera app, RTSP / HTTP IP camera, another MJPEG stream):
             --url http://192.168.1.20:8080/video     (Android "IP Webcam")
             --url rtsp://user:pass@192.168.1.30:554/stream1   (Tapo / Hikvision / Dahua IP cameras)
             The relay adds the CORS header, so the AI works even if that camera does not send it. (needs opencv-python)
    synthetic a drawn slope and road with moving shapes – tests the connection only (drawings are not real objects)

Run:   python fake_esp32cam.py                      then in SmartSlope: ESP32-CAM stream → http://localhost:8090/stream
       python fake_esp32cam.py --source webcam --port 8095
       python fake_esp32cam.py --no-cors             (tests the 'view only' warning)
Only Pillow is required for photo / synthetic.
"""
import argparse
import io
import math
import os
import random
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter

W, H = 640, 480
HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_PHOTO = os.path.join(HERE, '..', 'web', 'photo_examples', 'crossing.webp')


class Effects:
    """Operator-controlled conditions applied to every source (set from the control page)."""

    def __init__(self):
        self.rain = 0.0            # 0..1 – darker, greyer, rain streaks (tests 'Slope wet')
        self.slide_t0 = None       # landslide start time – debris grows over 15 s (tests 'Slope change')
        self.flood_t0 = None       # muddy water rises over the road over 10 s (tests ROAD_FLOOD → flood in the twin)
        self.quake_until = 0.0     # whole picture shakes (tests CAMERA_SHAKE → earthquake, with the vibration sensor)
        self.rocks = False         # rocks / debris on the road (tests ROAD_OBSTRUCTION → rockfall)
        self.tree = False          # fallen tree across the road (tests ROAD_OBSTRUCTION → fallen_tree)
        self.fire = False          # flames + smoke on the hillside (tests FIRE → wildfire)
        self.fog = False           # fog / haze (tests weather → fog)
        self.night = False         # night (tests night lighting in the twin)
        self.freeze_until = 0.0    # stream stalls: connection open, no new frames (tests the watchdog)
        self.down_until = 0.0      # camera off: connections refused (tests OFFLINE + auto-reconnect)
        self.lock = threading.Lock()

    def status(self):
        now = time.time()
        return {'rain': self.rain, 'landslide': self.slide_t0 is not None, 'flood': self.flood_t0 is not None,
                'quake_s': max(0, round(self.quake_until - now)), 'rocks': self.rocks, 'tree': self.tree, 'fire': self.fire, 'fog': self.fog, 'night': self.night,
                'frozen_s': max(0, round(self.freeze_until - now)), 'off_s': max(0, round(self.down_until - now))}


FX = Effects()


# ------------------------------------------------------------------ sources
class PhotoSource:
    def __init__(self, path):
        im = Image.open(path).convert('RGB')
        r = W / H
        w, h = im.size
        if w / h > r:
            nw = int(h * r)
            im = im.crop(((w - nw) // 2, 0, (w - nw) // 2 + nw, h))
        else:
            nh = int(w / r)
            im = im.crop((0, (h - nh) // 2, w, (h - nh) // 2 + nh))
        self.base = im.resize((W + 24, H + 18), Image.LANCZOS)   # margin for camera shake
        self.t0 = time.time()

    def frame(self):
        t = time.time() - self.t0
        dx = int(12 + 1.5 * math.sin(t * 0.3) + random.uniform(-.8, .8))   # very slight drift, like a steady pole
        dy = int(9 + 1.0 * math.cos(t * 0.25) + random.uniform(-.8, .8))
        return self.base.crop((dx, dy, dx + W, dy + H))


class CvSource:
    def __init__(self, arg, loop):
        try:
            import cv2  # noqa: PLC0415
        except ImportError:
            raise SystemExit('This source needs OpenCV:  pip install opencv-python')
        self.cv2, self.arg, self.loop = cv2, arg, loop
        self.cap = cv2.VideoCapture(arg)
        self.retry_at = 0.0
        if not self.cap.isOpened():
            name = 'webcam' if arg == 0 else str(arg).split('@')[-1]   # hide user:password of rtsp:// addresses
            raise SystemExit(f'Cannot open {name} – check the address, that the camera is on the same network, and its user / password')
        self.cap.set(cv2.CAP_PROP_FRAME_WIDTH, W)
        self.cap.set(cv2.CAP_PROP_FRAME_HEIGHT, H)
        self.last = Image.new('RGB', (W, H))

    def frame(self):
        ok, f = self.cap.read()
        if not ok and self.loop:
            self.cap.set(self.cv2.CAP_PROP_POS_FRAMES, 0)
            ok, f = self.cap.read()
        if not ok:
            # a live camera dropped: send NOTHING (SmartSlope's watchdog then shows OFFLINE, never a frozen old picture)
            if isinstance(self.arg, str) and time.time() >= self.retry_at:
                self.retry_at = time.time() + 3
                self.cap.release()
                self.cap = self.cv2.VideoCapture(self.arg)
            return None
        f = self.cv2.cvtColor(self.cv2.resize(f, (W, H)), self.cv2.COLOR_BGR2RGB)
        self.last = Image.fromarray(f)
        return self.last


class SyntheticSource:
    """Drawn scene – only for connection / watchdog tests (the AI will not see real objects here)."""

    def __init__(self):
        self.t0 = time.time()
        rnd = random.Random(7)
        self.bg = Image.new('RGB', (W, H), (150, 190, 225))
        d = ImageDraw.Draw(self.bg)
        d.polygon([(0, 20), (W, 20), (W, 230), (0, 290)], fill=(88, 110, 60))
        for _ in range(500):
            x, y, r = rnd.randint(0, W), rnd.randint(25, 270), rnd.randint(3, 9)
            d.rectangle([x, y, x + r, y + r], fill=(rnd.randint(60, 130), rnd.randint(80, 140), rnd.randint(35, 70)))
        d.polygon([(0, 300), (W, 240), (W, H), (0, H)], fill=(65, 66, 72))
        for i in range(0, W, 60):
            d.line([(i, 395 - i * 0.09), (i + 30, 395 - (i + 30) * 0.09)], fill=(240, 240, 240), width=3)

    def frame(self):
        t = time.time() - self.t0
        im = self.bg.copy()
        d = ImageDraw.Draw(im)
        for k, (lane, speed, col) in enumerate([(370, 90, (200, 30, 30)), (440, -120, (30, 80, 200))]):
            x = (t * speed + k * 300) % (W + 200) - 100
            if speed < 0:
                x = W - x
            d.rounded_rectangle([x, lane - 40, x + 110, lane], 8, fill=col)
            d.ellipse([x + 12, lane - 12, x + 32, lane + 8], fill=(20, 20, 20))
            d.ellipse([x + 78, lane - 12, x + 98, lane + 8], fill=(20, 20, 20))
        return im


# ------------------------------------------------------------------ effects + encoder
def apply_effects(im):
    im = im.copy()
    now = time.time()
    if FX.rain > 0:
        im = ImageEnhance.Brightness(im).enhance(1 - 0.45 * FX.rain)
        im = ImageEnhance.Color(im).enhance(1 - 0.5 * FX.rain)
        d = ImageDraw.Draw(im)
        for _ in range(int(220 * FX.rain)):
            x, y = random.randint(0, W), random.randint(0, H)
            d.line([(x, y), (x - 4, y + 16)], fill=(205, 210, 220), width=1)
    if FX.slide_t0 is not None:
        k = min(1.0, (now - FX.slide_t0) / 15)   # debris grows over 15 s
        d = ImageDraw.Draw(im)
        rnd = random.Random(3)
        top, bottom = 60, 60 + int(260 * k)
        d.polygon([(200, top), (360, top + 10), (420 + 60 * k, bottom), (150 - 40 * k, bottom + 10)], fill=(118, 78, 44))
        for _ in range(int(160 * k)):
            x, y = rnd.randint(150, 470), rnd.randint(top, max(top + 1, bottom))
            r = rnd.randint(4, 14)
            d.ellipse([x, y, x + r, y + r], fill=(rnd.randint(80, 140), rnd.randint(60, 90), rnd.randint(40, 60)))
    if FX.tree:   # trunk across both lanes + leafy crown
        d = ImageDraw.Draw(im)
        d.line([(40, int(H * .80)), (600, int(H * .70))], fill=(92, 62, 36), width=18)
        rnd = random.Random(5)
        for _ in range(130):
            x, y, r = rnd.randint(200, 630), rnd.randint(int(H * .66), int(H * .92)), rnd.randint(16, 38)
            d.ellipse([x, y, x + r, y + r * .8], fill=(rnd.randint(30, 60), rnd.randint(110, 160), rnd.randint(30, 60)))
    if FX.fire:   # flickering flames + smoke on the hillside
        d = ImageDraw.Draw(im)
        for _ in range(40):
            x, y = random.randint(150, 470), random.randint(90, 230)
            r = random.randint(10, 26)
            d.ellipse([x, y, x + r, y + r * 1.6], fill=(255, random.randint(110, 190), random.randint(10, 60)))
        for _ in range(25):
            x, y = random.randint(150, 500), random.randint(20, 120)
            r = random.randint(20, 50)
            d.ellipse([x, y, x + r, y + r], fill=(90, 88, 86))
    if FX.rocks:
        d = ImageDraw.Draw(im)
        rnd = random.Random(11)
        for _ in range(45):
            x, y, r = rnd.randint(60, 580), rnd.randint(int(H * .64), H - 45), rnd.randint(20, 44)
            c = rnd.randint(85, 130)
            d.ellipse([x, y, x + r * 1.4, y + r], fill=(c, c - 8, c - 18), outline=(50, 45, 40))
    if FX.flood_t0 is not None:
        k = min(1.0, (now - FX.flood_t0) / 10)   # water rises over 10 s
        top = int(H - (H * .36) * k)   # stays on the road (lower part of the picture)
        water = Image.new('RGB', (W, H - top), (150, 110, 66))
        dw = ImageDraw.Draw(water)
        for i in range(60):   # ripples moving with the current
            y = random.randint(0, max(1, H - top - 1)); x = (i * 53 + int(now * 40)) % W
            dw.line([(x, y), (x + 40, y + 2)], fill=(176, 136, 90), width=2)
        im.paste(Image.blend(im.crop((0, top, W, H)), water, 0.85), (0, top))
    if now < FX.quake_until:   # shake: shift the whole picture a different way every frame
        dx, dy = random.randint(-16, 16), random.randint(-12, 12)
        shaken = Image.new('RGB', (W, H), (0, 0, 0))
        shaken.paste(im.filter(ImageFilter.BoxBlur(1)), (dx, dy))
        im = shaken
    if FX.fog:
        im = Image.blend(im, Image.new('RGB', (W, H), (205, 207, 210)), 0.72)
    if FX.night:
        im = ImageEnhance.Brightness(im).enhance(0.13)
        im = Image.blend(im, Image.new('RGB', (W, H), (5, 10, 30)), 0.2)
    # sensor noise – a real camera never sends two identical frames
    d = ImageDraw.Draw(im)
    for _ in range(300):
        x, y = random.randint(0, W - 1), random.randint(0, H - 1)
        v = random.randint(-18, 18)
        p = im.getpixel((x, y))
        d.point((x, y), fill=tuple(max(0, min(255, c + v)) for c in p))
    stamp = time.strftime('%Y-%m-%d %H:%M:%S') + '  FAKE ESP32-CAM'
    d.rectangle([0, H - 18, 7 * len(stamp) + 8, H], fill=(0, 0, 0))
    d.text((4, H - 15), stamp, fill=(255, 255, 255))
    return im


class Producer(threading.Thread):
    def __init__(self, source, fps):
        super().__init__(daemon=True)
        self.source, self.dt = source, 1 / fps
        self.jpeg, self.seq = None, 0
        self.cond = threading.Condition()

    def run(self):
        while True:
            t = time.time()
            if t >= FX.freeze_until:
                try:
                    src = self.source.frame()
                    if src is None:   # camera dropped – no frame
                        time.sleep(0.2)
                        continue
                    im = apply_effects(src)
                    buf = io.BytesIO()
                    im.save(buf, 'JPEG', quality=80)
                    with self.cond:
                        self.jpeg, self.seq = buf.getvalue(), self.seq + 1
                        self.cond.notify_all()
                except Exception as e:  # noqa: BLE001 – keep streaming
                    print('frame error:', e)
            time.sleep(max(0.0, self.dt - (time.time() - t)))


CONTROL_PAGE = """<!doctype html><meta name=viewport content="width=device-width,initial-scale=1"><title>Fake ESP32-CAM</title>
<style>body{font:15px system-ui;margin:20px;max-width:760px}button{font:600 14px system-ui;padding:9px 14px;margin:4px;border-radius:9px;border:0;background:#4c3b8f;color:#fff;cursor:pointer}
img{width:100%;max-width:640px;border-radius:10px;background:#000}code{background:#eee;padding:2px 5px;border-radius:5px}#s{font-weight:700}</style>
<h2>📷 Fake ESP32-CAM <small style="font-weight:400">· source: %SOURCE%</small></h2>
<p>In SmartSlope → Digital Twin → CCTV → <b>ESP32-CAM stream</b>: <code>%STREAM%</code> · photo bridge: <code>CAMERA_CAPTURE_URL=%CAPTURE%</code></p>
<img src="/stream">
<p><button onclick="c('rain=0.8')">🌧 Heavy rain</button><button onclick="c('rain=0')">☀ Dry</button>
<button onclick="c('slide=1')">⛰ Landslide</button><button onclick="c('flood=1')">🌊 Flood</button>
<button onclick="c('quake=25')">🌍 Earthquake 25 s</button><button onclick="c('rocks=1')">🪨 Rocks on road</button>
<button onclick="c('tree=1')">🌳 Fallen tree</button><button onclick="c('fire=1')">🔥 Fire on slope</button><br>
<button onclick="c('fog=1')">🌫 Fog</button><button onclick="c('night=1')">🌙 Night</button><button onclick="c('freeze=20')">⏸ Freeze 20 s</button>
<button onclick="c('off=25')">🔌 Camera off 25 s</button><button onclick="c('reset=1')">↺ Reset</button></p>
<p id=s></p>
<p>Tip: lock the baseline in SmartSlope while it is dry and calm, then try one incident at a time (↺ Reset between them).
The CCTV needs about 3 analyses (≈ 3 s) to confirm an incident; the twin then shows it and ▶ replays it in 3D.
<b>Earthquake</b> counts as an earthquake in the twin only when the vibration sensor is also high (≥ 40/60 s) – otherwise it is treated as wind.
For <b>flood</b> use <code>--source synthetic</code>: the default photo already shows a flood, so nothing new appears.
<b>Animals, people and vehicles</b> need real pictures for the real AI: the default photo has people and motorbikes; for animals use
<code>--file your_dog_photo.jpg</code>, <code>--source video --file clip.mp4</code> or <code>--source webcam</code> with a pet.
<b>Freeze</b> = the stream stalls (watchdog → RECONNECTING). <b>Camera off</b> = connection refused (→ OFFLINE, then back to LIVE by itself).</p>
<script>async function c(q){const r=await fetch('/control?'+q);document.getElementById('s').textContent=JSON.stringify(await r.json())}
setInterval(()=>c(''),3000)</script>"""


def make_handler(producer, cors, port, source_name):
    class H(BaseHTTPRequestHandler):
        protocol_version = 'HTTP/1.1'

        def log_message(self, fmt, *a):
            pass

        def hdrs(self, ctype, length=None):
            self.send_response(200)
            self.send_header('Content-Type', ctype)
            if cors:
                self.send_header('Access-Control-Allow-Origin', '*')
            self.send_header('Cache-Control', 'no-store')
            if length is not None:
                self.send_header('Content-Length', str(length))
            self.end_headers()

        def do_GET(self):
            u = urlparse(self.path)
            if u.path == '/control':
                q = {k: v[0] for k, v in parse_qs(u.query).items()}
                with FX.lock:
                    if 'rain' in q:
                        FX.rain = max(0.0, min(1.0, float(q['rain'])))
                    if 'slide' in q:
                        FX.slide_t0 = time.time()
                    if 'freeze' in q:
                        FX.freeze_until = time.time() + float(q['freeze'])
                    if 'off' in q:
                        FX.down_until = time.time() + float(q['off'])
                    if 'flood' in q:
                        FX.flood_t0 = time.time()
                    if 'quake' in q:
                        FX.quake_until = time.time() + float(q['quake'])
                    if 'rocks' in q:
                        FX.rocks = True
                    for k in ('tree', 'fire', 'fog', 'night'):
                        if k in q:
                            setattr(FX, k, q[k] != '0')
                    if 'reset' in q:
                        FX.rain, FX.slide_t0, FX.freeze_until, FX.down_until = 0.0, None, 0.0, 0.0
                        FX.flood_t0, FX.quake_until, FX.rocks = None, 0.0, False
                        FX.tree = FX.fire = FX.fog = FX.night = False
                body = str(FX.status()).replace("'", '"').replace('True', 'true').replace('False', 'false').encode()
                self.hdrs('application/json', len(body))
                self.wfile.write(body)
                return
            if u.path in ('/', '/index.html'):
                body = (CONTROL_PAGE.replace('%SOURCE%', source_name)
                        .replace('%STREAM%', f'http://localhost:{port}/stream')
                        .replace('%CAPTURE%', f'http://localhost:{port}/capture')).encode()
                self.hdrs('text/html; charset=utf-8', len(body))
                self.wfile.write(body)
                return
            if time.time() < FX.down_until:   # camera "unplugged"
                self.close_connection = True
                self.connection.close()
                return
            if u.path == '/health':
                self.hdrs('text/plain', 2)
                self.wfile.write(b'ok')
            elif u.path == '/capture':
                with producer.cond:
                    producer.cond.wait_for(lambda: producer.jpeg is not None, timeout=5)
                    j = producer.jpeg
                self.hdrs('image/jpeg', len(j))
                self.wfile.write(j)
            elif u.path == '/stream':
                self.close_connection = True
                self.hdrs('multipart/x-mixed-replace;boundary=smartslopeframe')
                seen = -1
                try:
                    while time.time() >= FX.down_until:
                        with producer.cond:
                            producer.cond.wait_for(lambda: producer.seq != seen, timeout=1)
                            if producer.seq == seen:
                                continue          # frozen – keep the socket open, send nothing (a real stall)
                            j, seen = producer.jpeg, producer.seq
                        self.wfile.write(b'--smartslopeframe\r\nContent-Type: image/jpeg\r\nContent-Length: '
                                         + str(len(j)).encode() + b'\r\n\r\n' + j + b'\r\n')
                        self.wfile.flush()
                except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError, OSError):
                    pass   # viewer closed the page / reconnected
            else:
                self.send_error(404)

    return H


def find_file(name):
    if '://' in str(name):
        return name   # a camera / web address, not a file
    """Accept a full path, or just a file name found in: current folder, project root, python/, web/photo_examples/,
    Downloads, Pictures or Desktop."""
    if os.path.isfile(name):
        return name
    home = os.path.expanduser('~')
    places = [os.getcwd(), os.path.join(HERE, '..'), HERE, os.path.join(HERE, '..', 'web', 'photo_examples'),
              os.path.join(home, 'Downloads'), os.path.join(home, 'Pictures'), os.path.join(home, 'Desktop'),
              os.path.join(home, 'OneDrive', 'Desktop'), os.path.join(home, 'OneDrive', 'Pictures')]
    for d in places:
        f = os.path.join(d, os.path.basename(name))
        if os.path.isfile(f):
            print(f'Using {os.path.abspath(f)}')
            return f
    raise SystemExit(f'Cannot find "{name}".\nLooked in:\n  ' + '\n  '.join(os.path.abspath(d) for d in places) +
                     '\nGive the full path, e.g.  --file "C:\\Users\\you\\Downloads\\flooding.webp"'
                     '\n(In File Explorer: right-click the photo → Copy as path, then paste it after --file.)')


def main():
    ap = argparse.ArgumentParser(description='Fake ESP32-CAM for SmartSlope (no hardware needed)')
    ap.add_argument('--source', choices=['photo', 'webcam', 'video', 'synthetic', 'url'], default='photo')
    ap.add_argument('--url', help='relay another camera: http(s)://… MJPEG / video URL or rtsp://… (implies --source url)')
    ap.add_argument('--file', help='photo or video file (default photo: web/photo_examples/crossing.webp)')
    ap.add_argument('--port', type=int, default=8090)
    ap.add_argument('--fps', type=float, default=10)
    ap.add_argument('--no-cors', action='store_true', help='omit the CORS header (tests the "view only" warning)')
    a = ap.parse_args()

    if a.url:
        a.source = 'url'
    if a.source == 'url':
        if not a.url:
            raise SystemExit('--source url needs --url http://…  or  rtsp://…')
        print(f'Relaying {a.url.split("@")[-1]} …')   # never print the password part of an rtsp:// address
        src = CvSource(a.url, loop=False)
    elif a.source == 'photo':
        try:
            src = PhotoSource(find_file(a.file) if a.file else DEFAULT_PHOTO)
        except OSError as e:
            raise SystemExit(f'Cannot open the photo: {e}  (JPG, PNG and WEBP work)')
    elif a.source == 'webcam':
        src = CvSource(0, loop=False)
    elif a.source == 'video':
        if not a.file:
            raise SystemExit('--source video needs --file your_video.mp4')
        src = CvSource(find_file(a.file), loop=True)
    else:
        src = SyntheticSource()

    prod = Producer(src, a.fps)
    prod.start()
    try:
        srv = ThreadingHTTPServer(('0.0.0.0', a.port), make_handler(prod, not a.no_cors, a.port, a.source))
    except OSError as e:
        raise SystemExit(f'Port {a.port} is not available ({e}). Try another, e.g. --port 8095')
    srv.daemon_threads = True
    print(f'Fake ESP32-CAM ({a.source}{", NO CORS" if a.no_cors else ""}) running\n'
          f'  control page : http://localhost:{a.port}/\n'
          f'  stream (CCTV): http://localhost:{a.port}/stream\n'
          f'  photo bridge : http://localhost:{a.port}/capture\n'
          'Ctrl+C to stop.')
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        print('\nstopped')


if __name__ == '__main__':
    main()
