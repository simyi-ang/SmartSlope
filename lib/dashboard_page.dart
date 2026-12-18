import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'ai_engine.dart';
import 'ai_assessment.dart';
import 'slope_twin_view.dart';

// Soft lavender / blush design inspired by the supplied dashboard reference.
const _aqua = Color(0xFF836CE0);
const _muted = Color(0xFF77798D);
const _warning = Color(0xFFD99835);
const _danger = Color(0xFFE05C76);

Color riskColor(String risk) => switch (risk.toUpperCase()) {
      'NORMAL' => const Color(0xFF2EA88A),
      'WARNING' => _warning,
      'HIGH_RISK' || 'DANGER' => _danger,
      _ => _muted,
    };

String displayValue(dynamic value, String unit, {int digits = 1}) {
  if (value == null) return 'Not available';
  final parsed = SmartSlopeAnalyzer.number(value);
  if (parsed == null) return '$value$unit';
  return '${parsed.toStringAsFixed(digits)}$unit';
}

String displayTime(dynamic raw) {
  final time = DateTime.tryParse('$raw')?.toLocal();
  if (time == null) return 'Unknown';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(time.day)}/${two(time.month)} '
      '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
}

class DashboardPanel extends StatelessWidget {
  const DashboardPanel({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Card(
        // When a grid gives this card a fixed height (equal-height rows), the
        // content scrolls inside the card instead of overflowing.
        child: LayoutBuilder(builder: (context, box) {
          final body = _body();
          if (!box.hasBoundedHeight) return body;
          return SingleChildScrollView(primary: false, child: body);
        }),
      );

  Widget _body() => Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(width: 4, height: 18, decoration: BoxDecoration(
                  color: const Color(0xFF7051C6), borderRadius: BorderRadius.circular(4))),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(title,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                ),
                if (trailing != null) trailing!,
              ]),
              if (subtitle != null) ...[
                const SizedBox(height: 5),
                Text(subtitle!, style: const TextStyle(color: _muted, fontSize: 12)),
              ],
              const Divider(height: 20, thickness: 0.7, color: Color(0xFFE9E3F2)),
              child,
            ],
          ),
        );
}

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key, required this.rows, this.aiAssessment, this.onView3D});

  final List<Map<String, dynamic>> rows; // newest first
  final Map<String, dynamic>? aiAssessment;
  final VoidCallback? onView3D;

  @override
  Widget build(BuildContext context) {
    final latest = rows.first;
    final assessment = SmartSlopeAnalyzer.evaluate(rows);
    final risk = '${latest['risk_level'] ?? 'UNKNOWN'}'.toUpperCase();
    final aiRisk = SmartSlopeAiStatus.level(aiAssessment);
    final populatedChannels = [
      'soil_pct', 'rain_pct', 'vib_last_60s',
      'tilt_deg', 'temperature', 'humidity',
    ].where((field) => latest[field] != null).length;
    final lastUpdate = DateTime.tryParse('${latest['created_at']}');
    final stale = lastUpdate == null ||
        DateTime.now().difference(lastUpdate).inSeconds > 45;

    final counts = <String, int>{'NORMAL': 0, 'WARNING': 0, 'HIGH_RISK': 0};
    for (final row in rows.take(60)) {
      final label = '${row['risk_level'] ?? 'UNKNOWN'}'.toUpperCase();
      if (label == 'DANGER' || label == 'HIGH_RISK') {
        counts['HIGH_RISK'] = counts['HIGH_RISK']! + 1;
      } else if (counts.containsKey(label)) {
        counts[label] = counts[label]! + 1;
      }
    }

    return LayoutBuilder(builder: (context, limits) {
      final contentWidth = math.min(1500.0, limits.maxWidth - 40);
      final columns = contentWidth >= 1120 ? 3 : contentWidth >= 690 ? 2 : 1;
      final panelWidth = (contentWidth - (columns - 1) * 14) / columns;
      final kpiColumns = contentWidth >= 1050 ? 4 : contentWidth >= 600 ? 2 : 1;
      final kpiWidth = (contentWidth - (kpiColumns - 1) * 12) / kpiColumns;

      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1500),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 18,
                    runSpacing: 12,
                    children: [
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Live Monitoring Dashboard',
                              style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800)),
                          SizedBox(height: 3),
                          Text('Real-time slope conditions and intelligent insights',
                              style: TextStyle(color: _muted)),
                        ],
                      ),
                      Chip(
                        avatar: Icon(stale ? Icons.error_outline : Icons.wifi_tethering,
                            size: 16, color: stale ? _danger : _aqua),
                        label: Text(stale ? 'STALE DATA' : 'LATEST DATA RECEIVED'),
                        backgroundColor: stale
                            ? _danger.withValues(alpha: 0.10)
                            : _aqua.withValues(alpha: 0.10),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Device: ${latest['device_id']}  •  Sample: ${displayTime(latest['created_at'])}  •  Record #${latest['id']}',
                    style: const TextStyle(color: _muted, fontSize: 12),
                  ),
                  const SizedBox(height: 20),
                  Wrap(spacing: 12, runSpacing: 12, children: [
                    SizedBox(width: kpiWidth, child: _KpiCard(
                      title: 'Soil Moisture',
                      value: displayValue(latest['soil_pct'], '%', digits: 0),
                      note: 'Latest sensor reading', icon: Icons.water_drop_outlined,
                    )),
                    SizedBox(width: kpiWidth, child: _KpiCard(
                      title: 'Rain Sensor',
                      value: displayValue(latest['rain_pct'], '%', digits: 0),
                      note: 'Calibrated scale to confirm', icon: Icons.cloud_outlined,
                    )),
                    SizedBox(width: kpiWidth, child: _KpiCard(
                      title: 'Vibration (60s)',
                      value: displayValue(latest['vib_last_60s'], '', digits: 0),
                      note: 'Events in last 60 seconds', icon: Icons.vibration,
                    )),
                    SizedBox(width: kpiWidth, child: _KpiCard(
                      title: 'Reporting Channels',
                      value: '$populatedChannels / 6',
                      note: 'Non-null measurements', icon: Icons.sensors_outlined,
                    )),
                  ]),
                  const SizedBox(height: 18),
                  DashboardPanel(
                    title: 'SmartSlope · 3D Digital Twin',
                    subtitle: 'Interactive miniature hillside · sensor markers follow stored values',
                    trailing: TextButton.icon(
                      onPressed: onView3D,
                      icon: const Icon(Icons.open_in_full, size: 17),
                      label: const Text('Full 3D Twin'),
                    ),
                    child: SlopeTwinView(latest: latest, aiAssessment: aiAssessment, height: 355),
                  ),
                  const SizedBox(height: 18),
                  DashboardPanel(
                    title: 'AI Multi-Sensor Assessment (Experimental)',
                    subtitle: 'Groq analyses recent sensor records; this is separate from the ESP32 risk flag.',
                    trailing: Icon(Icons.psychology_outlined, color: riskColor(aiRisk)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        Text(aiRisk.replaceAll('_', ' '),
                          style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900,
                            color: riskColor(aiRisk))),
                        Chip(label: Text('Quality: ${aiAssessment?['data_quality'] ?? 'Not assessed'}')),
                        Chip(label: Text('Last AI run: ${SmartSlopeAiStatus.lastEvaluated(aiAssessment)}')),
                      ]),
                      const SizedBox(height: 8),
                      if (SmartSlopeAiStatus.hasNewerReadings(aiAssessment, latest))
                        const Text('Newer ESP32 readings are waiting for the next AI assessment.',
                            style: TextStyle(color: _warning)),
                      if (aiAssessment != null)
                        Text('${aiAssessment!['explanation'] ?? ''}',
                            maxLines: 3, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: _muted)),
                      if (aiAssessment == null)
                        const Text('No AI result yet. Open AI Insights to analyze now or configure a scheduled job.',
                            style: TextStyle(color: _muted)),
                    ]),
                  ),
                  const SizedBox(height: 16),
                  DashboardPanel(
                    title: 'ESP32 / BACKEND STORED RISK',
                    trailing: Icon(Icons.shield_outlined, color: riskColor(risk)),
                    child: Wrap(
                      spacing: 18,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(risk.replaceAll('_', ' '),
                            style: TextStyle(
                                fontSize: 34,
                                fontWeight: FontWeight.w900,
                                color: riskColor(risk))),
                        Text('Stored ESP32/backend classification  •  Sensor status: ${latest['sensor_status'] ?? 'Unknown'}',
                            style: const TextStyle(color: _muted)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 14,
                    runSpacing: 14,
                    children: [
                      SizedBox(
                        width: panelWidth,
                        child: DashboardPanel(
                          title: 'Soil Moisture',
                          subtitle: 'Percentage reported by sensor',
                          child: SensorGauge(
                              value: SmartSlopeAnalyzer.number(latest['soil_pct']),
                              label: 'SOIL', color: _aqua),
                        ),
                      ),
                      SizedBox(
                        width: panelWidth,
                        child: DashboardPanel(
                          title: 'Rain Sensor',
                          subtitle: 'Raw rain percentage + wet/dry flag',
                          child: Column(children: [
                            SensorGauge(
                              value: SmartSlopeAnalyzer.number(latest['rain_pct']),
                              label: 'RAIN', color: _warning),
                            Text(
                              latest['rain_wet'] == null
                                  ? 'Rain flag: Unknown'
                                  : latest['rain_wet'] == true
                                      ? 'Rain flag: WET' : 'Rain flag: NOT WET',
                              style: const TextStyle(color: _muted),
                            ),
                          ]),
                        ),
                      ),
                      SizedBox(
                        width: panelWidth,
                        child: DashboardPanel(
                          title: 'Sensor Overview',
                          subtitle: 'Latest reported values',
                          child: Column(children: [
                            _metric(Icons.vibration, 'Vibration (60s)',
                                displayValue(latest['vib_last_60s'], '', digits: 0)),
                            _metric(Icons.rotate_90_degrees_cw_outlined, 'Tilt',
                                displayValue(latest['tilt_deg'], '°')),
                            _metric(Icons.show_chart, 'Acceleration X',
                                displayValue(latest['accel_x_g'], ' g')),
                            _metric(Icons.show_chart, 'Acceleration Y',
                                displayValue(latest['accel_y_g'], ' g')),
                            _metric(Icons.show_chart, 'Acceleration Z',
                                displayValue(latest['accel_z_g'], ' g')),
                            _metric(Icons.thermostat, 'Temperature',
                                displayValue(latest['temperature'], '°C')),
                            _metric(Icons.water_drop_outlined, 'Humidity',
                                displayValue(latest['humidity'], '%')),
                          ]),
                        ),
                      ),
                      SizedBox(
                        width: panelWidth,
                        child: DashboardPanel(
                          title: 'Vibration Trend',
                          subtitle: 'Latest 35 samples, vibration events / 60s',
                          child: SizedBox(
                            height: 220,
                            child: SensorTrendChart(
                              rows: rows, keyName: 'vib_last_60s', color: _danger),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: panelWidth,
                        child: DashboardPanel(
                          title: 'Risk Distribution',
                          subtitle: 'Stored classifications in latest 60 samples',
                          child: RiskDonut(counts: counts),
                        ),
                      ),
                      SizedBox(
                        width: panelWidth,
                        child: DashboardPanel(
                          title: 'Environment Comparison',
                          subtitle: 'Percentage-based measurements only',
                          child: SizedBox(
                            height: 230,
                            child: PercentBarChart(latest: latest),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  DashboardPanel(
                    title: 'Explainable AI / Decision-Tree Baseline',
                    subtitle: 'Demonstration rules only — not a trained or validated landslide model',
                    trailing: const Icon(Icons.psychology_outlined, color: _aqua),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(spacing: 16, runSpacing: 8, children: [
                          Chip(
                            label: Text('Tree result: ${assessment.level}'),
                            backgroundColor: riskColor(assessment.level)
                                .withValues(alpha: 0.14),
                          ),
                          Chip(label: Text('Stored result: $risk')),
                        ]),
                        const SizedBox(height: 8),
                        Text(assessment.rule),
                        const SizedBox(height: 6),
                        Text(assessment.anomalyMessage,
                            style: const TextStyle(color: _warning)),
                        if (assessment.missingFields.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text('Missing sensor data: ${assessment.missingFields.join(', ')}',
                              style: const TextStyle(color: _warning)),
                        ],
                        const SizedBox(height: 10),
                        const Text(
                          'Open AI Insights for the full explanation and optional Groq AI analysis.',
                          style: TextStyle(color: _muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  DashboardPanel(
                    title: 'Actuators / Indicators',
                    subtitle: 'Proposed prototype outputs; actual actuator state is not stored in the current schema.',
                    child: Wrap(spacing: 8, runSpacing: 8, children: const [
                      _OutputChip(icon: Icons.directions_car_outlined, name: 'Servo road barrier'),
                      _OutputChip(icon: Icons.volume_up_outlined, name: 'Active buzzer'),
                      _OutputChip(icon: Icons.traffic, name: 'Traffic light'),
                      _OutputChip(icon: Icons.record_voice_over_outlined, name: 'Voice playback'),
                    ]),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Educational monitoring prototype. This dashboard shows stored sensor readings; '
                    'it is not a certified landslide early-warning system.',
                    style: TextStyle(color: _muted, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    });
  }

  Widget _metric(IconData icon, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          Icon(icon, color: _aqua, size: 21),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: const TextStyle(color: _muted))),
          Flexible(
            child: Text(value,
                textAlign: TextAlign.end,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ]),
      );
}

class _OutputChip extends StatelessWidget {
  const _OutputChip({required this.icon, required this.name});
  final IconData icon;
  final String name;

  @override
  Widget build(BuildContext context) => Chip(
        avatar: Icon(icon, size: 18, color: _muted),
        label: Text('$name · NOT REPORTED'),
        backgroundColor: const Color(0xFFF0EAFB),
        labelStyle: const TextStyle(color: _muted, fontSize: 12),
      );
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.title, required this.value,
    required this.note, required this.icon,
  });

  final String title;
  final String value;
  final String note;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(title, style: const TextStyle(
                fontSize: 12, color: _muted, fontWeight: FontWeight.w600,
              ))),
              Icon(icon, size: 20, color: _aqua),
            ]),
            const SizedBox(height: 10),
            Text(value, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w900)),
            const SizedBox(height: 5),
            Text(note, style: const TextStyle(fontSize: 11, color: _muted)),
          ]),
        ),
      );
}

