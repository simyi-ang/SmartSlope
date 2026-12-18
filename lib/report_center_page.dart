import 'dart:convert';
import 'twin_closure_evidence.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dashboard_page.dart';
import 'operations_lab_page.dart';
import 'workspace_layout.dart';

class ReportCenterPage extends StatelessWidget {
  const ReportCenterPage({super.key, required this.rows});
  final List<Map<String, dynamic>> rows;
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Column(
          children: [
            const Material(
              color: Colors.white,
              child: TabBar(
                tabs: [
                  Tab(
                    icon: Icon(Icons.description_outlined),
                    text: 'Professional PDF Report',
                  ),
                  Tab(
                    icon: Icon(Icons.science_outlined),
                    text: '10-Min Experiments',
                  ),
                  Tab(
                    icon: Icon(Icons.fact_check_outlined),
                    text: '7 Validation Tests',
                  ),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _ReportComposer(rows: rows),
                  ExperimentRunsPage(rows: rows),
                  ValidationTestsPage(latest: rows.isEmpty ? null : rows.first),
                ],
              ),
            ),
          ],
        ),
      );
}

class _ReportComposer extends StatefulWidget {
  const _ReportComposer({required this.rows});
  final List<Map<String, dynamic>> rows;
  @override
  State<_ReportComposer> createState() => _ReportComposerState();
}

class _ReportComposerState extends State<_ReportComposer> {
  final title = TextEditingController(
    text: 'SmartSlope Prototype Monitoring & Incident Report',
  );
  String window = '7d';
  bool busy = false;
  String? status;
  late Future<Map<String, dynamic>> data;
  @override
  void initState() {
    super.initState();
    data = load();
  }

