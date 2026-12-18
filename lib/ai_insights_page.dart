import 'quality_panel.dart';
import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'aligned_card_grid.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'model_benchmark_card.dart';
import 'ai_engine.dart';
import 'ai_assessment.dart';
import 'dashboard_page.dart';
import 'prediction_panel.dart';
import 'smartslope_operations.dart';
import 'weather_pre_warning.dart';

const _violet = Color(0xFF7759D9);
const _muted = Color(0xFF77798D);

class AiInsightsPage extends StatefulWidget {
  const AiInsightsPage({super.key, required this.rows, this.aiAssessment});
  final List<Map<String, dynamic>> rows;
  final Map<String, dynamic>? aiAssessment;
  @override
  State<AiInsightsPage> createState() => _AiInsightsPageState();
}

class _AiInsightsPageState extends State<AiInsightsPage> {
  late Future<Map<String, dynamic>> metrics;
  Map<String, dynamic>? latestFromFunction;
  bool busy = false;
  String? errorText;
  @override
  void initState() {
    super.initState();
    metrics = loadMetrics();
  }

  Future<Map<String, dynamic>> loadMetrics() async {
    final db = Supabase.instance.client;
    Future<List<Map<String, dynamic>>> get(
      String t,
      String order,
      int limit,
    ) async {
      try {
        return List<Map<String, dynamic>>.from(
          await db
              .from(t)
              .select()
              .eq('device_id', 'smartslope-01')
              .order(order, ascending: false)
              .limit(limit),
        );
      } catch (_) {
        return [];
      } // each missing optional table is nonfatal
    }

    final model = await get('mlr_models', 'trained_at', 10);
    final predicted = await get('tilt_predictions', 'issued_at', 80);
    final experiments = await get('experiment_runs', 'started_at', 80);
    final thresholds = await get('smartslope_thresholds', 'changed_at', 1);
    return {
      'models': model,
      'prediction': predicted,
      'runs': experiments,
      'thresholds': thresholds,
    };
  }