class SensorGauge extends StatelessWidget {
  const SensorGauge({super.key, required this.value, required this.label, required this.color});
  final double? value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 160,
        width: double.infinity,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: const Size(165, 145),
              painter: _GaugePainter(value: value, color: color),
            ),
            Column(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(height: 24),
              Text(value == null ? '--' : '${value!.toStringAsFixed(0)}%',
                  style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900)),
              Text(label, style: const TextStyle(color: _muted, fontSize: 12)),
            ]),
          ],
        ),
      );
}

class _GaugePainter extends CustomPainter {
  const _GaugePainter({required this.value, required this.color});
  final double? value;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(
        center: Offset(size.width / 2, size.height / 2 + 15), radius: 63);
    final base = Paint()
      ..color = const Color(0xFFE5DFF1)
      ..strokeWidth = 15
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    const start = 3 * math.pi / 4;
    const sweep = 3 * math.pi / 2;
    canvas.drawArc(rect, start, sweep, false, base);
    if (value != null) {
      final fill = Paint()
        ..color = color
        ..strokeWidth = 15
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      canvas.drawArc(rect, start, sweep * (value!.clamp(0, 100) / 100), false, fill);
    }
  }

  @override
  bool shouldRepaint(covariant _GaugePainter old) =>
      old.value != value || old.color != color;
}

