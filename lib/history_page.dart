import 'dart:async';
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'ai_engine.dart';
import 'dashboard_page.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, required this.deviceId});
  final String deviceId;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  static const metrics = <String, String>{
    'soil_pct': 'Soil Moisture (%)',
    'rain_pct': 'Rain Sensor (%)',
    'vib_last_60s': 'Vibration Count (60s)',
    'tilt_deg': 'Tilt Angle (°)',
    'accel_x_g': 'MPU6050 Acceleration X (g)',
    'accel_y_g': 'MPU6050 Acceleration Y (g)',
    'accel_z_g': 'MPU6050 Acceleration Z (g)',
    'temperature': 'Temperature (°C)',
    'humidity': 'Humidity (%)',
  };

  Timer? timer;
  late Future<List<Map<String, dynamic>>> readingsFuture;
  String chosen = 'vib_last_60s';

  @override
  void initState() {
    super.initState();
    readingsFuture = getReadings();
    timer = Timer.periodic(const Duration(seconds: 15), (_) => refresh());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> getReadings() async {
    final result = await Supabase.instance.client
        .from('slope_readings')
        .select('id,created_at,device_id,soil_pct,rain_pct,rain_wet,'
            'vib_last_60s,tilt_deg,accel_x_g,accel_y_g,accel_z_g,temperature,humidity,risk_level,sensor_status')
        .eq('device_id', widget.deviceId)
        .order('created_at', ascending: false)
        .limit(200);
    return List<Map<String, dynamic>>.from(result);
  }

  void refresh() {
    if (mounted) setState(() { readingsFuture = getReadings(); });
  }

  String formatted(dynamic raw, {int precision = 1}) {
    if (raw == null) return '--';
    final numeric = SmartSlopeAnalyzer.number(raw);
    if (numeric == null) return '$raw';
    return numeric.toStringAsFixed(precision);
  }

  Future<void> copyCsv(List<Map<String, dynamic>> rows) async {
    const columns = [
      'id', 'created_at', 'device_id', 'soil_pct', 'rain_pct', 'rain_wet',
      'vib_last_60s', 'tilt_deg', 'accel_x_g', 'accel_y_g', 'accel_z_g', 'temperature', 'humidity',
      'risk_level', 'sensor_status',
    ];
    String csvCell(dynamic value) {
      final text = '${value ?? ''}'.replaceAll('"', '""');
      // Excel/Sheets formula-injection defense for device-controlled strings.
      final safe = RegExp(r'^[=+@\-\t\r]').hasMatch(text) ? "'$text" : text;
      return '"$safe"';
    }

    final csv = [
      columns.join(','),
      for (final row in rows) columns.map((col) => csvCell(row[col])).join(','),
    ].join('\r\n');
    await Clipboard.setData(ClipboardData(text: csv));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('CSV records copied to clipboard.')),
      );
    }
  }

  Widget _chart(List<Map<String, dynamic>> rows) {
    final chronological = rows.reversed.toList();
    final spots = <FlSpot>[];
    final values = <double>[];
    var missing = 0;
    for (var i = 0; i < chronological.length; i++) {
      final value = SmartSlopeAnalyzer.number(chronological[i][chosen]);
      if (value == null) {
        missing++;
      } else {
        values.add(value);
        spots.add(FlSpot(i.toDouble(), value));
      }
    }
    if (spots.isEmpty) {
      return const SizedBox(
        height: 240,
        child: Center(child: Text('This sensor has no reported values.')),
      );
    }
    final minValue = values.reduce(math.min);
    final maxValue = values.reduce(math.max);
    final average = values.reduce((a, b) => a + b) / values.length;
    final padding = math.max(1.0, (maxValue - minValue) * .15);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 9, runSpacing: 8, children: [
        Chip(label: Text('Min ${minValue.toStringAsFixed(1)}')),
        Chip(label: Text('Avg ${average.toStringAsFixed(1)}')),
        Chip(label: Text('Max ${maxValue.toStringAsFixed(1)}')),
        if (missing > 0) Chip(label: Text('$missing missing')),
      ]),
      const SizedBox(height: 18),
      SizedBox(
        height: 270,
        child: LineChart(LineChartData(
          minX: 0,
          maxX: math.max(1, chronological.length - 1).toDouble(),
          minY: minValue - padding,
          maxY: maxValue + padding,
          borderData: FlBorderData(show: false),
          gridData: const FlGridData(show: true, drawVerticalLine: false),
          titlesData: const FlTitlesData(
            topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
            bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          ),
          lineBarsData: [LineChartBarData(
            spots: spots,
            color: const Color(0xFF836CE0),
            isCurved: false,
            barWidth: 3,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true, color: const Color(0xFF836CE0).withValues(alpha: .1)),
          )],
        )),
      ),
      const SizedBox(height: 8),
      const Text(
        'Oldest → newest (up to 200 records). Missing values are not plotted.',
        style: TextStyle(color: Color(0xFF77798D), fontSize: 12),
      ),
    ]);
  }

  Widget _table(List<Map<String, dynamic>> rows) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowColor: WidgetStateProperty.all(const Color(0xFFECE6F8)),
        columns: const [
          DataColumn(label: Text('Time')),
          DataColumn(label: Text('Soil %')),
          DataColumn(label: Text('Rain %')),
          DataColumn(label: Text('Wet')),
          DataColumn(label: Text('Vibration')),
          DataColumn(label: Text('Tilt °')),
          DataColumn(label: Text('Temp °C')),
          DataColumn(label: Text('Humidity %')),
          DataColumn(label: Text('Risk Level')),
        ],
        rows: [
          for (final row in rows.take(12))
            DataRow(cells: [
              DataCell(Text(displayTime(row['created_at']))),
              DataCell(Text(formatted(row['soil_pct'], precision: 0))),
              DataCell(Text(formatted(row['rain_pct'], precision: 0))),
              DataCell(Text(row['rain_wet'] == null
                  ? '--' : row['rain_wet'] == true ? 'Yes' : 'No')),
              DataCell(Text(formatted(row['vib_last_60s'], precision: 0))),
              DataCell(Text(formatted(row['tilt_deg']))),
              DataCell(Text(formatted(row['temperature']))),
              DataCell(Text(formatted(row['humidity']))),
              DataCell(Text('${row['risk_level'] ?? 'UNKNOWN'}',
                  style: TextStyle(
                    color: riskColor('${row['risk_level'] ?? 'UNKNOWN'}'),
                    fontWeight: FontWeight.w700,
                  ))),
            ]),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map<String, dynamic>>>(
        future: readingsFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text('Cannot load history: ${snapshot.error}'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snapshot.data!;
          if (rows.isEmpty) {
            return const Center(child: Text('No sensor history is visible.'));
          }
          final riskCounts = <String, int>{};
          for (final row in rows) {
            final risk = '${row['risk_level'] ?? 'UNKNOWN'}';
            riskCounts[risk] = (riskCounts[risk] ?? 0) + 1;
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1400),
              child: ListView(padding: const EdgeInsets.all(20), children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Historical Trends & Reports',
                            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                        Text('Live history refresh every 15 seconds',
                            style: TextStyle(color: Color(0xFF77798D))),
                      ],
                    ),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      OutlinedButton.icon(
                        onPressed: refresh,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Refresh'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: () => copyCsv(rows),
                        icon: const Icon(Icons.copy_all),
                        label: const Text('Copy CSV'),
                      ),
                    ]),
                  ],
                ),
                const SizedBox(height: 18),
                Wrap(spacing: 12, runSpacing: 12, children: [
                  Chip(label: Text('${rows.length} readings loaded')),
                  for (final entry in riskCounts.entries)
                    Chip(label: Text('${entry.key}: ${entry.value}')),
                ]),
                const SizedBox(height: 16),
                DashboardPanel(
                  title: 'Sensor Trend Analysis',
                  trailing: SizedBox(
                    width: 210,
                    child: DropdownButtonFormField<String>(
                      initialValue: chosen,
                      isDense: true,
                      decoration: const InputDecoration(
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        border: OutlineInputBorder(),
                      ),
                      items: [for (final item in metrics.entries)
                        DropdownMenuItem(value: item.key, child: Text(item.value,
                            overflow: TextOverflow.ellipsis))],
                      onChanged: (value) => setState(() => chosen = value ?? chosen),
                    ),
                  ),
                  child: _chart(rows),
                ),
                const SizedBox(height: 16),
                DashboardPanel(
                  title: 'Latest 12 Sensor Records',
                  subtitle: 'All values are read from public.slope_readings',
                  child: _table(rows),
                ),
                const SizedBox(height: 18),
                const Text(
                  'Report note: soil/rain percentages depend on calibration. '
                  'This database does not label simulated vs physical readings.',
                  style: TextStyle(color: Color(0xFF77798D), fontSize: 12),
                ),
              ]),
            ),
          );
        },
      );
}
