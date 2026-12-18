// Live AI CCTV panel (web) – shown beside the 3D twin on the Digital Twin page.
//
//  • Hosts web/engineering/cctv.html (ESP32-CAM MJPEG + TensorFlow.js COCO-SSD, dual ROI, watchdog, demo).
//  • Shows its telemetry as cards and relays it to the 3D twin (LabSync.sendCctv → {type:'cctv-counts'}).
//  • HIGH RISK evidence: when a HIGH RISK episode starts (ESP32 sensor level, or the live twin level incl. the
//    station camera – never a simulation), the annotated CCTV frame is uploaded ONCE to the private bucket
//    smartslope-incident-snapshots and recorded in smartslope_incident_snapshots (sql/22). Throttled to one upload
//    per 10 min; the episode ends after 2 min below HIGH RISK. Failed uploads retry 3× (15 s apart).
//    Scripted DEMO frames are never stored as evidence.
// ignore_for_file: avoid_web_libraries_in_flutter
import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'lab_sync.dart';
import 'main.dart' show smartSlopeUrl, smartSlopePublishableKey;

const _bucket = 'smartslope-incident-snapshots';
const _device = 'smartslope-01';

class LiveCctvPanel extends StatefulWidget {
  const LiveCctvPanel({super.key, required this.sensorLevel, this.height = 600});

  /// Level from the latest ESP32 reading (smartslopeCondition): NORMAL / WARNING / HIGH_RISK / OFFLINE / FAULT.
  final String sensorLevel;
  final double height;

  @override
  State<LiveCctvPanel> createState() => _LiveCctvPanelState();
}

class _LiveCctvPanelState extends State<LiveCctvPanel> {
  late final String viewType = 'smartslope-cctv-${identityHashCode(this)}';
  late final html.IFrameElement frame;
  StreamSubscription<html.MessageEvent>? msgSub;
  StreamSubscription<AuthState>? authSub;
  Timer? ticker;
  Map<String, dynamic>? tel;
  DateTime? telAt;

  // evidence upload state
  bool inEpisode = false, uploading = false;
  DateTime? calmSince, lastUpload, lastAttempt, lastPaint;
  String? uploadNote;
  int retries = 0;
  final Map<String, Completer<Map<String, dynamic>?>> pending = {};

  @override
  void initState() {
    super.initState();
    frame = html.IFrameElement()
      ..src = 'engineering/cctv.html?embed'
      ..title = 'SmartSlope live AI CCTV'
      ..allow = 'fullscreen'
      ..style.border = '0'
      ..style.width = '100%'
      ..style.height = '100%';
    ui_web.platformViewRegistry.registerViewFactory(viewType, (int _) => frame);
    msgSub = html.window.onMessage.listen(_onMessage);
    frame.onLoad.listen((_) => _sendAuth());
    authSub = Supabase.instance.client.auth.onAuthStateChange.listen((_) => _sendAuth());   // token refresh / sign-out
    LabSync.fromTwin.addListener(_checkLevel);
    ticker = Timer.periodic(const Duration(seconds: 5), (_) { _checkLevel(); if (mounted) setState(() {}); });
  }

  /// The CCTV page needs the signed-in session for the 🧠 AI check (smartslope-cctv-vision, operators only).
  void _sendAuth() {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    frame.contentWindow?.postMessage(
        jsonEncode({'type': 'cctv-auth', 'url': smartSlopeUrl, 'key': smartSlopePublishableKey, 'token': token}), Uri.base.origin);
  }

  void _onMessage(html.MessageEvent e) {
    if (e.origin != Uri.base.origin) return;   // cctv-* message types are only sent by cctv.html
    Object? d;
    try { d = e.data is String ? jsonDecode(e.data as String) : null; } catch (_) { return; }
    if (d is! Map) return;
    final m = Map<String, dynamic>.from(d);
    if (m['type'] == 'cctv-telemetry') {
      LabSync.sendCctv(m);
      if (!mounted) return;
      final now = DateTime.now(), paint = tel == null || lastPaint == null || now.difference(lastPaint!) >= const Duration(seconds: 1);
      tel = m; telAt = now;
      if (paint) { lastPaint = now; setState(() {}); }   // cards refresh at most 1×/s
    } else if (m['type'] == 'cctv-need-auth') {
      _sendAuth();   // the CCTV page asks for the login (AI check)
    } else if (m['type'] == 'cctv-snapshot') {
      pending.remove('${m['id']}')?.complete(m);
    }
  }

  /// Effective level for evidence: the ESP32 sensors, or the live twin (sensor rules + station camera). Never a simulation.
  String get level {
    final ctx = LabSync.freshContext;
    final twin = ctx != null && ctx['sim'] != true ? '${ctx['level'] ?? ''}' : '';
    return widget.sensorLevel == 'HIGH_RISK' || twin == 'HIGH_RISK' ? 'HIGH_RISK' : widget.sensorLevel;
  }

