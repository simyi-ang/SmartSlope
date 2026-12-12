import 'package:flutter/material.dart';

class LiveCctvPanel extends StatelessWidget {
  const LiveCctvPanel({super.key, required this.sensorLevel, this.height = 600});
  final String sensorLevel;
  final double height;
  @override
  Widget build(BuildContext context) => const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('The live AI CCTV runs in the web app.')));
}
