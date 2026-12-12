// Web-only embedded Three.js terrain viewer. Does not expose Supabase credentials.
// ignore_for_file: avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:async';
import 'dart:convert';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'photo_vision.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'ai_assessment.dart';
import 'twin_closure_evidence.dart';
import 'live_camera_feed_web.dart';
import 'incident_evidence_service.dart';
import 'lab_sync.dart';
import 'ai_rescue_advisor.dart';

class SlopeTwinView extends StatefulWidget {
  const SlopeTwinView({
    super.key,
    required this.latest,
    this.aiAssessment,
    this.height = 420,
    this.incidents = const [],
    this.history,
    this.actuator,
    this.gps,
    this.prediction,
    this.model,
    this.thresholds,
    this.demo = false,
    this.dashboardPreview = false,
    this.onSelect,
  });

  final Map<String, dynamic> latest;
  final Map<String, dynamic>? aiAssessment;
  final double height;
  final List<SlopeIncident> incidents;
  // Newer engineering twin receives full history for its replay timeline.
  // Keep the existing incident list for native Flutter evidence dialogs.
  final List<Map<String, dynamic>>? history;
  final Map<String, dynamic>? actuator;
  final Map<String, dynamic>? gps;
  // Latest tilt_predictions row and ACTIVE mlr_models row (coefficients are not secret).
  final Map<String, dynamic>? prediction;
  final Map<String, dynamic>? model;
  final Map<String, dynamic>? thresholds;
  final bool demo;
  final bool dashboardPreview;
  final void Function(String kind, String id, String eventType)? onSelect;

  @override
  State<SlopeTwinView> createState() => _SlopeTwinViewState();
}

class _SlopeTwinViewState extends State<SlopeTwinView> {
  late final String viewType;
  late final html.IFrameElement iframe;
  bool loaded = false;
  bool photoViewerReady = false;
  RealtimeChannel? legacyMedia;
  bool photoEventPending = false;
  bool photoQueryRunning = false;
  final photoWindowStart = DateTime.now().toUtc().toIso8601String();
  String lastPhoto = '';
  DateTime? lastPhotoTime;
  final evidence = IncidentEvidenceService();
  late final liveCamera = LiveCameraFeed(evidence.client, (message) {
    if (mounted && photoViewerReady) {
      iframe.contentWindow?.postMessage(message, Uri.base.origin);
    }
  });
  // AI advice (asked from the twin OR from the Flutter lab) is shown in both.
  void _adviceToTwin() {
    final a = RescueAi.latest.value;
    if (a == null || a['pending'] == true || !loaded) return;
    iframe.contentWindow?.postMessage(jsonEncode({'type': 'ai-advice', 'advice': a}), Uri.base.origin);
  }

  void _labSender(Map<String, dynamic> inputs) {
    if (!loaded) return;
    iframe.contentWindow?.postMessage(jsonEncode({'type': 'lab-sync-in', 'inp': inputs}), Uri.base.origin);
  }

  void watchCamera() {
    if (!widget.demo && !widget.dashboardPreview && photoViewerReady) {
      liveCamera
          .watch(widget.latest['device_id']?.toString() ?? 'smartslope-01');
    } else {
      liveCamera.dispose();
    }
  }

  Future<void> checkPhotos() async {
    if (!mounted ||
        !photoViewerReady ||
        widget.dashboardPreview ||
        widget.demo) {
      return;
    }
    if (photoQueryRunning) {
      photoEventPending = true;
      return;
    }
    final device = widget.latest['device_id']?.toString() ?? 'smartslope-01';
    photoQueryRunning = true;
    try {
      Future<Map<String, dynamic>?> newest(bool camera) async {
        final time = camera ? 'created_at' : 'captured_at';
        try {
          var query = evidence.client
              .from(camera ? 'high_risk_photos' : 'incident_media')
              .select(
                  camera ? 'image_url,created_at' : 'storage_path,captured_at')
              .gte(time, photoWindowStart);
          // Camera photos may arrive without device_id (older firmware).
          query = camera
              ? query.or('device_id.eq.$device,device_id.is.null')
              : query.eq('device_id', device);
          if (!camera) query = query.eq('media_type', 'photo');
          return await query
              .order(time, ascending: false)
              .limit(1)
              .maybeSingle()
              .timeout(const Duration(seconds: 10));
        } catch (_) {
          // One evidence source may be unavailable to this account.
          return null;
        }
      }

      final candidates = (await Future.wait([newest(true), newest(false)]))
          .whereType<Map<String, dynamic>>()
          .toList();
      String timestamp(Map<String, dynamic> row) =>
          (row['created_at'] ?? row['captured_at']).toString();
      candidates.sort((a, b) => timestamp(b).compareTo(timestamp(a)));
      for (final row in candidates) {
        final when = DateTime.tryParse(timestamp(row));
        if (when == null || (lastPhotoTime?.isAfter(when) ?? false)) continue;
        final path = row['storage_path']?.toString();
        final token = '$device/${timestamp(row)}/${path ?? row['image_url']}';
        if (token == lastPhoto) break;
        if (path != null && !path.startsWith('$device/')) continue;
        final url = path == null
            ? row['image_url']?.toString()
            : await evidence.client.storage
                .from(evidenceBucket)
                .createSignedUrl(path, 900);
        if (!IncidentEvidenceService.isHttpUrl(url)) continue;
        if (!mounted ||
            (widget.latest['device_id']?.toString() ?? 'smartslope-01') !=
                device) {
          return;
        }
        iframe.contentWindow?.postMessage({
          'type': 'incoming-photo',
          'url': url,
          'label': path == null ? 'Camera photo' : 'Incident photo',
        }, Uri.base.origin);
        lastPhoto = token;
        lastPhotoTime = when;
        break;
      }
    } catch (_) {
      // A later media event or channel reconnection retries the latest record.
    } finally {
      photoQueryRunning = false;
      if (photoEventPending && mounted) {
        photoEventPending = false;
        unawaited(checkPhotos());
      }
    }
  }

