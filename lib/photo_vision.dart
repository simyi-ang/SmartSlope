// AI analysis of RECORDED photos: analysed once by the server, saved in
// smartslope_photo_vision (sql/25), and the saved answer is reused every time
// the photo is viewed again – by anyone. The browser never writes the result.
import 'package:supabase_flutter/supabase_flutter.dart';

class PhotoVision {
  /// One request per photo per app session (no duplicate AI calls while the
  /// first one is still running).
  static final Map<String, Future<Map<String, dynamic>?>> _pending = {};
  static final Map<String, Map<String, dynamic>> _known = {};

  static String key(String table, Object id) => '$table:$id';

  /// Saved results for many photos in one query (no AI call).
  static Future<Map<String, Map<String, dynamic>>> storedMany(
      SupabaseClient client, Iterable<String> keys) async {
    final want = keys.where((k) => !_known.containsKey(k)).toSet().toList();
    if (want.isNotEmpty) {
      try {
        final rows = await client
            .from('smartslope_photo_vision')
            .select('photo_key,vision,model,analysed_at')
            .inFilter('photo_key', want);
        for (final r in rows) {
          _known['${r['photo_key']}'] = {...r, 'cached': true};
        }
      } catch (_) {
        // Table not created yet (sql/25) – callers simply show "not analysed".
      }
    }
    return {for (final k in keys) if (_known[k] != null) k: _known[k]!};
  }

  /// Saved result, or – the first time only – ask the server to analyse and save it.
  /// Returns {vision, model, analysed_at, cached} or {error} / null.
  static Future<Map<String, dynamic>?> get(
      SupabaseClient client, String table, Object id) {
    final k = key(table, id);
    final known = _known[k];
    if (known != null) return Future.value(known);
    return _pending[k] ??= () async {
      try {
        final saved = await storedMany(client, [k]);
        if (saved[k] != null) return saved[k];
        final res = await client.functions
            .invoke('smartslope-cctv-vision', body: {
              'photo': {'table': table, 'id': id}
            })
            .timeout(const Duration(seconds: 60));
        final data = res.data;
        if (data is Map && data['available'] == true && data['vision'] is Map) {
          final out = Map<String, dynamic>.from(data);
          _known[k] = out;
          return out;
        }
        return {'error': data is Map ? (data['reason'] ?? data['error'] ?? 'AI unavailable') : 'AI unavailable'};
      } catch (e) {
        return {'error': 'AI check failed: $e'};
      } finally {
        _pending.remove(k);
      }
    }();
  }

  /// Short human text, e.g. "AI: flood (high) · ~4 people · water covers the road".
  static String describe(Map<String, dynamic>? r) {
    if (r == null) return 'AI: not analysed yet';
    if (r['error'] != null) return 'AI: ${r['error']}';
    final v = Map<String, dynamic>.from(r['vision'] as Map);
    if (v['relevant'] == false) return 'AI: not a slope/road scene';
    final hz = [v['situation'], ...((v['also'] as List?) ?? const [])]
        .map((e) => '$e'.replaceAll('_', ' '))
        .join(' + ');
    final people = (v['people_count'] as num?)?.toInt() ?? -1;
    final parts = [
      v['situation'] == 'clear' ? 'no hazard seen' : '$hz (${v['confidence']})',
      if (people > 0) '~$people people',
      if ('${v['weather']}' != 'uncertain') '${v['weather']}'.replaceAll('_', ' '),
      if ('${v['summary'] ?? ''}'.isNotEmpty) '${v['summary']}',
    ];
    return 'AI: ${parts.join(' · ')}';
  }

  static String when(Map<String, dynamic>? r) {
    final t = DateTime.tryParse('${r?['analysed_at'] ?? ''}')?.toLocal();
    if (t == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return 'analysed once on ${t.day}/${t.month} ${two(t.hour)}:${two(t.minute)} · ${r?['model'] ?? ''}';
  }
}
