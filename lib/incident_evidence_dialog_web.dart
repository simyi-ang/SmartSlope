// Interactive incident evidence inspector; works in Flutter Web.
// No historical video is invented: the viewer shows only real stored recordings.
// ignore_for_file: avoid_web_libraries_in_flutter
import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'incident_evidence_service.dart';

const evidenceInk = Color(0xFF262B43);
const evidencePurple = Color(0xFF795CE1);

class IncidentEvidenceDialog extends StatefulWidget {
  const IncidentEvidenceDialog({super.key, required this.deviceId,
    required this.latest, this.incident, this.markerId = 'risk'});
  final String deviceId;
  final Map<String, dynamic> latest;
  final SlopeIncident? incident;
  final String markerId;

  @override
  State<IncidentEvidenceDialog> createState() => _IncidentEvidenceDialogState();
}

class _IncidentEvidenceDialogState extends State<IncidentEvidenceDialog> {
  late final IncidentEvidenceService service;
  late Future<IncidentEvidenceBundle> evidenceFuture;
  bool uploading = false;
  String? uploadError;
  static final cameraOverrides = <String, List<String>>{};

  Future<void> _editCamera(String? stream, String? capture) async {
    final form = GlobalKey<FormState>();
    var streamValue = stream ?? '';
    var captureValue = capture ?? '';
    String? validate(String? value) {
      final uri = Uri.tryParse(value?.trim() ?? '');
      return uri != null && (uri.scheme == 'http' || uri.scheme == 'https') &&
          uri.host.isNotEmpty && uri.userInfo.isEmpty
          ? null : 'Enter a full HTTP or HTTPS camera URL.';
    }
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Camera addresses'),
        content: SingleChildScrollView(child: Form(key: form, child: Column(
          mainAxisSize: MainAxisSize.min, children: [
            const Text('Use the addresses verified on the camera Wi-Fi. Changes apply to this device in this tab until reload.'),
            TextFormField(initialValue: streamValue,
              decoration: const InputDecoration(labelText: 'Live stream URL'),
              validator: validate, onChanged: (value) => streamValue = value.trim()),
            TextFormField(initialValue: captureValue,
              decoration: const InputDecoration(labelText: 'Snapshot URL'),
              validator: validate, onChanged: (value) => captureValue = value.trim()),
          ]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, 'registered'),
            child: const Text('Use registered addresses')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            if (form.currentState!.validate()) Navigator.pop(context, 'apply');
          }, child: const Text('Apply')),
        ],
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      if (result == 'apply') {
        cameraOverrides[widget.deviceId] = [streamValue, captureValue];
      } else {
        cameraOverrides.remove(widget.deviceId);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    service = IncidentEvidenceService();
    evidenceFuture = service.loadEvidence(widget.deviceId, widget.incident);
  }

  String _time(dynamic raw) {
    final dt = DateTime.tryParse('${raw ?? ''}')?.toLocal();
    if (dt == null) return 'Not recorded';
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} '
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  String _measure(String field, String unit) {
    final raw = widget.latest[field];
    if (raw is num) return '${raw.toStringAsFixed(unit == '%' ? 0 : 2)}$unit';
    return 'Not available';
  }

