import 'dart:math';

// A transparent decision-tree BASELINE for a classroom prototype.
// These thresholds are NOT trained or calibrated for a real slope and must
// never be presented as a validated physical landslide prediction.
class LocalAssessment {
  const LocalAssessment({
    required this.level,
    required this.rule,
    required this.reasons,
    required this.anomalyMessage,
    required this.missingFields,
  });

  final String level;
  final String rule;
  final List<String> reasons;
  final String anomalyMessage;
  final List<String> missingFields;
}

/// One shared set of thresholds (must match the station firmware constants).
class RiskRules {
  static const double soilWet = 60;     // %
  static const double rainWet = 50;     // %
  static const double shakePulses = 10; // SW-420 pulses per 60 s (VIB_HIGH_60S)
  static const double tiltWarn = 3;     // degrees
  static const double tiltHigh = 5;     // degrees
}

class SmartSlopeAnalyzer {
  static double? number(dynamic raw) {
    if (raw is num) return raw.toDouble();
    return double.tryParse('$raw');
  }

  static LocalAssessment evaluate(List<Map<String, dynamic>> newestFirst) {
    if (newestFirst.isEmpty) {
      return const LocalAssessment(
        level: 'UNKNOWN',
        rule: 'No reading available',
        reasons: ['No recent data to assess.'],
        anomalyMessage: 'Not enough data',
        missingFields: ['all readings'],
      );
    }
    final newest = newestFirst.first;
    final soil = number(newest['soil_pct']);
    final rain = number(newest['rain_pct']);
    final vibration = number(newest['vib_last_60s']);
    final tilt = number(newest['tilt_deg']);

    final missing = <String>[
      if (soil == null) 'soil moisture',
      if (rain == null) 'rain sensor',
      if (vibration == null) 'vibration',
      if (tilt == null) 'tilt angle',
    ];

    // SAME business rules as the ESP32-C6 station firmware (report Table "Business Rules"):
    //   BR1  tilt >= 5°                                   -> HIGH_RISK
    //   BR2  wet (soil >= 60 % or rain >= 50 %) AND shaking (>= 10 pulses / 60 s) -> HIGH_RISK
    //   BR3  wet only, or shaking only                     -> WARNING
    //   BR3b 3° <= tilt < 5° (proposal warning band)       -> WARNING
    // The station also requires BR2 to hold for 2 s; one stored reading cannot show that, so the
    // station's own stored risk_level stays the authoritative level. This check explains it.
    String level;
    String rule;
    final reasons = <String>[];
    final wet = (soil != null && soil >= RiskRules.soilWet) || (rain != null && rain >= RiskRules.rainWet);
    final shaking = vibration != null && vibration >= RiskRules.shakePulses;
    if (tilt != null && tilt.abs() >= RiskRules.tiltHigh) {
      level = 'HIGH_RISK';
      rule = 'BR1: tilt >= ${RiskRules.tiltHigh.toStringAsFixed(0)}°';
      reasons.add('The measured tilt reached the high-risk limit.');
    } else if (wet && shaking) {
      level = 'HIGH_RISK';
      rule = 'BR2: wet (soil >= ${RiskRules.soilWet.toStringAsFixed(0)}% or rain >= ${RiskRules.rainWet.toStringAsFixed(0)}%) AND shaking (>= ${RiskRules.shakePulses.toStringAsFixed(0)}/60 s)';
      reasons.add('Wet ground and vibration occurred together (the station also checks that this lasts 2 s).');
    } else if (wet || shaking) {
      level = 'WARNING';
      rule = wet ? 'BR3: wet only' : 'BR3: shaking only';
      reasons.add(wet ? 'Soil or rain plate is wet, without vibration.' : 'Vibration detected, while the slope is dry.');
    } else if (tilt != null && tilt.abs() >= RiskRules.tiltWarn) {
      level = 'WARNING';
      rule = 'BR3b: ${RiskRules.tiltWarn.toStringAsFixed(0)}° <= tilt < ${RiskRules.tiltHigh.toStringAsFixed(0)}°';
      reasons.add('Tilt is in the proposal warning band (3–5 degrees).');
    } else if (soil == null &&
        rain == null &&
        vibration == null &&
        tilt == null) {
      level = 'UNKNOWN';
      rule = 'Insufficient inputs';
      reasons.add('The tree cannot assess the missing measurements.');
    } else {
      level = 'NORMAL';
      rule = 'No business rule matched';
      reasons.add('Available inputs are below every warning threshold.');
    }

    if (missing.isNotEmpty) {
      if (level == 'NORMAL') {
        level = 'UNKNOWN';
        rule = 'Insufficient sensor coverage (no safe conclusion)';
      }
      reasons
          .add('Missing: ${missing.join(', ')}. The assessment is incomplete.');
    }

    // Simple statistical anomaly detection: compare latest vibration against
    // a rolling previous-window median. Not a trained machine-learning model.
    final previous = newestFirst
        .skip(1)
        .take(30)
        .map((row) => number(row['vib_last_60s']))
        .whereType<double>()
        .toList()
      ..sort();
    String anomaly = 'Need at least five previous vibration readings.';
    if (previous.length >= 5 && vibration != null) {
      final median = previous[previous.length ~/ 2];
      final deviations = previous.map((v) => (v - median).abs()).toList()
        ..sort();
      final mad = deviations[deviations.length ~/ 2];
      final threshold = max(20.0, 3 * 1.4826 * mad);
      anomaly = vibration > median + threshold
          ? 'Vibration spike detected against the recent baseline.'
          : 'No unusually high vibration spike in the latest sample.';
    }

    return LocalAssessment(
      level: level,
      rule: rule,
      reasons: reasons,
      anomalyMessage: anomaly,
      missingFields: missing,
    );
  }
}

