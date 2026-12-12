// Tab 2 – public report triage map (web/engineering/reports_map.html) inside the app.
// The signed-in operator's access token is handed to the same-origin map page so it can read and triage reports
// under the operator's own row-level security. Nothing is stored in the page.
// ignore_for_file: avoid_web_libraries_in_flutter
import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'lab_sync.dart';
import 'main.dart' show smartSlopeUrl, smartSlopePublishableKey;

class ReportsMapPage extends StatefulWidget {
  const ReportsMapPage({super.key});
  @override
  State<ReportsMapPage> createState() => _ReportsMapPageState();
}

class _ReportsMapPageState extends State<ReportsMapPage> {
  late final String viewType = 'smartslope-reports-${identityHashCode(this)}';
  late final html.IFrameElement frame;
  StreamSubscription<AuthState>? authSub;
  StreamSubscription<html.MessageEvent>? msgSub;
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    frame = html.IFrameElement()
      ..src = 'engineering/reports_map.html'
      ..title = 'SmartSlope public reports map'
      ..style.border = '0'
      ..style.width = '100%'
      ..style.height = '100%';
    frame.onLoad.listen((_) { loaded = true; _sendAuth(); });
    ui_web.platformViewRegistry.registerViewFactory(viewType, (int _) => frame);
    authSub = Supabase.instance.client.auth.onAuthStateChange.listen((_) => _sendAuth());   // token refresh
    LabSync.openReportsFocus.addListener(_sendAuth);
    msgSub = html.window.onMessage.listen((e) {
      if (e.origin != Uri.base.origin) return;
      final d = e.data is String ? (() { try { return jsonDecode(e.data as String); } catch (_) { return null; } })() : null;
      if (d is Map && d['type'] == 'reports-changed') LabSync.reportsChanged.value++;
    });
  }

  void _sendAuth() {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (!loaded || token == null) return;
    final focus = LabSync.openReportsFocus.value;
    frame.contentWindow?.postMessage(jsonEncode({'type': 'reports-auth', 'url': smartSlopeUrl, 'key': smartSlopePublishableKey,
      'token': token, 'focus': focus}), Uri.base.origin);
    if (focus != null) LabSync.openReportsFocus.value = null;
  }

  @override
  void dispose() {
    authSub?.cancel();
    msgSub?.cancel();
    LabSync.openReportsFocus.removeListener(_sendAuth);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(12),
        child: ClipRRect(borderRadius: BorderRadius.circular(14), child: HtmlElementView(viewType: viewType)),
      );
}