  @override
  void didUpdateWidget(covariant LiveCctvPanel old) {
    super.didUpdateWidget(old);
    if (old.sensorLevel != widget.sensorLevel) _checkLevel();
  }

  void _checkLevel() {
    if (!mounted) return;
    final now = DateTime.now();
    if (level == 'HIGH_RISK') {
      calmSince = null;
      if (!inEpisode) { inEpisode = true; retries = 0; unawaited(_upload(auto: true)); }
      else if (uploadNote != null && uploadNote!.startsWith('⚠️') && retries < 3 && !uploading &&
          (lastAttempt == null || now.difference(lastAttempt!) >= const Duration(seconds: 15)) &&
          (lastUpload == null || now.difference(lastUpload!) > const Duration(minutes: 10))) {
        retries++; unawaited(_upload(auto: true));   // earlier attempt failed – retry
      }
    } else if (inEpisode) {
      calmSince ??= now;
      if (now.difference(calmSince!) >= const Duration(minutes: 2)) { inEpisode = false; calmSince = null; }   // hysteresis: no flapping uploads
    }
  }

  Future<Map<String, dynamic>?> _requestSnapshot() async {
    final id = '${DateTime.now().microsecondsSinceEpoch}';
    final c = Completer<Map<String, dynamic>?>();
    pending[id] = c;
    frame.contentWindow?.postMessage(jsonEncode({'type': 'cctv-snapshot-request', 'id': id}), Uri.base.origin);
    return c.future.timeout(const Duration(seconds: 6), onTimeout: () { pending.remove(id); return null; });
  }

  static String _uuid() {
    final r = math.Random.secure(), b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40; b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  Future<void> _upload({required bool auto}) async {
    if (uploading) return;
    final now = DateTime.now();
    if (auto && lastUpload != null && now.difference(lastUpload!) < const Duration(minutes: 10)) return;   // throttle
    if (tel?['demo'] == true || tel?['test'] == true) {
      setState(() => uploadNote = 'ℹ️ CCTV source is ${tel?['demo'] == true ? 'the scripted DEMO' : 'a test (${tel?['source']})'} – only ESP32-CAM frames are stored as incident evidence.');
      return;
    }
    if (Supabase.instance.client.auth.currentSession == null) { setState(() => uploadNote = '⚠️ Sign in as an operator to store CCTV evidence.'); return; }
    lastAttempt = now;
    setState(() { uploading = true; uploadNote = '⏳ Capturing CCTV evidence…'; });
    try {
      final snap = await _requestSnapshot();
      final url = snap?['dataUrl'];
      if (url is! String || !url.startsWith('data:image/jpeg;base64,')) {
        throw Exception(snap == null ? 'CCTV did not answer' : 'frame not readable (camera without CORS header?)');
      }
      final Uint8List bytes = base64Decode(url.substring(url.indexOf(',') + 1));
      if (bytes.length > 3 * 1024 * 1024) throw Exception('frame larger than 3 MB');
      final path = '$_device/${_uuid()}.jpg';
      final client = Supabase.instance.client;
      await client.storage.from(_bucket).uploadBinary(path, bytes, fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: false));
      final t = Map<String, dynamic>.from((snap?['telemetry'] as Map?) ?? const {});
      await client.from('smartslope_incident_snapshots').insert({
        'storage_path': path, 'source': 'cctv', 'risk_level': level,
        'telemetry': {'trigger': auto ? 'auto_high_risk' : 'manual', 'sensor_level': widget.sensorLevel, 'state': t['state'],
          'counts': t['counts'], 'metrics': t['metrics'], 'flags': t['flags'], 'baseline_at': t['baselineAt'], 'captured_at': t['at']},
      });
      lastUpload = DateTime.now();
      if (mounted) setState(() => uploadNote = '✅ ${auto ? 'HIGH RISK' : 'Manual'} CCTV evidence stored ${_hm(lastUpload!)} · $path');
    } catch (e) {
      final m = e.toString();
      if (mounted) setState(() => uploadNote = '⚠️ CCTV evidence not stored: ${m.length > 140 ? m.substring(0, 140) : m}${auto && retries < 3 ? ' – retrying' : ''}');
    } finally {
      if (mounted) { setState(() { uploading = false; }); } else { uploading = false; }
    }
  }

  static String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

