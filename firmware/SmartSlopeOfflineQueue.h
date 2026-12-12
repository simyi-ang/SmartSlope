#pragma once
// ESP32-C6 Arduino sample helper: durable offline-first sensor queue.
// LittleFS buffers full JSON sensor samples. Each includes sample_uid and
// sampled_at so Supabase can deduplicate on reconnect. Adapt to the team's
// current firmware, wiring, and actual sensor-reading function.
// Requires ArduinoJson v7, LittleFS, WiFi, HTTPClient. Do not paste ESP32
// credentials, Wi-Fi passwords or device tokens into a Flutter repository.
#include <Arduino.h>
#include <ArduinoJson.h>
#include <LittleFS.h>
#include <WiFi.h>
#include <HTTPClient.h>

class SmartSlopeOfflineQueue {
 public:
  explicit SmartSlopeOfflineQueue(const String &url, const String &deviceToken)
      : url_(url), token_(deviceToken) {}

  bool begin() { return LittleFS.begin(false); }

  bool enqueue(JsonDocument &reading) {
    if (!reading["sample_uid"].is<const char*>() ||
        !reading["sampled_at"].is<const char*>()) return false;
    String json; serializeJson(reading, json);
    const size_t maxBytes = 128 * 1024;
    File current = LittleFS.open("/pending.log", "r");
    size_t used = current ? current.size() : 0;
    if (current) current.close();
    if (used + json.length() + 2 > maxBytes) {
      // Queue full: signal UNCONFIRMED_BUFFER_FULL; DO NOT silently discard
      // a critical warning or overwrite a still-unacknowledged sample.
      return false;
    }
    File out = LittleFS.open("/pending.log", "a");
    if (!out) return false;
    bool ok = out.println(json) == json.length() + 2;
    out.flush(); out.close();
    return ok;
  }

  bool uploadOnce() {
    if (WiFi.status() != WL_CONNECTED) return false;
    File input = LittleFS.open("/pending.log", "r");
    if (!input) return !LittleFS.exists("/pending.log");
    if (!input.size()) { input.close(); return true; }
    // Read at most one event per request and only discard after HTTP ACK.
    String first = input.readStringUntil('\n');
    first.trim();
    if (first.isEmpty()) { input.close(); return false; }
    HTTPClient http;
    http.begin(url_);
    http.addHeader("Content-Type", "application/json");
    http.addHeader("X-Device-Token", token_);
    const int code = http.POST(first);
    const String response = http.getString();
    http.end();
    JsonDocument responseJson;
    const bool acknowledged = code == 200 &&
      deserializeJson(responseJson, response) == DeserializationError::Ok &&
      responseJson["accepted"].as<int>() == 1;
    if (!acknowledged) { input.close(); return false; }
    // Build a replacement file first. If the operation crashes before rename,
    // the old file remains and this unique sample_uid is safely replayed.
    File replacement = LittleFS.open("/pending.next", "w");
    if (!replacement) { input.close(); return false; }
    const size_t remaining = input.size() - input.position();
    size_t copied = 0;
    uint8_t buffer[512];
    while (copied < remaining) {
      const size_t take = remaining - copied < sizeof(buffer)
          ? remaining - copied : sizeof(buffer);
      const size_t count = input.read(buffer, take);
      if (count != take || replacement.write(buffer, count) != count) break;
      copied += count;
    }
    replacement.flush();
    const bool complete = copied == remaining && replacement.size() == remaining;
    replacement.close();
    input.close();
    if (!complete) return false;
    // Arduino LittleFS rename semantics depend on ESP-IDF version; test power
    // failure at this point using the team's exact ESP32 firmware/build.
    if (!LittleFS.rename("/pending.next", "/pending.log")) {
      // Keep original unmodified; server deduplicates on next replay.
      return false;
    }
    return true;
  }
 private:
  String url_, token_;
};
