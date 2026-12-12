// Live model benchmark: baseline vs MLR vs Kalman trend vs trained GBDT, ensemble and Fukuzono time-to-failure.
// Same numbers as the 3D twin's "Model ensemble & time-to-failure" section (web/engineering/models.js).
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'advanced_models.dart';

class ModelBenchmarkCard extends StatefulWidget {
  const ModelBenchmarkCard({super.key, this.deviceId = 'smartslope-01'});
  final String deviceId;
  @override
  State<ModelBenchmarkCard> createState() => _ModelBenchmarkCardState();
}

class _ModelBenchmarkCardState extends State<ModelBenchmarkCard> {
  List<TiltPoint> rows = [];
  Map<String, dynamic>? mlr, gbdt;
  String? error;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    _load();
    timer = Timer.periodic(const Duration(seconds: 30), (_) => _load());
  }

  @override
  void dispose() { timer?.cancel(); super.dispose(); }

  double? _d(Object? v) => v is num ? v.toDouble() : double.tryParse('$v');

  Future<void> _load() async {
    final db = Supabase.instance.client;
    try {
      final r = await db.from('slope_readings').select('created_at,tilt_deg,soil_pct,rain_pct,vib_last_60s')
          .eq('device_id', widget.deviceId).order('created_at', ascending: false).limit(360);
      final pts = <TiltPoint>[];
      for (final x in r) {
        final t = DateTime.tryParse('${x['created_at']}'), tilt = _d(x['tilt_deg']);
        if (t == null || tilt == null) continue;
        pts.add(TiltPoint(t.millisecondsSinceEpoch, tilt, soil: _d(x['soil_pct']), rain: _d(x['rain_pct']), vib: _d(x['vib_last_60s'])));
      }
      pts.sort((a, b) => a.t.compareTo(b.t));
      Map<String, dynamic>? m;
      try {
        final mm = await db.from('mlr_models').select().eq('device_id', widget.deviceId).eq('active', true).limit(1);
        if (mm.isNotEmpty) m = Map<String, dynamic>.from(mm.first);
      } catch (_) {}
      Map<String, dynamic>? g;
      try {
        final bundle = NetworkAssetBundle(Uri.base);
        final man = jsonDecode(await bundle.loadString('engineering/models/manifest.json', cache: false));
        if (man is Map && man['gbdt'] is String) {
          g = Map<String, dynamic>.from(jsonDecode(await bundle.loadString('engineering/models/${man['gbdt']}', cache: false)) as Map);
        }
      } catch (_) {/* no trained GBDT yet */}
      if (mounted) setState(() { rows = pts; mlr = m; gbdt = g; error = null; });
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  double? _mlr(TiltPoint r) {
    final m = mlr;
    if (m == null || r.soil == null || r.rain == null || r.vib == null) return null;
    final c = [m['intercept'], m['coef_soil'], m['coef_rain'], m['coef_tilt'], m['coef_vibration']].map(_d).toList();
    if (c.any((v) => v == null)) return null;
    return c[0]! + c[1]! * r.soil! + c[2]! * r.rain! + c[3]! * r.tilt + c[4]! * r.vib!;
  }

  Map<String, double?> _feat(TiltPoint r) => {'soil_pct': r.soil, 'rain_pct': r.rain, 'tilt_t0_deg': r.tilt, 'vib_last_60s': r.vib};

  @override
  Widget build(BuildContext context) {
    Widget card(Widget child) => Card(
          margin: const EdgeInsets.only(bottom: 16),
          child: Padding(padding: const EdgeInsets.all(16), child: child),
        );
    const title = Text('🧠 Model ensemble & time-to-failure (live back-test)', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16));
    if (error != null) return card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title, Text('Could not load readings: $error')]));
    if (rows.length < 6) return card(const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title, Text('Needs at least 6 readings of history.')]));

    final predictors = <String, Predictor>{
      'No change (baseline)': (r, k) => r.tilt,
      'MLR': (r, k) => _mlr(r),
      'Kalman trend': (r, k) => kalmanProjection(k),
      if (gbdt != null) 'GBDT (trained)': (r, k) => gbdtPredict(gbdt, _feat(r)),
    };
    final bt = backtest(rows, predictors);
    final ks = kalman(rows), k = ks.last, last = rows.last;
    final now = <String, double?>{for (final e in predictors.entries) e.key: e.value(last, k)};
    final fallback = {'No change (baseline)': _d(mlr?['baseline_rmse']) ?? .0959, 'MLR': _d(mlr?['rmse']) ?? .0959, 'Kalman trend': .12, 'GBDT (trained)': _d(gbdt?['rmse']) ?? .1};
    final rm = {for (final n in now.keys) n: (bt[n]?.n ?? 0) >= 5 ? bt[n]!.rmse : fallback[n]!};
    final e = ensemble(now, rm);
    final best = (rm.keys.toList()..sort((a, b) => rm[a]!.compareTo(rm[b]!))).first;
    final f = fukuzono(ks);

    TableRow row(List<String> c, {bool head = false, bool hi = false}) => TableRow(
          decoration: BoxDecoration(color: hi ? const Color(0xFFECFDF5) : null),
          children: [for (final x in c) Padding(padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
              child: Text(x, style: TextStyle(fontSize: 12.5, fontWeight: head || hi ? FontWeight.w800 : FontWeight.w400)))],
        );
    return card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      title,
      const SizedBox(height: 4),
      Text('Every model is scored on this station’s last ${rows.length} readings against what was measured 10 minutes later. '
          'The baseline “no change” is what every model must beat.', style: const TextStyle(fontSize: 12, color: Colors.black54)),
      const SizedBox(height: 8),
      Table(columnWidths: const {0: FlexColumnWidth(2.2)}, children: [
        row(['Model', 'Now → +10 min', 'MAE', 'RMSE', 'Ensemble weight'], head: true),
        for (final n in now.keys)
          row([
            n,
            now[n] == null ? '–' : '${now[n]!.toStringAsFixed(2)}°',
            (bt[n]?.n ?? 0) > 0 ? bt[n]!.mae.toStringAsFixed(3) : '–',
            '${rm[n]!.toStringAsFixed(3)}${(bt[n]?.n ?? 0) >= 5 ? '' : '*'}',
            e?.weights[n] == null ? '–' : '${(e!.weights[n]! * 100).round()}%',
          ], hi: n == best),
      ]),
      const SizedBox(height: 8),
      if (e != null)
        Text('Ensemble ${e.value.toStringAsFixed(2)}° (95%: ${e.lo.toStringAsFixed(2)}–${e.hi.toStringAsFixed(2)}°) · models agree ${(e.agreement * 100).round()}% · '
            'Kalman tilt ${k.tilt.toStringAsFixed(2)}° (raw ${last.tilt.toStringAsFixed(2)}°), creep ${(k.v * 60).toStringAsFixed(3)}°/h',
            style: const TextStyle(fontWeight: FontWeight.w700)),
      Text('Fukuzono time-to-failure: ${f.state == 'accelerating' ? '≈ ${f.ttfMin!.round()} min (${f.note})' : f.state == 'critical' ? 'critical now' : f.note.isEmpty ? f.state : f.note}',
          style: TextStyle(fontWeight: FontWeight.w700, color: f.state == 'accelerating' || f.state == 'critical' ? Colors.red.shade800 : Colors.black87)),
      const SizedBox(height: 4),
      Text('* too few pairs yet – the validation RMSE is used. '
          '${gbdt == null ? 'GBDT: no trained model yet – run python/train_gbdt.py (writes web/engineering/models/gbdt_model.json).' : 'GBDT ${gbdt!['version']}: hold-out MAE ${(_d(gbdt!['mae']) ?? 0).toStringAsFixed(3)} vs baseline ${(_d(gbdt!['baseline_mae']) ?? 0).toStringAsFixed(3)}.'}',
          style: const TextStyle(fontSize: 11, color: Colors.black54)),
    ]));
  }
}
