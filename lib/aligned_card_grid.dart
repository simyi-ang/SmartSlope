import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'equal_height_columns.dart' show GrowBy;

/// Fits complete, equal-width rows to the actual parent width. Text can grow
/// vertically and every cell in a row follows the tallest cell. Cells are laid out at their
/// NATURAL height first (no intrinsic-height estimate, which under-measured some cards and
/// caused "RenderFlex overflowed"); shorter cells are then grown to match after the frame.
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
      rows.add(_EqualRow(
        gap: gap,
        flex: [for (var i = 0; i < cells.length; i++) flex.isEmpty ? 1 : flex[i]],
        children: cells,
      ));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  });
}


class _EqualRow extends StatefulWidget {
  const _EqualRow({required this.children, required this.flex, required this.gap});
  final List<Widget> children;
  final List<int> flex;
  final double gap;
  @override
  State<_EqualRow> createState() => _EqualRowState();
}

class _EqualRowState extends State<_EqualRow> {
  List<GlobalKey> keys = [];
  List<double> extra = [];

  void _sync() {
    if (keys.length != widget.children.length) {
      keys = List.generate(widget.children.length, (_) => GlobalKey());
      extra = List.filled(widget.children.length, 0);
    }
  }

  void _balance(Duration _) {
    if (!mounted) return;
    final natural = <double>[];
    for (var i = 0; i < keys.length; i++) {
      final box = keys[i].currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      natural.add(box.size.height - extra[i]);
    }
    if (natural.isEmpty) return;
    final top = natural.reduce(math.max);
    final next = [for (final n in natural) top - n];
    var changed = false;
    for (var i = 0; i < next.length; i++) {
      if ((next[i] - extra[i]).abs() > 1) changed = true;
    }
    if (changed) setState(() { extra = next; });
  }

  @override
  Widget build(BuildContext context) {
    _sync();
    WidgetsBinding.instance.addPostFrameCallback(_balance);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < widget.children.length; i++) ...[
        if (i > 0) SizedBox(width: widget.gap),
        Expanded(
          flex: widget.flex[i],
          child: GrowBy(key: keys[i], extra: extra[i], child: widget.children[i]),
        ),
      ],
    ]);
  }
}
