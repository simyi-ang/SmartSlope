import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'dashboard_page.dart';
import 'smartslope_operations.dart';
import 'weather_pre_warning.dart';
import 'sensor_calibration_page.dart';
import 'aligned_card_grid.dart';
import 'quality_panel.dart';
import 'telemetry_quality.dart';

const _violet = Color(0xFF7651D8);
const _soft = Color(0xFF77798D);

class MonitoringPage extends StatefulWidget {
  const MonitoringPage({super.key, required this.rows});
  final List<Map<String, dynamic>> rows;
  @override
  State<MonitoringPage> createState() => _MonitoringPageState();
}

class _MonitoringPageState extends State<MonitoringPage> {
  Duration? window;
  late Future<Map<String, dynamic>?> actuatorFuture;
  @override
  void initState() {
    super.initState();
    actuatorFuture = SmartSlopeOperations.latestActuator();
  }

  static double? numValue(dynamic raw) =>
      raw is num ? raw.toDouble() : double.tryParse('$raw');
  @override
  Widget build(BuildContext context) {
    final visible = reviewWindow(widget.rows, window);
    final current = widget.rows.first;
    final condition = smartslopeCondition(current);
    final offline = smartslopeOffline(current);
    final faults = [
      for (final key in [
        'soil_pct',
        'rain_pct',
        'vib_last_60s',
        'tilt_deg',
        'temperature',
        'humidity',
      ])
        if (validMeasurement(key, current[key]) == null) key,
    ];
    final metrics =
        <({String label, String key, String unit, IconData icon, Color color})>[
          (
            label: 'Soil moisture',
            key: 'soil_pct',
            unit: '%',
            icon: Icons.water_drop,
            color: _violet,
          ),
          (
            label: 'Rain plate',
            key: 'rain_pct',
            unit: '%',
            icon: Icons.cloud_outlined,
            color: Colors.blue,
          ),
          (
            label: 'Vibration',
            key: 'vib_last_60s',
            unit: '/60s',
            icon: Icons.graphic_eq,
            color: Colors.redAccent,
          ),
          (
            label: 'Tilt angle',
            key: 'tilt_deg',
            unit: '°',
            icon: Icons.screen_rotation,
            color: _violet,
          ),
          (
            label: 'Temperature',
            key: 'temperature',
            unit: '°C',
            icon: Icons.thermostat,
            color: Colors.deepOrange,
          ),
          (
            label: 'Humidity',
            key: 'humidity',
            unit: '%',
            icon: Icons.water_outlined,
            color: Colors.blue,
          ),
          (
            label: 'Accel X',
            key: 'accel_x_g',
            unit: ' g',
            icon: Icons.trending_up,
            color: _violet,
          ),
          (
            label: 'Accel Y',
            key: 'accel_y_g',
            unit: ' g',
            icon: Icons.trending_up,
            color: Colors.blue,
          ),
          (
            label: 'Accel Z',
            key: 'accel_z_g',
            unit: ' g',
            icon: Icons.trending_up,
            color: Colors.green,
          ),
        ];
    return LayoutBuilder(
      builder: (context, box) {
        final available = math.max(0.0, math.min(box.maxWidth - 32, 1680.0));
        final chartW = available >= 1050 ? (available - 12) / 2 : available;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1680),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Sensor Monitoring',
                                style: TextStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              Text(
                                'smartslope-01 · ${displayTime(current['sampled_at'] ?? current['created_at'])} · '
                                '${offline ? 'Historical readings (device offline)' : 'Recent sensor telemetry'}',
                                style: const TextStyle(
                                  color: _soft,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => SensorCalibrationPage(
                                latest: current,
                                history: widget.rows,
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.tune),
                          label: const Text('Calibration & tests'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Chip(
                          avatar: Icon(
                            offline ? Icons.wifi_off : Icons.sensors,
                            size: 15,
                          ),
                          label: Text('Device: $condition'),
                        ),
                        Chip(
                          label: Text(
                            'Stored class: ${current['risk_level'] ?? 'UNKNOWN'}',
                          ),
                        ),
                        Chip(
                          label: Text(
                            '${widget.rows.length} historical samples loaded',
                          ),
                        ),
                        Chip(
                          label: Text(
                            'Missing: ${faults.isEmpty ? 'None' : faults.join(', ')}',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (offline)
                      const Card(
                        color: Color(0xFFFFF2F2),
                        child: Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                            'OFFLINE: no new reading in over 45 seconds. '
                            'Displayed values are old. Risk is NOT assumed Normal.',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    const SizedBox(height: 10),
                    AlignedCardGrid(
                      columns: const [9, 3, 1],
                      minWidth: 144,
                      gap: 8,
                      children: [
                        for (final m in metrics)
                          Card(
                              child: Padding(
                                padding: const EdgeInsets.all(13),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(m.icon, size: 18, color: m.color),
                                        const SizedBox(width: 7),
                                        Expanded(
                                          child: Text(
                                            m.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 9),
                                    Text(
                                      validMeasurement(m.key, current[m.key]) == null
                                          ? '—' : displayValue(
                                        validMeasurement(m.key, current[m.key]),
                                        m.unit,
                                        digits: m.key.startsWith('accel')
                                            ? 3
                                            : m.key == 'vib_last_60s'
                                            ? 0
                                            : 1,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      validMeasurement(m.key, current[m.key]) == null
                                          ? 'No reading'
                                          : (offline
                                                ? 'Historical value'
                                                : 'Last reported'),
                                      style: const TextStyle(
                                        color: _soft,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text('Review window', style: TextStyle(fontWeight: FontWeight.w800)),
                        for (final option in const [Duration(minutes: 10), Duration(hours: 1), null])
                          ChoiceChip(label: Text(option == null ? 'All loaded' :
                              option.inHours == 1 ? 'Last hour' : 'Last 10 min'),
                            selected: window == option, onSelected: (_) => setState(() => window = option)),
                        Text('${visible.length} samples · ending at latest acquisition'),
                      ]),
                    QualityPanel(rows: visible),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final t in [
                          ('Soil moisture trend', 'soil_pct', '%', _violet),
                          ('Rain plate trend', 'rain_pct', '%', Colors.blue),
                          (
                            'Vibration events (60s)',
                            'vib_last_60s',
                            'count',
                            Colors.redAccent,
                          ),
                          (
                            'MPU6050 tilt angle',
                            'tilt_deg',
                            'degrees',
                            _violet,
                          ),
                          (
                            'Acceleration X',
                            'accel_x_g',
                            'g',
                            Colors.deepPurple,
                          ),
                          ('Acceleration Y', 'accel_y_g', 'g', Colors.blue),
                          ('Acceleration Z', 'accel_z_g', 'g', Colors.green),
                          (
                            'Temperature',
                            'temperature',
                            '°C',
                            Colors.deepOrange,
                          ),
                          ('Humidity', 'humidity', '%', Colors.teal),
                          (
                            'Sensor completeness',
                            'coverage',
                            '% of six fields',
                            Colors.indigo,
                          ),
                        ])
                          SizedBox(
                            width: chartW,
                            height: 255,
                            child: Card(
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      t.$1,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      'Measured sample history · ${t.$3}',
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: _soft,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Expanded(
                                      child: t.$2 == 'coverage'
                                          ? _TidyChart(
                                              rows: [
                                                for (final row in visible)
                                                  {
                                                    ...row,
                                                    'coverage':
                                                        [
                                                              'soil_pct',
                                                              'rain_pct',
                                                              'vib_last_60s',
                                                              'tilt_deg',
                                                              'temperature',
                                                              'humidity',
                                                            ]
                                                            .where(
                                                              (k) =>
                                                                  validMeasurement(
                                                                    k, row[k],
                                                                  )?.isFinite ==
                                                                  true,
                                                            )
                                                            .length *
                                                        100 /
                                                        6,
                                                  },
                                              ],
                                              keyName: 'coverage',
                                              color: t.$4,
                                            )
                                          : _TidyChart(
                                              rows: visible,
                                              keyName: t.$2,
                                              color: t.$4,
                                            ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    AlignedCardGrid(
                      children: [
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(15),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Data quality & device condition',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Sensor values present: ${6 - faults.length} / 6 critical fields',
                                ),
                                Text(
                                  'Sample age: ${measurementTime(current) == null ? 'Unknown' : '${DateTime.now().difference(measurementTime(current)!).inSeconds} sec'}',
                                ),
                                Text(
                                  'RSSI (if firmware reports): ${current['wifi_rssi_dbm'] ?? 'Not reported'}',
                                ),
                                Text(
                                  'Buffered readings (if firmware reports): ${current['buffered_count'] ?? 'Not reported'}',
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'A missing tilt value is a FAULT for full-risk assessment, '
                                  'not 0°. Stuck-value and noise checks require several measured samples.',
                                  style: TextStyle(fontSize: 11, color: _soft),
                                ),
                              ],
                            ),
                          ),
                        ),
                        FutureBuilder<Map<String, dynamic>?>(
                          future: actuatorFuture,
                          builder: (context, s) {
                            final a = s.data;
                            final ts = DateTime.tryParse(
                              '${a?['recorded_at'] ?? ''}',
                            );
                            final fresh =
                                ts != null && !ts.isAfter(DateTime.now()) &&
                                DateTime.now().difference(ts).inSeconds <= 45;
                            return Card(
                              child: Padding(
                                padding: const EdgeInsets.all(15),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Real actuator telemetry',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      fresh
                                          ? 'Device acknowledgement received'
                                          : 'Output state NOT REPORTED / stale',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      'Traffic light: ${fresh ? (a?['traffic_light'] ?? 'UNKNOWN') : 'UNKNOWN'}',
                                    ),
                                    Text(
                                      'Servo barrier: ${fresh ? (a?['barrier'] ?? 'UNKNOWN') : 'UNKNOWN'}',
                                    ),
                                    Text(
                                      'Buzzer: ${fresh ? (a?['buzzer_on'] ?? 'UNKNOWN') : 'UNKNOWN'}',
                                    ),
                                    Text(
                                      'Voice: ${fresh ? (a?['voice_on'] ?? 'UNKNOWN') : 'UNKNOWN'}',
                                    ),
                                    Text(
                                      'Reported at: ${displayTime(a?['recorded_at'])}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: _soft,
                                      ),
                                    ),
                                    TextButton.icon(
                                      onPressed: () => setState(
                                        () => actuatorFuture =
                                            SmartSlopeOperations.latestActuator(),
                                      ),
                                      icon: const Icon(Icons.refresh),
                                      label: const Text(
                                        'Refresh output telemetry',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    WeatherPreWarning(soilPct: numValue(current['soil_pct'])),
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text(
                        'Soil and rain percentages are sensor-relative scales requiring calibration. '
                        'Vibration is event count, not mm/s or RMS; MPU6050 g is acceleration, not displacement. '
                        'Graphs use real Supabase values only, and missing measurements are never drawn as zero.',
                        style: TextStyle(fontSize: 11, color: _soft),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Keeps chart titles outside the plot, reserves axis space, hides absent
/// measurements, and chooses a sensible dynamic Y-range (not a zero crossing
/// just because readings are around zero).
class _TidyChart extends StatelessWidget {
  const _TidyChart({
    required this.rows,
    required this.keyName,
    required this.color,
  });
  final List<Map<String, dynamic>> rows;
  final String keyName;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final chron = rows.reversed.toList();
    final spots = <FlSpot>[];
    for (int i = 0; i < chron.length; i++) {
      final value = chron[i][keyName];
      final n = validMeasurement(keyName, value);
      if (n != null && n.isFinite) {
        spots.add(FlSpot(i.toDouble(), n));
      } else if (spots.isNotEmpty && spots.last != FlSpot.nullSpot) {
        spots.add(FlSpot.nullSpot);
      }
    }
    if (spots.isNotEmpty && spots.last == FlSpot.nullSpot) spots.removeLast();
    if (spots.isEmpty) {
      return const Center(
        child: Text(
          'No measured data for this sensor',
          style: TextStyle(fontSize: 12, color: _soft),
        ),
      );
    }
    final low = spots.where((p) => p != FlSpot.nullSpot).map((s) => s.y).reduce(math.min);
    final high = spots.where((p) => p != FlSpot.nullSpot).map((s) => s.y).reduce(math.max);
    final isPercent =
        keyName == 'soil_pct' || keyName == 'rain_pct' || keyName == 'humidity';
    final isCount = keyName == 'vib_last_60s';
    final margin = math.max(0.2, (high - low) * 0.14);
    final yMin = isPercent
        ? math.max(0.0, low - margin)
        : isCount
        ? 0.0
        : low - margin;
    final yMax = isPercent ? math.min(100.0, high + margin) : high + margin;
    final chartMax = yMax <= yMin ? yMin + 1 : yMax;
    final step = math.max(1, (chron.length / 3).ceil());
    final yStep = math.max(.01, (chartMax - yMin) / 4);
    return Padding(
      padding: const EdgeInsets.only(right: 7, bottom: 3),
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: math.max(1, chron.length - 1).toDouble(),
          minY: yMin,
          maxY: chartMax,
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: yStep,
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 47,
                interval: yStep,
                getTitlesWidget: (value, meta) => Text(
                  value.abs() >= 100
                      ? value.toStringAsFixed(0)
                      : value.toStringAsFixed(value.abs() < 1 ? 2 : 1),
                  style: const TextStyle(fontSize: 9, color: _soft),
                  textAlign: TextAlign.right,
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 30,
                interval: step.toDouble(),
                getTitlesWidget: (value, meta) {
                  final index = value.round();
                  if (index < 0 || index >= chron.length || index % step != 0) {
                    return const SizedBox.shrink();
                  }
                  final ts = DateTime.tryParse(
                    '${chron[index]['sampled_at'] ?? chron[index]['created_at']}',
                  )?.toLocal();
                  if (ts == null) return const SizedBox.shrink();
                  final label =
                      '${ts.hour.toString().padLeft(2, '0')}:${ts.minute.toString().padLeft(2, '0')}';
                  return Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      label,
                      style: const TextStyle(fontSize: 9, color: _soft),
                      textAlign: TextAlign.center,
                    ),
                  );
                },
              ),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: false,
              color: color,
              barWidth: 2,
              dotData: FlDotData(show: spots.length < 40 || spots.contains(FlSpot.nullSpot)),
              belowBarData: BarAreaData(
                show: true,
                color: color.withValues(alpha: .09),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
