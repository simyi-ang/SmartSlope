// SmartSlope multi-model forecasting – Dart port of web/engineering/models.js (same maths, same numbers).
//  Kalman filter (tilt + creep velocity) · Fukuzono inverse-velocity time-to-failure · trained GBDT (JSON from
//  python/train_gbdt.py) · live back-test against the reading 10 min later · inverse-variance ensemble.
import 'dart:math' as math;

class TiltPoint {
  const TiltPoint(this.t, this.tilt, {this.soil, this.rain, this.vib});
  final int t; // epoch ms
  final double tilt;
  final double? soil, rain, vib;
}

class KalmanState {
  const KalmanState(this.t, this.raw, this.tilt, this.v);
  final int t;
  final double raw, tilt, v; // v = creep velocity °/min
}

/// Constant-velocity Kalman filter. q = random-acceleration noise (°²/min³), r = measurement noise (°²).
List<KalmanState> kalman(List<TiltPoint> points, {double q = 2e-5, double r = .0225}) {
  final out = <KalmanState>[];
  double? x0;
  double x1 = 0, p00 = 1, p01 = 0, p10 = 0, p11 = .01;
  int tPrev = 0;
  for (final p in points) {
    if (!p.tilt.isFinite) continue;
    if (x0 == null) { x0 = p.tilt; tPrev = p.t; out.add(KalmanState(p.t, p.tilt, x0, 0)); continue; }
    final dt = ((p.t - tPrev) / 60000).clamp(1 / 60, 30).toDouble();
    tPrev = p.t;
    x0 = x0 + dt * x1;
    final q00 = q * dt * dt * dt / 3, q01 = q * dt * dt / 2, q11 = q * dt;
    final a00 = p00 + dt * (p10 + p01) + dt * dt * p11 + q00, a01 = p01 + dt * p11 + q01, a10 = p10 + dt * p11 + q01, a11 = p11 + q11;
    final y = p.tilt - x0, s = a00 + r, k0 = a00 / s, k1 = a10 / s;
    x0 = x0 + k0 * y;
    x1 = x1 + k1 * y;
    p00 = (1 - k0) * a00; p01 = (1 - k0) * a01; p10 = a10 - k1 * a00; p11 = a11 - k1 * a01;
    out.add(KalmanState(p.t, p.tilt, x0, x1));
  }
  return out;
}

class FukuzonoResult {
  const FukuzonoResult(this.state, {this.ttfMin, this.r2, this.note = ''});
  final String state; // no-data | stable | watch | accelerating | critical
  final double? ttfMin, r2;
  final String note;
}

FukuzonoResult fukuzono(List<KalmanState> s, {double windowMin = 60, double vMin = .005, int minPoints = 5, double minR2 = .8, double critical = 5}) {
  if (s.isEmpty) return const FukuzonoResult('no-data');
  final now = s.last.t, last = s.last;
  if (last.tilt >= critical) return FukuzonoResult('critical', ttfMin: 0, note: 'Filtered tilt ${last.tilt.toStringAsFixed(2)}° ≥ $critical°');
  final pts = s.where((p) => now - p.t <= windowMin * 60000 && p.v > vMin).toList();
  if (pts.length < minPoints) return FukuzonoResult('stable', note: 'Creep ${math.max(0, last.v * 60).toStringAsFixed(2)}°/h – no acceleration');
  final xs = [for (final p in pts) (p.t - now) / 60000], ys = [for (final p in pts) 1 / p.v];
  final n = xs.length, mx = xs.reduce((a, b) => a + b) / n, my = ys.reduce((a, b) => a + b) / n;
  double sxy = 0, sxx = 0, syy = 0;
  for (var i = 0; i < n; i++) { sxy += (xs[i] - mx) * (ys[i] - my); sxx += (xs[i] - mx) * (xs[i] - mx); syy += (ys[i] - my) * (ys[i] - my); }
  if (sxx == 0) return const FukuzonoResult('stable');
  final b = sxy / sxx, a = my - b * mx, r2 = syy == 0 ? 0.0 : (sxy * sxy) / (sxx * syy);
  if (b >= 0) return const FukuzonoResult('stable', note: 'Velocity not increasing (1/v not falling)');
  if (r2 < minR2) return FukuzonoResult('watch', r2: r2, note: 'Velocity rising but fit is weak (R² ${r2.toStringAsFixed(2)})');
  return FukuzonoResult('accelerating', ttfMin: math.max(0.0, -a / b), r2: r2, note: '1/v falling, R² ${r2.toStringAsFixed(2)} over $n points');
}

