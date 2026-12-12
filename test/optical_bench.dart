// Run directly with dart run test/optical_bench.dart.
import 'dart:math';
import 'package:smartslope/ai_engine.dart';

void main() {
  final rng = Random(77),
      p = <String, dynamic>{
        'soil': [
          [.05, .05],
          [.85, .05],
          [.85, .85],
          [.05, .85]
        ],
        'gray': [
          [.87, .86],
          [.95, .95]
        ],
        'pins': [
          [.16, .2],
          [.4, .4],
          [.7, .65]
        ],
        'anchor': [
          [.6, .2]
        ]
      };
  final base = List<int>.generate(160 * 120 * 4, (_) => 80 + rng.nextInt(85));
  final now = List<int>.of(base),
      a = OpticalGrid(base, p),
      b = OpticalGrid(now, p);
  for (final pt in a.points('pins')) {
    for (var y = pt.y - 5; y <= pt.y + 5; y++) {
      for (var x = pt.x - 5; x <= pt.x + 5; x++) {
        for (var c = 0; c < 3; c++) {
          now[(y * 160 + x + 2) * 4 + c] = base[(y * 160 + x) * 4 + c];
        }
      }
    }
  }
  if (b.creepPixels(a) != 2) {
    throw StateError('Known two-pixel translation failed');
  }
  if (a.normalizedSoil() == null ||
      OpticalGrid(now, {}).normalizedSoil() != null) {
    throw StateError('Calibration handling failed');
  }
}
