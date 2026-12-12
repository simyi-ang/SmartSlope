import 'telemetry_quality.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'ai_assessment.dart';
import 'dashboard_page.dart';
import 'emergency_response_panel.dart';
import 'incident_evidence_dialog.dart';
import 'incident_evidence_service.dart';
import 'slope_twin_view.dart';
import 'smartslope_operations.dart';
import 'weather_pre_warning.dart';
import 'aligned_card_grid.dart';
import 'live_cctv_panel.dart';
import 'equal_height_columns.dart';
import 'lab_sync.dart';

class DigitalTwinPage extends StatefulWidget {
  const DigitalTwinPage({super.key, required this.rows, this.aiAssessment});
  final List<Map<String, dynamic>> rows;
  final Map<String, dynamic>? aiAssessment;

  @override
  State<DigitalTwinPage> createState() => _DigitalTwinPageState();
}

class _DigitalTwinPageState extends State<DigitalTwinPage> {
  late Future<Map<String, dynamic>> extras;
  Timer? refreshTimer;
  List<Map<String, dynamic>> refreshedRows = const [];
  bool syncing = false;

  List<Map<String, dynamic>> get readings {
    final byId = {
      for (final row in [...widget.rows, ...refreshedRows]) row['id']: row,
    };
    return byId.values.toList()
      ..sort((a, b) => sampleTimestamp(b).compareTo(sampleTimestamp(a)));
  }

