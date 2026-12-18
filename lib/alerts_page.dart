import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dashboard_page.dart';
import 'incident_evidence_dialog.dart';
import 'incident_evidence_service.dart';
import 'smartslope_operations.dart';
import 'weather_pre_warning.dart';
import 'workspace_layout.dart';

const _purple = Color(0xFF7651D8);
const _red = Color(0xFFDB4764);
const _yellow = Color(0xFFE0A03D);

class AlertsPage extends StatefulWidget {
  const AlertsPage({super.key, required this.deviceId});
  final String deviceId;
  @override
  State<AlertsPage> createState() => _AlertsPageState();
}

class _AlertsPageState extends State<AlertsPage> {
  late Future<Map<String, dynamic>> loading;
  Timer? timer;
  RealtimeChannel? realtime;
  String filter = 'All';
  String query = '';
  String role = 'viewer';
  int? selectedId;
  bool processing = false;
  @override
  void initState() {
    super.initState();
    loading = load();
    // Native Realtime where publication permits it; timed refresh is fallback.
    realtime = Supabase.instance.client
        .channel('smartslope-operator-events')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'smartslope_alert_cases',
          callback: (_) {
            if (mounted) refresh();
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'warning_events',
          callback: (_) {
            if (mounted) refresh();
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'high_risk_events',
          callback: (_) {
            if (mounted) refresh();
          },
        )
        .subscribe();
    timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted && !processing) refresh();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    if (realtime != null) Supabase.instance.client.removeChannel(realtime!);
    super.dispose();
  }

  Future<Map<String, dynamic>> load() async {
    final db = Supabase.instance.client;
    role = await SmartSlopeOperations.myRole();
    Future<List<Map<String, dynamic>>> fetch(String table) async =>
        List<Map<String, dynamic>>.from(
          await db
              .from(table)
              .select()
              .eq('device_id', widget.deviceId)
              .order('started_at', ascending: false)
              .limit(100),
        );
    final results = <String, dynamic>{};
    for (final t in ['high_risk_events', 'warning_events']) {
      try {
        results[t] = await fetch(t);
      } catch (e) {
        results[t] = <Map<String, dynamic>>[];
        results['${t}_error'] = '$e';
      }
    }
    try {
      results['cases'] = await SmartSlopeOperations.cases();
    } catch (e) {
      results['cases'] = <Map<String, dynamic>>[];
      results['cases_error'] = '$e';
    }
    return results;
  }

  void refresh() => setState(() { loading = load(); });

