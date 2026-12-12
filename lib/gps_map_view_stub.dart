import 'package:flutter/material.dart';

class GpsMapView extends StatelessWidget {
  const GpsMapView({super.key, this.gps});
  final Map<String, dynamic>? gps;

  @override
  Widget build(BuildContext context) => const Center(
    child: Text('Interactive GPS map is available in Flutter Web (Chrome).'),
  );
}