  Future<void> refreshInputs() async {
    if (syncing) return;
    setState(() => syncing = true);
    try {
      final table = Supabase.instance.client.from('slope_readings');
      List<Map<String, dynamic>> rows;
      try {
        rows = await table
            .select()
            .eq('device_id', deviceId)
            .order('console_sample_at', ascending: false)
            .limit(180);
      } on PostgrestException catch (e) {
        if (e.code != '42703' && e.code != 'PGRST204') rethrow;
        rows = await table
            .select()
            .eq('device_id', deviceId)
            .order('created_at', ascending: false)
            .limit(180);
      }
      final metadata = await loadExtras();
      if (!mounted) return;
      setState(() {
        refreshedRows = rows;
        extras = Future.value(metadata);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            rows.isEmpty
                ? 'No Supabase readings were returned.'
                : 'Simulation inputs refreshed from Supabase.',
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not refresh Supabase readings. Previously loaded readings are still available.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => syncing = false);
    }
  }

  final evidenceService = IncidentEvidenceService();

  String get deviceId => widget.rows.isNotEmpty
      ? '${widget.rows.first['device_id'] ?? 'smartslope-01'}'
      : 'smartslope-01';
  Map<String, dynamic> get latest => readings.isNotEmpty
      ? readings.first
      : <String, dynamic>{'device_id': 'smartslope-01'};

  @override
  void initState() {
    super.initState();
    extras = loadExtras();
    refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() { extras = loadExtras(); });
    });
  }

  @override
  void dispose() {
    refreshTimer?.cancel();
    super.dispose();
  }

  Future<Map<String, dynamic>> loadExtras() async {
    final client = Supabase.instance.client;
    Future<Map<String, dynamic>?> newest(String table, String sort) async {
      try {
        return await client
            .from(table)
            .select()
            .eq('device_id', deviceId)
            .order(sort, ascending: false)
            .limit(1)
            .maybeSingle();
      } catch (_) {
        return null;
      }
    }

    Future<Map<String, dynamic>?> activeModel() async {
      try {
        return await client
            .from('mlr_models')
            .select()
            .eq('device_id', deviceId)
            .eq('active', true)
            .order('trained_at', ascending: false)
            .limit(1)
            .maybeSingle();
      } catch (_) {
        return null;
      }
    }

    final results = await Future.wait<dynamic>([
      newest('gps_logs', 'created_at'),
      newest('camera_info', 'updated_at'),
      evidenceService.loadIncidents(deviceId),
      newest('actuator_states', 'recorded_at'),
      newest('tilt_predictions', 'issued_at'),
      activeModel(),
      newest('smartslope_thresholds', 'changed_at'),
    ]);
    return {
      'gps': results[0] as Map<String, dynamic>?,
      'camera': results[1] as Map<String, dynamic>?,
      'incidents': results[2] as List<SlopeIncident>,
      'actuator': results[3] as Map<String, dynamic>?,
      'prediction': results[4] as Map<String, dynamic>?,
      'model': results[5] as Map<String, dynamic>?,
      'thresholds': results[6] as Map<String, dynamic>?,
    };
  }

  void openMarker(
    String kind,
    String id,
    String eventType,
    List<SlopeIncident> incidents,
  ) {
    if (!mounted) return;
    SlopeIncident? incident;
    if (kind == 'event') {
      for (final value in incidents) {
        if ('${value.id}' == id && value.type == eventType) {
          incident = value;
          break;
        }
      }
    } else if (kind == 'risk' && incidents.isNotEmpty) {
      incident = incidents.first;
    }
    showDialog<void>(
      context: context,
      builder: (_) => IncidentEvidenceDialog(
        deviceId: deviceId,
        latest: latest,
        incident: incident,
        markerId: kind == 'sensor' ? id : kind,
      ),
    );
  }

  Widget _value(String caption, String value, IconData icon) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Row(
      children: [
        Icon(icon, size: 19, color: const Color(0xFF8068D8)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            caption,
            style: const TextStyle(color: Color(0xFF77798D)),
          ),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    ),
  );

  Widget _incidentsPanel(List<SlopeIncident> incidents) => DashboardPanel(
    title: 'Incident timeline · select to view evidence',
    child: incidents.isEmpty
        ? const Column(
            children: [
              Icon(
                Icons.notifications_none_outlined,
                size: 33,
                color: Color(0xFF9993B5),
              ),
              SizedBox(height: 9),
              Text(
                'No recorded incidents are accessible yet.',
                style: TextStyle(color: Color(0xFF77798D)),
              ),
            ],
          )
        : Column(
            children: [
              AlignedCardGrid(
                columns: const [3, 2, 1],
                minWidth: 240,
                gap: 6,
                children: [
              for (final incident in incidents.take(6))
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: Material(
                    color: incident.type == 'high_risk'
                        ? const Color(0xFFFFF0F2)
                        : const Color(0xFFFFF9EA),
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => openMarker(
                        'event',
                        '${incident.id}',
                        incident.type,
                        incidents,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              incident.type == 'high_risk'
                                  ? Icons.crisis_alert
                                  : Icons.warning_amber,
                              color: incident.type == 'high_risk'
                                  ? const Color(0xFFDC526D)
                                  : const Color(0xFFD8A142),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    incident.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    displayTime(incident.startedAt),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF77798D),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                ],
              ),
              const Text(
                'Pins show recorded events but their 3D positions are illustrative.',
                style: TextStyle(color: Color(0xFF85879C), fontSize: 11),
              ),
            ],
          ),
  );

  List<Widget> _sidePanels(
    Map<String, dynamic> row,
    Map<String, dynamic> extra,
    List<SlopeIncident> incidents,
  ) {
    final gps = extra['gps'] as Map<String, dynamic>?;
    final camera = extra['camera'] as Map<String, dynamic>?;
    final gpsValid =
        gps?['fix'] == true &&
        gps?['latitude'] is num &&
        gps?['longitude'] is num;
    return [
        DashboardPanel(
          title: 'AI · sensor health',
          child: Column(
            children: [
              _value(
                'Experimental AI',
                SmartSlopeAiStatus.level(
                  widget.aiAssessment,
                ).replaceAll('_', ' '),
                Icons.psychology_outlined,
              ),
              _value(
                'Data quality',
                '${widget.aiAssessment?['data_quality'] ?? 'Not assessed'}',
                Icons.rule_outlined,
              ),
              _value(
                'Device status',
                widget.rows.isEmpty
                    ? 'NO RECORDS'
                    : (DateTime.tryParse('${row['created_at']}') != null &&
                          DateTime.now().difference(
                                DateTime.parse('${row['created_at']}'),
                              ) >
                              const Duration(seconds: 45))
                    ? 'STALE / OFFLINE'
                    : '${row['sensor_status'] ?? 'UNKNOWN'}',
                Icons.sensors_outlined,
              ),
            ],
          ),
        ),
        DashboardPanel(
          title: 'MPU6050 · tilt + acceleration',
          child: Column(
            children: [
              _value(
                'Tilt angle',
                displayValue(row['tilt_deg'], '°'),
                Icons.screen_rotation,
              ),
              _value(
                'Acceleration X',
                displayValue(row['accel_x_g'], ' g'),
                Icons.show_chart,
              ),
              _value(
                'Acceleration Y',
                displayValue(row['accel_y_g'], ' g'),
                Icons.show_chart,
              ),
              _value(
                'Acceleration Z',
                displayValue(row['accel_z_g'], ' g'),
                Icons.show_chart,
              ),
              const Text(
                'Accelerometer axes show actual values only after the ESP32 firmware '
                'uploads accel_x_g, accel_y_g and accel_z_g.',
                style: TextStyle(color: Color(0xFF888B9F), fontSize: 11),
              ),
            ],
          ),
        ),
        DashboardPanel(
          title: 'Camera & location',
          child: Column(
            children: [
              _value(
                'ESP32-CAM',
                camera == null ? 'Not configured' : 'URL registered',
                Icons.videocam_outlined,
              ),
              _value(
                'GPS fix',
                gpsValid ? 'Available' : 'Unavailable',
                Icons.location_on_outlined,
              ),
              if (gpsValid)
                Text(
                  '${gps!['latitude']}, ${gps['longitude']}',
                  style: const TextStyle(
                    color: Color(0xFF77798D),
                    fontSize: 12,
                  ),
                ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: () => openMarker('sensor', 'camera', '', incidents),
                icon: const Icon(Icons.perm_media_outlined),
                label: const Text('Camera & recorded evidence'),
              ),
            ],
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final row = latest;
    final aiRisk = SmartSlopeAiStatus.level(widget.aiAssessment);
    final wide = MediaQuery.sizeOf(context).width >= 1120;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1680),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFF4EDFF), Color(0xFFEDE6FC)],
                    ),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '3D Digital Twin',
                            style: TextStyle(
                              fontSize: 25,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF312953),
                            ),
                          ),
                          SizedBox(height: 5),
                          Text(
                            'Your 3D engineering model, real sensor history and incident evidence. Sensor locations remain illustrative.',
                            style: TextStyle(color: Color(0xFF635B80)),
                          ),
                        ],
                      ),
                      FilledButton.icon(
                        onPressed: syncing ? null : refreshInputs,
                        icon: const Icon(Icons.refresh),
                        label: Text(syncing ? 'Syncing…' : 'Sync latest data'),
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: const Color(0xFF57438B),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 13),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Chip(
                      avatar: Icon(
                        Icons.psychology_outlined,
                        color: riskColor(aiRisk),
                        size: 17,
                      ),
                      label: Text('AI: ${aiRisk.replaceAll('_', ' ')}'),
                    ),
                    Chip(
                      label: Text('ESP32: ${row['risk_level'] ?? 'UNKNOWN'}'),
                    ),
                    Chip(label: Text('Device: $deviceId')),
                    Chip(
                      label: Text(
                        'Last sensor report: ${displayTime(row['sampled_at'] ?? row['created_at'])}',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 13),
                if (smartslopeOffline(row))
                  const Card(
                    color: Color(0xFFFFF4E7),
                    child: Padding(
                      padding: EdgeInsets.all(12),
                      child: Text(
                        'OFFLINE · Historical sensor data. Scenario colors and movement animation '
                        'are illustrative, not a live prediction of slope collapse.',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                FutureBuilder<Map<String, dynamic>>(
                  future: extras,
                  builder: (context, snapshot) {
                    final extra = snapshot.data ?? <String, dynamic>{};
                    final incidents =
                        extra['incidents'] as List<SlopeIncident>? ??
                        <SlopeIncident>[];
                    final model = SlopeTwinView(
                      latest: row,
                      aiAssessment: widget.aiAssessment,
                      incidents: incidents,
                      history: readings.take(180).toList(),
                      thresholds: extra['thresholds'] as Map<String, dynamic>?,
                      actuator: extra['actuator'] as Map<String, dynamic>?,
                      gps: extra['gps'] as Map<String, dynamic>?,
                      prediction: extra['prediction'] as Map<String, dynamic>?,
                      model: extra['model'] as Map<String, dynamic>?,
                      height: wide ? 600 : 490,
                      onSelect: (kind, id, type) =>
                          openMarker(kind, id, type, incidents),
                    );
                    final coverage = DashboardPanel(
                      title: 'Monitored Area & Risk Heat Map',
                      subtitle:
                          'D-02 · smartslope-01 · approximate position in the terrain model',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _ZoneHeatMap(
                            level:
                                smartslopeCondition(row) == 'OFFLINE' ||
                                    !usableModelFrame(row)
                                ? 'UNKNOWN'
                                : '${row['risk_level'] ?? 'UNKNOWN'}',
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 10,
                            runSpacing: 4,
                            children: [
                              for (final tier in _heatColors.keys)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.circle,
                                      size: 9,
                                      color: _heatColors[tier],
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      tier.replaceAll('_', ' '),
                                      style: const TextStyle(fontSize: 10),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'In the twin, turn on Risk Heat Map. In What-if, use Latest Complete Reading or run the same rain adjustment across the loaded history.',
                          ),
                        ],
                      ),
                    );
                    final inputs = DashboardPanel(
                      title: 'Scenario & Data Readiness',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _value(
                            'Sensor time',
                            displayTime(row['sampled_at'] ?? row['created_at']),
                            Icons.schedule,
                          ),
                          _value(
                            'Loaded observations',
                            '${readings.where(usableModelFrame).length} usable / ${readings.length} loaded',
                            Icons.history,
                          ),
                          _value(
                            'MLR model',
                            '${(extra['model'] as Map?)?['version'] ?? 'Inactive'}',
                            Icons.model_training,
                          ),
                          _value(
                            'Source state',
                            smartslopeCondition(row),
                            Icons.sensors,
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: syncing ? null : refreshInputs,
                            icon: const Icon(Icons.sync),
                            label: const Text('Refresh simulation inputs'),
                          ),
                        ],
                      ),
                    );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Split screen: verified 3D twin (left) · live AI CCTV (right). Fixed row height = twin height:
                        // the CCTV card fills it exactly (no measuring pass → no overflow, no gap).
                        LayoutBuilder(builder: (context, box) {
                          final twinH = wide ? 600.0 : 490.0;
                          final cctv = LiveCctvPanel(sensorLevel: smartslopeCondition(row));
                          if (box.maxWidth < 952) {
                            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              model,
                              const SizedBox(height: 12),
                              SizedBox(height: 560, child: cctv),
                            ]);
                          }
                          return SizedBox(
                            height: twinH,
                            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              Expanded(flex: 6, child: model),
                              const SizedBox(width: 12),
                              Expanded(flex: 4, child: cctv),
                            ]),
                          );
                        }),
                        const SizedBox(height: 12),
                        // Sensor panels (left) · inputs, heat map, live situation (right): both columns end at the same
                        // line – the last card of each column takes the remaining height, so no gaps between cards.
                        LayoutBuilder(builder: (context, box) {
                          final left = _sidePanels(row, extra, incidents);
                          final right = <Widget>[inputs, coverage, _LiveSituation(sensorLevel: smartslopeCondition(row))];
                          List<Widget> spaced(List<Widget> w) => [
                                for (var i = 0; i < w.length; i++) ...[if (i > 0) const SizedBox(height: 12), w[i]],
                              ];
                          if (box.maxWidth < 952) {
                            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: spaced([...left, ...right]));
                          }
                          return EqualHeightColumns(left: left, right: right, leftFlex: 6, rightFlex: 4);
                        }),
                        const SizedBox(height: 12),
                        EmergencyResponsePanel(row: row, history: readings.take(360).toList()),
                        const SizedBox(height: 12),
                        _incidentsPanel(incidents),
                        WeatherPreWarning(
                          soilPct: row['soil_pct'] is num
                              ? (row['soil_pct'] as num).toDouble() : null,
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),
                const Text(
                  'Digital Twin limitations: terrain shape and sensor/incident coordinates are illustrative. '
                  'Clicking a marker retrieves actual Supabase records, but a historical recording '
                  'appears only if it was captured and stored. A live camera stream is not automatically '
                  'a saved event video. No GPS location is inferred from these 3D marker positions.',
                  style: TextStyle(color: Color(0xFF77798D), fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

const _heatColors = {
  'NORMAL': Color(0xFF43CF80),
  'WARNING': Color(0xFFFFB938),
  'HIGH_RISK': Color(0xFFFF526E),
  'UNKNOWN': Color(0xFFA5AEC1),
};

class _ZoneHeatMap extends StatelessWidget {
  const _ZoneHeatMap({required this.level});
  final String level;
  @override
  Widget build(BuildContext context) {
    final color = _heatColors[level] ?? _heatColors['UNKNOWN']!;
    return Semantics(
      label: 'D-02. Recorded condition ${level.replaceAll('_', ' ')}.',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          height: 100,
          width: double.infinity,
          child: CustomPaint(
            painter: _ZoneTerrainPainter(color),
            child: Align(
              alignment: const Alignment(.35, -.08),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: color, width: 2),
                  color: const Color(0xFF201A38),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  child: Text(
                    'D-02',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ZoneTerrainPainter extends CustomPainter {
  const _ZoneTerrainPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF253C37),
    );
    for (var r = -1; r < 10; r++) {
      final y = r * h / 7;
      final path = Path()
        ..moveTo(0, y + 16)
        ..cubicTo(w * .3, y - 19, w * .56, y + 19, w, y - 14);
      canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFF6D997E)
          ..strokeWidth = 1
          ..style = PaintingStyle.stroke,
      );
    }
    final footprint = Rect.fromCenter(
      center: Offset(w * .65, h * .48),
      width: w * .56,
      height: h * .68,
    );
    canvas.drawOval(
      footprint,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withAlpha(205),
            color.withAlpha(120),
            color.withAlpha(0),
          ],
        ).createShader(footprint),
    );
    final road = Path()
      ..moveTo(0, h * .97)
      ..quadraticBezierTo(w * .5, h * .82, w, h * .86);
    canvas.drawPath(
      road,
      Paint()
        ..color = const Color(0xFFBDC9B8)
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _ZoneTerrainPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Live situation: one place that combines the sensors, the 3D twin, the live CCTV and the public reports.
class _LiveSituation extends StatelessWidget {
  const _LiveSituation({required this.sensorLevel});
  final String sensorLevel;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([LabSync.fromTwin, LabSync.cctv]),
        builder: (context, _) {
          final ctx = LabSync.freshContext;
          final sim = ctx?['sim'] == true;
          final twinLevel = ctx == null ? null : '${ctx['level'] ?? ''}';
          final level = sensorLevel == 'HIGH_RISK' || (!sim && twinLevel == 'HIGH_RISK')
              ? 'HIGH_RISK'
              : sensorLevel == 'WARNING' || (!sim && twinLevel == 'WARNING')
                  ? 'WARNING'
                  : sensorLevel;
          final c = LabSync.cctv.value;
          final counts = c?['counts'] as Map?;
          const flagTxt = {'SLOPE_CHANGE': 'landslide', 'ROAD_FLOOD': 'flood', 'ROAD_OBSTRUCTION': 'debris on road', 'CAMERA_SHAKE': 'shaking', 'FIRE': 'fire', 'ANIMAL_ON_ROAD': 'animal on road'};
          final observed = c != null && c['online'] == true && c['demo'] != true
              ? <String>[for (final f in ((c['flags'] as List?) ?? const [])) if (flagTxt[f] != null) flagTxt[f]!]
              : <String>[];
          final byClass = (counts?['byClass'] as Map?) ?? const {};
          final seen = byClass.entries.map((e) => '${e.value} ${e.key}').join(', ');
          final cctvTxt = c == null
              ? 'not started'
              : c['online'] != true
                  ? 'offline'
                  : counts == null
                      ? '${c['state']} · AI not counting'
                      : '${counts['vehiclesInZone']} vehicle(s) · ${counts['peopleInZone']} person(s) in zone'
                          '${c['demo'] == true ? ' (demo)' : c['test'] == true ? ' (test)' : ''}';
          final reps = LabSync.lastCitizen;
          final unverified = reps.where((r) => r['status'] == 'new' || r['status'] == 'reviewing').length;
          final verified = reps.where((r) => r['status'] == 'confirmed' || r['status'] == 'patrol').length;
          final age = LabSync.receivedAt == null ? null : DateTime.now().difference(LabSync.receivedAt!).inSeconds;
          final color = level == 'HIGH_RISK'
              ? const Color(0xFFDC2626)
              : level == 'WARNING'
                  ? const Color(0xFFD97706)
                  : level == 'NORMAL'
                      ? const Color(0xFF16A34A)
                      : const Color(0xFF64748B);
          final todo = level == 'HIGH_RISK'
              ? 'Road closed by the system. Follow the rescue plan in the Emergency panel; CCTV evidence is stored automatically.'
              : level == 'WARNING'
                  ? 'Watch the CCTV, verify public reports (Public reports tab) and prepare a patrol.'
                  : level == 'NORMAL'
                      ? 'Routine monitoring. Lock the CCTV baseline in dry daylight; check public reports once per shift.'
                      : 'Sensor data is not live – check the station power and Wi-Fi.';
          Widget line(IconData i, String k, String v, {Color? vc}) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(i, size: 17, color: const Color(0xFF57438B)),
                  const SizedBox(width: 8),
                  SizedBox(width: 112, child: Text(k, style: const TextStyle(fontSize: 12.5, color: Color(0xFF635B80)))),
                  Expanded(child: Text(v, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: vc ?? const Color(0xFF312953)))),
                ]),
              );
          return DashboardPanel(
            title: 'Live situation',
            subtitle: 'Sensors · 3D twin · CCTV · public reports',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(color: color.withValues(alpha: .1), borderRadius: BorderRadius.circular(10), border: Border.all(color: color)),
                child: Text('Now: ${level.replaceAll('_', ' ')}', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: color)),
              ),
              const SizedBox(height: 6),
              line(Icons.sensors, 'Sensors', sensorLevel.replaceAll('_', ' ')),
              line(Icons.view_in_ar, '3D twin', ctx == null ? 'not linked' : '${(twinLevel ?? '–').replaceAll('_', ' ')}${sim ? ' (simulation)' : ''} · synced ${age ?? '–'} s ago'),
              line(Icons.videocam_outlined, 'Live CCTV', cctvTxt,
                  vc: counts != null && (((counts['vehiclesInZone'] as num?) ?? 0) + ((counts['peopleInZone'] as num?) ?? 0)) > 0 ? const Color(0xFFB91C1C) : null),
              if (seen.isNotEmpty) line(Icons.visibility_outlined, 'On camera', seen),
              if (observed.isNotEmpty) line(Icons.report_outlined, 'CCTV observed', observed.join(' · '), vc: const Color(0xFFB91C1C)),
              line(Icons.campaign_outlined, 'Public reports', '$unverified unverified · $verified verified (24 h)'),
              if (ctx?['peds'] != null) line(Icons.groups_outlined, 'People at risk', '${ctx!['peds']} (twin estimate)'),
              const SizedBox(height: 6),
              Text(todo, style: const TextStyle(fontSize: 12.5, color: Color(0xFF312953))),
            ]),
          );
        },
      );
}
