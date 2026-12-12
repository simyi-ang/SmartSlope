// SmartSlope ESP32-CAM live stream for the in-browser AI CCTV (web/engineering/cctv.html).
// Board: AI-Thinker ESP32-CAM (OV2640). Arduino core for ESP32 2.x / 3.x, "Huge APP" partition, PSRAM enabled.
//
//   http://<camera-ip>/capture     one JPEG – used by python/live_camera_bridge.py (CAMERA_CAPTURE_URL), port 80
//   http://<camera-ip>/health      "ok" – quick check, port 80
//   http://<camera-ip>:81/stream   MJPEG (multipart/x-mixed-replace), VGA 640x480, ~10-15 fps – the live AI CCTV
// Same layout as Espressif's CameraWebServer example, so an existing CAMERA_CAPTURE_URL keeps working.
//
// The stream sends  Access-Control-Allow-Origin: *  – without it the browser shows the video but forbids
// reading its pixels, so TensorFlow.js (COCO-SSD) and the slope metrics cannot run ("view only").
// Keep the camera on the station LAN / hotspot; do NOT port-forward it to the internet (the stream has no login).
// If the SmartSlope app is served over HTTPS, browsers block this HTTP stream (mixed content): open the app over
// http on the LAN, or put the camera behind an HTTPS reverse proxy.
//
#include <WiFi.h>
#include "esp_camera.h"
#include "esp_http_server.h"

// ---- set these (do not commit real credentials) ----
static const char *WIFI_SSID = "YOUR_WIFI";
static const char *WIFI_PASS = "YOUR_PASSWORD";

// AI-Thinker pin map
#define PWDN_GPIO_NUM 32
#define RESET_GPIO_NUM -1
#define XCLK_GPIO_NUM 0
#define SIOD_GPIO_NUM 26
#define SIOC_GPIO_NUM 27
#define Y9_GPIO_NUM 35
#define Y8_GPIO_NUM 34
#define Y7_GPIO_NUM 39
#define Y6_GPIO_NUM 36
#define Y5_GPIO_NUM 21
#define Y4_GPIO_NUM 19
#define Y3_GPIO_NUM 18
#define Y2_GPIO_NUM 5
#define VSYNC_GPIO_NUM 25
#define HREF_GPIO_NUM 23
#define PCLK_GPIO_NUM 22

#define PART_BOUNDARY "smartslopeframe"
static const char *STREAM_CONTENT_TYPE = "multipart/x-mixed-replace;boundary=" PART_BOUNDARY;
static const char *STREAM_BOUNDARY = "\r\n--" PART_BOUNDARY "\r\n";
static const char *STREAM_PART = "Content-Type: image/jpeg\r\nContent-Length: %u\r\n\r\n";

static void cors(httpd_req_t *req) {
  httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");   // required for the browser AI (canvas pixel access)
  httpd_resp_set_hdr(req, "Cache-Control", "no-store");
}

static esp_err_t health_handler(httpd_req_t *req) {
  cors(req);
  httpd_resp_set_type(req, "text/plain");
  return httpd_resp_sendstr(req, "ok");
}

static esp_err_t capture_handler(httpd_req_t *req) {
  camera_fb_t *fb = esp_camera_fb_get();
  if (!fb) { httpd_resp_send_500(req); return ESP_FAIL; }
  cors(req);
  httpd_resp_set_type(req, "image/jpeg");
  httpd_resp_set_hdr(req, "Content-Disposition", "inline; filename=capture.jpg");
  esp_err_t res = httpd_resp_send(req, (const char *)fb->buf, fb->len);
  esp_camera_fb_return(fb);
  return res;
}

static esp_err_t stream_handler(httpd_req_t *req) {
  esp_err_t res = httpd_resp_set_type(req, STREAM_CONTENT_TYPE);
  if (res != ESP_OK) return res;
  cors(req);
  char part[64];
  while (true) {
    camera_fb_t *fb = esp_camera_fb_get();
    if (!fb) { delay(20); continue; }                    // transient sensor hiccup – the browser watchdog covers longer gaps
    size_t hlen = snprintf(part, sizeof(part), STREAM_PART, fb->len);
    res = httpd_resp_send_chunk(req, STREAM_BOUNDARY, strlen(STREAM_BOUNDARY));
    if (res == ESP_OK) res = httpd_resp_send_chunk(req, part, hlen);
    if (res == ESP_OK) res = httpd_resp_send_chunk(req, (const char *)fb->buf, fb->len);
    esp_camera_fb_return(fb);
    if (res != ESP_OK) break;                             // client disconnected
    delay(60);                                            // ≈ 12-15 fps, leaves CPU / Wi-Fi headroom
  }
  return res;
}

