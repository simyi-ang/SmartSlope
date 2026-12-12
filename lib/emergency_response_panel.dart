// Prevention & Rescue Lab card for the 3D Twin page:
//  1. Explainable risk – share of risk pressure per input (rule-based attribution, not SHAP)
//  2. A/B life safety – expected people at risk / injuries WITHOUT vs WITH SmartSlope, per safety layer
//  3. Rescue & recovery manifest – personnel, fleet, materials, clearance time (JBPM/Bomba, KKM, APM, JKR, PDRM)
// The same engine drives the 3D twin's simulator → 🚑 Rescue tab (web/engineering/rescue.js).
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'dashboard_page.dart';
import 'emergency_response.dart';
import 'incident_decision.dart';
import 'lab_sync.dart';
import 'ai_rescue_advisor.dart';
import 'impact.dart';
import 'report_triage.dart';
import 'evidence_browser.dart';

class EmergencyResponsePanel extends StatefulWidget {
  const EmergencyResponsePanel({super.key, required this.row, this.forecastTilt, this.history = const []});
  final Map<String, dynamic> row;
  /// Recent slope_readings rows (any order) – used for the drainage-health check.
  final List<Map<String, dynamic>> history;
  final double? forecastTilt;
  @override
  State<EmergencyResponsePanel> createState() => _EmergencyResponsePanelState();
}

class _EmergencyResponsePanelState extends State<EmergencyResponsePanel> {
  bool smartSlope = true;
  SafetyLayers layers = const SafetyLayers();
  double traffic = 360, speed = 50;
  int pedestrians = 2;
  String scenario = 'live'; // live | warning | failure
  // incident decision support conditions
  final Set<String> hazards = {'slide'};
  bool? rainingOverride;
  bool night = false, detour = true;
  String weather = 'rain';
  int trapped = 0, sar = 20, excavators = 2, ambulances = 2;
  double minutesSince = 0;
  String passable = 'both';
  // Auto = the decision follows the ACTUAL incident (sensors + camera AI); What-if = choose conditions by hand.
  bool auto = true, pedManual = false;
  Map<String, dynamic>? _vision;
  DateTime? _visionAt;
  Timer? _cam;

  @override
  void initState() {
    super.initState();
    _loadCamera();
    _cam = Timer.periodic(const Duration(seconds: 10), (_) => _loadCamera());
    LabSync.fromTwin.addListener(_onTwin);
    LabSync.reportsChanged.addListener(_loadCitizen);
  }

  @override
  void dispose() { _cam?.cancel(); LabSync.fromTwin.removeListener(_onTwin); LabSync.reportsChanged.removeListener(_loadCitizen); super.dispose(); }

  // ---- two-way sync with the 3D twin (same inputs, same context → same numbers) ----
  String _lastSent = '';
  Map<String, dynamic> _inputs() => {
    'scenario': scenario, 'smartSlope': smartSlope,
    'layers': {'forecast': layers.forecast, 'barrier': layers.barrier, 'siren': layers.siren, 'v2x': layers.v2x},
    'flow': traffic.round(), 'speed': speed.round(), 'peds': pedestrians, 'pedManual': pedManual,
    'trapped': trapped, 'since': minutesSince.round(), 'sar': sar, 'exc': excavators, 'amb': ambulances,
    'pass': passable, 'detour': detour, 'rainOverride': rainingOverride,
  };

  void _onTwin() {
    final i = LabSync.fromTwin.value?['inp'];
    if (!mounted || i is! Map) { if (mounted) setState(() {}); return; }
    num n(Object? v, num d) => v is num ? v : d;
    setState(() {
      scenario = '${i['scenario'] ?? scenario}';
      smartSlope = i['smartSlope'] != false;
      final l = i['layers'];
      if (l is Map) layers = SafetyLayers(forecast: l['forecast'] != false, barrier: l['barrier'] != false, siren: l['siren'] != false, v2x: l['v2x'] != false);
      traffic = n(i['flow'], traffic).toDouble(); speed = n(i['speed'], speed).toDouble();
      pedestrians = n(i['peds'], pedestrians).toInt(); pedManual = i['pedManual'] == true;
      trapped = n(i['trapped'], trapped).toInt(); minutesSince = n(i['since'], minutesSince).toDouble();
      sar = n(i['sar'], sar).toInt(); excavators = n(i['exc'], excavators).toInt(); ambulances = n(i['amb'], ambulances).toInt();
      passable = '${i['pass'] ?? passable}'; detour = i['detour'] != false;
      rainingOverride = i['rainOverride'] is bool ? i['rainOverride'] as bool : null;
      _lastSent = jsonEncode(_inputs());   // came from the twin – do not echo it back
    });
  }

  void _syncOut() {
    final j = jsonEncode(_inputs());
    if (j == _lastSent) return;
    _lastSent = j;
    final m = _inputs();
    WidgetsBinding.instance.addPostFrameCallback((_) => LabSync.send(m));
  }

