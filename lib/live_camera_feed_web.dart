// ignore_for_file: avoid_web_libraries_in_flutter
import 'dart:async';
import 'ai_engine.dart';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'photo_vision.dart';

class LiveCameraFeed {
  LiveCameraFeed(this.client, this.send);
  final SupabaseClient client;
  final void Function(Map<String, dynamic>) send;
  StreamSubscription<List<Map<String, dynamic>>>? subscription;
  String? device;
  int generation = 0;
  Map<String, dynamic>? pending;
  bool busy = false;
  String? frameId, baselineId, assessedId, assessedImage;
  Map<String, dynamic>? cached;
  double? baselineSoil;
  OpticalGrid? baselineGrid;
  Future<Map<String, dynamic>>? profile;
  Future<Map<String, dynamic>> loadProfile() async {
    try {
      return jsonDecode(
              await html.HttpRequest.getString('engineering/calibration.json'))
          as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  Timer? poller;
  int pollFailures = 0;

  void _status(String message) => send({'type': 'live-camera-status', 'message': message});

  void _rows(List<Map<String, dynamic>> rows, int epoch) {
    if (epoch != generation) return;
    if (rows.isEmpty) {
      _status('Connected – no camera photos in the table yet.');
      return;
    }
    final latest = rows.first;
    final evaluated = rows.where((r) => r['vision'] != null);
    pending = {
      ...latest,
      'assessment': evaluated.isEmpty ? null : evaluated.first
    };
    unawaited(_drain());
  }

  // Backup path: a plain query every 5 s, so photos still arrive if Realtime is off or blocked.
  Future<void> _poll(String value, int epoch) async {
    try {
      final result = await client
          .from('camera_frames')
          .select()
          .eq('device_id', value)
          .order('captured_at', ascending: false)
          .limit(12)
          .timeout(const Duration(seconds: 8));
      pollFailures = 0;
      _rows(List<Map<String, dynamic>>.from(result as List), epoch);
    } catch (error) {
      if (epoch != generation) return;
      pollFailures++;
      final text = error.toString();
      _status('Camera table not readable: '
          '${text.length > 140 ? text.substring(0, 140) : text} '
          '– check you are signed in and migration 16 ran.');
    }
  }

  void watch(String value) {
    if (device == value) return;
    dispose();
    device = value;
    final epoch = generation;
    _status('Camera feed starting… (device $value)');
    unawaited(_poll(value, epoch));
    poller = Timer.periodic(const Duration(seconds: 5), (_) {
      if (epoch == generation) unawaited(_poll(value, epoch));
    });
    subscription = client
        .from('camera_frames')
        .stream(primaryKey: ['id'])
        .eq('device_id', value)
        .order('captured_at', ascending: false)
        .limit(12)
        .listen((rows) => _rows(rows, epoch), onError: (Object error) {
          // Realtime failed – the 5 s backup query keeps photos coming.
          if (epoch == generation && pollFailures > 0) {
            _status('Camera events unavailable: $error');
          }
        });
  }

  Future<void> _drain() async {
    if (busy) return;
    busy = true;
    try {
      while (pending != null) {
        final row = pending!;
        final epoch = generation;
        pending = null;
        try {
          final stamp = DateTime.parse(row['captured_at'] as String);
          final age = DateTime.now().difference(stamp);
          // Allow up to 30 s of clock difference between this PC and Supabase.
          if (age < const Duration(seconds: -30) ||
              age > const Duration(seconds: 45)) {
            if (epoch == generation) {
              send({
                'type': 'live-camera-status',
                'message': age.isNegative
                    ? 'Photo time is ahead of this PC clock – sync the PC clock.'
                    : 'Latest photo is older than 45 s – waiting for a fresh capture.'
              });
            }
            continue;
          }
          if (frameId != row['id'] || cached == null) {
            final storage = client.storage.from('smartslope-live-camera');
            final bytes = await storage
                .download(row['storage_path'] as String)
                .timeout(const Duration(seconds: 10));
            final cfg = await (profile ??= loadProfile());
            final current = await measureCameraPixels(bytes, cfg);
            final grid = current.remove('grid') as OpticalGrid;
            if (epoch != generation) continue;
            final ref = row['baseline_id'] as String?;
            if (ref != baselineId || (ref != null && baselineGrid == null)) {
              double? reference;
              if (ref == row['id']) {
                reference = current['soil'] as double?;
                baselineGrid = grid;
              } else if (ref != null) {
                try {
                  final base = await storage
                      .download('${row['device_id']}/$ref.jpg')
                      .timeout(const Duration(seconds: 10));
                  final m = await measureCameraPixels(base, cfg);
                  reference = m['soil'] as double?;
                  baselineGrid = m['grid'] as OpticalGrid;
                } catch (_) {
                  reference = null;
                  baselineGrid = null;
                }
              }
              if (epoch != generation) continue;
              baselineId = ref;
              baselineSoil = reference;
            }
            final pixels = baselineId != null && baselineGrid != null
                ? grid.creepPixels(baselineGrid!)
                : null;
            current['creep_px'] = pixels;
            final scale = cfg['mm_per_pixel'];
            current['creep_mm'] = pixels != null && scale is num && scale > 0
                ? pixels * scale
                : null;
            cached = {
              'type': 'live-camera-frame',
              'id': row['id'],
              'device': row['device_id'],
              'captured': row['captured_at'],
              'image': 'data:image/jpeg;base64,${base64Encode(bytes)}',
              'metrics': current,
              'baseline': baselineId,
              'darkening': baselineSoil == null || current['soil'] == null
                  ? null
                  : ((baselineSoil! - (current['soil'] as double)) /
                          math.max(.02, baselineSoil!))
                      .clamp(0, 1)
            };
            frameId = row['id'] as String;
          }
          final assessment = row['assessment'] as Map<String, dynamic>?;
          final assessedTime =
              DateTime.tryParse(assessment?['captured_at']?.toString() ?? '');
          final recent = assessedTime != null &&
              DateTime.now().difference(assessedTime).inSeconds.abs() <= 45;
          String? sourceImage;
          if (recent && assessment != null) {
            if (assessment['id'] == frameId) {
              sourceImage = cached?['image'] as String?;
            } else if (assessment['id'] == assessedId) {
              sourceImage = assessedImage;
            } else {
              try {
                final source = await client.storage
                    .from('smartslope-live-camera')
                    .download(assessment['storage_path'] as String)
                    .timeout(const Duration(seconds: 8));
                sourceImage = 'data:image/jpeg;base64,${base64Encode(source)}';
              } catch (_) {
                sourceImage = null;
              }
            }
          }
          if (epoch == generation) {
            assessedId =
                sourceImage == null ? null : assessment?['id'] as String?;
            assessedImage = sourceImage;
            send({
              ...cached!,
              'vision': assessment?['vision'],
              'visionAt': assessment?['captured_at'],
              'visionImage': sourceImage
            });
          }
        } catch (_) {
          if (epoch == generation) {
            send({
              'type': 'live-camera-status',
              'message':
                  'Photo row found but the image could not be downloaded – check the file name in Storage (smartslope-01/<id>.jpg) and that you are signed in.'
            });
          }
        }
      }
    } finally {
      busy = false;
    }
  }

  void dispose() {
    generation++;
    subscription?.cancel();
    poller?.cancel();
    poller = null;
    assessedId = null;
    assessedImage = null;
    baselineGrid = null;
    subscription = null;
    device = null;
    pending = null;
    cached = null;
    frameId = null;
    baselineId = null;
    baselineSoil = null;
  }
}

// Browser-native JPEG decode. Only the 64×48 sample grid is processed in Dart.
Future<Map<String, dynamic>> measureCameraPixels(
    Uint8List bytes, Map<String, dynamic> profile) async {
  final url =
      html.Url.createObjectUrlFromBlob(html.Blob([bytes], 'image/jpeg'));
  try {
    final img = html.ImageElement();
    final ready = Completer<void>();
    final loaded = img.onLoad.listen((_) {
      if (!ready.isCompleted) ready.complete();
    });
    final failed = img.onError.listen((_) {
      if (!ready.isCompleted) {
        ready.completeError(StateError('JPEG decode failed'));
      }
    });
    try {
      img.src = url;
      await ready.future.timeout(const Duration(seconds: 8));
    } finally {
      await loaded.cancel();
      await failed.cancel();
    }
    final fine = html.CanvasElement(width: 160, height: 120).context2D;
    fine.drawImageScaled(img, 0, 0, 160, 120);
    final grid = OpticalGrid(fine.getImageData(0, 0, 160, 120).data, profile);
    final ctx = html.CanvasElement(width: 64, height: 48).context2D;
    ctx.drawImageScaled(img, 0, 0, 64, 48);
    final p = ctx.getImageData(0, 0, 64, 48).data;
    double sum = 0, square = 0, color = 0, center = 0, edge = 0;
    int nc = 0, ne = 0;
    for (var y = 0; y < 48; y++) {
      for (var x = 0; x < 64; x++) {
        final k = (y * 64 + x) * 4;
        final r = p[k] / 255, g = p[k + 1] / 255, b = p[k + 2] / 255;
        final lum = .299 * r + .587 * g + .114 * b;
        sum += lum;
        square += lum * lum;
        color += math.max(r, math.max(g, b)) - math.min(r, math.min(g, b));
        if (x >= 20 && x < 44 && y >= 14 && y < 34) {
          center += lum;
          nc++;
        }
        if ((x < 12 || x >= 52) && (y < 10 || y >= 38)) {
          edge += lum;
          ne++;
        }
      }
    }
    const n = 64 * 48;
    return {
      'brightness': sum / n,
      'contrast': math.sqrt(math.max(0.0, square / n - (sum / n) * (sum / n))),
      'chroma': color / n,
      'flashRatio': (center / nc) / math.max(.01, edge / ne),
      'soil': grid.normalizedSoil(),
      'grid': grid
    };
  } finally {
    html.Url.revokeObjectUrl(url);
  }
}

Future<Map<String, dynamic>?> recordedCameraNear(
    SupabaseClient client, String device, DateTime time) async {
  // 1) Live camera bridge recordings (every few seconds, with AI vision).
  try {
    final bridged = await _bridgeFrameNear(client, device, time);
    if (bridged != null) return bridged;
  } catch (_) {
    // Table or bucket not available to this account: try the station photos.
  }
  // 2) ESP32-CAM station photos (high_risk_photos) and 3) incident photos,
  //    taken around the replayed moment.
  final from = time.subtract(const Duration(minutes: 2)).toUtc().toIso8601String();
  final to = time.add(const Duration(minutes: 2)).toUtc().toIso8601String();
  final candidates = <Map<String, dynamic>>[];
  try {
    final rows = await client
        .from('high_risk_photos')
        .select('id,created_at,image_url,trigger,event_id')
        .or('device_id.eq.$device,device_id.is.null')
        .gte('created_at', from)
        .lte('created_at', to)
        .limit(20);
    for (final r in rows) {
      final url = r['image_url']?.toString() ?? '';
      if (url.startsWith('http')) {
        candidates.add({
          'id': 'hrp-${r['id']}',
          'table': 'high_risk_photos',
          'rowId': r['id'],
          'captured': r['created_at'],
          'url': url,
          'label': 'ESP32-CAM photo${r['event_id'] == null ? '' : ' · event #${r['event_id']}'}'
        });
      }
    }
  } catch (_) {}
  try {
    final rows = await client
        .from('incident_media')
        .select('id,captured_at,storage_path')
        .eq('device_id', device)
        .eq('media_type', 'photo')
        .gte('captured_at', from)
        .lte('captured_at', to)
        .limit(20);
    for (final r in rows) {
      final path = r['storage_path']?.toString() ?? '';
      if (path.isEmpty) continue;
      candidates.add({
        'id': 'im-${r['id']}',
        'table': 'incident_media',
        'rowId': r['id'],
        'captured': r['captured_at'],
        'path': path,
        'label': 'Incident photo'
      });
    }
  } catch (_) {}
  if (candidates.isEmpty) return null;
  int distance(Map<String, dynamic> r) =>
      (DateTime.tryParse('${r['captured']}')?.difference(time).inMilliseconds ?? 1 << 40).abs();
  candidates.sort((a, b) => distance(a).compareTo(distance(b)));
  final best = candidates.first;
  // Saved AI result (analysed once, reused every time). If there is none yet,
  // the twin view asks for it right after showing the photo (PhotoVision.get).
  final k = PhotoVision.key(best['table'] as String, best['rowId'] as Object);
  final saved = (await PhotoVision.storedMany(client, [k]))[k];
  return {
    'id': best['id'],
    'captured': best['captured'],
    'vision': saved?['vision'],
    'visionNote': saved == null ? 'AI analysing this photo (first view)…' : PhotoVision.when(saved),
    'visionAt': best['captured'],
    'photoTable': best['table'],
    'photoId': best['rowId'],
    'label': best['label'],
    'image': await _photoImage(client, best),
  };
}

/// Image for the twin: embedded bytes when readable (works for private buckets
/// and avoids cross-origin problems in 3D textures), otherwise the link itself.
Future<String> _photoImage(SupabaseClient client, Map<String, dynamic> photo) async {
  try {
    if (photo['path'] != null) {
      final bytes = await client.storage
          .from('smartslope-evidence')
          .download(photo['path'] as String)
          .timeout(const Duration(seconds: 10));
      return 'data:image/jpeg;base64,${base64Encode(bytes)}';
    }
    final url = photo['url'] as String;
    final m = RegExp(r'/storage/v1/object/(?:public|sign|authenticated)/([^/]+)/([^?]+)')
        .firstMatch(url);
    if (m != null) {
      final bytes = await client.storage
          .from(m.group(1)!)
          .download(Uri.decodeComponent(m.group(2)!))
          .timeout(const Duration(seconds: 10));
      return 'data:image/jpeg;base64,${base64Encode(bytes)}';
    }
    return url;
  } catch (_) {
    return (photo['url'] ?? '') as String;
  }
}

Future<Map<String, dynamic>?> _bridgeFrameNear(
    SupabaseClient client, String device, DateTime time) async {
  final rows = await client
      .from('camera_frames')
      .select('id,captured_at,storage_path,vision')
      .eq('device_id', device)
      .gte('captured_at',
          time.subtract(const Duration(seconds: 15)).toUtc().toIso8601String())
      .lte('captured_at',
          time.add(const Duration(seconds: 15)).toUtc().toIso8601String())
      .order('captured_at')
      .limit(32);
  if (rows.isEmpty) return null;
  int distance(Map<String, dynamic> r) =>
      DateTime.parse(r['captured_at'] as String)
          .difference(time)
          .inMilliseconds
          .abs();
  rows.sort((a, b) => distance(a).compareTo(distance(b)));
  final row = rows.first;
  final bytes = await client.storage
      .from('smartslope-live-camera')
      .download(row['storage_path'] as String)
      .timeout(const Duration(seconds: 10));
  return {
    'id': row['id'],
    'captured': row['captured_at'],
    'vision': row['vision'],
    'image': 'data:image/jpeg;base64,${base64Encode(bytes)}'
  };
}
