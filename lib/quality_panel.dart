import 'aligned_card_grid.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'telemetry_quality.dart';

class QualityPanel extends StatelessWidget {
  const QualityPanel({super.key, required this.rows});
  final List<Map<String, dynamic>> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final latest = rows.first;
    final ready = rows.where(usableModelFrame).length;
    final lines = <String>[];
    final items = <Widget>[];
    for (final entry in sensorFields.entries) {
      final key = entry.key;
      final valid = rows.where((r) => validMeasurement(key, r[key]) != null);
      final last = valid.isEmpty ? null : measurementTime(valid.first);
      final state = validMeasurement(key, latest[key]) != null
          ? 'Present' : latest[key] == null ? 'Missing' : 'Invalid';
      final detail = '${valid.length}/${rows.length} valid · Latest field: $state';
      final stamp = last?.toLocal().toIso8601String() ?? 'Unavailable';
      lines.add('${entry.value}: $detail · Last valid: $stamp');
      items.add(SizedBox(
        width: 190,
        child: Tooltip(
          message: 'Last valid measurement: $stamp',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(entry.value, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 5),
            LinearProgressIndicator(value: valid.length / rows.length,
              color: state == 'Present' ? const Color(0xFF6853BB) : const Color(0xFFAD6226)),
            const SizedBox(height: 4),
            Text(detail, style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      ));
    }
    return Card(child: Padding(padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.fact_check_outlined, color: Color(0xFF6551AD)),
          const SizedBox(width: 8),
          const Expanded(child: Text('Sensor quality review',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
          IconButton(tooltip: 'Copy quality report', icon: const Icon(Icons.copy_outlined),
            onPressed: () async {
              final report = [
                'SmartSlope · ${latest['device_id'] ?? 'Unknown device'}',
                'Window ends: ${measurementTime(latest)?.toIso8601String() ?? 'Unknown'}',
                '$ready/${rows.length} observations have usable model inputs',
                ...lines,
              ].join('\n');
              try {
                await Clipboard.setData(ClipboardData(text: report));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Quality report copied')));
                }
              } catch (_) {
                if (context.mounted) {
                  await showDialog<void>(context: context,
                    builder: (_) => AlertDialog(title: const Text('Quality report'),
                      content: SelectableText(report)));
                }
              }
            }),
        ]),
        Text('$ready of ${rows.length} observations have usable model inputs'),
        const SizedBox(height: 14),
        AlignedCardGrid(columns: const [6, 3, 2, 1], minWidth: 160, children: items),
      ])));
  }
}