  Future<void> showEvidence(Map<String, dynamic> event, bool high) async {
    final db = Supabase.instance.client;
    final newest = await db
        .from('slope_readings')
        .select()
        .eq('device_id', widget.deviceId)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle()
        .catchError((_) => null);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => IncidentEvidenceDialog(
        deviceId: widget.deviceId,
        latest: newest ?? {'device_id': widget.deviceId},
        incident: SlopeIncident(
          type: high ? 'high_risk' : 'warning',
          row: event,
        ),
      ),
    );
  }

  Future<String?> requestNote(String action) async {
    final ctrl = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$action incident'),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: ctrl,
            maxLines: 3,
            maxLength: 1000,
            decoration: InputDecoration(
              labelText: action == 'CLOSE'
                  ? 'Closure reason (required)'
                  : 'Operator note',
              hintText: 'Describe evidence, action and responsible person',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, ctrl.text.trim()),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return value;
  }

  Future<void> action(String kind, int id, String operation) async {
    if (processing) return;
    String? note;
    if (['NOTE', 'CLOSE', 'ESCALATE'].contains(operation)) {
      note = await requestNote(operation);
      if (note == null ||
          (operation == 'CLOSE' && note.length < 5) ||
          (operation == 'NOTE' && note.length < 2)) {
        return;
      }
    }
    if (!mounted) return;
    setState(() => processing = true);
    try {
      await SmartSlopeOperations.act(
        kind: kind,
        eventId: id,
        action: operation,
        note: note,
        assignee: operation == 'ASSIGN'
            ? Supabase.instance.client.auth.currentUser?.id
            : null,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Saved: $operation · ${kind.toUpperCase()} event #$id',
            ),
          ),
        );
      }
      refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Not saved: $e'), backgroundColor: _red),
        );
      }
    } finally {
      if (mounted) setState(() => processing = false);
    }
  }

  Widget stat(String title, String value, IconData icon, Color color) =>
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE8E4F3)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF77798D),
                    ),
                  ),
                  Text(
                    value,
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 22,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget eventCard(
    Map<String, dynamic> event,
    bool high,
    Map<String, dynamic>? c,
  ) {
    final id = (event['id'] as num).toInt();
    final kind = high ? 'high_risk' : 'warning';
    final state = '${c?['state'] ?? 'NOT REGISTERED'}';
    final expanded = selectedId == (high ? -id : id);
    final canWrite = role == 'admin' || role == 'operator';
    final sourceStatus = '${event['status'] ?? 'UNKNOWN'}';
    final timerStart = DateTime.tryParse('${event['started_at']}');
    final seconds = timerStart == null
        ? 0
        : DateTime.now().difference(timerStart).inSeconds;
    final overdue = high && state == 'OPEN' && seconds > 300;
    final caseId = c?['id'];
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: expanded
          ? (high ? const Color(0xFFFFF1F3) : const Color(0xFFFFFAEF))
          : Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => setState(
                () => selectedId = expanded ? null : (high ? -id : id),
              ),
              child: Row(
                children: [
                  Icon(
                    high ? Icons.error_outline : Icons.warning_amber_outlined,
                    color: high ? _red : _yellow,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${high ? 'HIGH RISK' : 'WARNING'} · Event #$id',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          'Recorded ${displayTime(event['started_at'])} · Device: $sourceStatus',
                          style: const TextStyle(
                            color: Color(0xFF77798D),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Chip(
                    label: Text(
                      state.replaceAll('_', ' '),
                      style: const TextStyle(fontSize: 10),
                    ),
                    backgroundColor: high
                        ? const Color(0xFFFFE0E6)
                        : const Color(0xFFFFF4D5),
                  ),
                  Icon(expanded ? Icons.expand_less : Icons.expand_more),
                ],
              ),
            ),
            if (expanded) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 7,
                runSpacing: 6,
                children: [
                  Chip(label: Text('Soil ${event['start_soil_pct'] ?? '—'} %')),
                  Chip(
                    label: Text(
                      'Max rain plate ${event['max_rain_pct'] ?? '—'} %',
                    ),
                  ),
                  Chip(
                    label: Text('Vibration/60s ${event['max_vib_60s'] ?? '—'}'),
                  ),
                  Chip(
                    label: Text(
                      'Acknowledged: ${c?['acknowledged_at'] == null ? 'No' : displayTime(c!['acknowledged_at'])}',
                    ),
                  ),
                  if (overdue)
                    const Chip(
                      label: Text('Escalation overdue · awaiting worker'),
                    ),
                ],
              ),
              Text(
                'Assigned: ${c?['assigned_to'] == null ? 'Nobody' : 'Operator ${c!['assigned_to']}'}',
                style: const TextStyle(fontSize: 12),
              ),
              if (c?['note'] != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Text(
                    'Latest note: ${c!['note']}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  if (canWrite && caseId != null && state != 'CLOSED') ...[
                    if (c?['acknowledged_at'] == null)
                      FilledButton.icon(
                        onPressed: processing
                            ? null
                            : () => action(kind, id, 'ACKNOWLEDGE'),
                        icon: const Icon(Icons.check),
                        label: const Text('Acknowledge'),
                      ),
                    OutlinedButton.icon(
                      onPressed: processing
                          ? null
                          : () => action(kind, id, 'ASSIGN'),
                      icon: const Icon(Icons.person_add_alt),
                      label: const Text('Assign to me'),
                    ),
                    OutlinedButton.icon(
                      onPressed: processing
                          ? null
                          : () => action(kind, id, 'NOTE'),
                      icon: const Icon(Icons.edit_note),
                      label: const Text('Add note'),
                    ),
                    OutlinedButton.icon(
                      onPressed: processing
                          ? null
                          : () => action(kind, id, 'ESCALATE'),
                      icon: const Icon(Icons.priority_high),
                      label: const Text('Escalate'),
                    ),
                    OutlinedButton.icon(
                      onPressed: processing || c?['acknowledged_at'] == null
                          ? null
                          : () => action(kind, id, 'CLOSE'),
                      icon: const Icon(Icons.task_alt),
                      label: const Text('Close with reason'),
                    ),
                  ],
                  OutlinedButton.icon(
                    onPressed: () => showEvidence(event, high),
                    icon: const Icon(Icons.perm_media_outlined),
                    label: const Text('Real photos / video'),
                  ),
                ],
              ),
              if (caseId is num) _DeliveryAudit(caseId: caseId.toInt()),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: loading,
    builder: (context, snapshot) {
      final d = snapshot.data ?? {};
      final high = d['high_risk_events'] as List<Map<String, dynamic>>? ?? [];
      final warning = d['warning_events'] as List<Map<String, dynamic>>? ?? [];
      final cases = d['cases'] as List<Map<String, dynamic>>? ?? [];
      final lookup = <String, Map<String, dynamic>>{
        for (final c in cases) '${c['source_kind']}|${c['source_id']}': c,
      };
      final all =
          [
            for (final r in high) (event: r, high: true),
            for (final r in warning) (event: r, high: false),
          ]..sort(
            (a, b) => '${b.event['started_at']}'.compareTo(
              '${a.event['started_at']}',
            ),
          );
      final visible = all.where((e) {
        final kind = e.high ? 'high_risk' : 'warning';
        final c = lookup['$kind|${e.event['id']}'];
        return (filter == 'All' ||
                filter == 'Acknowledged' && c?['state'] == 'ACKNOWLEDGED' ||
                filter == 'Escalated' && c?['state'] == 'ESCALATED' ||
                filter == 'High risk' && e.high ||
                filter == 'Warning' && !e.high ||
                filter == 'Open' &&
                    (c?['state'] == 'OPEN' || c?['state'] == 'ESCALATED')) &&
            (query.isEmpty ||
                '${e.event['id']} $kind'.contains(query.toLowerCase()));
      }).toList();
      final openCount = cases
          .where((c) => c['state'] == 'OPEN' || c['state'] == 'ESCALATED')
          .length;
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1550),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Warning & High-Risk Events',
                          style: TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          'Audited operator acknowledgement, escalation and evidence',
                          style: TextStyle(color: Color(0xFF77798D)),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh incidents',
                    onPressed: refresh,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              WorkspaceRow(
                breakpoint: 720,
                children: [
                  stat(
                    'Recorded high-risk',
                    '${high.length}',
                    Icons.error_outline,
                    _red,
                  ),
                  stat(
                    'Warnings',
                    d['warning_events_error'] == null ? '${warning.length}' : '—',
                    Icons.warning_amber_outlined,
                    _yellow,
                  ),
                  stat('Open cases', '$openCount', Icons.access_time, _purple),
                  stat(
                    'Escalated cases',
                    '${cases.where((c) => c['state'] == 'ESCALATED').length}',
                    Icons.arrow_upward,
                    _purple,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (d['cases_error'] != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(13),
                    child: Text(
                      'Operator workflow not installed or not permitted: ${d['cases_error']}',
                    ),
                  ),
                ),
              if (d['high_risk_events_error'] != null ||
                  d['warning_events_error'] != null)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(14),
                    child: Text(
                      'Some events are unavailable. Check Supabase SELECT policies.',
                    ),
                  ),
                ),
              WorkspaceRow(
                children: [
                  const WeatherPreWarning(),
                  DashboardPanel(
                    title: 'Incident Response Queue',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Visible cases: ${visible.length}'),
                        Text(
                          'Acknowledged: ${cases.where((c) => c['state'] == 'ACKNOWLEDGED').length}',
                        ),
                        Text(
                          'Closed: ${cases.where((c) => c['state'] == 'CLOSED').length}',
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Open an event to review evidence and delivery logs.',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 9,
                runSpacing: 9,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final f in ['All', 'Open', 'Escalated', 'Acknowledged', 'High risk', 'Warning'])
                    ChoiceChip(
                      label: Text(f),
                      selected: filter == f,
                      onSelected: (_) => setState(() => filter = f),
                    ),
                  SizedBox(
                    width: 210,
                    child: TextField(
                      decoration: const InputDecoration(
                        labelText: 'Find event ID',
                        isDense: true,
                        prefixIcon: Icon(Icons.search),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => setState(() => query = v.trim()),
                    ),
                  ),
                  Chip(label: Text('Role: $role')),
                ],
              ),
              const SizedBox(height: 10),
              if (!snapshot.hasData && !snapshot.hasError)
                const Center(child: CircularProgressIndicator()),
              if (visible.isEmpty && snapshot.hasData)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('No matching recorded events.'),
                  ),
                ),
              for (final e in visible)
                eventCard(
                  e.event,
                  e.high,
                  lookup['${e.high ? 'high_risk' : 'warning'}|${e.event['id']}'],
                ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  'Notification delivery requires the separately deployed operations worker. '
                  'A queued notification is not proof of delivery; event timestamps and 3D pin positions are distinct.',
                  style: TextStyle(color: Colors.grey, fontSize: 11),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _DeliveryAudit extends StatefulWidget {
  const _DeliveryAudit({required this.caseId});
  final int caseId;
  @override
  State<_DeliveryAudit> createState() => _DeliveryAuditState();
}

class _DeliveryAuditState extends State<_DeliveryAudit> {
  late Future<List<Map<String, dynamic>>> future;
  @override
  void initState() {
    super.initState();
    future = SmartSlopeOperations.deliveries(widget.caseId);
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<List<Map<String, dynamic>>>(
        future: future,
        builder: (context, s) {
          if (s.hasError) {
            return Text(
              'Notification status unavailable: ${s.error}',
              style: const TextStyle(fontSize: 11),
            );
          }
          final rows = s.data ?? [];
          return Padding(
            padding: const EdgeInsets.only(top: 9),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final n in rows)
                  Chip(
                    avatar: Icon(
                      n['status'] == 'SENT'
                          ? Icons.check_circle
                          : Icons.schedule,
                      size: 15,
                    ),
                    label: Text(
                      '${n['destination']}: ${n['status']}',
                      style: const TextStyle(fontSize: 10),
                    ),
                  ),
                if (rows.isEmpty)
                  const Text(
                    'No operator notification queued for this event.',
                    style: TextStyle(fontSize: 11),
                  ),
              ],
            ),
          );
        },
      );
}
