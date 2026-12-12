import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smartslope/advanced_models.dart';

void main() {
  test('GBDT evaluator matches scikit-learn (same values as the JS test)', () {
    final m = Map<String, dynamic>.from(jsonDecode(File('test/fixtures_gbdt_synthetic.json').readAsStringSync()) as Map);
    const ref = [0.034417901915593505, 0.04060044741559351, 0.050790529415593505];
    const x = [[85.0, 70.0, 1.2, 3.0], [40.0, 10.0, 0.5, 1.0], [90.0, 95.0, 2.0, 8.0]];
    for (var i = 0; i < 3; i++) {
      final p = gbdtPredict(m, {'soil_pct': x[i][0], 'rain_pct': x[i][1], 'tilt_t0_deg': x[i][2], 'vib_last_60s': x[i][3]})!;
      expect((p - (x[i][2] + ref[i])).abs() < 1e-6, isTrue, reason: 'row $i: $p');
    }
  });
  test('Kalman finds the creep velocity (same numbers as the JS engine)', () {
    // integer generator – identical sequence in Dart and JavaScript (test/models.test.cjs)
    var seed = 3;
    double rnd() { seed = (seed * 16807) % 2147483647; return seed / 2147483647 - .5; }
    final pts = [for (var i = 0; i < 120; i++) TiltPoint(i * 60000, 1 + .01 * i + rnd() * .4)]; // 0.01°/min + ±0.2° noise
    final k = kalman(pts);
    final mean30 = k.sublist(k.length - 30).fold<double>(0, (a, x) => a + x.v) / 30;
    expect((mean30 - .01).abs() < .005, isTrue, reason: 'mean velocity $mean30');
    // parity with web/engineering/models.js
    expect((k.last.v - 0.006311241805922937).abs() < 1e-9, isTrue, reason: 'v ${k.last.v}');
    expect((k.last.tilt - 2.182640835646506).abs() < 1e-9, isTrue, reason: 'tilt ${k.last.tilt}');
  });
  test('Fukuzono gives the true time-to-failure for 1/v → 0 at 60 min', () {
    final s = [for (var t = 0; t <= 40; t += 2) KalmanState(t * 60000, 1, 1, .3 / (60 - t))];
    final f = fukuzono(s);
    expect(f.state, 'accelerating');
    expect((f.ttfMin! - 20).abs() < 1, isTrue);
    expect(fukuzono([for (var i = 0; i < 20; i++) KalmanState(i * 60000, 1, 1, .02)]).state, isNot('accelerating'));
  });
  test('backtest + ensemble', () {
    final rows = [for (var i = 0; i < 60; i++) TiltPoint(i * 60000, .02 * i)];
    final bt = backtest(rows, {'persist': (r, k) => r.tilt, 'perfect': (r, k) => r.tilt + .2});
    expect(bt['perfect']!.mae < .005 && bt['persist']!.mae > .19, isTrue);
    final e = ensemble({'a': 1.0, 'b': 2.0}, {'a': .1, 'b': .3})!;
    expect(e.weights['a']! > .85, isTrue);
  });
}