  // Citizen reports from the public page whose photo Gemini found CONSISTENT (python/public_report_analyzer.py).
  List<Map<String, dynamic>> _citizen = const [];
  Future<void> _loadCitizen() async {
    try {
      final db = Supabase.instance.client;
      final since24 = DateTime.now().toUtc().subtract(const Duration(hours: 24)).toIso8601String();
      final rows = await db.from('smartslope_public_reports')
          .select('id,created_at,category,status,lat,lon,device_hash,hazard_tag,vision,photo_path,reviewed_at,reviewed_by,gps_accuracy_m,location_source,duplicate_of')
          .gte('created_at', since24).order('created_at', ascending: false).limit(60).timeout(const Duration(seconds: 8));
      final list = [for (final r in rows) Map<String, dynamic>.from(r)];
      final muted = <String>{};
      try {
        final t = await db.from('smartslope_reporter_trust').select('device_hash,muted').eq('muted', true);
        for (final x in t) { muted.add('${x['device_hash']}'); }
      } catch (_) {}
      // → 3D twin (Tab 1): only VERIFIED reports become markers; the rest drive the badge + the escalation rule.
      final out = <Map<String, dynamic>>[];
      for (final r in list) {
        final v = r['vision'] is Map ? Map<String, dynamic>.from(r['vision'] as Map) : null;
        final verified = r['status'] == 'confirmed' || r['status'] == 'patrol';
        String? photo;
        if (verified && r['photo_path'] is String) {
          try { photo = await db.storage.from('smartslope-public-reports').createSignedUrl(r['photo_path'] as String, 600); } catch (_) {}
        }
        final t = DateTime.tryParse('${r['created_at']}');
        out.add({...r, 'vision': v, 'photo': photo, 'muted': muted.contains(r['device_hash']),
          'minutes': t == null ? 0 : DateTime.now().difference(t).inMinutes});
      }
      LabSync.sendCitizen(out);
      if (mounted) setState(() { _citizen = list; });
    } catch (_) {/* table/columns not installed or no operator role – ignore */}
  }


  // Twin not open: same policy as the twin – verified reports are evidence, unverified ones only count via the escalation rule.
  DetectedIncident _withCitizen(DetectedIncident d, {double? rain, double? soil, double? tilt, double? vib}) {
    if (_citizen.isEmpty) return d;
    final src = [...d.sources], hz = [...d.hazards];
    const tagHz = {'fallen_tree': 'fallen_tree', 'slope_crack': 'slide', 'rockfall': 'rockfall', 'flooding': 'flood'};
    for (final r in _citizen.where((r) => r['status'] == 'confirmed' || r['status'] == 'patrol')) {
      src.add('✅ Verified field evidence: ${r['hazard_tag'] ?? r['category']}${r['status'] == 'patrol' ? ' (patrol en route)' : ''}');
      final h = tagHz[r['hazard_tag']];
      if (h != null && !hz.contains(h)) hz.add(h);
    }
    final e = escalateReports(_citizen, rain: rain, soil: soil, tilt: tilt, vib: vib);
    if (e.warning) {
      for (final x in e.reasons) { src.insert(0, '⚠️ WARNING advisory (public reports + sensor): $x'); }
    } else if (e.unverified > 0) {
      src.add('📸 ${e.unverified} unverified public report(s) nearby – triage them on the Public reports tab (they do not change this plan)');
    }
    return DetectedIncident(hz, d.possible, d.weather, d.raining, d.night, src, d.atRisk);
  }

  Future<void> _loadCamera() async {
    unawaited(_loadCitizen());
    try {
      final rows = await Supabase.instance.client.from('camera_frames').select('captured_at,vision')
          .eq('device_id', 'smartslope-01').order('captured_at', ascending: false).limit(1).timeout(const Duration(seconds: 8));
      if (!mounted || rows.isEmpty) return;
      final r = rows.first;
      setState(() {
        final raw = r['vision'];
        _vision = (raw is Map) ? Map<String, dynamic>.from(raw) : null;
        _visionAt = DateTime.tryParse('${r['captured_at']}');
      });
    } catch (_) {/* no camera table / offline – sensors only */}
  }

  double? _num(String k) => widget.row[k] is num ? (widget.row[k] as num).toDouble() : null;

