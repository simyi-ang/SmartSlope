import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Fits complete, equal-width rows to the actual parent width. Text can grow
/// vertically and every cell in a row follows the tallest measured cell.
class AlignedCardGrid extends StatelessWidget {
  const AlignedCardGrid({
    super.key,
    required this.children,
    this.columns = const [2, 1],
    this.minWidth = 320,
    this.gap = 12,
    this.flex = const [],
  });

  final List<Widget> children;
  final List<int> columns;
  final double minWidth;
  final double gap;
  final List<int> flex;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    if (children.isEmpty) return const SizedBox.shrink();
    final scale = math.max(1.0, MediaQuery.textScalerOf(context).scale(14) / 14);
    final count = columns.firstWhere(
      (n) => n <= children.length &&
          n * minWidth * scale + (n - 1) * gap <= box.maxWidth,
      orElse: () => 1,
    );
    final rows = <Widget>[];
    for (var start = 0; start < children.length; start += count) {
      final cells = children.sublist(start, math.min(start + count, children.length));
      if (start > 0) rows.add(SizedBox(height: gap));
      rows.add(Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.intrinsicHeight,
        columnWidths: {
          for (var i = 0; i < cells.length; i++) ...{
            2 * i: FlexColumnWidth(flex.isEmpty ? 1.0 : flex[i].toDouble()),
            if (i + 1 < cells.length) 2 * i + 1: FixedColumnWidth(gap),
          },
        },
        children: [TableRow(children: [
          for (var i = 0; i < cells.length; i++) ...[
            if (i > 0) const SizedBox.shrink(),
            cells[i],
          ],
        ])],
      ));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  });
}
