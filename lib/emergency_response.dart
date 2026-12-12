// SmartSlope Prevention & Rescue engine – Dart port of web/engineering/rescue.js + runout.js.
// Keep both files in step: test/emergency_response_test.dart checks the same numbers as
// test/rescue_engine.test.cjs.
//
// 1. LIFE SAFETY – expected people in the debris zone at the moment of failure, WITHOUT vs WITH SmartSlope.
//    vehicles in zone = flow × time to cross the zone (Little's law); late arrivals = flow × time to cover the
//    wet-road stopping distance d = v·t_r + v²/(2·μ·g), μ 0.70 dry → 0.40 soaked.
// 2. RESCUE & RECOVERY – debris volume, personnel, machinery and materials.
// All coefficients are stated planning assumptions, not an official JBPM / JKR / NADMA standard.
import 'dart:math' as math;

class RescueAssumptions {
  static const occupancy = 1.5, pInjVehicle = 0.6, pInjPedestrian = 0.9, reactionS = 1.5;
  static const muDry = 0.70, muWet = 0.40, zoneMarginM = 10.0;
  static const leadForecastMin = 10, leadDetectMin = 1;
  static const complianceBarrier = 0.97, complianceV2X = 0.6, complianceSiren = 0.3;
  static const v2xDiversion = 0.4, sirenEvacuation = 0.9, noSirenEvacuation = 0.2;
  static const swell = 1.25, shapeFactor = 0.55, excavatorM3h = 45.0, truckM3 = 7.0, truckCycleH = 0.67;
  static const mobilisationH = 1.0, searchH = 2.0, roadWidthM = 7.0, scarLengthM = 18.0, barrierUnitM = 2.0;
  // Tanjung Bungah site profile (approximate) – same as web/engineering/runout.js
  static const slopeHeightM = 18.0, roadOffsetM = 8.0;
}

typedef _A = RescueAssumptions;

double _clamp(double v, double a, double b) => math.min(b, math.max(a, v));
double _r1(double v) => (v * 10).round() / 10;

class SafetyLayers {
  const SafetyLayers({this.forecast = true, this.barrier = true, this.siren = true, this.v2x = true});
  final bool forecast, barrier, siren, v2x;
  SafetyLayers copyWith({bool? forecast, bool? barrier, bool? siren, bool? v2x}) => SafetyLayers(
      forecast: forecast ?? this.forecast, barrier: barrier ?? this.barrier, siren: siren ?? this.siren, v2x: v2x ?? this.v2x);
  bool get canWarn => barrier || siren || v2x;
}

class Exposure {
  const Exposure(this.vehicles, this.pedestrians, this.injuries, this.atRisk);
  final double vehicles, pedestrians, injuries;
  final int atRisk;
  // Rounded for display; atRisk uses the unrounded values (same as rescue.js).
  static Exposure of(double v, double p) => Exposure(_r1(v), _r1(p),
      _r1(v * RescueAssumptions.occupancy * RescueAssumptions.pInjVehicle + p * RescueAssumptions.pInjPedestrian),
      (v * RescueAssumptions.occupancy + p - 1e-9).ceil());
}

class StoppingDistance {
  const StoppingDistance(this.mu, this.metres);
  final double mu, metres;
  static StoppingDistance of(double speedKmh, double wetness) {
    final v = speedKmh / 3.6;
    final mu = RescueAssumptions.muDry - (RescueAssumptions.muDry - RescueAssumptions.muWet) * _clamp(wetness, 0, 1);
    return StoppingDistance(mu, v * RescueAssumptions.reactionS + v * v / (2 * mu * 9.81));
  }
}

class LifeSafetyResult {
  const LifeSafetyResult({required this.stop, required this.leadMin, required this.without, required this.withSystem,
      required this.active, required this.prevented, required this.reductionPct, required this.actions});
  final StoppingDistance stop;
  final int leadMin, reductionPct;
  final Exposure without, withSystem, active;
  final double prevented;
  final List<String> actions;
}