  Future<void> _upload() async {
    if (widget.incident == null || uploading) return;
    setState(() { uploading = true; uploadError = null; });
    try {
      await service.uploadEvidence(widget.incident!);
      if (mounted) setState(() { evidenceFuture = service.loadEvidence(widget.deviceId, widget.incident); });
    } catch (e) {
      if (mounted) setState(() => uploadError = 'Upload failed: $e');
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  Widget _metric(String label, String data, IconData icon) => Container(
    width: 175,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFF5F2FC), borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFEDE8F6))),
    child: Row(children: [
      Icon(icon, color: evidencePurple, size: 20), const SizedBox(width: 9),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(label, style: const TextStyle(color: Color(0xFF71758A), fontSize: 11)),
          Text(data, style: const TextStyle(color: evidenceInk, fontWeight: FontWeight.w800, fontSize: 13))])),
    ]),
  );

  Widget _sectionHeader(String label, IconData icon) => Padding(
    padding: const EdgeInsets.only(top: 15, bottom: 9),
    child: Row(children: [Icon(icon, size: 20, color: evidencePurple),
      const SizedBox(width: 8), Text(label, style: const TextStyle(fontSize: 16,
        fontWeight: FontWeight.w800, color: evidenceInk))]),
  );

  void _openPhoto(EvidenceMedia photo, bool replay) {
    showDialog<void>(context: context, builder: (context) => Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: Column(children: [
        ListTile(title: Text(replay ? 'Replay with camera evidence' : 'Simulate photo in 3D'),
          trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context))),
        Expanded(child: _PhotoWorkspace(photo: photo, incident: widget.incident,
          device: widget.deviceId, service: service, replay: replay)),
      ]),
    ));
  }

  Widget _mediaCard(EvidenceMedia entry) => Container(
    margin: const EdgeInsets.only(bottom: 13),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFE9E6F0))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ClipRRect(borderRadius: BorderRadius.circular(10), child:
        entry.type == 'video'
          ? StoredVideoPlayer(url: entry.url)
          : Image.network(entry.url, fit: BoxFit.contain, width: double.infinity,
              height: 235,
              errorBuilder: (_, __, ___) => const SizedBox(height: 110,
                child: Center(child: Text('Unable to load image. Check its link or access permission.'))))),
      const SizedBox(height: 8),
      Row(children: [
        Icon(entry.type == 'video' ? Icons.play_circle_outline : Icons.photo_outlined,
          size: 18, color: evidencePurple),
        const SizedBox(width: 7),
        Expanded(child: Text(entry.caption, style: const TextStyle(fontWeight: FontWeight.w700))),
        TextButton.icon(onPressed: () => IncidentEvidenceService.openExternal(entry.url),
          icon: const Icon(Icons.open_in_new, size: 16), label: const Text('Open')),
      ]),
      if (entry.type == 'photo') Wrap(spacing: 8, children: [
        TextButton.icon(icon: const Icon(Icons.animation), label: const Text('Simulate photo in 3D'),
          onPressed: () => _openPhoto(entry, false)),
        TextButton.icon(icon: const Icon(Icons.replay), label: const Text('Replay with camera evidence'),
          onPressed: () => _openPhoto(entry, true)),
      ]),
      Text('${entry.source} · ${_time(entry.capturedAt)}',
        style: const TextStyle(fontSize: 11, color: Color(0xFF82869A))),
    ]),
  );

  @override
  Widget build(BuildContext context) {
    final incident = widget.incident;
    final category = incident == null ? widget.markerId : incident.type;
    final title = incident?.title ?? switch (category) {
      'camera' || 'S5' => 'Live ESP32-CAM',
      'S1' => 'Rain plate monitoring',
      'S2' => 'Soil moisture monitoring',
      'S3' => 'MPU6050 tilt and acceleration',
      'S4' => 'SW-420 vibration monitoring',
      'S6' => 'DHT11 temperature and humidity',
      'accelerometer' => 'MPU6050 movement sensor',
      'soil' => 'Soil moisture',
      'rain' => 'Rain monitoring',
      'tilt' => 'Slope tilt',
      'vibration' => 'Vibration monitoring',
      _ => 'Slope risk & incident evidence',
    };
    final status = '${incident?.status ?? widget.latest['sensor_status'] ?? 'UNKNOWN'}';
    return Dialog(
      backgroundColor: const Color(0xFFFBFAFE),
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 22),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 820,
          maxHeight: MediaQuery.sizeOf(context).height * .9),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(padding: const EdgeInsets.fromLTRB(22, 16, 14, 14),
            decoration: const BoxDecoration(color: Color(0xFFEDE7FB),
              borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
            child: Row(children: [
              const CircleAvatar(backgroundColor: Color(0xFFDDD2F5),
                child: Icon(Icons.view_in_ar_outlined, color: evidencePurple)),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900,
                  color: evidenceInk)),
                Text(incident == null ? 'Real sensor data and available camera evidence'
                  : 'Recorded ${incident.type.replaceAll('_', ' ')} · ${_time(incident.startedAt)}',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF737089))),
              ])),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
            ]),
          ),
          Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(22, 8, 22, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Chip(label: Text(incident == null ? 'SENSOR VIEW' : status.toUpperCase()),
                  backgroundColor: incident?.type == 'high_risk'
                    ? const Color(0xFFFCE2E6) : const Color(0xFFE9E2FA)),
                const SizedBox(width: 10),
                Flexible(child: Text('Device: ${widget.deviceId} · Latest sample: ${_time(widget.latest['created_at'])}',
                  style: const TextStyle(color: Color(0xFF77798D), fontSize: 12))),
              ]),
              _sectionHeader('Current sensor readings', Icons.sensors_outlined),
              Wrap(spacing: 8, runSpacing: 8, children: [
                _metric('Soil moisture', _measure('soil_pct', '%'), Icons.water_drop_outlined),
                _metric('Rain plate', _measure('rain_pct', '%'), Icons.cloud_outlined),
                _metric('Vibration / 60 s', _measure('vib_last_60s', ''), Icons.graphic_eq),
                _metric('Tilt angle', _measure('tilt_deg', '°'), Icons.screen_rotation),
                _metric('Acceleration X', _measure('accel_x_g', ' g'), Icons.ssid_chart),
                _metric('Acceleration Y', _measure('accel_y_g', ' g'), Icons.ssid_chart),
                _metric('Acceleration Z', _measure('accel_z_g', ' g'), Icons.ssid_chart),
                _metric('Temperature', _measure('temperature', '°C'), Icons.thermostat_outlined),
                _metric('Humidity', _measure('humidity', '%'), Icons.water_outlined),
              ]),
              if (incident != null) ...[
                _sectionHeader('Recorded incident details', Icons.warning_amber_rounded),
                Text('Status: ${incident.status}  •  Started: ${_time(incident.startedAt)}  •  '
                  'Ended: ${_time(incident.row['ended_at'])}',
                  style: const TextStyle(color: Color(0xFF686D82))),
                const SizedBox(height: 6),
                Wrap(spacing: 7, children: [
                  Chip(label: Text('Max soil ${incident.row['max_soil_pct'] ?? '—'}%')),
                  Chip(label: Text('Max rain ${incident.row['max_rain_pct'] ?? '—'}%')),
                  Chip(label: Text('Max vibrations ${incident.row['max_vib_60s'] ?? '—'}')),
                ]),
              ],
              _sectionHeader('Real photos & recorded video', Icons.perm_media_outlined),
              const Text('Only actual uploaded camera images and recordings appear here. '
                'Historical video is not automatically available from a live ESP32-CAM stream.',
                style: TextStyle(color: Color(0xFF77798D), fontSize: 12)),
              const SizedBox(height: 12),
              FutureBuilder<IncidentEvidenceBundle>(
                future: evidenceFuture,
                builder: (context, snapshot) {
                  if (!snapshot.hasData) return const LinearProgressIndicator(minHeight: 3);
                  final bundle = snapshot.data!;
                  final camera = bundle.camera;
                  final local = cameraOverrides[widget.deviceId];
                  final stream = local?.first ?? camera?['stream_url']?.toString();
                  final capture = local?.last ?? camera?['capture_url']?.toString();
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (bundle.media.isEmpty)
                      Container(width: double.infinity, padding: const EdgeInsets.all(22),
                        decoration: BoxDecoration(color: const Color(0xFFF3F1F9),
                          borderRadius: BorderRadius.circular(14)),
                        child: const Column(children: [
                          Icon(Icons.perm_media_outlined, size: 34, color: Color(0xFF9994AF)),
                          SizedBox(height: 7),
                          Text('No real photo or recording is available for this selection yet.',
                            textAlign: TextAlign.center),
                        ])),
                    if (bundle.media.where((m) => m.type == 'photo').length >= 2) ...[
                      _sectionHeader('Earlier vs later photo comparison', Icons.compare_outlined),
                      BeforeAfterComparison(photos: bundle.media.where((m) => m.type == 'photo').toList()),
                      const SizedBox(height: 13),
                    ],
                    for (final item in bundle.media) _mediaCard(item),
                    if (bundle.note.isNotEmpty) Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(bundle.note, style: const TextStyle(color: Color(0xFFAD6933), fontSize: 12))),
                    _sectionHeader('ESP32-CAM (live)', Icons.videocam_outlined),
                    SelectableText('Stream: ${stream ?? "Unconfigured"}\nSnapshot: ${capture ?? "Unconfigured"}'),
                    TextButton.icon(onPressed: () => _editCamera(stream, capture),
                      icon: const Icon(Icons.settings_outlined), label: const Text('Camera addresses')),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      OutlinedButton.icon(onPressed: IncidentEvidenceService.isHttpUrl(stream)
                        ? () => IncidentEvidenceService.openExternal(stream) : null,
                        icon: const Icon(Icons.live_tv_outlined), label: const Text('Open live camera')),
                      OutlinedButton.icon(onPressed: () => _openPhoto(
                        const EvidenceMedia(url: '', type: 'photo', caption: 'Photo scenario'), false),
                        icon: const Icon(Icons.terrain_outlined), label: const Text('Test a photo in 3D')),
                      OutlinedButton.icon(onPressed: IncidentEvidenceService.isHttpUrl(capture)
                        ? () => _openPhoto(EvidenceMedia(url: capture!, type: 'photo', caption: 'Current snapshot'), false) : null,
                        icon: const Icon(Icons.animation), label: const Text('Simulate snapshot in 3D')),
                      OutlinedButton.icon(onPressed: IncidentEvidenceService.isHttpUrl(capture)
                        ? () => IncidentEvidenceService.openExternal(capture) : null,
                        icon: const Icon(Icons.photo_camera_outlined), label: const Text('Current snapshot')),
                    ]),
                    const SizedBox(height: 6),
                    const Text('For direct HTTP cameras, use the same Wi-Fi. HTTPS dashboards may block HTTP video. '
                      'Never expose an unauthenticated ESP32-CAM publicly.',
                      style: TextStyle(color: Color(0xFF8C90A0), fontSize: 11)),
                  ]);
                }),
              if (incident != null) ...[
                const SizedBox(height: 16),
                FilledButton.icon(onPressed: uploading ? null : _upload,
                  icon: const Icon(Icons.upload_file_outlined),
                  label: Text(uploading ? 'Uploading...' : 'Attach real photo or video')),
                const SizedBox(height: 5),
                const Text('For signed-in team members. JPG/PNG/WebP or MP4/WebM, maximum 25 MB. '
                  'Requires private Supabase Storage policies from SQL 03.',
                  style: TextStyle(color: Color(0xFF81859A), fontSize: 11)),
                if (uploadError != null) Padding(padding: const EdgeInsets.only(top: 10),
                  child: Text(uploadError!, style: const TextStyle(color: Colors.red))),
              ],
            ]))),
        ]),
      ),
    );
  }
}