class SensorTrendChart extends StatelessWidget {
  const SensorTrendChart({super.key, required this.rows, required this.keyName, required this.color});
  final List<Map<String, dynamic>> rows;
  final String keyName;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final values = rows.take(35).toList().reversed
        .map((row) => SmartSlopeAnalyzer.number(row[keyName]))
        .toList();
    final spots = <FlSpot>[
      for (var i = 0; i < values.length; i++)
        if (values[i] != null) FlSpot(i.toDouble(), values[i]!),
    ];
    if (spots.isEmpty) {
      return const Center(child: Text('No data', style: TextStyle(color: _muted)));
    }
    final minY = spots.map((v) => v.y).reduce(math.min);
    final maxY = spots.map((v) => v.y).reduce(math.max);
    final pad = math.max(3.0, (maxY - minY) * .2);
    return LineChart(LineChartData(
      minX: 0,
      maxX: math.max(1, values.length - 1).toDouble(),
      minY: minY - pad,
      maxY: maxY + pad,
      gridData: const FlGridData(show: true, drawVerticalLine: false),
      borderData: FlBorderData(show: false),
      titlesData: const FlTitlesData(
        topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
        bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
      ),
      lineBarsData: [LineChartBarData(
        spots: spots,
        color: color,
        barWidth: 3,
        dotData: const FlDotData(show: false),
        belowBarData: BarAreaData(show: true, color: color.withValues(alpha: .10)),
      )],
    ));
  }
}

