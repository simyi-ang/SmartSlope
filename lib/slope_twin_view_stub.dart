import 'package:flutter/material.dart';
import 'incident_evidence_service.dart';

/// Safe fallback for native widget tests. Real interactive Three.js works on web.
class SlopeTwinView extends StatelessWidget {
  const SlopeTwinView({
    super.key,
    required this.latest,
    this.aiAssessment,
    this.height = 420,
    this.incidents = const [],
    this.history,
    this.actuator,
    this.gps,
    this.prediction,
    this.model,
    this.thresholds,
    this.demo = false,
    this.onSelect,
  });

  final Map<String, dynamic> latest;
  final Map<String, dynamic>? aiAssessment;
  final double height;
  final List<SlopeIncident> incidents;
  final List<Map<String, dynamic>>? history;
  final Map<String, dynamic>? actuator;
  final Map<String, dynamic>? gps;
  final Map<String, dynamic>? prediction;
  final Map<String, dynamic>? model;
  final Map<String, dynamic>? thresholds;
  final bool demo;
  final void Function(String kind, String id, String eventType)? onSelect;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: const Center(
      child: Text('3D Digital Twin is available in Flutter Web (Chrome).'),
    ),
  );
}