  Timer? replayRequest;
  int replayGeneration = 0;
  void sendRecorded(String stamp) {
    replayRequest?.cancel();
    final token = ++replayGeneration;
    final time = DateTime.tryParse(stamp);
    if (time == null || widget.demo || widget.dashboardPreview) {
      return;
    }
    replayRequest = Timer(const Duration(milliseconds: 120), () async {
      Map<String, dynamic>? photo;
      try {
        photo = await recordedCameraNear(evidence.client,
            widget.latest['device_id']?.toString() ?? 'smartslope-01', time);
      } catch (_) {
        photo = null;
      }
      if (mounted && token == replayGeneration) {
        iframe.contentWindow?.postMessage(
            {'type': 'recorded-camera', 'stamp': stamp, 'frame': photo},
            Uri.base.origin);
      }
      // Recorded station photo without a saved AI result: analyse it ONCE
      // (server saves it), then update the same replay moment.
      final frame = photo;
      if (frame != null && frame['vision'] == null && frame['photoTable'] != null) {
        final r = await PhotoVision.get(evidence.client,
            frame['photoTable'] as String, frame['photoId'] as Object);
        if (mounted && token == replayGeneration) {
          iframe.contentWindow?.postMessage({
            'type': 'recorded-camera',
            'stamp': stamp,
            'frame': {
              ...frame,
              'vision': r?['vision'],
              'visionNote': r?['error'] != null
                  ? PhotoVision.describe(r)
                  : PhotoVision.when(r),
            }
          }, Uri.base.origin);
        }
      }
    });
  }

  StreamSubscription<html.MessageEvent>? readySubscription;