  @override
  Widget build(BuildContext context) {
    final soil = _num('soil_pct'), rain = _num('rain_pct'), tilt = _num('tilt_deg'), vib = _num('vib_last_60s');
    final live = '${widget.row['risk_level'] ?? 'UNKNOWN'}'.toUpperCase();
    // The live incident (sensors + camera AI) – drives this whole card in Auto mode.
    _syncOut();
    // When the 3D twin is open it supplies the incident context, so both show IDENTICAL numbers.
    final tc = LabSync.freshContext;
    double d(Object? v, double def) => v is num ? v.toDouble() : def;
    List<String> ls0(Object? v) => v is List ? v.whereType<String>().toList() : const [];
    final ageSec = _visionAt == null ? null : DateTime.now().difference(_visionAt!).inSeconds.toDouble();
    final det0 = tc != null
        ? DetectedIncident(ls0(tc['detected'] == true || tc['sim'] == true ? tc['hazards'] : const []), ls0(tc['possible']), '${tc['weather'] ?? 'rain'}',
        tc['raining'] == true, tc['decNight'] == true,
        [if (tc['sim'] == true) '🎮 Following the 3D simulation: ${tc['simLabel'] ?? ''}', ...ls0(tc['sources'])], d(tc['atRisk'], 0).round())
        : detectIncident(tilt: tilt, vib: vib, rain: rain, soil: soil, vision: _vision, visionAgeSec: ageSec, hour: DateTime.now().hour);
    final det = tc != null ? det0 : _withCitizen(det0, rain: rain, soil: soil, tilt: tilt, vib: vib);
    // HIGH RISK only from sensors / station camera (det0); verified public evidence or the report escalation rule → WARNING at most
    final citizenWarn = tc == null && det.sources.any((x) => x.startsWith('⚠️ WARNING advisory') || x.startsWith('✅ Verified'));
    var liveLevel = auto && det0.detected ? 'HIGH_RISK' : (live == 'DANGER' ? 'HIGH_RISK' : live);
    if (citizenWarn && liveLevel != 'HIGH_RISK' && liveLevel != 'WARNING') liveLevel = 'WARNING';
    final level = tc != null ? '${tc['level']}' : scenario == 'live' ? liveLevel : scenario == 'warning' ? 'WARNING' : 'HIGH_RISK';
    final camFresh = _vision != null && (ageSec ?? 9999) <= 180;
    final camPeople = (camFresh && _vision!['people_count'] is num) ? math.max(0, (_vision!['people_count'] as num).toInt()) : null;
    final peds = tc != null ? d(tc['peds'], pedestrians.toDouble()).round() : (!pedManual && auto && camPeople != null ? camPeople : pedestrians);
    final pedFromCamera = tc != null ? tc['pedFromCamera'] == true : (!pedManual && auto && camPeople != null);
    final wet = tc != null ? d(tc['wet'], .8) : (soil == null ? .8 : ((soil - 20) / 75).clamp(0.0, 1.0).toDouble());
    final fos = tc != null ? d(tc['fos'], 1.4) : (level == 'HIGH_RISK' ? .95 : level == 'WARNING' ? 1.15 : 1.4);
    final ro = Runout.of(saturation: wet, tilt: tc != null ? d(tc['tilt'], 0) : (tilt ?? 0), fos: fos);
    final ls = lifeSafety(trafficPerHour: traffic, speedKmh: speed, pedestrians: peds.toDouble(), wetness: wet,
        width: ro.width, smartSlope: smartSlope, layers: layers);
    final flood = tc != null ? tc['flood'] == true : ((rain ?? 0) >= 70 || det.hazards.any((h) => h == 'flood' || h == 'debris_flow'));
    final nightNow = tc != null ? tc['night'] == true : det.night;
    RescueManifest manifest(Exposure e) => rescueManifest(level: level, runout: ro.length, width: ro.width, wetness: wet, night: nightNow,
        blocksRoad: ro.blocksRoad, flood: flood, injuries: e.injuries, vehiclesInZone: (e.vehicles - .05).ceil());
    final mWith = manifest(ls.withSystem), mWithout = manifest(ls.without), m = smartSlope ? mWith : mWithout, other = smartSlope ? mWithout : mWith;
    final attr = riskAttribution(tilt: tilt, soil: soil, rain: rain, vib: vib, forecastTilt: widget.forecastTilt);

    return DashboardPanel(
      title: 'Prevention & Rescue Lab',
      subtitle: 'With vs without SmartSlope · rescue & recovery manifest · planning model, not an official JBPM/JKR standard',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // 1. Explainable risk
        const _H('Why is the risk at this level?', Icons.insights),
        if (attr.isEmpty) const Text('No sensor values yet.', style: TextStyle(fontSize: 12))
        else for (final e in attr.entries) _Bar(label: e.key, pct: e.value),
        const Text('Share of risk pressure = how close each input is to its threshold (rule-based attribution).',
            style: TextStyle(fontSize: 11, color: Colors.black54)),
        const Divider(height: 24),

        // 2. Scenario + A/B
        _SyncBanner(twin: tc != null, sim: tc?['sim'] == true),
        const _H('Life safety: with vs without SmartSlope', Icons.health_and_safety),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'live', label: Text('Live incident')),
              ButtonSegment(value: 'warning', label: Text('Assume WARNING')),
              ButtonSegment(value: 'failure', label: Text('Assume slope failure')),
            ],
            selected: {scenario},
            onSelectionChanged: (s) => setState(() => scenario = s.first),
          ),
          FilterChip(
              avatar: Icon(smartSlope ? Icons.verified_user : Icons.gpp_bad, size: 18, color: smartSlope ? Colors.green : Colors.red),
              label: Text(smartSlope ? 'SmartSlope ON' : 'SmartSlope OFF (unmonitored)'),
              selected: smartSlope, onSelected: (v) => setState(() => smartSlope = v)),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          _layer('10-min forecast', layers.forecast, (v) => layers = layers.copyWith(forecast: v)),
          _layer('Barrier + red light', layers.barrier, (v) => layers = layers.copyWith(barrier: v)),
          _layer('Voice siren', layers.siren, (v) => layers = layers.copyWith(siren: v)),
          _layer('V2X / detour', layers.v2x, (v) => layers = layers.copyWith(v2x: v)),
        ]),
        _slider('Traffic', traffic, 60, 1200, '${traffic.round()} vehicles/h', (v) => traffic = v),
        _slider('Speed', speed, 30, 90, '${speed.round()} km/h', (v) => speed = v),
        Row(children: [
          const SizedBox(width: 90, child: Text('Pedestrians', style: TextStyle(fontSize: 12))),
          IconButton(onPressed: peds > 0 ? () => setState(() { pedestrians = peds - 1; pedManual = true; }) : null, icon: const Icon(Icons.remove_circle_outline)),
          Text('$peds'),
          IconButton(onPressed: peds < 12 ? () => setState(() { pedestrians = peds + 1; pedManual = true; }) : null, icon: const Icon(Icons.add_circle_outline)),
          if (pedFromCamera) const Text('from the camera photo', style: TextStyle(fontSize: 11, color: Colors.black54)),
        ]),
        _EqualRow(breakpoint: 520, children: [
          _AbCard(title: 'Without SmartSlope', e: ls.without, good: false, active: !smartSlope),
          _AbCard(title: 'With SmartSlope', e: ls.withSystem, good: true, active: smartSlope),
        ]),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: const Color(0xFFECFDF5), borderRadius: BorderRadius.circular(10)),
          child: Text(
              '${ls.prevented > 0 ? '${ls.prevented} expected injuries prevented (${ls.reductionPct}% fewer)' : 'No injuries prevented in this configuration'}'
                  ' · lead time ${ls.leadMin} min · stopping distance on a ${ls.stop.mu >= .6 ? 'dry' : ls.stop.mu >= .5 ? 'damp' : 'wet'} road ${ls.stop.metres.toStringAsFixed(0)} m (μ ${ls.stop.mu.toStringAsFixed(2)})'
                  ' · debris runout ≈ ${ro.length.toStringAsFixed(0)} m × ${ro.width.toStringAsFixed(0)} m',
              style: const TextStyle(color: Color(0xFF065F46), fontSize: 12.5, fontWeight: FontWeight.w600)),
        ),
        const SizedBox(height: 6),
        for (final a in ls.actions) Text('• $a', style: const TextStyle(fontSize: 12)),
        const Divider(height: 24),

        // 3. Manifest
        _H('Rescue & recovery manifest – ${smartSlope ? 'with' : 'without'} SmartSlope', Icons.local_shipping),
        if (m.none)
          const Text('Routine monitoring – no dispatch needed.')
        else ...[
          Text(m.tier, style: const TextStyle(fontWeight: FontWeight.w800)),
          if (m.volumeM3 > 0)
            Text('Debris ≈ ${m.volumeM3} m³ (${m.bulkedM3} m³ loose) · road reopens in ≈ ${m.hours} h',
                style: const TextStyle(fontSize: 12.5)),
          const SizedBox(height: 8),
          _EqualRow(breakpoint: 760, children: [
            _Manifest(title: 'Personnel (${m.personnel})', icon: Icons.groups, rows: [
              _Row('Bomba SAR', m.sar, other.sar), _Row('USAR / K9 unit', m.usarK9 ? 'Yes' : 'No'),
              _Row('Paramedics (KKM)', m.paramedics, other.paramedics), _Row('APM perimeter', m.apm),
              _Row('JKR engineers', m.jkr), _Row('Traffic marshals', m.marshals),
            ]),
            _Manifest(title: 'Fleet & equipment', icon: Icons.construction, rows: [
              _Row('Excavators 20 t', m.excavators, other.excavators), _Row('Tipper lorries', m.trucks),
              _Row('Lorry trips', m.trips), _Row('Ambulances', m.ambulances, other.ambulances),
              _Row('Floodlights', m.floodlights), _Row('Water pumps', m.pumps),
            ]),
            _Manifest(title: 'Materials & debris', icon: Icons.inventory_2, rows: [
              _Row('Tarpaulin (m²)', m.tarpaulinM2), _Row('Sandbags', m.sandbags),
              _Row('Jersey barriers', m.jerseyBarriers), _Row('Toe rock / gabion (t)', m.rockTons),
              _Row('Loose debris (m³)', m.bulkedM3), _Row('Road reopens (h)', m.hours),
            ]),
          ]),
        ],
        const Divider(height: 28),
        _impact(ls, mWithout, mWith),
        const Divider(height: 28),
        _decision(ro, wet, rain, ls, det, fos),
        const SizedBox(height: 8),
        const ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text('Model assumptions', style: TextStyle(fontSize: 12.5)),
          children: [
            Text('Occupancy 1.5 per vehicle · injury probability 60% (vehicle occupant) / 90% (pedestrian) in the debris zone · '
                'reaction 1.5 s, friction 0.70 dry → 0.40 soaked · barrier compliance 97%, V2X 60%, siren-only 30% · '
                'V2X diverts 40% upstream · siren evacuates 90% with ≥ 2 min warning · debris = runout × width × 1.2 m × 0.55, '
                'swell 1.25 · excavator 45 m³/h, lorry 7 m³ per 40-min trip · 2 h search before machines when people may be trapped. '
                'In the 3D twin: Disaster & weather simulator → 🚑 Rescue shows the same numbers with cars, barriers, excavators and tarpaulin.',
                style: TextStyle(fontSize: 11.5)),
          ],
        ),
      ]),
    );
  }

  // 💰 cost-benefit · 🌱 carbon · 💧 drainage (lib/impact.dart ≡ web/engineering/impact.js – same numbers as the twin)
  Widget _impact(LifeSafetyResult ls, RescueManifest mWithout, RescueManifest mWith) {
    String rm(num v) {
      final s = v.round().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
      return 'RM $s';
    }
    final cb = costBenefit(without: ls.without, withSystem: ls.withSystem, mWithout: mWithout, mWith: mWith, trafficPerHour: traffic);
    final cw = carbon(mWithout, traffic), cs = carbon(mWith, traffic), pv = preventiveCarbonKg();
    final rows = <SoilRain>[];
    for (final r in widget.history) {
      final t = DateTime.tryParse('${r['created_at']}'), so = _numOf(r['soil_pct']), ra = _numOf(r['rain_pct']);
      if (t != null && so != null && ra != null) rows.add(SoilRain(t.millisecondsSinceEpoch, so, ra));
    }
    rows.sort((a, b) => a.t.compareTo(b.t));
    final dr = drainage(rows);
    TableRow tr(String k, String a, String b, {bool bold = false}) => TableRow(children: [
      for (final (i, x) in [k, a, b].indexed)
        Padding(padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 6),
            child: Text(x, textAlign: i == 0 ? TextAlign.left : TextAlign.right,
                style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.w800 : FontWeight.w400))),
    ]);
    final drLabel = const {'good': '✅ Draining well', 'fair': '🟠 Draining slowly', 'poor': '🔴 Poor drainage', 'waiting': '⏳ Waiting for a rain event', 'no-data': '– No history'}[dr.state] ?? dr.state;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _EqualRow(breakpoint: 900, children: [
        _Box2(title: '💰 Cost-benefit for this event', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Table(columnWidths: const {0: FlexColumnWidth(2.2)}, children: [
            tr('', '⛔ Without', '✅ With', bold: true),
            tr('Casualties (MIROS values)', rm(cb.without.casualty), rm(cb.withSystem.casualty)),
            tr('Vehicle damage', rm(cb.without.vehicles), rm(cb.withSystem.vehicles)),
            tr('Closure & detour (${cb.without.closureH} h / ${cb.withSystem.closureH} h)', rm(cb.without.closure), rm(cb.withSystem.closure)),
            tr('Rescue & clearance', rm(cb.without.operations), rm(cb.withSystem.operations)),
            tr('Total', rm(cb.without.total), rm(cb.withSystem.total), bold: true),
          ]),
          const SizedBox(height: 6),
          Text('SmartSlope avoids ${rm(cb.avoidedPerEvent)} per event · station ${rm(cb.capex)} (≈ ${cb.vsTraditional}× cheaper than RM 50,000 conventional instrumentation) · '
              '10-year benefit ${rm(cb.benefit10y)} vs cost ${rm(cb.lifeCost)} → benefit-cost ratio ${cb.bcr}',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF065F46))),
        ])),
        _Box2(title: '🌱 Carbon (kg CO₂e) – SDG 11 & 13', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Table(columnWidths: const {0: FlexColumnWidth(2.2)}, children: [
            tr('', '⛔ Without', '✅ With', bold: true),
            tr('Excavators (diesel)', '${cw.excavators}', '${cs.excavators}'),
            tr('Tipper lorry trips', '${cw.lorries}', '${cs.lorries}'),
            tr('Detour traffic', '${cw.detour}', '${cs.detour}'),
            tr('Sandbags + tarpaulin', '${cw.materials}', '${cs.materials}'),
            tr('Total', '${cw.total}', '${cs.total}', bold: true),
          ]),
          const SizedBox(height: 6),
          Text('${math.max(0, cw.total - cs.total)} kg saved by the early warning · a purely preventive response '
              '(20 sandbags + 60 m² tarpaulin + one pickup trip) is only $pv kg – ${(cw.total / math.max(1, pv)).round()}× less than a full collapse clean-up',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF065F46))),
        ])),
        _Box2(title: '💧 Drainage health (after the last rain)', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$drLabel${dr.score != null ? ' · score ${dr.score}/100' : ''}', style: const TextStyle(fontWeight: FontWeight.w800)),
          Text(dr.note, style: const TextStyle(fontSize: 12.5)),
          if (dr.ticketTitle != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFF59E0B))),
              child: Text('🛠 ${dr.priority} – ${dr.ticketTitle}\n${dr.ticketDetail}', style: const TextStyle(fontSize: 12.5)),
            ),
          ],
        ])),
      ]),
      const SizedBox(height: 4),
      const Text(kCostSource, style: TextStyle(fontSize: 11, color: Colors.black54)),
    ]);
  }

  double? _numOf(Object? v) => v is num ? v.toDouble() : double.tryParse('$v');

  Widget _decision(Runout ro, double wet, double? rain, LifeSafetyResult ls, DetectedIncident det, double fos) {
    final autoTrapped = (ls.active.vehicles * 1.5 + ls.active.pedestrians).round();
    final useHz = auto ? (det.hazards.isNotEmpty ? det.hazards : det.possible.isNotEmpty ? det.possible : const ['slide']) : hazards.toList();
    final useWeather = auto ? det.weather : weather, useNight = auto ? det.night : night;
    final raining = rainingOverride ?? (auto ? det.raining : (rain ?? 0) >= 55);
    final a = assessIncident(IncidentConditions(hazards: useHz, raining: raining, night: useNight, weather: useWeather,
        fos: fos, wetness: wet, trapped: trapped > 0 ? trapped : (auto && det.atRisk > 0 ? det.atRisk : autoTrapped), minutesSince: minutesSince,
        runout: ro.length, width: ro.width, blocksRoad: ro.blocksRoad, traffic: traffic, detour: detour, passable: passable,
        smartSlope: smartSlope, sar: sar, excavators: excavators, ambulances: ambulances));
    final best = a.best;
    final ordered = [...a.strategies]..sort((x, y) => x.ok != y.ok ? (x.ok ? -1 : 1) : x.score.compareTo(y.score));
    Widget stepper(String label, int v, int max, void Function(int) set) => Row(mainAxisSize: MainAxisSize.min, children: [
      Text(label, style: const TextStyle(fontSize: 12)),
      IconButton(visualDensity: VisualDensity.compact, onPressed: v > 0 ? () => setState(() => set(v - 1)) : null, icon: const Icon(Icons.remove_circle_outline, size: 18)),
      Text('$v', style: const TextStyle(fontWeight: FontWeight.w700)),
      IconButton(visualDensity: VisualDensity.compact, onPressed: v < max ? () => setState(() => set(v + 1)) : null, icon: const Icon(Icons.add_circle_outline, size: 18)),
    ]);
    final sevColor = a.severity.startsWith('LIFE') ? const Color(0xFFB4233A) : a.secondaryRisk > .5 ? const Color(0xFFB45309) : const Color(0xFF334155);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const _H('Incident decision support', Icons.alt_route),
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: true, icon: Icon(Icons.sensors), label: Text('Auto – from the live incident')),
          ButtonSegment(value: false, icon: Icon(Icons.tune), label: Text('What-if (manual)')),
        ],
        selected: {auto},
        onSelectionChanged: (v) => setState(() { auto = v.first; rainingOverride = null; }),
      ),
      const SizedBox(height: 8),
      if (auto) _Detected(det: det),
      if (!auto) Wrap(spacing: 6, runSpacing: 6, children: [
        for (final e in hazardNeeds.entries)
          FilterChip(label: Text(e.value.label), selected: hazards.contains(e.key),
              onSelected: (v) => setState(() { if (v) { hazards.add(e.key); } else if (hazards.length > 1) { hazards.remove(e.key); } })),
      ]),
      const SizedBox(height: 6),
      Wrap(spacing: 14, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (!auto) FilterChip(label: Text(raining ? 'Still raining' : 'Not raining'), selected: raining, onSelected: (v) => setState(() => rainingOverride = v)),
        if (!auto) FilterChip(label: const Text('Night'), selected: night, onSelected: (v) => setState(() => night = v)),
        if (!auto) DropdownButton<String>(value: weather, onChanged: (v) => setState(() { weather = v ?? 'rain'; rainingOverride = const {'drizzle': false, 'rain': true, 'heavy_rain': true, 'storm': true, 'windstorm': true, 'hail': true}[weather] ?? false; }), items: const [
          DropdownMenuItem(value: 'clear', child: Text('☀ Clear')), DropdownMenuItem(value: 'cloudy', child: Text('☁ Cloudy')),
          DropdownMenuItem(value: 'drizzle', child: Text('🌦 Drizzle')), DropdownMenuItem(value: 'rain', child: Text('🌧 Rain')),
          DropdownMenuItem(value: 'heavy_rain', child: Text('🌧 Heavy rain')), DropdownMenuItem(value: 'storm', child: Text('⛈ Thunderstorm')),
          DropdownMenuItem(value: 'windstorm', child: Text('🌬 Windstorm / gale')), DropdownMenuItem(value: 'hail', child: Text('🧊 Hail')),
          DropdownMenuItem(value: 'fog', child: Text('🌫 Fog')), DropdownMenuItem(value: 'haze', child: Text('🌫 Haze / smoke')),
          DropdownMenuItem(value: 'drought', child: Text('🔥 Drought / heatwave')),
        ]),
        FilterChip(label: const Text('Detour exists'), selected: detour, onSelected: (v) => setState(() => detour = v)),
        DropdownButton<String>(value: passable, onChanged: (v) => setState(() => passable = v ?? 'both'), items: const [
          DropdownMenuItem(value: 'both', child: Text('Both road ends passable')),
          DropdownMenuItem(value: 'north', child: Text('Only north end passable')),
          DropdownMenuItem(value: 'south', child: Text('Only south end passable')),
        ]),
      ]),
      Wrap(spacing: 14, children: [
        stepper('People trapped${trapped == 0 ? ' (est. ${auto && det.atRisk > 0 ? '${det.atRisk} from photo' : autoTrapped})' : ''}', trapped, 30, (v) => trapped = v),
        stepper('SAR available', sar, 200, (v) => sar = v),
        stepper('Excavators', excavators, 10, (v) => excavators = v),
        stepper('Ambulances', ambulances, 20, (v) => ambulances = v),
      ]),
      _slider('Since event', minutesSince, 0, 360, '${minutesSince.round()} min', (v) => minutesSince = v),
      Container(
        width: double.infinity, padding: const EdgeInsets.all(10), margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(color: sevColor.withValues(alpha: .08), borderRadius: BorderRadius.circular(10), border: Border.all(color: sevColor.withValues(alpha: .4))),
        child: Text('${a.severity} · ${a.c.hazards.map((h) => hazardNeeds[h]!.label).join(' + ')} · second-failure risk ${(a.secondaryRisk * 100).round()}% · ${a.c.trapped} people may be trapped',
            style: TextStyle(color: sevColor, fontWeight: FontWeight.w800)),
      ),
      Table(
        columnWidths: const {0: FixedColumnWidth(26), 1: FlexColumnWidth(4), 2: FlexColumnWidth(1.2), 3: FlexColumnWidth(1.2), 4: FlexColumnWidth(1.2), 5: FlexColumnWidth(1.2), 6: FlexColumnWidth(1)},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          const TableRow(children: [Text(''), _Th('Strategy'), _Th('Reach victims'), _Th('Saved'), _Th('Responder risk'), _Th('Road closed'), _Th('Score')]),
          for (final st in ordered)
            TableRow(
              decoration: BoxDecoration(color: identical(st, best) ? const Color(0xFFECFDF5) : null),
              children: [
                Padding(padding: const EdgeInsets.all(4), child: Text(identical(st, best) ? '✅' : st.ok ? '' : '⛔')),
                Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(st.name, style: TextStyle(fontSize: 12, fontWeight: identical(st, best) ? FontWeight.w800 : FontWeight.w500, color: st.ok ? null : Colors.black45)),
                  if (!st.ok) Text(st.reason, style: const TextStyle(fontSize: 11, color: Colors.black45)),
                ])),
                Text(_mins(st.accessMin), style: const TextStyle(fontSize: 12)),
                Text(a.c.trapped > 0 ? '${st.saved} / ${a.c.trapped}' : '–', style: const TextStyle(fontSize: 12)),
                Text('${(st.responderRisk * 100).round()}%', style: const TextStyle(fontSize: 12)),
                Text('${st.closureH} h', style: const TextStyle(fontSize: 12)),
                Text(st.ok ? '${st.score}' : '–', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ],
            ),
        ],
      ),
      const SizedBox(height: 10),
      if (best != null)
        Container(
          width: double.infinity, padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFFECFDF5), borderRadius: BorderRadius.circular(10)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Recommended: ${best.name}', style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF065F46))),
            for (final r in a.reasons) Text('• $r', style: const TextStyle(fontSize: 12, color: Color(0xFF065F46))),
          ]),
        ),
      const SizedBox(height: 10),
      _AiAdvisor(onAsk: () => RescueAi.ask(RescueAi.payload(a, detectedFrom: det.sources))),
      const SizedBox(height: 8),
      Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(
        icon: const Icon(Icons.picture_as_pdf_outlined),
        label: const Text('JKR / MBPP inspection report (print → PDF)'),
        onPressed: () {
          LabSync.requestReport();
          openEvidenceUrl(Uri.base.resolve('engineering/inspection_report.html').toString());
        },
      )),
      if (!LabSync.connected) const Text('Open the 3D twin above first – the report is built from its current incident, evidence photo and CAP log.',
          style: TextStyle(fontSize: 11, color: Colors.black54)),
      const SizedBox(height: 10),
      _EqualRow(breakpoint: 760, children: [
        _Box(title: 'Safest approach', icon: Icons.near_me, lines: [
          'From the ${a.approach.sideName}${a.approach.otherNotes.isEmpty ? '' : ' (other end: ${a.approach.otherNotes.join(', ')})'}',
          Approach.lane, 'Staging area ${a.approach.stagingM} m from the toe', 'Lookout: ${Approach.lookout}', 'Stop work if: ${Approach.stopWork}',
        ]),
        _Box(title: 'Step-by-step plan', icon: Icons.checklist, lines: [for (final p in a.plan) '${p[0]} · ${p[1]}']),
      ]),
      const SizedBox(height: 10),
      if (a.extras.isNotEmpty)
        Text('Hazard-specific extras: ${a.extras.entries.map((e) => '${e.key} ${e.value}').join(' · ')}', style: const TextStyle(fontSize: 12)),
      if (a.shortages.isNotEmpty)
        Padding(padding: const EdgeInsets.only(top: 6), child: Text(
            '⚠ Shortage: ${a.shortages.map((x) => '${x.item} ${x.have} of ${x.need}').join(' · ')} – request mutual aid (neighbouring Bomba stations / JKR depots)',
            style: const TextStyle(fontSize: 12, color: Color(0xFFB4233A), fontWeight: FontWeight.w700))),
      Padding(padding: const EdgeInsets.only(top: 6), child: Text(
          'If nobody acts: ≈ ${a.publicInjuriesNoAction} expected injuries among road users${a.c.trapped > 0 ? ', and only ≈ ${a.trappedSurviving6h} of ${a.c.trapped} trapped people still alive after 6 h' : ''}.',
          style: const TextStyle(fontSize: 12, color: Color(0xFF78470A)))),
      const Text('Score = 100 × (people not saved + responders hurt) + 2 × road-closure hours × traffic + shortage penalty. Lower is better.',
          style: TextStyle(fontSize: 11, color: Colors.black54)),
    ]);
  }

  Widget _layer(String label, bool on, void Function(bool) set) =>
      FilterChip(label: Text(label), selected: on, onSelected: (v) => setState(() => set(v)));

  Widget _slider(String label, double value, double min, double max, String text, void Function(double) set) => Row(children: [
    SizedBox(width: 90, child: Text(label, style: const TextStyle(fontSize: 12))),
    Expanded(child: Slider(value: value, min: min, max: max, onChanged: (v) => setState(() => set(v)))),
    SizedBox(width: 110, child: Text(text, style: const TextStyle(fontSize: 12))),
  ]);
}

