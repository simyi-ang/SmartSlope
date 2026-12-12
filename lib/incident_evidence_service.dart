// Cross-platform evidence queries; browser-only interactions are isolated.
import 'evidence_browser.dart' as browser;

import 'package:supabase_flutter/supabase_flutter.dart';
import 'photo_vision.dart';

const evidenceBucket = 'smartslope-evidence';

class SlopeIncident {
  const SlopeIncident({required this.type, required this.row});
  final String type; // 'high_risk' or 'warning'
  final Map<String, dynamic> row;

  int? get id => (row['id'] as num?)?.toInt();
  String get deviceId => '${row['device_id'] ?? 'smartslope-01'}';
  String get status => '${row['status'] ?? 'UNKNOWN'}';
  String get title => type == 'high_risk' ? 'High-risk event #$id' : 'Warning event #$id';
  String? get startedAt => row['started_at']?.toString();
}

class EvidenceMedia {
  const EvidenceMedia({required this.url, required this.type, required this.caption,
    this.capturedAt, this.source = 'Stored incident evidence'});
  final String url;
  final String type; // photo or video
  final String caption;
  final String? capturedAt;
  final String source;
}

class IncidentEvidenceBundle {
  const IncidentEvidenceBundle({this.camera, this.media = const [], this.note = ''});
  final Map<String, dynamic>? camera;
  final List<EvidenceMedia> media;
  final String note;
}

class IncidentEvidenceService {
  IncidentEvidenceService({SupabaseClient? client}) : client = client ?? Supabase.instance.client;
  final SupabaseClient client;

  Future<List<SlopeIncident>> loadIncidents(String deviceId) async {
    final all = <SlopeIncident>[];
    for (final entry in ['high_risk', 'warning']) {
      final table = entry == 'high_risk' ? 'high_risk_events' : 'warning_events';
      try {
        final data = await client.from(table).select().eq('device_id', deviceId)
          .order('started_at', ascending: false).limit(12);
        all.addAll(List<Map<String, dynamic>>.from(data)
            .map((row) => SlopeIncident(type: entry, row: row)));
      } catch (_) {
        // Keep the other event category usable if one table has no SELECT policy.
      }
    }
    all.sort((a, b) => (b.startedAt ?? '').compareTo(a.startedAt ?? ''));
    return all.take(12).toList();
  }

  Future<IncidentEvidenceBundle> loadEvidence(String deviceId, SlopeIncident? incident) async {
    final media = <EvidenceMedia>[];
    final notes = <String>[];
    Map<String, dynamic>? camera;
    try {
      camera = await client.from('camera_info').select()
        .eq('device_id', deviceId)
        .order('updated_at', ascending: false).limit(1).maybeSingle();
    } catch (_) {
      notes.add('Camera configuration is not readable by this account.');
    }

    if (incident != null && incident.id != null) {
      if (incident.type == 'high_risk') {
        try {
          // Some camera firmware leaves device_id empty: the event link is enough.
          final photos = await client.from('high_risk_photos').select()
            .eq('event_id', incident.id!)
            .or('device_id.eq.$deviceId,device_id.is.null')
            .order('created_at', ascending: false).limit(20);
          final shown = photos.where((r) => isHttpUrl(r['image_url']?.toString())).toList();
          final ai = await _visions(shown.map((r) => ('high_risk_photos', r['id'] as Object)).toList());
          for (final row in shown) {
            final k = PhotoVision.key('high_risk_photos', row['id'] as Object);
            media.add(EvidenceMedia(url: row['image_url'].toString(), type: 'photo',
              caption: 'Camera capture${row['trigger'] == null ? '' : ' · ${row['trigger']}'}'
                  '\n${PhotoVision.describe(ai[k])}${ai[k]?['vision'] != null ? '\n(${PhotoVision.when(ai[k])})' : ''}',
              capturedAt: row['created_at']?.toString(),
              source: 'Existing high_risk_photos'));
          }
        } catch (_) {
          notes.add('Existing high-risk photos are unavailable (check SELECT policy).');
        }
      }
      try {
        final files = await client.from('incident_media').select()
          .eq('device_id', deviceId).eq('event_type', incident.type)
          .eq('event_id', incident.id!).order('captured_at', ascending: false).limit(25);
        final aiMedia = await _visions(files
            .where((r) => r['media_type'] == 'photo')
            .map((r) => ('incident_media', r['id'] as Object)).toList());
        for (final row in files) {
          final path = row['storage_path']?.toString();
          if (path == null || !path.startsWith('$deviceId/')) continue;
          try {
            final signedUrl = await client.storage.from(evidenceBucket).createSignedUrl(path, 900);
            media.add(EvidenceMedia(url: signedUrl,
              type: '${row['media_type']}',
              caption: '${row['caption'] ?? 'Recorded evidence'}'
                  '${row['media_type'] == 'photo' ? '\n${PhotoVision.describe(aiMedia[PhotoVision.key('incident_media', row['id'] as Object)])}' : ''}',
              capturedAt: row['captured_at']?.toString(),
              source: 'Private Supabase Storage (15-min URL)'));
          } catch (_) {
            notes.add('A private recording cannot be opened (check storage access).');
          }
        }
      } catch (_) {
        notes.add('Optional incident_media table unavailable. Run SQL 03 to add saved videos.');
      }
    }
    return IncidentEvidenceBundle(camera: camera, media: media, note: notes.join(' '));
  }

