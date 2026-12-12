import 'package:flutter/material.dart';
import 'incident_evidence_service.dart';

/// Native test fallback. Web version displays actual media and camera streams.
class IncidentEvidenceDialog extends StatelessWidget {
  const IncidentEvidenceDialog({
    super.key,
    required this.deviceId,
    required this.latest,
    this.incident,
    this.markerId = 'risk',
  });
  final String deviceId;
  final Map<String, dynamic> latest;
  final SlopeIncident? incident;
  final String markerId;

  @override
  Widget build(BuildContext context) => const AlertDialog(
    title: Text('Incident evidence'),
    content: Text('Camera and incident media are available on Flutter Web.'),
  );
}

class StoredVideoPlayer extends StatelessWidget {
  const StoredVideoPlayer({super.key, required this.url});
  final String url;
  @override
  Widget build(BuildContext context) => const Text('Video playback is web-only.');
}

class BeforeAfterComparison extends StatelessWidget {
  const BeforeAfterComparison({super.key, required this.photos});
  final List<EvidenceMedia> photos;
  @override
  Widget build(BuildContext context) => const Text('Photo comparison is web-only.');
}