class StoredVideoPlayer extends StatefulWidget {
  const StoredVideoPlayer({super.key, required this.url});
  final String url;
  @override
  State<StoredVideoPlayer> createState() => _StoredVideoPlayerState();
}

class _StoredVideoPlayerState extends State<StoredVideoPlayer> {
  late final String viewType;
  late final html.VideoElement video;
  @override
  void initState() {
    super.initState();
    viewType = 'smart-video-${identityHashCode(this)}';
    video = html.VideoElement()
      ..src = widget.url
      ..controls = true
      ..preload = 'metadata';
    video.style
      ..width = '100%'
      ..height = '100%'
      ..backgroundColor = '#0C1425';
    ui_web.platformViewRegistry.registerViewFactory(viewType, (int viewId) => video);
  }
  @override
  void dispose() {
    video.pause();
    video.src = '';
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 250, width: double.infinity, child: HtmlElementView(viewType: viewType));
}


// Only actual stored incident photos may appear in this comparison.
// An early timestamp is not automatically a guaranteed pre-rain baseline.
class BeforeAfterComparison extends StatefulWidget {
  const BeforeAfterComparison({super.key,required this.photos});
  final List<EvidenceMedia> photos;
  @override State<BeforeAfterComparison> createState()=>_BeforeAfterComparisonState();
}
class _BeforeAfterComparisonState extends State<BeforeAfterComparison> {
  double fraction=.5;
  @override Widget build(BuildContext context){
    final images=[...widget.photos]..sort((a,b)=>(a.capturedAt??'').compareTo(b.capturedAt??''));
    if(images.length<2)return const SizedBox.shrink();
    final before=images.first,after=images.last;
    return Container(padding:const EdgeInsets.all(9),decoration:BoxDecoration(
      color:const Color(0xFFF5F2FC),borderRadius:BorderRadius.circular(13)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('Drag to compare the earliest and latest real recorded photos. The stage (baseline / after rain / after movement) must be verified from captions and timestamps.',
          style:TextStyle(color:Color(0xFF72768A),fontSize:11)),
        const SizedBox(height:8),
        LayoutBuilder(builder:(ctx,c){const h=225.0;final w=c.maxWidth;
          return Stack(children:[
            Image.network(after.url,width:w,height:h,fit:BoxFit.cover,errorBuilder:(_,__,___)=>const Center(child:Text('Later image unavailable'))),
            ClipPath(clipper:_CompareClip(fraction),child:Image.network(before.url,width:w,height:h,fit:BoxFit.cover,
              errorBuilder:(_,__,___)=>const Center(child:Text('Earlier image unavailable')))),
            Positioned(left:w*fraction-1,top:0,bottom:0,child:Container(width:2,color:Colors.white)),
            Positioned(top:8,left:8,child:const Chip(label:Text('Earlier photo'))),
            Positioned(top:8,right:8,child:const Chip(label:Text('Later photo'))),
          ]);
        }),
        Slider(value:fraction,min:.03,max:.97,onChanged:(v)=>setState(()=>fraction=v)),
        Text('Earlier: ${before.capturedAt??'time unavailable'}    |    Later: ${after.capturedAt??'time unavailable'}',
          style:const TextStyle(fontSize:10,color:Color(0xFF73798A))),
      ]));
  }
}
class _CompareClip extends CustomClipper<Path>{
  const _CompareClip(this.fraction);final double fraction;
  @override Path getClip(Size s)=>Path()..addRect(Rect.fromLTWH(0,0,s.width*fraction,s.height));
  @override bool shouldReclip(covariant _CompareClip old)=>fraction!=old.fraction;
}