  @override
  void dispose() {
    msgSub?.cancel();
    authSub?.cancel();
    ticker?.cancel();
    LabSync.fromTwin.removeListener(_checkLevel);
    for (final c in pending.values) { if (!c.isCompleted) c.complete(null); }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = tel, fresh = telAt != null && DateTime.now().difference(telAt!).inSeconds <= 15;
    final online = fresh && t?['online'] == true;
    final Map? counts = online ? (t?['counts'] as Map?) : null;
    final Map? m = online ? (t?['metrics'] as Map?) : null;
    final state = !fresh ? 'NO SIGNAL' : '${t?['state'] ?? '–'}'.toUpperCase();
    final stateColor = !fresh || state == 'OFFLINE' ? const Color(0xFFDC2626) : state == 'LIVE' ? const Color(0xFF16A34A) : state == 'DEMO' ? const Color(0xFF2563EB) : const Color(0xFFD97706);
    String pct(Object? v) => v is num ? '${(v * 100).round()}%' : '–';
    final exposed = counts != null && (((counts['vehiclesInZone'] as num?) ?? 0) + ((counts['peopleInZone'] as num?) ?? 0)) > 0;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.videocam_outlined, color: Color(0xFF57438B)),
            const SizedBox(width: 8),
            const Expanded(child: Text('Live AI CCTV · ESP32-CAM', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: Color(0xFF312953)))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(color: stateColor, borderRadius: BorderRadius.circular(99)),
              child: Text(state, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11)),
            ),
            const SizedBox(width: 6),
            Tooltip(
              message: 'Store the current annotated frame as incident evidence (operators only)',
              child: IconButton.filledTonal(
                onPressed: uploading || !online ? null : () => _upload(auto: false),
                icon: uploading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.cloud_upload_outlined, size: 18),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          // the parent always gives this card a fixed height (beside the 3D twin) – the video takes what is left
          Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(12), child: HtmlElementView(viewType: viewType))),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: _Tile('Vehicles in zone', '${counts?['vehiclesInZone'] ?? '–'}', bad: ((counts?['vehiclesInZone'] as num?) ?? 0) > 0)),
            const SizedBox(width: 6),
            Expanded(child: _Tile('People in zone', '${counts?['peopleInZone'] ?? '–'}', bad: ((counts?['peopleInZone'] as num?) ?? 0) > 0)),
            const SizedBox(width: 6),
            Expanded(child: _Tile('Animals', '${counts?['animals'] ?? '–'}', warn: ((counts?['animalsInZone'] as num?) ?? 0) > 0)),
            const SizedBox(width: 6),
            Expanded(child: _Tile('Weather', _weather(online ? (t?['weather'] as Map?) : null))),
            const SizedBox(width: 6),
            Expanded(child: _Tile('Slope change', m?['quality'] == 'ok' ? pct(m?['change']) : '–', bad: ((m?['change'] as num?) ?? 0) >= .25)),
            const SizedBox(width: 6),
            Expanded(child: _Tile('Source', _source(t))),
          ]),
          const SizedBox(height: 6),
          Text(
            uploadNote ?? (level == 'HIGH_RISK'
                ? 'HIGH RISK – CCTV evidence is captured automatically.'
                : exposed
                    ? 'People / vehicles in the danger zone are mirrored in the 3D twin. Picture change = WARNING; AI-confirmed disaster or CCTV + matching sensor = HIGH RISK.'
                    : 'Picture change = WARNING · AI-confirmed disaster (🧠, medium/high confidence) or CCTV + matching sensor = HIGH RISK (frame stored automatically).'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: (uploadNote ?? '').startsWith('⚠️') ? const Color(0xFFB91C1C) : const Color(0xFF635B80)),
          ),
        ]),
      ),
    );
  }
}

String _weather(Map? w) {
  if (w == null) return '–';
  final k = '${w['weather'] ?? ''}'.replaceAll('_', ' ');
  return w['night'] == true ? 'night${k == 'clear' ? '' : ', $k'}' : (k.isEmpty ? '–' : k);
}

String _source(Map<String, dynamic>? t) {
  if (t == null) return '–';
  if (t['demo'] == true) return t['demoKind'] == 'twin' ? '3D twin cam' : 'demo';
  if (t['source'] == 'webcam') return 'webcam test';
  if (t['source'] == 'file') return 'video test';
  if (t['viewOnly'] == true) return 'no CORS';
  return t['inferMs'] != null ? 'AI ${t['inferMs']} ms' : '${t['model']}';
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.value, {this.bad = false, this.warn = false});
  final String label, value;
  final bool bad, warn;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: bad ? const Color(0xFFFEE2E2) : warn ? const Color(0xFFFEF3C7) : const Color(0xFFF5F2FF),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: bad ? const Color(0xFFEF4444) : warn ? const Color(0xFFF59E0B) : const Color(0xFFE4DDF8)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: Color(0xFF635B80))),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: Color(0xFF312953))),
        ]),
      );
}