class _H extends StatelessWidget {
  const _H(this.text, this.icon);
  final String text;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [Icon(icon, size: 18, color: const Color(0xFF6544C5)), const SizedBox(width: 6),
        Flexible(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)))]));
}

class _Bar extends StatelessWidget {
  const _Bar({required this.label, required this.pct});
  final String label;
  final double pct;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [
        SizedBox(width: 170, child: Text(label, style: const TextStyle(fontSize: 12))),
        Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: pct / 100, minHeight: 9, backgroundColor: const Color(0xFFEDE9FE),
                color: pct >= 40 ? const Color(0xFFDC2626) : const Color(0xFF7C3AED)))),
        SizedBox(width: 44, child: Text('${pct.round()}%', textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700))),
      ]));
}

class _AbCard extends StatelessWidget {
  const _AbCard({required this.title, required this.e, required this.good, required this.active});
  final String title;
  final Exposure e;
  final bool good, active;
  @override
  Widget build(BuildContext context) {
    final color = good ? const Color(0xFF16A34A) : const Color(0xFFDC2626);
    return Opacity(
      opacity: active ? 1.0 : .6,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: active ? color.withValues(alpha: .07) : Colors.white,
            border: Border.all(color: active ? color : const Color(0xFFE2E8F0), width: 2), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: TextStyle(fontWeight: FontWeight.w800, color: color)),
          Text('${e.injuries}', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: color)),
          const Text('expected injuries', style: TextStyle(fontSize: 11, color: Colors.black54)),
          Text('${e.atRisk} ${e.atRisk == 1 ? 'person' : 'people'} at risk · ${e.vehicles} vehicles · ${e.pedestrians} pedestrians in zone',
              style: const TextStyle(fontSize: 11, color: Colors.black54)),
        ]),
      ),
    );
  }
}

