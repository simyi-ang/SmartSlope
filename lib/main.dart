import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'ai_insights_page.dart';
import 'digital_twin_page.dart';
import 'monitoring_page.dart';
import 'alerts_page.dart';
import 'command_dashboard_page.dart';
import 'report_center_page.dart';
import 'prediction_panel.dart';
import 'visitor_demo_page.dart';
import 'reports_map_page.dart';
import 'lab_sync.dart';
import 'smartslope_operations.dart' show sampleTimestamp;

const smartSlopeDeviceId = 'smartslope-01';
const smartSlopeUrl = 'https://fvtlwwowqkgwfyohaolz.supabase.co';
const smartSlopePublishableKey =
    'sb_publishable_3j47NwiZDG1JVzr7wqSEDA_tLKk3fDH';

// Never put service-role, device, or Groq API secrets into Flutter.
const dashboardAccent = Color(0xFF6544C5);
const dashboardBackground = Color(0xFFF1EFF9);
const dashboardCard = Color(0xFFFDFBFF);
const dashboardMuted = Color(0xFF7C7E90);
const dashboardInk = Color(0xFF29283B);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Capture the recovery link before the SDK processes its URL fragments.
  final recoveryLink =
      Uri.base.fragment.contains('type=recovery') ||
          Uri.base.queryParameters['type'] == 'recovery';
  await Supabase.initialize(
    url: smartSlopeUrl,
    publishableKey: smartSlopePublishableKey,
  );
  runApp(SmartSlopeApp(initialRecovery: recoveryLink));
}

class SmartSlopeApp extends StatelessWidget {
  const SmartSlopeApp({super.key, this.initialRecovery = false});

  final bool initialRecovery;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'SmartSlope · IoT Control Center',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: dashboardBackground,
      colorScheme: ColorScheme.fromSeed(
        seedColor: dashboardAccent,
        brightness: Brightness.light,
        surface: dashboardCard,
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        shadowColor: const Color(0x246A50AF),
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
          side: const BorderSide(color: Color(0xFFEDE9F6)),
        ),
      ),
      visualDensity: VisualDensity.compact,
      chipTheme: ChipThemeData(
        side: const BorderSide(color: Color(0xFFE2DCEF)),
        selectedColor: const Color(0xFFE4DBFF),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      appBarTheme: const AppBarTheme(
        toolbarHeight: 54,
        backgroundColor: Color(0xFFFDFBFF),
        foregroundColor: dashboardInk,
      ),
    ),
    home: AuthGate(initialRecovery: initialRecovery),
  );
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key, this.initialRecovery = false});

  final bool initialRecovery;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late bool signedIn;
  late bool recovering;
  late final StreamSubscription<AuthState> authSubscription;

  @override
  void initState() {
    super.initState();
    final auth = Supabase.instance.client.auth;
    signedIn = auth.currentSession != null;
    recovering = widget.initialRecovery;
    authSubscription = auth.onAuthStateChange.listen(
          (state) {
        if (!mounted) return;
        setState(() {
          signedIn = state.session != null;
          if (state.event == AuthChangeEvent.passwordRecovery) {
            recovering = true;
          } else if (state.event == AuthChangeEvent.signedOut) {
            recovering = false;
          }
        });
      },
      onError: (Object error, StackTrace stack) {
        debugPrint('Supabase auth listener error: $error');
      },
    );
  }

  @override
  void dispose() {
    authSubscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => recovering
      ? SmartSlopePasswordUpdate(
    onFinished: () {
      if (mounted) setState(() => recovering = false);
    },
  )
      : signedIn
      ? const SmartSlopeShell()
      : const SmartSlopeLogin();
}

enum _AuthMode { login, register, recover }

String? passwordValidation(String value) {
  if (value.length < 8 ||
      !RegExp(r'[a-z]').hasMatch(value) ||
      !RegExp(r'[A-Z]').hasMatch(value) ||
      !RegExp(r'\d').hasMatch(value)) {
    return 'Use at least 8 characters with uppercase, lowercase and a number.';
  }
  return null;
}

class SmartSlopeLogin extends StatefulWidget {
  const SmartSlopeLogin({super.key});

  @override
  State<SmartSlopeLogin> createState() => _SmartSlopeLoginState();
}

class _SmartSlopeLoginState extends State<SmartSlopeLogin> {
  final email = TextEditingController();
  final password = TextEditingController();
  final confirmPassword = TextEditingController();
  _AuthMode mode = _AuthMode.login;
  bool busy = false;
  bool showPassword = false;
  String? error;
  String? message;

