import 'package:flutter/material.dart';

/// On wide workspaces, cards in the same row share the tallest card's height.
class WorkspaceRow extends StatelessWidget {
  const WorkspaceRow({
    super.key,
    required this.children,
    this.flex = const [],
    this.breakpoint = 800,
    this.matchHeight = true,
  });
  final List<Widget> children;
  final List<int> flex;
  final double breakpoint;
  final bool matchHeight;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth < breakpoint) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              children[i],
            ],
          ],
        );
      }
      final row = Row(
          crossAxisAlignment: matchHeight ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(flex: flex.isEmpty ? 1 : flex[i], child: children[i]),
            ],
          ],
      );
      return matchHeight ? IntrinsicHeight(child: row) : row;
    },
  );
}
