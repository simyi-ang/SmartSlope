// SmartSlope STARTER forecaster – works immediately, needs no training data.
//
// Used only while no trained MLR model is active. It is NOT machine learning and
// NOT trained on SmartSlope experiments, and the UI always labels it that way.
// Once a validated MLR model is activated in `mlr_models`, the app uses MLR instead.
//
// Method (same logic as web/slope_twin.html, so app and 3D twin agree):
//   1. Trend: least-squares slope of tilt over the last 5 minutes (needs >= 4
//      readings spanning >= 60 s), projected 10 minutes ahead, weighted 0.6 and
//      clamped to -2..+4 degrees.
//   2. Condition drift with hand-set coefficients:
//      0.012 x (soil - 50)+  +  0.006 x (rain - 40)+  +  0.009 x vibration
//   predicted = max(0, tilt_now + 0.6 x trend + drift)
import 'dart:math' as math;

class StarterForecast {
  const StarterForecast({
    required this.current,
    required this.predicted,
    required this.trendDeg,
    required this.driftDeg,
    required this.usedTrend,
  });

  static const label = 'Starter forecast · NOT trained on SmartSlope data';
  static const explanation =
      'Trend of the last 5 minutes plus hand-set rain/soil/vibration rules. '
      'Replaced automatically by the trained MLR model once one is activated.';

  final double current;
  final double predicted;
  final double trendDeg;
  final double driftDeg;
  final bool usedTrend;

  static double? _n(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

  /// [newestFirst] are slope_readings rows, newest first.
  static StarterForecast? compute(List<Map<String, dynamic>> newestFirst) {
    if (newestFirst.isEmpty) return null;
    final latest = newestFirst.first;
    final tilt = _n(latest['tilt_deg']);
    final t0 = DateTime.tryParse('${latest['created_at'] ?? ''}');
    if (tilt == null) return null;

    var trend = 0.0;
    var usedTrend = false;
    if (t0 != null) {
      final xs = <double>[], ys = <double>[];
      for (final row in newestFirst) {
        final t = DateTime.tryParse('${row['created_at'] ?? ''}');
        final v = _n(row['tilt_deg']);
        if (t == null || v == null) continue;
        final age = t0.difference(t).inMilliseconds / 1000;
        if (age < 0) continue;
        if (age > 300) break;
        xs.add(-age);
        ys.add(v);
      }
      if (xs.length >= 4 && (xs.reduce(math.max) - xs.reduce(math.min)) >= 60) {
        final mx = xs.reduce((a, b) => a + b) / xs.length;
        final my = ys.reduce((a, b) => a + b) / ys.length;
        var sxy = 0.0, sxx = 0.0;
        for (var i = 0; i < xs.length; i++) {
          sxy += (xs[i] - mx) * (ys[i] - my);
          sxx += (xs[i] - mx) * (xs[i] - mx);
        }
        if (sxx > 0) {
          trend = (sxy / sxx * 600).clamp(-2.0, 4.0).toDouble();
          usedTrend = true;
        }
      }
    }
    final soil = _n(latest['soil_pct']) ?? 0, rain = _n(latest['rain_pct']) ?? 0, vib = _n(latest['vib_last_60s']) ?? 0;
    final drift = 0.012 * math.max(soil - 50, 0) + 0.006 * math.max(rain - 40, 0) + 0.009 * vib;
    final predicted = math.max(0.0, tilt + 0.6 * trend + drift);
    return StarterForecast(current: tilt, predicted: predicted, trendDeg: trend, driftDeg: drift, usedTrend: usedTrend);
  }
}
