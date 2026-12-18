import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Two side-by-side columns of cards that END ON THE SAME LINE, without Flutter's intrinsic-height
/// measuring (which can underestimate card heights and cause "RenderFlex overflowed").
///
/// Every card is first laid out at its natural height – it can never be squeezed. After the frame the two
/// column heights are compared and the LAST card of the shorter column is grown by the difference.
/// Content can only gain space, so an overflow is impossible; live content that grows simply re-balances.
class EqualHeightColumns extends StatefulWidget {
  const EqualHeightColumns({
    super.key,
    required this.left,
    required this.right,
    this.leftFlex = 1,
    this.rightFlex = 1,
    this.gap = 12,
  });

  final List<Widget> left, right;
  final int leftFlex, rightFlex;
  final double gap;

  @override
  State<EqualHeightColumns> createState() => _EqualHeightColumnsState();
}

class _EqualHeightColumnsState extends State<EqualHeightColumns> {
  final _kL = GlobalKey(), _kR = GlobalKey();
  double _extraL = 0, _extraR = 0;

  void _balance(Duration _) {
    if (!mounted) return;
    final bl = _kL.currentContext?.findRenderObject(), br = _kR.currentContext?.findRenderObject();
    if (bl is! RenderBox || br is! RenderBox || !bl.hasSize || !br.hasSize) return;
    final natL = bl.size.height - _extraL, natR = br.size.height - _extraR;   // heights without our extension
    final h = natL > natR ? natL : natR;
    final eL = h - natL, eR = h - natR;
    if ((eL - _extraL).abs() > 1 || (eR - _extraR).abs() > 1) setState(() { _extraL = eL; _extraR = eR; });
  }

  Widget _column(Key key, List<Widget> cards, double extra) => Column(
        key: key,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) SizedBox(height: widget.gap),
            if (i == cards.length - 1) GrowBy(extra: extra, child: cards[i]) else cards[i],
          ],
        ],
      );

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback(_balance);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(flex: widget.leftFlex, child: _column(_kL, widget.left, _extraL)),
      SizedBox(width: widget.gap),
      Expanded(flex: widget.rightFlex, child: _column(_kR, widget.right, _extraR)),
    ]);
  }
}

/// Lays the child out at its natural height, then (if extra > 0) again at natural height + extra.
class GrowBy extends SingleChildRenderObjectWidget {
  const GrowBy({super.key, required this.extra, required super.child});
  final double extra;
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGrowBy(extra);
  @override
  void updateRenderObject(BuildContext context, _RenderGrowBy renderObject) => renderObject.extra = extra;
}

class _RenderGrowBy extends RenderProxyBox {
  _RenderGrowBy(this._extra);
  double _extra;
  set extra(double v) {
    if (v == _extra) return;
    _extra = v;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final c = child;
    if (c == null) { size = constraints.smallest; return; }
    final natural = constraints.copyWith(minHeight: 0);
    c.layout(natural, parentUsesSize: true);
    if (_extra > 0.5 && natural.hasBoundedWidth) {
      final h = constraints.constrainHeight(c.size.height + _extra);
      c.layout(constraints.copyWith(minHeight: h, maxHeight: h), parentUsesSize: true);
    }
    size = constraints.constrain(c.size);
  }
}