  @override
  void dispose() {
    title.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> load() async {
    final db = Supabase.instance.client;
    final start = DateTime.now()
        .toUtc()
        .subtract(
          window == '24h'
              ? const Duration(hours: 24)
              : window == '30d'
                  ? const Duration(days: 30)
                  : const Duration(days: 7),
        )
        .toIso8601String();
    final unavailable = <String>[];
    Future<List<Map<String, dynamic>>> from(
      String table,
      String order, {
      bool filter = true,
      int limit = 150,
    }) async {
      try {
        var q = db.from(table).select().eq('device_id', 'smartslope-01');
        if (filter) q = q.gte(order, start);
        return List<Map<String, dynamic>>.from(
          await q.order(order, ascending: false).limit(limit),
        );
      } catch (_) {
        unavailable.add(table);
        return [];
      }
    }

    final reading = await from('slope_readings', 'created_at', limit: 500);
    final warn = await from('warning_events', 'started_at', limit: 80);
    final high = await from('high_risk_events', 'started_at', limit: 80);
    final tests = await from('test_evidence', 'tested_at', limit: 60);
    final acts = await from('actuator_states', 'recorded_at', limit: 30);
    final mlr = await from('mlr_models', 'trained_at', filter: false, limit: 8);
    final pred = await from('tilt_predictions', 'issued_at', limit: 80);
    final photo = await from('high_risk_photos', 'created_at', limit: 40);
    final media = await from('incident_media', 'captured_at', limit: 40);
    final cases = await from(
      'smartslope_alert_cases',
      'source_started_at',
      limit: 100,
    );
    final cal = await from('smartslope_calibration', 'measured_at', limit: 40);
    // These tables have no device_id; their SELECT policies enforce device scope.
    Future<List<Map<String, dynamic>>> readOperatorTable(
      String table,
      String order,
    ) async {
      try {
        return List<Map<String, dynamic>>.from(
          await db
              .from(table)
              .select()
              .order(order, ascending: false)
              .limit(100),
        );
      } catch (_) {
        unavailable.add(table);
        return [];
      }
    }

    final audit = await readOperatorTable(
      'smartslope_alert_audit',
      'occurred_at',
    );
    final deliveries = await readOperatorTable(
      'smartslope_notification_queue',
      'created_at',
    );
    return {
      'unavailable': unavailable,
      'readings': reading,
      'warning': warn,
      'high': high,
      'tests': tests,
      'actuators': acts,
      'models': mlr,
      'predictions': pred,
      'photos': photo,
      'media': media,
      'cases': cases,
      'audit': audit,
      'deliveries': deliveries,
      'calibrations': cal,
    };
  }

  String v(dynamic x, {int digits = 1}) =>
      x is num ? x.toStringAsFixed(digits) : x?.toString() ?? 'Not reported';
  String safe(dynamic x) => x == null ? '—' : '$x';
  pw.Widget cell(String text, {bool title = false}) => pw.Padding(
        padding: const pw.EdgeInsets.all(5),
        child: pw.Text(
          text,
          style: pw.TextStyle(
            fontSize: title ? 8 : 7,
            fontWeight: title ? pw.FontWeight.bold : pw.FontWeight.normal,
          ),
        ),
      );
  pw.Widget h(String text) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 16, bottom: 7),
        child: pw.Text(
          text,
          style: pw.TextStyle(
            fontSize: 14,
            fontWeight: pw.FontWeight.bold,
            color: PdfColor.fromHex('#43338C'),
          ),
        ),
      );
  pw.Widget tbl(List<String> heads, List<List<String>> items) => pw.Table(
        border:
            pw.TableBorder.all(color: PdfColor.fromHex('#DFD8EE'), width: .45),
        columnWidths: {
          for (int i = 0; i < heads.length; i++) i: const pw.FlexColumnWidth(),
        },
        children: [
          pw.TableRow(
            decoration: pw.BoxDecoration(color: PdfColor.fromHex('#ECE7F9')),
            children: [for (final e in heads) cell(e, title: true)],
          ),
          for (int i = 0; i < items.length; i++)
            pw.TableRow(
              decoration: pw.BoxDecoration(
                color: i.isEven ? PdfColors.white : PdfColor.fromHex('#FAF9FD'),
              ),
              children: [for (final e in items[i]) cell(e)],
            ),
        ],
      );
  Future<void> generate(Map<String, dynamic> d) async {
    setState(() {
      busy = true;
      status = null;
    });
    try {
      List<Map<String, dynamic>> rr(String key) =>
          d[key] as List<Map<String, dynamic>>? ?? [];
      final readings = rr('readings'),
          warning = rr('warning'),
          high = rr('high'),
          tests = rr('tests'),
          acts = rr('actuators'),
          models = rr('models'),
          pred = rr('predictions'),
          photos = rr('photos'),
          media = rr('media');
      final cases = rr('cases'),
          audit = rr('audit'),
          deliveries = rr('deliveries'),
          calibrations = rr('calibrations');
      final latest = readings.isEmpty ? <String, dynamic>{} : readings.first;
      final active = models.where((m) => m['active'] == true).toList();
      final model = active.isEmpty ? null : active.first;
      final now = DateTime.now();
      final docId =
          'SS-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}-${now.millisecondsSinceEpoch % 100000}';
      final pdf = pw.Document(
        title: title.text.trim().isEmpty
            ? 'SmartSlope Monitoring Report'
            : title.text.trim(),
        author: 'SmartSlope classroom prototype',
      );
      final purple = PdfColor.fromHex('#6350B8'),
          grey = PdfColor.fromHex('#667085');
      final counts = <String, int>{
        'NORMAL': 0,
        'WARNING': 0,
        'HIGH_RISK': 0,
        'OTHER': 0,
      };
      for (final r in readings) {
        final s = '${r['risk_level'] ?? ''}'.toUpperCase();
        final k = s == 'DANGER'
            ? 'HIGH_RISK'
            : counts.containsKey(s)
                ? s
                : 'OTHER';
        counts[k] = counts[k]! + 1;
      }
      final stamp = DateTime.tryParse('${latest['created_at'] ?? ''}');
      final stale = stamp == null || now.difference(stamp).inSeconds > 45;
      final tiltMissing = latest['tilt_deg'] == null;
      final deviceHealth = stale
          ? 'OFFLINE'
          : tiltMissing
              ? 'FAULT - missing tilt'
              : 'DATA REPORTED';
      final rowsCut = readings.take(22).toList();
      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(38),
          header: (c) => pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'SMARTSLOPE  /  RESEARCH PROTOTYPE',
                style: pw.TextStyle(
                  fontSize: 10,
                  color: purple,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Text(docId, style: pw.TextStyle(fontSize: 8, color: grey)),
            ],
          ),
          footer: (c) => pw.Container(
            padding: const pw.EdgeInsets.only(top: 8),
            decoration: pw.BoxDecoration(
              border: pw.Border(
                top: pw.BorderSide(color: PdfColor.fromHex('#DBD4ED')),
              ),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Not certified for real-world landslide prediction or public-road control',
                  style: pw.TextStyle(fontSize: 7, color: grey),
                ),
                pw.Text(
                  'Page ${c.pageNumber} of ${c.pagesCount}',
                  style: pw.TextStyle(fontSize: 8, color: grey),
                ),
              ],
            ),
          ),
          build: (ctx) => [
            pw.SizedBox(height: 15),
            pw.Text(
              'SmartSlope',
              style: pw.TextStyle(
                fontSize: 29,
                fontWeight: pw.FontWeight.bold,
                color: purple,
              ),
            ),
            pw.Text(
              title.text.trim().isEmpty
                  ? 'Prototype Monitoring & Incident Report'
                  : title.text.trim(),
              style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 8),
            pw.Text(
              'Report ID: $docId  |  Generated: ${now.toIso8601String().split('.')[0]} (local)',
              style: pw.TextStyle(fontSize: 9, color: grey),
            ),
            pw.Text(
              'Device: smartslope-01  |  Requested period: $window  |  Readings returned: ${readings.length}',
              style: pw.TextStyle(fontSize: 9, color: grey),
            ),
            if ((d['unavailable'] as List).isNotEmpty)
              pw.Text(
                  "Partial report. Unavailable sources: ${(d['unavailable'] as List).join(', ')}. Counts for these sources are unknown."),
            pw.Container(
              margin: const pw.EdgeInsets.symmetric(vertical: 14),
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#F3EFFC'),
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'EXECUTIVE SUMMARY',
                    style: pw.TextStyle(
                      fontSize: 10,
                      fontWeight: pw.FontWeight.bold,
                      color: purple,
                    ),
                  ),
                  pw.SizedBox(height: 5),
                  pw.Text(
                    'Latest device condition: $deviceHealth. '
                    'The report summarizes ${readings.length} accessible samples, ${warning.length} warning events and ${high.length} high-risk events in the selected window. '
                    'Displayed stored risk values are not validated landslide probabilities.',
                    style: const pw.TextStyle(fontSize: 9),
                  ),
                ],
              ),
            ),
            h('1. System and monitoring scope'),
            pw.Text(
              'Controlled miniature-slope prototype. Inputs: soil moisture, rain plate, MPU6050 tilt/acceleration, SW-420 vibration and DHT11 temperature/humidity. '
              'The ESP32-C6 is responsible for tested local actuator fallback. Supabase stores observations, optional ESP32-CAM evidence and analysis.',
              style: const pw.TextStyle(fontSize: 9),
            ),
            h('2. Latest recorded sensor data'),
            tbl(
              ['Measurement', 'Recorded value', 'Quality / source'],
              [
                [
                  'Sample time',
                  safe(latest['created_at']),
                  'Supabase slope_readings',
                ],
                [
                  'Soil moisture',
                  "${v(latest['soil_pct'])} %",
                  latest['soil_pct'] == null
                      ? 'Missing'
                      : 'Sensor-relative percentage',
                ],
                [
                  'Rain plate',
                  "${v(latest['rain_pct'])} %",
                  'Wet flag: ${safe(latest['rain_wet'])}',
                ],
                [
                  'Vibration',
                  "${v(latest['vib_last_60s'])} / 60 s",
                  'SW-420 counts',
                ],
                [
                  'Tilt',
                  "${v(latest['tilt_deg'])} deg",
                  tiltMissing ? 'MISSING' : 'MPU6050',
                ],
                [
                  'Acceleration X/Y/Z',
                  '${v(latest['accel_x_g'], digits: 3)} / ${v(latest['accel_y_g'], digits: 3)} / ${v(latest['accel_z_g'], digits: 3)} g',
                  'Optional accelerometer axes',
                ],
                [
                  'Temperature / Humidity',
                  '${v(latest['temperature'])} C / ${v(latest['humidity'])} %',
                  'DHT11',
                ],
                [
                  'Sensor status',
                  safe(latest['sensor_status']),
                  stale ? 'Offline / stale' : 'See timestamp',
                ],
              ],
            ),
            h('3. Event and risk summary'),
            tbl(
              ['Category', 'Count'],
              [
                ['Normal (stored)', '${counts['NORMAL']}'],
                ['Warning (stored)', '${counts['WARNING']}'],
                ['High risk (stored)', '${counts['HIGH_RISK']}'],
                ['Unclassified / other', '${counts['OTHER']}'],
                ['Warning event records', '${warning.length}'],
                ['High-risk event records', '${high.length}'],
              ],
            ),
            h('4. Ten-minute tilt prediction / validation'),
            pw.Text(
              model == null
                  ? 'MLR model: NOT TRAINED OR NOT ACTIVE. No forecast accuracy is claimed.'
                  : 'Active MLR: ${model['version']}  |  Training runs: ${model['training_samples']}  |  Held-out runs: ${model['validation_samples']}',
              style: const pw.TextStyle(fontSize: 9),
            ),
            tbl(
              ['Metric', 'MLR', 'No-change baseline'],
              [
                ['MAE (deg)', v(model?['mae']), v(model?['baseline_mae'])],
                ['RMSE (deg)', v(model?['rmse']), v(model?['baseline_rmse'])],
                [
                  'Recent matched predictions',
                  '${pred.where((p) => p['actual_tilt_deg'] != null).length}',
                  'Baseline copies measured t=0 tilt',
                ],
              ],
            ),
            pw.Text(
              'Future tilt t+10 is measured only when a subsequent recorded sample exists; it is not inferred from Groq.',
              style: pw.TextStyle(fontSize: 8, color: grey),
            ),
            h('5. Physical actuator telemetry'),
            tbl(
              ['Latest actuator state', 'Reported value'],
              [
                [
                  'Last telemetry',
                  safe(acts.isEmpty ? null : acts.first['recorded_at']),
                ],
                [
                  'Traffic light',
                  safe(acts.isEmpty ? null : acts.first['traffic_light']),
                ],
                [
                  'Servo barrier',
                  safe(acts.isEmpty ? null : acts.first['barrier']),
                ],
                [
                  'Buzzer / voice',
                  acts.isEmpty
                      ? 'Not reported'
                      : '${safe(acts.first['buzzer_on'])} / ${safe(acts.first['voice_on'])}',
                ],
              ],
            ),
            h('6. Seven validation scenarios'),
            tbl(
              ['Test', 'Last result', 'Recorded at'],
              [
                for (int i = 1; i <= 7; i++)
                  [
                    '$i',
                    tests.where((x) => x['case_number'] == i).isEmpty
                        ? 'Not tested'
                        : tests.firstWhere(
                                  (x) => x['case_number'] == i,
                                )['passed'] ==
                                true
                            ? 'PASS'
                            : 'FAIL / not verified',
                    tests.where((x) => x['case_number'] == i).isEmpty
                        ? '—'
                        : safe(
                            tests.firstWhere(
                              (x) => x['case_number'] == i,
                            )['tested_at'],
                          ),
                  ],
              ],
            ),
            h('7. Camera evidence inventory'),
            pw.Text(
              'High-risk camera photo records: ${photos.length}. Other saved incident media: ${media.length}. '
              'Media access, contents and timestamped provenance must be verified in the Evidence Viewer; a live camera link alone does not create a recorded video.',
              style: const pw.TextStyle(fontSize: 9),
            ),
            if (media.isNotEmpty)
              tbl(
                ['Date', 'Type', 'Description'],
                [
                  for (final item in media.take(12))
                    [
                      safe(item['captured_at']),
                      safe(item['media_type']),
                      safe(item['caption']),
                    ],
                ],
              ),
            h('8. Most recent sensor observations'),
            tbl(
              ['Time', 'Soil', 'Rain', 'Vib', 'Tilt', 'Stored risk'],
              [
                for (final r in rowsCut)
                  [
                    safe(r['created_at']).replaceAll('T', ' ').split('.').first,
                    v(r['soil_pct'], digits: 0),
                    v(r['rain_pct'], digits: 0),
                    v(r['vib_last_60s'], digits: 0),
                    v(r['tilt_deg']),
                    safe(r['risk_level']),
                  ],
              ],
            ),
            h('9. Interpretation, limitations and verification'),
            pw.Text(
              'Data are retrieved from a one-device classroom prototype, not a calibrated field station. '
              'Camera footage is not a sole landslide classifier. For samples older than 45 seconds, current monitoring state is OFFLINE; for missing essential values it is FAULT. '
              'A relative rain sensor percentage is not rainfall in mm/hour. Acceleration is not displacement in millimetres. '
              'Report extraction is capped at 500 most recent samples and 80 recent events per class within the requested period. '
              'Consequently, counts are counts of returned records, not assured complete historical totals. '
              'Review firmware calibration, RLS access, timestamp consistency and the physical miniature before making claims.',
              style: const pw.TextStyle(fontSize: 9),
            ),
            h('10. Alert acknowledgement, assignment and escalation'),
            pw.Text(
              'The following status rows are auditable operator workflow records. '
              'A warning shown on screen is not evidence that a phone notification was delivered.',
              style: const pw.TextStyle(fontSize: 9),
            ),
            if (cases.isEmpty)
              pw.Text(
                'No accessible operator workflow cases have been recorded.',
                style: const pw.TextStyle(fontSize: 9),
              ),
            if (cases.isNotEmpty)
              tbl(
                ['Source', 'State', 'Acknowledged', 'Escalated', 'Closed'],
                [
                  for (final c in cases.take(16))
                    [
                      '${safe(c['source_kind'])} #${safe(c['source_id'])}',
                      safe(c['state']),
                      safe(c['acknowledged_at']),
                      safe(c['escalated_at']),
                      safe(c['closed_at']),
                    ],
                ],
              ),
            if (audit.isNotEmpty)
              tbl(
                ['Time', 'Action', 'Operator / note'],
                [
                  for (final a in audit.take(12))
                    [
                      safe(a['occurred_at']),
                      safe(a['action']),
                      '${safe(a['actor_id'])}  ${safe(a['detail'])}',
                    ],
                ],
              ),
            h('11. Notification delivery and data quality evidence'),
            pw.Text(
              'Queues do not prove delivery. SENT is recorded only after the provider accepted the request; '
              'end-to-end receipt and reading still require external confirmation.',
              style: const pw.TextStyle(fontSize: 9),
            ),
            if (deliveries.isNotEmpty)
              tbl(
                ['Queue ID', 'Channel', 'Status', 'Attempts', 'Sent at'],
                [
                  for (final n in deliveries.take(15))
                    [
                      safe(n['id']),
                      safe(n['destination']),
                      safe(n['status']),
                      safe(n['attempt_count']),
                      safe(n['sent_at']),
                    ],
                ],
              ),
            pw.Text(
              'Calibration reference entries: ${calibrations.length}. '
              'Sensor calibration changes take effect only once integrated into ESP32 firmware.',
              style: const pw.TextStyle(fontSize: 9),
            ),
            if (calibrations.isNotEmpty)
              tbl(
                ['Reference', 'Value', 'Recorded'],
                [
                  for (final c in calibrations.take(12))
                    [
                      '${safe(c['sensor'])} ${safe(c['reference_condition'])}',
                      safe(c['measured_raw']),
                      safe(c['measured_at']),
                    ],
                ],
              ),
            h('12. Review and sign-off'),
            pw.SizedBox(height: 8),
            tbl(
              ['Prepared by', 'Reviewed by', 'Date / decision'],
              [
                ['________________', '________________', '________________'],
              ],
            ),
          ],
        ),
      );
      final evidence = TwinClosureEvidence.forWindow(
          TwinClosureEvidence.loginId(
              Supabase.instance.client.auth.currentSession?.accessToken),
          now.subtract(Duration(
              days: window == '24h'
                  ? 1
                  : window == '30d'
                      ? 30
                      : 7)),
          now);
      if (evidence != null) {
        pw.Image? imageFor(String field) {
          final src = evidence[field];
          if (src is! String || !src.startsWith('data:image/jpeg;base64,')) {
            return null;
          }
          return pw.Image(pw.MemoryImage(base64Decode(src.split(',').last)),
              height: 190, fit: pw.BoxFit.contain);
        }

        final scene = imageFor('canvas'), photo = imageFor('image');
        pdf.addPage(pw.Page(
            build: (_) => pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('Live twin road closure'),
                      pw.Text(evidence['title'].toString()),
                      pw.Text(evidence['fields'].toString()),
                      pw.Text('Recent soil moisture (%)'),
                      pw.SizedBox(
                          height: 50,
                          width: 440,
                          child: pw.CustomPaint(painter: (canvas, size) {
                            final series = evidence['series'] as List? ?? [];
                            canvas.setStrokeColor(purple);
                            for (var i = 1; i < series.length; i++) {
                              final a = series[i - 1], b = series[i];
                              if (a is num && b is num) {
                                canvas.drawLine(
                                    (i - 1) * size.x / (series.length - 1),
                                    a.clamp(0, 100) * size.y / 100,
                                    i * size.x / (series.length - 1),
                                    b.clamp(0, 100) * size.y / 100);
                              }
                            }
                            canvas.strokePath();
                          })),
                      pw.Text('Scene at trigger'),
                      if (scene != null) scene,
                      pw.Text('Camera evidence'),
                      if (photo != null)
                        photo
                      else
                        pw.Text('Matching camera frame unavailable'),
                    ])));
      }
      await Printing.layoutPdf(
        onLayout: (format) async => pdf.save(),
        name: 'SmartSlope_Report_$docId.pdf',
      );
      if (mounted) {
        setState(
          () => status =
              'Report generated for print/PDF export. Review displayed data provenance.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => status = 'Could not generate PDF: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
        future: data,
        builder: (context, s) {
          final d = s.data ?? {};
          int count(String key) => (d[key] as List?)?.length ?? 0;
          final reading = d['readings'] as List<Map<String, dynamic>>? ?? [];
          final latest = reading.isEmpty ? <String, dynamic>{} : reading.first;
          return ListView(
            padding: const EdgeInsets.all(17),
            children: [
              WorkspaceRow(
                flex: const [3, 2],
                children: [
                  DashboardPanel(
                    title: 'Formal SmartSlope Report Builder',
                    subtitle:
                        'Multi-page A4 document with metadata, executive summary, sensor tables, MLR validation, events, media and test evidence',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: title,
                          decoration: const InputDecoration(
                            labelText: 'Document title',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final entry in const {
                              '24h': 'Past 24 hours',
                              '7d': 'Past 7 days',
                              '30d': 'Past 30 days',
                            }.entries)
                              ChoiceChip(
                                label: Text(entry.value),
                                selected: window == entry.key,
                                onSelected: (_) {
                                  setState(() {
                                    window = entry.key;
                                    data = load();
                                  });
                                },
                              ),
                            OutlinedButton.icon(
                              onPressed: () => setState(() { data = load(); }),
                              icon: const Icon(Icons.refresh),
                              label: const Text('Refresh data'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            Chip(label: Text('Readings: ${count('readings')}')),
                            Chip(
                              label:
                                  Text('Warning events: ${count('warning')}'),
                            ),
                            Chip(
                                label:
                                    Text('High-risk events: ${count('high')}')),
                            Chip(
                                label:
                                    Text('Test evidence: ${count('tests')}')),
                            Chip(
                              label: Text(
                                'Media references: ${count('photos') + count('media')}',
                              ),
                            ),
                            Chip(
                              label:
                                  Text('Operational cases: ${count('cases')}'),
                            ),
                            Chip(
                              label: Text(
                                'Notifications queued: ${count('deliveries')}',
                              ),
                            ),
                            Chip(
                              label: Text(
                                'Calibration references: ${count('calibrations')}',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Latest reading: ${displayTime(latest['created_at'])} · Device smartslope-01',
                          style: const TextStyle(color: Color(0xFF77798D)),
                        ),
                        const SizedBox(height: 10),
                        if ((d['unavailable'] as List?)?.isNotEmpty == true)
                          Text(
                              "Partial report · Unavailable sources: ${(d['unavailable'] as List).join(', ')}. Counts for these sources are unknown.",
                              style: const TextStyle(color: Colors.deepOrange)),
                        FilledButton.icon(
                          onPressed: busy ||
                                  s.hasError ||
                                  !s.hasData ||
                                  s.connectionState != ConnectionState.done
                              ? null
                              : () => generate(d),
                          icon: const Icon(Icons.picture_as_pdf_outlined),
                          label: Text(
                            busy
                                ? 'Preparing PDF...'
                                : 'Export professional A4 PDF / Print',
                          ),
                        ),
                        if (status != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: SelectableText(status!),
                          ),
                        if (s.hasError)
                          Text(
                            'Could not load report records: ${s.error}',
                            style: const TextStyle(color: Colors.deepOrange),
                          ),
                      ],
                    ),
                  ),
                  DashboardPanel(
                    title: 'Validation & Experiment Evidence',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final metric in [
                          ('Validation test records', count('tests')),
                          ('Recorded forecasts', count('predictions')),
                          (
                            'Available evidence items',
                            count('photos') + count('media'),
                          ),
                          ('Calibration records', count('calibrations')),
                        ])
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(metric.$1),
                            trailing: Text('${metric.$2}'),
                          ),
                        const Text(
                          'Use the experiment and validation tabs to inspect the source records.',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              WorkspaceRow(
                flex: const [3, 2],
                children: [
                  DashboardPanel(
                    title: 'Report preview',
                    subtitle: 'Selected range · ${reading.length} readings',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'SMARTSLOPE',
                          style: TextStyle(
                            color: Color(0xFF7651D8),
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: title,
                          builder: (context, value, _) => Text(
                            value.text,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const Divider(height: 24),
                        Text(
                          'Recorded class: ${latest['risk_level'] ?? 'Unavailable'}',
                        ),
                        Text(
                          'Latest observation: ${displayTime(latest['sampled_at'] ?? latest['created_at'])}',
                        ),
                        const SizedBox(height: 8),
                        for (final m in const [
                          ('Tilt angle', 'tilt_deg', '°'),
                          ('Soil moisture', 'soil_pct', '%'),
                          ('Rain plate', 'rain_pct', '%'),
                          ('Vibration', 'vib_last_60s', ' /60 s'),
                        ])
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(m.$1),
                            trailing: Text(displayValue(latest[m.$2], m.$3)),
                          ),
                      ],
                    ),
                  ),
                  DashboardPanel(
                    title: 'Report contents',
                    subtitle: 'Always labels missing or stale data explicitly',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final item in const [
                          'Cover, report reference, generated date and monitoring window',
                          'Executive summary and device monitoring status',
                          'Latest sensor measurement table and provenance',
                          'Risk distribution and warning/high-risk event counts',
                          'MLR 10-minute forecast evaluation: MAE, RMSE and no-change baseline',
                          'Actual actuator telemetry: signal, servo, buzzer and voice',
                          'Seven validation tests with observed outcomes and warning delay',
                          'Incident photos and recorded-video evidence inventory',
                          'Recent observations and explicit system limitations',
                          'Prepared / reviewed sign-off fields',
                        ])
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.check_circle_outline,
                                  color: Color(0xFF8068D8),
                                  size: 16,
                                ),
                                const SizedBox(width: 8),
                                Expanded(child: Text(item)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      );
}