class RiskDonut extends StatelessWidget {
  const RiskDonut({super.key, required this.counts});
  final Map<String, int> counts;

  @override
  Widget build(BuildContext context) {
    final total = counts.values.fold<int>(0, (a, b) => a + b);
    if (total == 0) return const Text('No risk classifications available.');
    return SizedBox(
      height: 220,
      child: Row(children: [
        Expanded(
          child: PieChart(PieChartData(
            centerSpaceRadius: 42,
            sectionsSpace: 2,
            sections: [
              for (final entry in counts.entries)
                if (entry.value > 0)
                  PieChartSectionData(
                    value: entry.value.toDouble(),
                    color: riskColor(entry.key),
                    radius: 24,
                    showTitle: false,
                  ),
            ],
          )),
        ),
        const SizedBox(width: 8),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final entry in counts.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  CircleAvatar(radius: 5, backgroundColor: riskColor(entry.key)),
                  const SizedBox(width: 6),
                  Text('${entry.key.replaceAll('_', ' ')}: ${entry.value}',
                      style: const TextStyle(fontSize: 11)),
                ]),
              ),
          ],
        ),
      ]),
    );
  }
}

class PercentBarChart extends StatelessWidget {
  const PercentBarChart({super.key, required this.latest});
  final Map<String, dynamic> latest;