  /// Saved AI results for these photos. Photos never analysed before are
  /// analysed now – once, by the server, which saves the answer for everyone.
  /// At most 3 new analyses per opening (AI rate limits); the rest on later views.
  Future<Map<String, Map<String, dynamic>?>> _visions(List<(String, Object)> photos) async {
    final keys = [for (final p in photos) PhotoVision.key(p.$1, p.$2)];
    final out = <String, Map<String, dynamic>?>{...await PhotoVision.storedMany(client, keys)};
    final missing = photos.where((p) => !out.containsKey(PhotoVision.key(p.$1, p.$2))).take(3).toList();
    final fresh = await Future.wait(missing.map((p) => PhotoVision.get(client, p.$1, p.$2)
        .timeout(const Duration(seconds: 45), onTimeout: () => {'error': 'AI still analysing – reopen in a moment'})));
    for (var i = 0; i < missing.length; i++) {
      out[PhotoVision.key(missing[i].$1, missing[i].$2)] = fresh[i];
    }
    return out;
  }

  static bool isHttpUrl(String? value) {
    if (value == null) return false;
    final uri = Uri.tryParse(value);
    return uri != null && uri.hasAuthority && (uri.scheme == 'http' || uri.scheme == 'https');
  }

  static void openExternal(String? url) {
    if (!isHttpUrl(url)) return;
    browser.openEvidenceUrl(url!);
  }

  /// Signed-in team user attaches an ACTUAL local photo/recorded video to an
  /// existing incident. This does not make recordings or generate fake footage.
  Future<void> uploadEvidence(SlopeIncident incident) async {
    final file = await browser.selectEvidenceFile();
    if (file == null) return;
    const allowed = ['image/jpeg', 'image/png', 'image/webp', 'video/mp4', 'video/webm'];
    if (!allowed.contains(file.mimeType)) throw Exception('Choose JPG, PNG, WebP, MP4, or WebM.');
    if (file.bytes.lengthInBytes > 25 * 1024 * 1024) throw Exception('File is over the 25 MB prototype limit.');
    final user = client.auth.currentUser;
    if (user == null) throw Exception('Sign in to upload evidence.');
    final bytes = file.bytes;
    final ext = file.name.split('.').last.toLowerCase();
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final path = '${incident.deviceId}/${incident.type}/${incident.id}/$stamp.$ext';
    final type = file.mimeType.startsWith('video/') ? 'video' : 'photo';
    await client.storage.from(evidenceBucket).uploadBinary(
      path, bytes, fileOptions: FileOptions(contentType: file.mimeType, upsert: false));
    try {
      await client.from('incident_media').insert({
        'device_id': incident.deviceId,
        'event_type': incident.type,
        'event_id': incident.id,
        'media_type': type,
        'storage_path': path,
        'caption': file.name.substring(0, file.name.length > 150 ? 150 : file.name.length),
        'uploaded_by': user.id,
      });
    } catch (_) {
      // Avoid creating an unreferenced evidence object on metadata failure.
      try { await client.storage.from(evidenceBucket).remove([path]); }
      catch (_) { /* Cleanup requires delete policy; admin can resolve orphan. */ }
      rethrow;
    }
  }
}