LifeSafetyResult lifeSafety({double trafficPerHour = 360, double speedKmh = 50, double pedestrians = 2, double wetness = .5,
    double width = 10, bool smartSlope = true, SafetyLayers layers = const SafetyLayers()}) {
  final v = speedKmh / 3.6, rate = trafficPerHour / 3600, zone = width + _A.zoneMarginM, tCross = zone / v;
  final stop = StoppingDistance.of(speedKmh, wetness);
  final inZone0 = rate * tCross, late0 = rate * stop.metres / v;
  final without = Exposure.of(inZone0 + late0, pedestrians);

  final leadMin = layers.forecast ? _A.leadForecastMin : _A.leadDetectMin, leadS = leadMin * 60;
  final compliance = layers.barrier ? _A.complianceBarrier : layers.v2x ? _A.complianceV2X : layers.siren ? _A.complianceSiren : 0.0;
  final arrivals = rate * (layers.v2x ? 1 - _A.v2xDiversion : 1);
  final stillInside = inZone0 * _clamp(1 - leadS / (tCross + 5), 0, 1);
  final runners = arrivals * tCross * (1 - compliance);
  final late = layers.barrier ? 0.0 : arrivals * stop.metres / v * (1 - compliance);
  final evac = layers.siren ? (leadMin >= 2 ? _A.sirenEvacuation : .5) : _A.noSirenEvacuation;
  final withSystem = !layers.canWarn
      ? Exposure.of(inZone0 + late0, pedestrians)
      : Exposure.of((compliance > 0 ? stillInside : inZone0) + runners + late, pedestrians * (1 - evac));

  final actions = <String>[];
  if (smartSlope) {
    if (layers.forecast) actions.add('10-min forecast → $leadMin min warning before failure');
    if (layers.barrier) actions.add('Barrier + red light ≥ ${stop.metres.ceil()} m upstream (wet stopping distance) – 97% stop');
    if (layers.siren) actions.add('Voice siren – ${(evac * 100).round()}% of pedestrians leave the zone');
    if (layers.v2x) actions.add('V2X / navigation detour – 40% of traffic diverted upstream');
    if (!layers.canWarn) actions.add('No way to tell road users – a forecast alone saves nobody');
  } else {
    actions.add('Unmonitored slope – no warning, traffic keeps flowing');
  }
  final active = smartSlope ? withSystem : without;
  // Prevented / reduction use the unrounded expected injuries, exactly like rescue.js.
  final rawWithout = (inZone0 + late0) * _A.occupancy * _A.pInjVehicle + pedestrians * _A.pInjPedestrian;
  final rawActive = smartSlope
      ? (!layers.canWarn ? rawWithout
          : ((compliance > 0 ? stillInside : inZone0) + runners + late) * _A.occupancy * _A.pInjVehicle + pedestrians * (1 - evac) * _A.pInjPedestrian)
      : rawWithout;
  return LifeSafetyResult(stop: stop, leadMin: smartSlope ? leadMin : 0, without: without, withSystem: withSystem, active: active,
      prevented: _r1(math.max(0.0, rawWithout - rawActive)),
      reductionPct: rawWithout > 0 ? (100 * (1 - rawActive / rawWithout)).round() : 0, actions: actions);
}

class RescueManifest {
  const RescueManifest({required this.tier, this.none = false, this.volumeM3 = 0, this.bulkedM3 = 0, this.hours = 0,
      this.sar = 0, this.usarK9 = false, this.paramedics = 0, this.apm = 0, this.jkr = 0, this.marshals = 0,
      this.excavators = 0, this.trucks = 0, this.trips = 0, this.ambulances = 0, this.floodlights = 0, this.pumps = 0,
      this.tarpaulinM2 = 0, this.sandbags = 0, this.jerseyBarriers = 0, this.rockTons = 0});
  final String tier;
  final bool none, usarK9;
  final double volumeM3, bulkedM3;
  final int hours, sar, paramedics, apm, jkr, marshals, excavators, trucks, trips, ambulances, floodlights, pumps;
  final int tarpaulinM2, sandbags, jerseyBarriers, rockTons;
  int get personnel => sar + paramedics + apm + jkr + marshals;
}