/// Evaluates the JSON exported by python/train_gbdt.py.
double? gbdtPredict(Map<String, dynamic>? m, Map<String, double?> x) {
  if (m == null || m['trees'] is! List) return null;
  final feats = (m['features'] as List).map((e) => '$e').toList();
  final f = [for (final k in feats) x[k]];
  if (f.any((v) => v == null || !v.isFinite)) return null;
  double s = (m['init'] as num).toDouble();
  final lr = (m['lr'] as num).toDouble();
  for (final tr in m['trees'] as List) {
    final l = tr['l'] as List, r = tr['r'] as List, fi = tr['f'] as List, th = tr['t'] as List, v = tr['v'] as List;
    var i = 0;
    while (l[i] != -1) { i = f[fi[i] as int]! <= (th[i] as num) ? l[i] as int : r[i] as int; }
    s += lr * (v[i] as num).toDouble();
  }
  return m['target'] == 'delta' ? x['tilt_t0_deg']! + s : s;
}

class Score {
  const Score(this.n, this.mae, this.rmse);
  final int n;
  final double mae, rmse;
}

typedef Predictor = double? Function(TiltPoint row, KalmanState? k);

/// Scores each predictor against the reading CLOSEST to +10 min (within ±90 s).
Map<String, Score> backtest(List<TiltPoint> rows, Map<String, Predictor> predictors, {int tolMs = 90000}) {
  final ks = kalman(rows), byT = {for (final k in ks) k.t: k};
  final err = {for (final k in predictors.keys) k: <double>[]};
  var j = 0;
  for (var i = 0; i < rows.length; i++) {
    final target = rows[i].t + 600000;
    while (j < rows.length - 1 && rows[j].t < target - tolMs) { j++; }
    while (j < rows.length - 1 && (rows[j + 1].t - target).abs() <= (rows[j].t - target).abs()) { j++; }
    final r = rows[j];
    if ((r.t - target).abs() > tolMs) continue;
    predictors.forEach((name, fn) {
      final p = fn(rows[i], byT[rows[i].t]);
      if (p != null && p.isFinite) err[name]!.add(p - r.tilt);
    });
  }
  return {
    for (final e in err.entries)
      e.key: e.value.isEmpty
          ? const Score(0, double.nan, double.nan)
          : Score(e.value.length, e.value.fold<double>(0, (a, b) => a + b.abs()) / e.value.length,
              math.sqrt(e.value.fold<double>(0, (a, b) => a + b * b) / e.value.length)),
  };
}

class EnsembleResult {
  const EnsembleResult(this.value, this.sigma, this.weights, this.agreement);
  final double value, sigma, agreement;
  final Map<String, double> weights;
  double get lo => value - 1.96 * sigma;
  double get hi => value + 1.96 * sigma;
}

EnsembleResult? ensemble(Map<String, double?> preds, Map<String, double> rmse) {
  final ks = preds.keys.where((k) => preds[k] != null && preds[k]!.isFinite && (rmse[k] ?? 0) > 0).toList();
  if (ks.isEmpty) return null;
  final w = {for (final k in ks) k: 1 / math.pow(math.max(1e-4, rmse[k]!), 2)};
  final total = w.values.reduce((a, b) => a + b);
  final value = ks.fold<double>(0, (a, k) => a + w[k]! * preds[k]!) / total;
  final vals = [for (final k in ks) preds[k]!];
  final spread = vals.reduce(math.max) - vals.reduce(math.min);
  final worst = ks.map((k) => rmse[k]!).reduce(math.max);
  return EnsembleResult(value, math.sqrt(1 / total), {for (final k in ks) k: w[k]! / total}, (1 - spread / (4 * worst)).clamp(0.0, 1.0).toDouble());
}

double? kalmanProjection(KalmanState? k) => k == null ? null : k.tilt + k.v.clamp(-.05, .5) * 10;