class _Row {
  const _Row(this.label, this.value, [this.other]);
  final String label;
  final Object value;
  final int? other;
}

class _Manifest extends StatelessWidget {
  const _Manifest({required this.title, required this.icon, required this.rows});
  final String title;
  final IconData icon;
  final List<_Row> rows;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: const Color(0xFFF8F7FD), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE5E0F5))),
    child: SingleChildScrollView(physics: const NeverScrollableScrollPhysics(), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Icon(icon, size: 18), const SizedBox(width: 6), Text(title, style: const TextStyle(fontWeight: FontWeight.w800))]),
      const SizedBox(height: 6),
      for (final r in rows)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(r.label, style: const TextStyle(fontSize: 12))),
            Text('${r.value}', style: const TextStyle(fontWeight: FontWeight.w800)),
            if (r.other != null && r.value is int && r.other != r.value)
              Padding(padding: const EdgeInsets.only(left: 6), child: Text(
                  (r.other! > (r.value as int)) ? '−${r.other! - (r.value as int)}' : '+${(r.value as int) - r.other!}',
                  style: TextStyle(fontSize: 11, color: (r.other! > (r.value as int)) ? Colors.green : Colors.red))),
          ]),
        ),
    ])),
  );
}

/// Children side by side with EQUAL height (and equal width); stacked full-width on narrow screens.
class _EqualRow extends StatelessWidget {
  const _EqualRow({required this.children, this.breakpoint = 600});
  final List<Widget> children;
  final double breakpoint;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
    if (c.maxWidth < breakpoint) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < children.length; i++)
          Padding(padding: EdgeInsets.only(bottom: i == children.length - 1 ? 0 : 10), child: children[i]),
      ]);
    }
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(child: children[i]),
        ],
      ]),
    );
  });
}