  @override
  void initState() {
    super.initState();
    viewType = 'smartslope-twin-${identityHashCode(this)}';
    iframe = html.IFrameElement()
      ..src = widget.dashboardPreview
          ? 'slope_twin.html?view=dashboard&tw=$viewType'
          : 'slope_twin.html?tw=$viewType'
      ..title = 'SmartSlope 3D site digital twin';
    iframe.style
      ..width = '100%'
      ..height = '100%'
      ..border = '0'
      ..display = 'block';
    iframe.onLoad.listen((_) {
      loaded = true;
      sendReadings();
    });
    if (!widget.dashboardPreview) {
      final channel =
          evidence.client.channel('twin-media-${identityHashCode(this)}');
      for (final table in ['high_risk_photos', 'incident_media']) {
        channel.onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: table,
            callback: (_) => unawaited(checkPhotos()));
      }
      legacyMedia = channel.subscribe((status, _) {
        if (status == RealtimeSubscribeStatus.subscribed) {
          unawaited(checkPhotos());
        }
      });
    }
    readySubscription = html.window.onMessage.listen((event) {
      if (event.origin != Uri.base.origin) return;
      dynamic data = event.data;
      if (data is String) {
        try {
          data = jsonDecode(data);
        } on FormatException {
          return;
        }
      }
      // Only accept messages from THIS twin iframe. (dart:html cannot compare
      // event.source with iframe.contentWindow – it is always unequal – so each
      // iframe gets its own id in the URL and echoes it back as 'tw'.)
      if (data is! Map || data['tw'] != viewType) return;
      if (data['type'] == 'lab-sync' && !widget.dashboardPreview) {
        LabSync.receive(Map<String, dynamic>.from(data));
        return;
      }
      if (data['type'] == 'open-reports' && !widget.dashboardPreview) {
        LabSync.openReportsFocus.value = '${data['focus'] ?? 'top'}';   // the shell switches to the Public reports tab
        return;
      }
      if (data['type'] == 'ai-advice-request' && !widget.dashboardPreview && data['payload'] is Map) {
        unawaited(RescueAi.ask(Map<String, dynamic>.from(data['payload'] as Map)));
        return;
      }
      if (data['type'] == 'request-recorded-camera') {
        sendRecorded(data['stamp'].toString());
      }
      if (data['type'] == 'smartslope-closure' &&
          !widget.demo &&
          !widget.dashboardPreview) {
        TwinClosureEvidence.store(
            TwinClosureEvidence.loginId(
                evidence.client.auth.currentSession?.accessToken),
            data);
      }
      if (data['type'] == 'smartslope-twin-ready') {
        if (!widget.dashboardPreview) { LabSync.attach(_labSender); LabSync.reportRequester = () => iframe.contentWindow?.postMessage(jsonEncode({'type': 'prepare-report'}), Uri.base.origin); LabSync.citizenSender = (r) => iframe.contentWindow?.postMessage(jsonEncode({'type': 'citizen-reports', 'reports': r}), Uri.base.origin); LabSync.cctvSender = (t) => iframe.contentWindow?.postMessage(jsonEncode({'type': 'cctv-counts', 'telemetry': t}), Uri.base.origin); if (LabSync.lastCitizen.isNotEmpty) LabSync.citizenSender!(LabSync.lastCitizen); RescueAi.latest.removeListener(_adviceToTwin); RescueAi.latest.addListener(_adviceToTwin); }
        photoViewerReady = true;
        watchCamera();
        unawaited(checkPhotos());
        loaded = true;
        sendReadings();
      }
      if (data['type'] == 'smartslope-twin-select') {
        final id = data['id']?.toString() ?? '';
        if (id.startsWith('E|')) {
          final parts = id.split('|');
          if (parts.length == 3) {
            widget.onSelect?.call('event', parts[2], parts[1]);
          }
        } else {
          final label = id == 'S5'
              ? 'camera'
              : id == 'S3'
                  ? 'accelerometer'
                  : id;
          widget.onSelect?.call('sensor', label, '');
        }
      }
      if (data['type'] == 'smartslope-select') {
        final kind = data['kind']?.toString() ?? '';
        if (['event', 'risk', 'sensor'].contains(kind)) {
          widget.onSelect?.call(
            kind,
            data['id']?.toString() ?? '',
            data['event_type']?.toString() ?? '',
          );
        }
      }
    });
    ui_web.platformViewRegistry.registerViewFactory(viewType, (int viewId) {
      return iframe;
    });
  }

  @override
  void didUpdateWidget(covariant SlopeTwinView oldWidget) {
    super.didUpdateWidget(oldWidget);
    watchCamera();
    if (oldWidget.latest != widget.latest ||
        oldWidget.aiAssessment != widget.aiAssessment ||
        oldWidget.incidents != widget.incidents ||
        oldWidget.history != widget.history ||
        oldWidget.actuator != widget.actuator ||
        oldWidget.gps != widget.gps ||
        oldWidget.prediction != widget.prediction ||
        oldWidget.model != widget.model ||
        oldWidget.thresholds != widget.thresholds) {
      sendReadings();
    }
  }

  void sendReadings() {
    if (!loaded) return;
    final row = widget.latest;
    final message = <String, dynamic>{
      'type': 'smartslope-readings',
      'demo': widget.demo,
      'ai_risk_level': SmartSlopeAiStatus.level(widget.aiAssessment),
      'ai_data_quality':
          widget.aiAssessment?['data_quality']?.toString() ?? 'NOT_ASSESSED',
      'ai_evaluated_at': widget.aiAssessment?['evaluated_at']?.toString(),
      'ai_newer_readings': SmartSlopeAiStatus.hasNewerReadings(
        widget.aiAssessment,
        row,
      ),
      'ai_latest_reading_id': widget.aiAssessment?['latest_reading_id'],
      'id': row['id'],
      'device_id': row['device_id']?.toString() ?? 'Unknown',
      'risk_level': row['risk_level']?.toString() ?? 'UNKNOWN',
      'sensor_status': row['sensor_status']?.toString() ?? 'UNKNOWN',
      'created_at': (row['sampled_at'] ?? row['created_at'])?.toString(),
      'soil_pct': row['soil_pct'],
      'rain_pct': row['rain_pct'],
      'rain_wet': row['rain_wet'],
      'vib_last_60s': row['vib_last_60s'],
      'tilt_deg': row['tilt_deg'],
      'accel_x_g': row['accel_x_g'],
      'accel_y_g': row['accel_y_g'],
      'accel_z_g': row['accel_z_g'],
      'temperature': row['temperature'],
      'humidity': row['humidity'],
      'history': widget.history ?? <Map<String, dynamic>>[row],
      'actuator': widget.actuator,
      'gps': widget.gps,
      'prediction': widget.prediction,
      'thresholds': widget.thresholds,
      // Only an administratively activated model may drive forecasts in the twin.
      'model': widget.model?['active'] == true ? widget.model : null,
      'events': widget.incidents
          .map(
            (e) => {
              'id': e.id,
              'type': e.type,
              'status': e.status,
              'started_at': e.startedAt,
            },
          )
          .toList(),
    };
    iframe.contentWindow?.postMessage(message, Uri.base.origin);
  }

  @override
  void dispose() {
    LabSync.detach(_labSender);
    RescueAi.latest.removeListener(_adviceToTwin);
    replayGeneration++;
    replayRequest?.cancel();
    liveCamera.dispose();
    if (legacyMedia != null) evidence.client.removeChannel(legacyMedia!);
    readySubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: SizedBox(
          width: double.infinity,
          height: widget.height,
          child: HtmlElementView(viewType: viewType),
        ),
      );
}