// Coordinates use the fixed 160 × 120 analysis image, independent of JPEG size.
class OpticalGrid {
  OpticalGrid(this.rgb, this.profile);
  final List<int> rgb;
  final Map<String, dynamic> profile;
  static const width = 160, height = 120;

  List<Point<int>> points(String field) {
    final raw = profile[field];
    if (raw is! List) return [];
    return [
      for (final p in raw)
        if (p is List &&
            p.length == 2 &&
            p[0] is num &&
            p[1] is num &&
            (p[0] as num) >= 0 &&
            (p[0] as num) <= 1 &&
            (p[1] as num) >= 0 &&
            (p[1] as num) <= 1)
          Point(((p[0] as num) * 159).round(), ((p[1] as num) * 119).round())
    ];
  }

  bool inside(int x, int y, List<Point<int>> polygon) {
    var hit = false;
    for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
      final a = polygon[i], b = polygon[j];
      if ((a.y > y) != (b.y > y) &&
          x < (b.x - a.x) * (y - a.y) / (b.y - a.y) + a.x) {
        hit = !hit;
      }
    }
    return hit;
  }

  double lum(int x, int y) {
    final i = (y * width + x) * 4;
    return .299 * rgb[i] + .587 * rgb[i + 1] + .114 * rgb[i + 2];
  }

  double? normalizedSoil() {
    final roi = points('soil'), patch = points('gray');
    if (roi.length < 3 || patch.length != 2) return null;
    final reference = [0.0, 0.0, 0.0], soil = [0.0, 0.0, 0.0];
    var nr = 0, ns = 0;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final i = (y * width + x) * 4;
        if (x >= min(patch[0].x, patch[1].x) &&
            x <= max(patch[0].x, patch[1].x) &&
            y >= min(patch[0].y, patch[1].y) &&
            y <= max(patch[0].y, patch[1].y)) {
          nr++;
          for (var c = 0; c < 3; c++) {
            reference[c] += rgb[i + c];
          }
        }
        if (inside(x, y, roi)) {
          ns++;
          for (var c = 0; c < 3; c++) {
            soil[c] += rgb[i + c];
          }
        }
      }
    }
    if (nr < 4 || ns < 30 || reference.any((v) => v / nr < 20 || v / nr > 240)) {
      return null;
    }
    return List.generate(3, (c) => soil[c] * nr / (ns * reference[c]))
            .reduce((a, b) => a + b) /
        3;
  }

  // Normalized cross-correlation rejects uniform, occluded and ambiguous templates.
  Point<int>? displacement(OpticalGrid baseline, Point<int> p) {
    if (p.x < 9 || p.x >= width - 9 || p.y < 9 || p.y >= height - 9) {
      return null;
    }
    var best = -1.0, second = -1.0;
    Point<int>? shift;
    for (var dy = -6; dy <= 6; dy++) {
      for (var dx = -6; dx <= 6; dx++) {
        double a = 0, b = 0, aa = 0, bb = 0, ab = 0;
        for (var y = -3; y <= 3; y++) {
          for (var x = -3; x <= 3; x++) {
            final u = baseline.lum(p.x + x, p.y + y),
                v = lum(p.x + x + dx, p.y + y + dy);
            a += u;
            b += v;
            aa += u * u;
            bb += v * v;
            ab += u * v;
          }
        }
        final va = aa - a * a / 49, vb = bb - b * b / 49;
        if (va < 4900 || vb < 4900) continue;
        final score = (ab - a * b / 49) / sqrt(va * vb);
        if (score > best) {
          second = best;
          best = score;
          shift = Point(dx, dy);
        } else if (score > second) {
          second = score;
        }
      }
    }
    return best > .86 && best - second > .035 ? shift : null;
  }

  double? creepPixels(OpticalGrid baseline) {
    final anchors = points('anchor'), pins = points('pins');
    if (anchors.length != 1 || pins.length < 3) return null;
    final fixed = displacement(baseline, anchors.first);
    if (fixed == null || fixed.magnitude > 2) return null;
    final shifts = <double>[];
    for (final p in pins) {
      final d = displacement(baseline, p);
      if (d != null) shifts.add((d - fixed).magnitude);
    }
    if (shifts.length < 3) return null;
    shifts.sort();
    return shifts[shifts.length ~/ 2];
  }
}