class _Th extends StatelessWidget {
  const _Th(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: 4),
      child: Text(text, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.black54)));
}

class _Box extends StatelessWidget {
  const _Box({required this.title, required this.icon, required this.lines});
  final String title;
  final IconData icon;
  final List<String> lines;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: const Color(0xFFF8F7FD), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE5E0F5))),
    // Non-scrolling scroll view: absorbs the ±1 px rounding of IntrinsicHeight (equal-height rows) without an overflow error.
    child: SingleChildScrollView(physics: const NeverScrollableScrollPhysics(), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Icon(icon, size: 18), const SizedBox(width: 6), Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)))]),
      const SizedBox(height: 6),
      for (final l in lines) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text(l, style: const TextStyle(fontSize: 12))),
    ])),
  );
}

String _mins(double m) => m < 90 ? '${m.round()} min' : '${(m / 60).toStringAsFixed(1)} h';

class _Detected extends StatelessWidget {
  const _Detected({required this.det});
  final DetectedIncident det;
  @override
  Widget build(BuildContext context) {
    final c = det.detected ? const Color(0xFFB4233A) : const Color(0xFF15803D);
    return Container(
      width: double.infinity, padding: const EdgeInsets.all(10), margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(color: c.withValues(alpha: .06), borderRadius: BorderRadius.circular(10), border: Border.all(color: c.withValues(alpha: .35))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(det.detected ? '🔴 Incident detected automatically: ${det.hazards.map((h) => hazardNeeds[h]!.label).join(' + ')}'
            : det.possible.isNotEmpty ? '🟠 Possible ${det.possible.map((h) => hazardNeeds[h]!.label).join(' + ')} (unconfirmed – low-confidence camera or citizen report) – plan shown, confirm on site'
            : '🟢 No incident detected right now – plan below is for a possible landslide (preparedness)',
            style: TextStyle(color: c, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        for (final x in det.sources) Text('• $x', style: const TextStyle(fontSize: 12)),
        Text('• ${det.night ? 'Night' : 'Daylight'} (clock)', style: const TextStyle(fontSize: 12)),
      ]),
    );
  }
}

class _SyncBanner extends StatelessWidget {
  const _SyncBanner({required this.twin, required this.sim});
  final bool twin, sim;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity, margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(color: twin ? const Color(0xFFEEF2FF) : const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(8),
        border: Border.all(color: twin ? const Color(0xFFC7D2FE) : const Color(0xFFE2E8F0))),
    child: Text(
        twin
            ? (sim ? '🔗🎮 Linked to the 3D twin – following its simulation. Changes here and in the twin’s 🚑 Response tab stay identical.'
            : '🔗 Linked to the 3D twin – same settings and the same numbers in both. Change either one.')
            : 'Not linked: open the 3D twin above to link this lab to its Response tab.',
        style: const TextStyle(fontSize: 12)),
  );
}