  Future<void> runGroq() async {
    if (busy) return;
    setState(() {
      busy = true;
      errorText = null;
    });
    try {
      final response = await Supabase.instance.client.functions.invoke(
        'smartslope-ai-analysis',
        body: {'device_id': 'smartslope-01'},
      );
      if (response.status != 200 || response.data is! Map) {
        throw StateError('HTTP ${response.status}');
      }
      final d = Map<String, dynamic>.from(response.data as Map);
      if (d['risk_level'] is! String) {
        throw const FormatException('Unexpected AI response');
      }
      if (mounted) setState(() => latestFromFunction = d);
    } catch (e) {
      if (mounted) {
        setState(() => errorText = 'Groq assessment not available: $e');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  double? number(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v');
  Widget info(
    String label,
    String value, {
    IconData icon = Icons.insights_outlined,
  }) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFF6F3FE),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        Icon(icon, color: _violet, size: 19),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: _muted),
              ),
              Text(
                value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
  Widget panel(String title, Widget content, {String? subtitle}) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                subtitle,
                style: const TextStyle(color: _muted, fontSize: 11),
              ),
            ),
          const SizedBox(height: 11),
          content,
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final row = widget.rows.first;
    final local = SmartSlopeAnalyzer.evaluate(widget.rows);
    final effective = latestFromFunction ?? widget.aiAssessment;
    final ai = SmartSlopeAiStatus.level(effective);
    final incomplete = local.missingFields;
    final offline = smartslopeOffline(row);
    final measuredTilt = number(row['tilt_deg']);
    return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1680),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const ModelBenchmarkCard(),
                Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'AI Insights & Predictive Analytics',
                            style: TextStyle(
                              fontSize: 25,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            'MLR predicts 10-minute tilt; Groq explains measured conditions; rules support prototype fallback.',
                            style: TextStyle(fontSize: 12, color: _muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.refresh, color: _violet),
                      tooltip: 'Refresh model records',
                      onPressed: () => setState(() { metrics = loadMetrics(); }),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (offline || measuredTilt == null)
                  Card(
                    color: const Color(0xFFFFF4E7),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        offline
                            ? 'OFFLINE · no fresh sensor readings. A new forecast cannot be issued.'
                            : 'FAULT · MPU6050 tilt is missing; do not manufacture a numerical forecast.',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                FutureBuilder<Map<String, dynamic>>(
                  future: metrics,
                  builder: (context, s) {
                    final models =
                        s.data?['models'] as List<Map<String, dynamic>>? ?? [];
                    final active = models
                        .where((m) => m['active'] == true)
                        .toList();
                    final model = active.isEmpty ? null : active.first;
                    final forecasts =
                        s.data?['prediction'] as List<Map<String, dynamic>>? ??
                        [];
                    final actual = forecasts
                        .where(
                          (r) =>
                              r['actual_tilt_deg'] is num &&
                              r['predicted_tilt_deg'] is num,
                        )
                        .toList();
                    final runs =
                        s.data?['runs'] as List<Map<String, dynamic>>? ?? [];
                    final completed = runs
                        .where(
                          (r) =>
                              r['status'] == 'COMPLETED' &&
                              r['actual_t10_deg'] is num,
                        )
                        .length;
                    final t =
                        s.data?['thresholds'] as List<Map<String, dynamic>>? ??
                        [];
                    final latest = forecasts.isEmpty ? null : forecasts.first;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AlignedCardGrid(
                          columns: const [4, 2, 1],
                          minWidth: 188,
                          gap: 8,
                          children: [
                            info(
                                'MLR state',
                                model == null
                                    ? 'NOT TRAINED / INACTIVE'
                                    : 'Active ${model['version']}',
                                icon: Icons.model_training,
                            ),
                            info(
                                'Current sensor tilt',
                                displayValue(row['tilt_deg'], '°'),
                                icon: Icons.screen_rotation_outlined,
                            ),
                            info(
                                'Predicted t+10',
                                model == null || offline
                                    ? 'Not available'
                                    : displayValue(
                                        latest?['predicted_tilt_deg'],
                                        '°',
                                      ),
                                icon: Icons.trending_up,
                            ),
                            info(
                                'Completed experiments',
                                '$completed / ${runs.length}',
                                icon: Icons.science_outlined,
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        AlignedCardGrid(
                          flex: const [3, 2],
                          children: [
                            const PredictionPanel(),
                            panel(
                              'Validation & no-change baseline',
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  info(
                                    'MLR MAE',
                                    displayValue(model?['mae'], '°'),
                                  ),
                                  const SizedBox(height: 7),
                                  info(
                                    'MLR RMSE',
                                    displayValue(model?['rmse'], '°'),
                                  ),
                                  const SizedBox(height: 7),
                                  info(
                                    'Baseline MAE',
                                    displayValue(model?['baseline_mae'], '°'),
                                  ),
                                  const SizedBox(height: 7),
                                  info(
                                    'Baseline RMSE',
                                    displayValue(model?['baseline_rmse'], '°'),
                                  ),
                                  const SizedBox(height: 7),
                                  info(
                                    'Matched predictions',
                                    '${actual.length}',
                                  ),
                                  const SizedBox(height: 7),
                                  const Text(
                                    'Accept a model only if held-out errors beat the no-change baseline. '
                                    'No model score is reported until validated.',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: _muted,
                                    ),
                                  ),
                                ],
                              ),
                              subtitle: 'Experimental forecast evaluation',
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        QualityPanel(rows: widget.rows),
                        const SizedBox(height: 12),
                        AlignedCardGrid(
                          columns: const [3, 1],
                          minWidth: 330,
                          children: [
                            panel(
                              'Explainable rule comparison',
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    children: [
                                      Chip(
                                        label: Text('Local: ${local.level}'),
                                      ),
                                      Chip(
                                        label: Text(
                                          'Stored: ${row['risk_level'] ?? 'UNKNOWN'}',
                                        ),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    local.rule,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12,
                                    ),
                                  ),
                                  for (final reason in local.reasons.take(4))
                                    Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: Text(
                                        '• $reason',
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  const SizedBox(height: 7),
                                  const Text(
                                    'Local rule is illustrative, NOT a trained classifier.',
                                    style: TextStyle(
                                      color: _muted,
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                              subtitle:
                                  'Thresholds must match ESP32 local firmware',
                            ),
                            panel(
                              'Data quality & anomaly',
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  info('Device', smartslopeCondition(row)),
                                  const SizedBox(height: 8),
                                  Text(
                                    incomplete.isEmpty
                                        ? 'No required input missing'
                                        : 'Missing: ${incomplete.join(', ')}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 7),
                                  Text(
                                    local.anomalyMessage,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  const SizedBox(height: 8),
                                  if (row['rain_wet'] == false &&
                                      (number(row['rain_pct']) ?? 0) >= 70)
                                    const Text(
                                      'Check rain-sensor scaling: high rain_pct but rain_wet = false.',
                                      style: TextStyle(
                                        color: Colors.deepOrange,
                                        fontSize: 11,
                                      ),
                                    ),
                                  const Text(
                                    'Check sensor freshness, calibration, stuck values and offsets before trusting a forecast.',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: _muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            panel(
                              'Groq: explanatory layer',
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 7,
                                    runSpacing: 7,
                                    children: [
                                      Chip(label: Text('AI: $ai')),
                                      Chip(
                                        label: Text(
                                          'Quality: ${effective?['data_quality'] ?? 'PENDING'}',
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 7),
                                  Text(
                                    effective?['explanation']?.toString() ?? 'No saved explanation.',
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (effective?['explanation'] != null)
                                    TextButton(
                                      onPressed: () => showDialog<void>(
                                        context: context,
                                        builder: (dialog) => AlertDialog(
                                          title: const Text('Saved AI explanation'),
                                          content: SingleChildScrollView(
                                            child: SelectableText(effective!['explanation'].toString()),
                                          ),
                                          actions: [TextButton(
                                            onPressed: () => Navigator.pop(dialog),
                                            child: const Text('Close'),
                                          )],
                                        ),
                                      ),
                                      child: const Text('Read full explanation'),
                                    ),
                                  const SizedBox(height: 8),
                                  FilledButton.icon(
                                    onPressed: busy || offline ? null : runGroq,
                                    icon: const Icon(Icons.auto_awesome),
                                    label: Text(
                                      busy
                                          ? 'Analyzing...'
                                          : 'Request fresh explanation',
                                    ),
                                  ),
                                  if (errorText != null)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: Text(
                                        errorText!,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: Colors.red,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        AlignedCardGrid(
                          minWidth: 360,
                          children: [
                            panel(
                              'Recent forecast accuracy',
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (actual.length < 2) ...[
                                    info('Forecasts loaded', '${forecasts.length}', icon: Icons.timeline),
                                    const SizedBox(height: 6),
                                    info('Paired with actual tilt', '${actual.length}', icon: Icons.compare_arrows),
                                    const SizedBox(height: 8),
                                    const Text(
                                      'Two paired outcomes are needed to plot the error trend.',
                                    ),
                                  ],
                                  if (actual.length >= 2)
                                    SizedBox(
                                      height: 160,
                                      child: LineChart(
                                        LineChartData(
                                          minX: 0,
                                          maxX: math
                                              .max(1, actual.length - 1)
                                              .toDouble(),
                                          titlesData: const FlTitlesData(
                                            topTitles: AxisTitles(
                                              sideTitles: SideTitles(
                                                showTitles: false,
                                              ),
                                            ),
                                            rightTitles: AxisTitles(
                                              sideTitles: SideTitles(
                                                showTitles: false,
                                              ),
                                            ),
                                            bottomTitles: AxisTitles(
                                              sideTitles: SideTitles(
                                                showTitles: false,
                                              ),
                                            ),
                                            leftTitles: AxisTitles(
                                              sideTitles: SideTitles(
                                                showTitles: true,
                                                reservedSize: 44,
                                              ),
                                            ),
                                          ),
                                          lineBarsData: [
                                            LineChartBarData(
                                              isCurved: false,
                                              barWidth: 2,
                                              color: _violet,
                                              dotData: const FlDotData(
                                                show: false,
                                              ),
                                              spots: [
                                                for (
                                                  int i = 0;
                                                  i < actual.length;
                                                  i++
                                                )
                                                  FlSpot(
                                                    i.toDouble(),
                                                    ((actual[actual.length -
                                                                        1 -
                                                                        i]['predicted_tilt_deg']
                                                                    as num)
                                                                .toDouble() -
                                                            (actual[actual.length -
                                                                        1 -
                                                                        i]['actual_tilt_deg']
                                                                    as num)
                                                                .toDouble())
                                                        .abs(),
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Measured absolute error (degrees) · ${actual.length} matched outcomes',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: _muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            panel(
                              'Training readiness & threshold configuration',
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  info('Completed labelled runs', '$completed'),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Configured tilt ranges: WARNING ≥ '
                                    '${t.isEmpty ? '3' : t.first['tilt_warning_deg']}°, HIGH RISK ≥ '
                                    '${t.isEmpty ? '5' : t.first['tilt_high_deg']}°',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  const Text(
                                    'Collect measured t=0 and actual t+10 tilt pairs under controlled '
                                    'rain, dry-soil, wet-soil, vibration and movement scenarios. '
                                    'Split by experiment run/time, not random rows of the same trial. '
                                    'Report MAE/RMSE versus the no-change baseline.',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                  const SizedBox(height: 6),
                                  const Text(
                                    'Start in Reports → 10-Min Experiments; then run the packaged '
                                    'Python trainer and review the model before activation.',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: _muted,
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
                ),
                const SizedBox(height: 10),
                WeatherPreWarning(soilPct: number(row['soil_pct'])),
                const Padding(
                  padding: EdgeInsets.all(9),
                  child: Text(
                    'This is an educational prototype. The 3D what-if heatmap is a scenario illustration, '
                    'not a physically simulated landslide or a validated probability of failure.',
                    style: TextStyle(fontSize: 11, color: _muted),
                  ),
                ),
              ],
            ),
          ),
    );
  }
}
