// Two-way link between the Flutter "Prevention & Rescue Lab" and the 3D twin's Response tab.
//
// The 3D twin (web/engineering/simlab.js) posts {type:'lab-sync', inp, ctx, out} every time its inputs or the
// incident change; SlopeTwinView forwards it here. The panel posts its own input changes back through [send].
// Both sides use the SAME context (wetness, tilt, FoS, level, hazards …) so they show identical numbers.
import 'package:flutter/foundation.dart';

class LabSync {
  LabSync._();

  /// Latest message from the 3D twin: {'inp': {...}, 'ctx': {...}, 'out': {...}}.
  static final ValueNotifier<Map<String, dynamic>?> fromTwin = ValueNotifier(null);
  static DateTime? receivedAt;

  static void Function(Map<String, dynamic> inputs)? _sender;

  /// Called by SlopeTwinView when its iframe is ready.
  static void attach(void Function(Map<String, dynamic> inputs) sender) => _sender = sender;
  static void detach(void Function(Map<String, dynamic> inputs) sender) {
    if (_sender == sender) _sender = null;
  }

  static bool get connected => _sender != null;

  /// Context from the twin is used while it is fresh (the twin sends at least every few seconds while open).
  static Map<String, dynamic>? get freshContext {
    final m = fromTwin.value, t = receivedAt;
    if (m == null || t == null || DateTime.now().difference(t).inSeconds > (connected ? 120 : 20)) return null; // twin open: keep its context (it may run < 1 fps)
    final c = m['ctx'];
    return c is Map ? Map<String, dynamic>.from(c) : null;
  }

  static void receive(Map<String, dynamic> message) {
    receivedAt = DateTime.now();
    fromTwin.value = message;
  }

  /// Panel → twin.
  static void send(Map<String, dynamic> inputs) => _sender?.call(inputs);

  /// Asks the twin to (re)build the JKR/MBPP report data in localStorage (read by engineering/inspection_report.html).
  static void Function()? reportRequester;
  static void requestReport() => reportRequester?.call();

  /// Citizen photo reports checked by Gemini → shown as pins + evidence in the 3D twin.
  static void Function(List<Map<String, dynamic>> reports)? citizenSender;
  static List<Map<String, dynamic>> lastCitizen = const [];
  static void sendCitizen(List<Map<String, dynamic>> reports) { lastCitizen = reports; citizenSender?.call(reports); }

  /// Tab switching: the twin's "📸 N public reports – open map" badge asks the shell to open the reports map,
  /// focused on a report id (or 'top' = highest-priority unverified report).
  static final ValueNotifier<String?> openReportsFocus = ValueNotifier(null);
  /// Bumped when an operator verifies / dismisses a report on the map → the lab and twin reload reports.
  static final ValueNotifier<int> reportsChanged = ValueNotifier(0);

  /// Live AI CCTV (web/engineering/cctv.html) → latest telemetry; forwarded to the 3D twin as {type:'cctv-counts'}.
  static final ValueNotifier<Map<String, dynamic>?> cctv = ValueNotifier(null);
  static void Function(Map<String, dynamic> telemetry)? cctvSender;
  static void sendCctv(Map<String, dynamic> telemetry) { cctv.value = telemetry; cctvSender?.call(telemetry); }
}