/// Gemini rescue adviser (Edge Function). Shared with the 3D twin: advice asked in either place shows in both.
class _AiAdvisor extends StatelessWidget {
  const _AiAdvisor({required this.onAsk});
  final VoidCallback onAsk;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Map<String, dynamic>?>(
    valueListenable: RescueAi.latest,
    builder: (context, x, _) {
      final pending = x?['pending'] == true;
      List<String> l(Object? v) => v is List ? v.map((e) => '$e').toList() : const [];
      return Container(
        width: double.infinity, padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0xFFF5F3FF), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFDDD6FE))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(child: Text('🤖 AI rescue adviser (Gemini) – checks the ranking and gives the fastest safe plan',
                style: TextStyle(fontWeight: FontWeight.w800))),
            FilledButton.icon(onPressed: pending ? null : onAsk, icon: const Icon(Icons.auto_awesome, size: 18),
                label: Text(pending ? 'Asking…' : x == null ? 'Ask AI' : 'Ask again')),
          ]),
          if (x != null && !pending) ...[
            const SizedBox(height: 8),
            if (x['available'] == false || x['error'] != null)
              Text('⚠️ ${x['reason'] ?? x['error']}', style: const TextStyle(fontSize: 12))
            else ...[
              Text('AI recommends: ${x['recommended_name']}', style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF4C1D95))),
              Text(x['agrees_with_rules'] == true ? '✓ agrees with the safety rules' : 'differs from the rules’ first choice – compare the numbers above',
                  style: TextStyle(fontSize: 12, color: x['agrees_with_rules'] == true ? Colors.green.shade800 : Colors.orange.shade900)),
              if (x['overridden'] == true) const Text('The AI picked a blocked option, so the rule-based choice was kept.', style: TextStyle(fontSize: 12, color: Colors.red)),
              const SizedBox(height: 4),
              Text('${x['why']}', style: const TextStyle(fontSize: 12.5)),
              Text('Fastest safe access: ${x['fastest_safe_access']}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
              for (final (i, st) in l(x['steps']).indexed) Text('${i + 1}. $st', style: const TextStyle(fontSize: 12.5)),
              if (l(x['extra_risks']).isNotEmpty) Text('Risks to watch: ${l(x['extra_risks']).join(' · ')}', style: const TextStyle(fontSize: 12)),
              if (l(x['resources_to_request']).isNotEmpty) Text('Request now: ${l(x['resources_to_request']).join(' · ')}', style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 4),
              Text('🇬🇧 ${x['summary_en']}\n🇲🇾 ${x['summary_ms']}\n🇨🇳 ${x['summary_zh']}', style: const TextStyle(fontSize: 12)),
              Text('${x['model']} · advisory only – the rule-based plan and the incident commander decide',
                  style: const TextStyle(fontSize: 11, color: Colors.black54)),
            ],
          ],
        ]),
      );
    },
  );
}

class _Box2 extends StatelessWidget {
  const _Box2({required this.title, required this.child});
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: const Color(0xFFFAFAFF), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE4E2F0))),
    child: SingleChildScrollView(physics: const NeverScrollableScrollPhysics(), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      child,
    ])),
  );
}