RescueManifest rescueManifest({String level = 'HIGH_RISK', double runout = 20, double width = 10, double depth = 1.2,
    double wetness = .5, bool blocksRoad = true, bool night = false, bool flood = false, double injuries = 0, int vehiclesInZone = 0}) {
  if (level != 'HIGH_RISK' && level != 'WARNING') return const RescueManifest(tier: 'Routine monitoring – no dispatch', none: true);
  final warning = level == 'WARNING', trapped = injuries >= .5, casualties = (injuries - 1e-9).ceil();
  final volume = warning ? 0.0 : _clamp(runout * width * depth * _A.shapeFactor, 5, 5000), bulked = volume * _A.swell;
  final excavators = warning ? 0 : _clamp((bulked / (_A.excavatorM3h * 8)).ceilToDouble(), 1.0, width >= 12 ? 3.0 : 2.0).toInt();
  final hours = warning ? 0 : (_A.mobilisationH + (trapped ? _A.searchH : 0) + bulked / (excavators * _A.excavatorM3h)).ceil();
  final ambulances = trapped ? (casualties / 2).ceil() : (warning ? 0 : 1);
  final vehiclesForSar = vehiclesInZone > 0 ? vehiclesInZone : (casualties / _A.occupancy).ceil();
  final volumeOut = _r1(volume);
  return RescueManifest(
    tier: warning ? 'Tier 1 – preventive: JKR inspection, slope cover, traffic control'
        : (casualties >= 5 || volume > 1000) ? 'Tier 3 – major incident: state-level support, full SAR'
        : trapped ? 'Tier 2 – search & rescue + road clearance (Bomba USAR, KKM, JKR)'
        : 'Tier 2 – road clearance (JKR) with Bomba standby',
    volumeM3: volumeOut, bulkedM3: _r1(bulked), hours: hours,
    sar: trapped ? 12 + 4 * vehiclesForSar : (warning ? 0 : 6), usarK9: trapped, paramedics: ambulances * 2,
    apm: warning ? 0 : 4, jkr: warning ? 2 : 4, marshals: (blocksRoad || warning ? 4 : 2) + (blocksRoad ? 2 : 0),
    excavators: excavators, trucks: warning ? 0 : (excavators * _A.excavatorM3h * _A.truckCycleH / _A.truckM3).ceil(),
    trips: warning ? 0 : (bulked / _A.truckM3).ceil(), ambulances: ambulances,
    floodlights: (night || hours > 6) && !warning ? ((width + 20) / 15).ceil() : 0,
    pumps: wetness >= .65 || flood ? math.max(1, (wetness * 3).ceil()) : 0,
    tarpaulinM2: (width * _A.scarLengthM * 1.3).round(),
    sandbags: ((width + 10) * 6 + (wetness >= .65 ? width * 4 : 0)).round(),
    jerseyBarriers: blocksRoad ? 2 * (_A.roadWidthM / _A.barrierUnitM).ceil() : (_A.roadWidthM / _A.barrierUnitM).ceil(),
    rockTons: warning ? 0 : _clamp(volume * .35, 2.0, 800.0).round(),
  );
}

/// Runout (travel-angle / Fahrböschung) – same as web/engineering/runout.js.
class Runout {
  const Runout(this.alphaDeg, this.length, this.width, this.blocksRoad);
  final double alphaDeg, length, width;
  final bool blocksRoad;
  static Runout of({required double saturation, double tilt = 0, double fos = 1.4}) {
      final alpha = _clamp(36 - 18 * saturation - .4 * tilt.abs(), 14, 38);
    final instability = fos < 1 ? 1.0 : _clamp(1.5 - fos, .15, .85);
    final length = _clamp(_A.slopeHeightM / math.tan(alpha * math.pi / 180) * instability, 3, 65);
    final width = _clamp(length * .45, 4, 30);
    return Runout(alpha, length, width, length >= _A.roadOffsetM);
  }
}

/// Share of "risk pressure" per input (how close each input is to its threshold). Rule-based, not SHAP.
Map<String, double> riskAttribution({double? tilt, double? soil, double? rain, double? vib, double? forecastTilt, bool cameraHazard = false}) {
  final items = <String, double>{};
  void put(String k, double v) { if (v > 0) items[k] = v; }
  if (tilt != null) put('Tilt (MPU6050)', math.min(1.5, tilt.abs() / 5));
  if (soil != null) put('Soil moisture', math.min(1.5, soil / 65) * .8);
  if (rain != null) put('Rain plate', math.min(1.5, rain / 70) * .8);
  if (vib != null) put('Vibration (SW-420)', math.min(1.5, vib / 80));
  if (forecastTilt != null && tilt != null) put('10-min forecast trend', math.min(1.5, math.max(0.0, (forecastTilt - tilt) / 2)));
  if (cameraHazard) put('Camera (ESP32-CAM + AI)', 1.5);
  final sum = items.values.fold<double>(0, (a, b) => a + b);
  if (sum <= 0) return {};
  final entries = items.entries.map((e) => MapEntry(e.key, 100 * e.value / sum)).toList()..sort((a, b) => b.value.compareTo(a.value));
  return Map.fromEntries(entries);
}