  @override
  Widget build(BuildContext context) {
    final labels = <String>['Soil', 'Rain', 'Humidity'];
    final values = <double?>[
      SmartSlopeAnalyzer.number(latest['soil_pct']),
      SmartSlopeAnalyzer.number(latest['rain_pct']),
      SmartSlopeAnalyzer.number(latest['humidity']),
    ];
    final colors = <Color>[_aqua, const Color(0xFFE89AAA),
      const Color(0xFF8FAADE)];
    return Column(children: [
      Expanded(
        child: BarChart(BarChartData(
          minY: 0,
          maxY: 100,
          borderData: FlBorderData(show: false),
          gridData: const FlGridData(show: true, drawVerticalLine: false),
          titlesData: const FlTitlesData(
            topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
            bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          ),
          barGroups: [
            for (var i = 0; i < 3; i++)
              BarChartGroupData(x: i, barRods: [
                BarChartRodData(
                  toY: (values[i] ?? 0).clamp(0, 100).toDouble(),
                  color: colors[i], width: 25,
                  borderRadius: BorderRadius.circular(5),
                ),
              ]),
          ],
        )),
      ),
      const SizedBox(height: 8),
      Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        for (var i = 0; i < 3; i++)
          Text('${labels[i]}: ${values[i] == null ? '--' : '${values[i]!.toStringAsFixed(0)}%'}',
              style: TextStyle(color: colors[i], fontSize: 11)),
      ]),
    ]);
  }
}