class _PhotoWorkspace extends StatefulWidget {
  const _PhotoWorkspace({required this.photo, required this.incident, required this.device,
    required this.service, required this.replay});
  final EvidenceMedia photo;
  final SlopeIncident? incident;
  final String device;
  final IncidentEvidenceService service;
  final bool replay;
  @override
  State<_PhotoWorkspace> createState() => _PhotoWorkspaceState();
}

class _PhotoWorkspaceState extends State<_PhotoWorkspace> {
  late final String view;
  late final html.IFrameElement frame;


  Future<Map<String, dynamic>> load() async {
    final camera = widget.photo.source == 'Existing high_risk_photos';
    final center = DateTime.tryParse((camera ? widget.photo.capturedAt : widget.incident?.startedAt) ?? '');
    final result = <String, dynamic>{
      'type':'photo-workspace', 'url':widget.photo.url, 'replay':widget.replay,
      'camera':camera, 'anchor':center?.toUtc().toIso8601String(), 'rows':[],
    };
    if (!widget.replay || center == null) return result;
    final start = center.toUtc().subtract(const Duration(minutes:1)).toIso8601String();
    final end = center.toUtc().add(const Duration(minutes:1)).toIso8601String();
    try {
      final table = widget.service.client.from('slope_readings');
      // Older installations have only the database record timestamp.
      Future<List<Map<String,dynamic>>> query(String column) async =>
        await table.select().eq('device_id', widget.device)
          .gte(column, start).lte(column, end).order(column).order('id').limit(501);
      List<Map<String,dynamic>> rows;
      try {
        rows = await query('console_sample_at');
      } on PostgrestException catch (error) {
        if (error.code != '42703' && error.code != 'PGRST204') rethrow;
        rows = await query('created_at');
        result['legacy'] = true;
      }
      result['rows'] = rows.take(500).toList();
      result['limited'] = rows.length > 500;
    } catch (_) {
      result['error'] = 'Could not load recorded readings. Check your connection and account access.';
    }
    return result;
  }

  @override
  void initState() {
    super.initState();
    view = 'photo-workspace-${identityHashCode(this)}';
    frame = html.IFrameElement()..title = 'SmartSlope camera evidence'
      ..style.width = '100%'..style.height = '100%'..style.border = '0';
    frame.attributes['data-photo-url'] = widget.photo.url;
    frame.attributes['data-mode'] = widget.replay ? 'replay' : 'animate';
    if (widget.replay) {
      unawaited(_prepareReplay());
    }
    frame.src = 'photo_workspace.html?v=3';
    ui_web.platformViewRegistry.registerViewFactory(view, (_) => frame);
  }
  Future<void> _prepareReplay() async {
    try {
      final data = await load().timeout(const Duration(seconds: 20));
      if (mounted) frame.attributes['data-replay-data'] = jsonEncode(data);
    } catch (_) {
      if (mounted) {
        frame.attributes['data-replay-data'] = jsonEncode({
          'rows': [], 'error': 'Recorded readings could not be loaded. Reopen the incident to retry.',
        });
      }
    }
  }
  @override
  Widget build(BuildContext context) => HtmlElementView(viewType: view);
}