static void start_server() {
  // port 80: still photos for the Supabase bridge + health check
  httpd_config_t cfg80 = HTTPD_DEFAULT_CONFIG();
  cfg80.server_port = 80; cfg80.ctrl_port = 32768; cfg80.lru_purge_enable = true;
  httpd_handle_t s80 = nullptr;
  if (httpd_start(&s80, &cfg80) == ESP_OK) {
    httpd_uri_t capture = {.uri = "/capture", .method = HTTP_GET, .handler = capture_handler, .user_ctx = nullptr};
    httpd_uri_t health = {.uri = "/health", .method = HTTP_GET, .handler = health_handler, .user_ctx = nullptr};
    httpd_register_uri_handler(s80, &capture);
    httpd_register_uri_handler(s80, &health);
  }
  // port 81: the endless MJPEG stream gets its own server so it never blocks /capture
  httpd_config_t cfg81 = HTTPD_DEFAULT_CONFIG();
  cfg81.server_port = 81; cfg81.ctrl_port = 32769;
  cfg81.max_open_sockets = 3;                             // the AI page + one spare viewer
  cfg81.lru_purge_enable = true;                          // a stale socket never blocks a reconnect
  httpd_handle_t s81 = nullptr;
  if (httpd_start(&s81, &cfg81) == ESP_OK) {
    httpd_uri_t stream = {.uri = "/stream", .method = HTTP_GET, .handler = stream_handler, .user_ctx = nullptr};
    httpd_register_uri_handler(s81, &stream);
  }
}

void setup() {
  Serial.begin(115200);
  camera_config_t c = {};
  c.ledc_channel = LEDC_CHANNEL_0; c.ledc_timer = LEDC_TIMER_0;
  c.pin_d0 = Y2_GPIO_NUM; c.pin_d1 = Y3_GPIO_NUM; c.pin_d2 = Y4_GPIO_NUM; c.pin_d3 = Y5_GPIO_NUM;
  c.pin_d4 = Y6_GPIO_NUM; c.pin_d5 = Y7_GPIO_NUM; c.pin_d6 = Y8_GPIO_NUM; c.pin_d7 = Y9_GPIO_NUM;
  c.pin_xclk = XCLK_GPIO_NUM; c.pin_pclk = PCLK_GPIO_NUM; c.pin_vsync = VSYNC_GPIO_NUM; c.pin_href = HREF_GPIO_NUM;
  c.pin_sccb_sda = SIOD_GPIO_NUM; c.pin_sccb_scl = SIOC_GPIO_NUM; c.pin_pwdn = PWDN_GPIO_NUM; c.pin_reset = RESET_GPIO_NUM;
  c.xclk_freq_hz = 20000000; c.pixel_format = PIXFORMAT_JPEG;
  c.frame_size = FRAMESIZE_VGA; c.jpeg_quality = 12; c.fb_count = psramFound() ? 2 : 1;
  c.grab_mode = CAMERA_GRAB_LATEST; c.fb_location = psramFound() ? CAMERA_FB_IN_PSRAM : CAMERA_FB_IN_DRAM;
  if (esp_camera_init(&c) != ESP_OK) { Serial.println("Camera init failed – restarting"); delay(2000); ESP.restart(); }

  WiFi.mode(WIFI_STA);
  WiFi.setSleep(false);                                   // modem sleep causes stream stalls
  WiFi.begin(WIFI_SSID, WIFI_PASS);
  for (int i = 0; WiFi.status() != WL_CONNECTED; i++) { delay(500); if (i > 60) ESP.restart(); }
  start_server();
  Serial.printf("SmartSlope camera ready\n  photo : http://%s/capture\n  stream: http://%s:81/stream\n", WiFi.localIP().toString().c_str(), WiFi.localIP().toString().c_str());
}

void loop() {
  if (WiFi.status() != WL_CONNECTED) { WiFi.reconnect(); delay(5000); }   // the browser watchdog reconnects the stream
  delay(1000);
}