  void switchMode(_AuthMode next) {
    setState(() {
      mode = next;
      busy = false;
      error = null;
      message = null;
      password.clear();
      confirmPassword.clear();
    });
  }

  Future<void> submit() async {
    final userEmail = email.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(userEmail)) {
      setState(() => error = 'Please enter a valid email address.');
      return;
    }
    if (mode != _AuthMode.recover && password.text.isEmpty) {
      setState(() => error = 'Please enter your password.');
      return;
    }
    if (mode == _AuthMode.register) {
      final issue = passwordValidation(password.text);
      if (issue != null) {
        setState(() => error = issue);
        return;
      }
      if (password.text != confirmPassword.text) {
        setState(() => error = 'The confirmation password does not match.');
        return;
      }
    }

    setState(() {
      busy = true;
      error = null;
      message = null;
    });
    try {
      final auth = Supabase.instance.client.auth;
      final current = Uri.base;
      // For Flutter Web, this must be in Supabase Auth's redirect allow-list.
      final redirect = current.scheme == 'https' || current.scheme == 'http'
          ? current.origin
          : null;

      switch (mode) {
        case _AuthMode.login:
          await auth.signInWithPassword(
            email: userEmail,
            password: password.text,
          );
          break;
        case _AuthMode.register:
          final result = await auth.signUp(
            email: userEmail,
            password: password.text,
            emailRedirectTo: redirect,
          );
          if (mounted) {
            setState(() {
              mode = _AuthMode.login;
              message = result.session == null
                  ? 'Registration submitted. Check your email, confirm the account, then sign in.'
                  : 'Account created successfully. You are signing in.';
              password.clear();
              confirmPassword.clear();
            });
          }
          break;
        case _AuthMode.recover:
          await auth.resetPasswordForEmail(userEmail, redirectTo: redirect);
          if (mounted) {
            setState(() {
              mode = _AuthMode.login;
              message =
              'If this email has an account, you will receive a password-reset link.';
            });
          }
          break;
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
              () => error = 'The request could not be completed. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    confirmPassword.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final registering = mode == _AuthMode.register;
    final recovering = mode == _AuthMode.recover;
    final title = recovering
        ? 'Reset your password'
        : registering
        ? 'Create an account'
        : 'Welcome back';
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF9F6FD), Color(0xFFF1EBFC), Color(0xFFF8E6E6)],
          ),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 450),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(30),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircleAvatar(
                        radius: 29,
                        backgroundColor: Color(0xFFEAE3FF),
                        child: Icon(
                          Icons.terrain,
                          size: 32,
                          color: dashboardAccent,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'SmartSlope',
                        style: TextStyle(
                          fontSize: 29,
                          color: dashboardInk,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Text(
                        'Slope Monitoring • Intelligent Dashboard',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: dashboardMuted),
                      ),
                      const SizedBox(height: 24),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (recovering)
                        const Text(
                          'We will email you a secure recovery link.',
                          style: TextStyle(color: dashboardMuted),
                        ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: email,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(
                          labelText: 'Email address',
                          prefixIcon: Icon(Icons.mail_outline),
                          border: OutlineInputBorder(),
                        ),
                      ),
                      if (!recovering) ...[
                        const SizedBox(height: 13),
                        TextField(
                          controller: password,
                          obscureText: !showPassword,
                          autofillHints: [
                            registering
                                ? AutofillHints.newPassword
                                : AutofillHints.password,
                          ],
                          onSubmitted: (_) {
                            if (!busy && !registering) submit();
                          },
                          decoration: InputDecoration(
                            labelText: 'Password',
                            prefixIcon: const Icon(Icons.lock_outline),
                            border: const OutlineInputBorder(),
                            suffixIcon: IconButton(
                              tooltip: showPassword
                                  ? 'Hide password'
                                  : 'Show password',
                              icon: Icon(
                                showPassword
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                              ),
                              onPressed: () =>
                                  setState(() => showPassword = !showPassword),
                            ),
                          ),
                        ),
                      ],
                      if (registering) ...[
                        const SizedBox(height: 13),
                        TextField(
                          controller: confirmPassword,
                          obscureText: !showPassword,
                          decoration: const InputDecoration(
                            labelText: 'Confirm password',
                            prefixIcon: Icon(Icons.verified_user_outlined),
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          '8+ characters, uppercase, lowercase and number.',
                          style: TextStyle(color: dashboardMuted, fontSize: 12),
                        ),
                      ],
                      if (error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          error!,
                          style: const TextStyle(color: Color(0xFFC13F56)),
                        ),
                      ],
                      if (message != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          message!,
                          style: const TextStyle(color: Color(0xFF287E66)),
                        ),
                      ],
                      const SizedBox(height: 22),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: busy ? null : submit,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(
                              busy
                                  ? 'Please wait...'
                                  : recovering
                                  ? 'Send reset link'
                                  : registering
                                  ? 'Register'
                                  : 'Open dashboard',
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (mode == _AuthMode.login) ...[
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => switchMode(_AuthMode.recover),
                          child: const Text('Forgot password?'),
                        ),
                        Wrap(   // wraps on narrow phones instead of overflowing
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Text('New to SmartSlope?'),
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () => switchMode(_AuthMode.register),
                              child: const Text('Create account'),
                            ),
                          ],
                        ),
                        TextButton.icon(
                          onPressed: busy
                              ? null
                              : () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const VisitorDemoPage(),
                            ),
                          ),
                          icon: const Icon(Icons.visibility_outlined),
                          label: const Text('View read-only demonstration'),
                        ),
                      ] else
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => switchMode(_AuthMode.login),
                          child: const Text('Back to login'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SmartSlopePasswordUpdate extends StatefulWidget {
  const SmartSlopePasswordUpdate({super.key, required this.onFinished});

  final VoidCallback onFinished;

  @override
  State<SmartSlopePasswordUpdate> createState() =>
      _SmartSlopePasswordUpdateState();
}

class _SmartSlopePasswordUpdateState extends State<SmartSlopePasswordUpdate> {
  final password = TextEditingController();
  final confirmation = TextEditingController();
  bool busy = false;
  String? error;

  Future<void> savePassword() async {
    final validation = passwordValidation(password.text);
    if (validation != null || password.text != confirmation.text) {
      setState(() => error = validation ?? 'Passwords do not match.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final auth = Supabase.instance.client.auth;
      if (auth.currentSession == null) {
        throw AuthException('Recovery link expired. Request a new link.');
      }
      await auth.updateUser(UserAttributes(password: password.text));
      await auth.signOut(); // Require login with the new password.
      widget.onFinished();
    } on AuthException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Could not update password. Retry.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    password.dispose();
    confirmation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFFF8F5FD), Color(0xFFF4E8F2)],
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 450),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.lock_reset,
                    size: 48,
                    color: dashboardAccent,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Set New Password',
                    style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    controller: password,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'New password',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirmation,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Confirm new password',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(error!, style: const TextStyle(color: Colors.red)),
                  ],
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: busy ? null : savePassword,
                    child: Text(busy ? 'Saving...' : 'Save new password'),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                      await Supabase.instance.client.auth.signOut();
                      widget.onFinished();
                    },
                    child: const Text('Back to login'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class SmartSlopeShell extends StatefulWidget {
  const SmartSlopeShell({super.key});

  @override
  State<SmartSlopeShell> createState() => _SmartSlopeShellState();
}

class _SmartSlopeShellState extends State<SmartSlopeShell> {
  late final Stream<List<Map<String, dynamic>>> stream;
  late final Stream<List<Map<String, dynamic>>> aiStream;
  Timer? clockTimer;
  int tab = 0;

  @override
  void initState() {
    super.initState();
    LabSync.openReportsFocus.addListener(_openReports);
    // A single stream feeds the live dashboard and the AI insights screen.
    // Realtime publication and appropriate RLS SELECT policy are required.
    stream = Supabase.instance.client
        .from('slope_readings')
        .stream(primaryKey: ['id'])
        .eq('device_id', smartSlopeDeviceId)
        .order('created_at', ascending: false)
        .limit(180);
    // Separate low-frequency AI results; do not confuse them with ESP32 risk_level.
    aiStream = Supabase.instance.client
        .from('ai_risk_assessments')
        .stream(primaryKey: ['id'])
        .eq('device_id', smartSlopeDeviceId)
        .order('evaluated_at', ascending: false)
        .limit(1);
    clockTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) setState(() {});
    });
  }

  // The twin's "📸 public reports – open map" badge switches to Tab 2 (public reports map).
  void _openReports() { if (LabSync.openReportsFocus.value != null && mounted) setState(() { tab = 6; }); }

  @override
  void dispose() {
    clockTimer?.cancel();
    LabSync.openReportsFocus.removeListener(_openReports);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 960;
    const navLabels = [
      'Dashboard',
      '3D Twin',
      'Monitoring',
      'Alerts',
      'AI Insights',
      'Reports',
      'Public reports',
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.landscape_outlined, color: dashboardAccent),
            SizedBox(width: 10),
            Flexible(
              child: Text(
                'SmartSlope',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        actions: [
          if (wide)
            for (var index = 0; index < navLabels.length; index++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: tab == index
                        ? const Color(0xFFEAE3FB)
                        : Colors.transparent,
                    foregroundColor: tab == index
                        ? dashboardAccent
                        : dashboardInk,
                  ),
                  onPressed: () => setState(() => tab = index),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        const [
                          Icons.home_outlined,
                          Icons.view_in_ar_outlined,
                          Icons.monitor_heart_outlined,
                          Icons.notifications_none,
                          Icons.auto_awesome_outlined,
                          Icons.description_outlined,
                          Icons.campaign_outlined,
                        ][index],
                        size: 17,
                      ),
                      const SizedBox(width: 6),
                      Text(navLabels[index]),
                    ],
                  ),
                ),
              ),
          Tooltip(
            message:
            Supabase.instance.client.auth.currentUser?.email ?? 'Signed in',
            child: const CircleAvatar(
              radius: 16,
              backgroundColor: Color(0xFFEAE3FB),
              child: Icon(
                Icons.person_outline,
                size: 20,
                color: dashboardAccent,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () => Supabase.instance.client.auth.signOut(),
          ),
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF8F5FD), Color(0xFFF5F1FC), Color(0xFFF8EFF1)],
          ),
        ),
        child: StreamBuilder<List<Map<String, dynamic>>>(
          stream: stream,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Cannot read slope_readings. Check RLS and Realtime.\n${snapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final rows = List<Map<String, dynamic>>.from(snapshot.data!)
              ..sort((a, b) {
                return sampleTimestamp(b).compareTo(sampleTimestamp(a));
              });
            return StreamBuilder<List<Map<String, dynamic>>>(
              stream: aiStream,
              builder: (context, aiSnapshot) {
                // No AI row is not a sensor-data error. Show PENDING instead.
                final ai = aiSnapshot.hasData && aiSnapshot.data!.isNotEmpty
                    ? aiSnapshot.data!.first
                    : null;
                return switch (tab) {
                  0 => CommandDashboardPage(
                    rows: rows,
                    aiAssessment: ai,
                    onOpenTwin: () => setState(() => tab = 1),
                    onOpenReports: () => setState(() => tab = 5),
                    onOpenAi: () => setState(() => tab = 4),
                  ),
                  1 => DigitalTwinPage(rows: rows, aiAssessment: ai),
                  2 =>
                  rows.isNotEmpty
                      ? MonitoringPage(rows: rows)
                      : const Center(
                    child: Text(
                      'OFFLINE · No readable sensor samples. Turn on the ESP32 for live monitoring.',
                    ),
                  ),
                  3 => const AlertsPage(deviceId: smartSlopeDeviceId),
                  4 =>
                  rows.isNotEmpty
                      ? AiInsightsPage(rows: rows, aiAssessment: ai)
                      : ListView(
                    children: [
                      Padding(
                        padding: EdgeInsets.all(12),
                        child: PredictionPanel(),
                      ),
                      ListTile(
                        title: Text('Groq explanation pending'),
                        subtitle: Text(
                          'No actual sensor readings are currently accessible.',
                        ),
                      ),
                    ],
                  ),
                  6 => const ReportsMapPage(),
                  _ => ReportCenterPage(rows: rows),
                };
              },
            );
          },
        ),
      ),
      bottomNavigationBar: wide
          ? null
          : SizedBox(
        height: 74,
        child: Material(
          color: const Color(0xFFFEFCFF),
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (var index = 0; index < navLabels.length; index++)
                InkWell(
                  onTap: () => setState(() => tab = index),
                  child: SizedBox(
                    width: 116,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          const [
                            Icons.dashboard_outlined,
                            Icons.terrain_outlined,
                            Icons.sensors_outlined,
                            Icons.warning_amber_outlined,
                            Icons.psychology_outlined,
                            Icons.analytics_outlined,
                            Icons.campaign_outlined,   // 7th page: Public reports (was missing → RangeError on narrow screens)
                          ][index],
                          size: 22,
                          color: index == tab
                              ? dashboardAccent
                              : dashboardMuted,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          navLabels[index],
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: index == tab
                                ? FontWeight.w800
                                : FontWeight.w500,
                            color: index == tab
                                ? dashboardAccent
                                : dashboardMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}