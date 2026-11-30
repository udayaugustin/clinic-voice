import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../api.dart';
import '../widgets.dart';
import 'assistant/intake_screens.dart';
import 'doctor/doctor_home_screen.dart';
import 'staff/staff_queue_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final TextEditingController _url;
  List<Json> _users = [];
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _url = TextEditingController(text: context.read<Api>().baseUrl);
    // Api notifies listeners, which is not allowed during the first build.
    WidgetsBinding.instance.addPostFrameCallback((_) => _connect());
  }

  Future<void> _connect() async {
    final api = context.read<Api>();
    api.setBaseUrl(_url.text);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await api.loadHealth();
      final users = await api.users();
      setState(() => _users = users);
    } catch (e) {
      setState(() => _error = 'Cannot reach the server at ${api.baseUrl}');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _enter(Json u) {
    HapticFeedback.selectionClick();
    context.read<Api>().login(u);
    final Widget home = switch (u['role']) {
      'assistant' => const AttendantHomeScreen(),
      'doctor' => const DoctorHomeScreen(),
      _ => const StaffQueueScreen(),
    };
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => home,
        settings: const RouteSettings(name: homeRoute),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final api = context.watch<Api>();
    final h = api.health;
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            padding: EdgeInsets.fromLTRB(
              24,
              MediaQuery.of(context).padding.top + 36,
              24,
              36,
            ),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [teal, tealLight],
              ),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(
                        Icons.graphic_eq_rounded,
                        color: Colors.white,
                        size: 30,
                      ),
                    ),
                    const Spacer(),
                    ModeBadge(api),
                  ],
                ),
                const SizedBox(height: 22),
                const Text(
                  'Clinic Voice',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Speak the visit in Tamil or English.\nThe doctor signs once. Staff get the tasks.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 15,
                    height: 1.4,
                  ),
                ),
                if (h != null) ...[
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _heroChip(
                        Icons.mic_rounded,
                        'Speech: ${h['stt_provider'] ?? (h['stt'] == true ? 'on' : 'demo')}',
                      ),
                      _heroChip(
                        Icons.auto_awesome_rounded,
                        'Drafting: ${h['llm'] == true ? 'Claude' : 'rules'}',
                      ),
                      if (h['today'] != null)
                        _heroChip(Icons.today_rounded, fmtDate(h['today'])),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 26, 24, 6),
            child: Text(
              'Who is using the app?',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
          if (_loading) ...[
            const SizedBox(height: 8),
            for (var i = 0; i < 3; i++)
              const AppCard(
                child: Row(
                  children: [
                    Skeleton(height: 48, width: 48, radius: 24),
                    SizedBox(width: 14),
                    Expanded(child: Skeleton(height: 16)),
                  ],
                ),
              ),
          ],
          if (_error != null)
            AppCard(
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              color: Colors.red.shade50,
              child: Row(
                children: [
                  Icon(Icons.cloud_off_rounded, color: Colors.red.shade700),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _error!,
                      style: TextStyle(color: Colors.red.shade900),
                    ),
                  ),
                  TextButton(onPressed: _connect, child: const Text('Retry')),
                ],
              ),
            ),
          const SizedBox(height: 8),
          for (final (i, u) in _users.indexed)
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: Duration(milliseconds: 350 + i * 120),
              curve: Curves.easeOutCubic,
              builder: (_, v, child) => Opacity(
                opacity: v,
                child: Transform.translate(
                  offset: Offset(0, 24 * (1 - v)),
                  child: child,
                ),
              ),
              child: _RoleCard(user: u, onTap: () => _enter(u)),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ExpansionTile(
              shape: const Border(),
              leading: const Icon(Icons.settings_ethernet_rounded),
              title: const Text('Server settings'),
              childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
              children: [
                TextField(
                  controller: _url,
                  decoration: const InputDecoration(labelText: 'Server URL'),
                  onSubmitted: (_) => _connect(),
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: _connect,
                    child: const Text('Connect'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _heroChip(IconData icon, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: Colors.white),
        const SizedBox(width: 6),
        Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

class _RoleCard extends StatelessWidget {
  final Json user;
  final VoidCallback onTap;
  const _RoleCard({required this.user, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final role = user['role'] as String? ?? '';
    final (icon, desc, color) = switch (role) {
      'assistant' => (
        Icons.record_voice_over_rounded,
        'Front desk · patient intake',
        tealLight,
      ),
      'doctor' => (
        Icons.medical_services_rounded,
        'Consultation · review & sign',
        const Color(0xFF2563EB),
      ),
      _ => (Icons.receipt_long_rounded, 'Appointments & billing', accent),
    };
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: color, size: 28),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user['name'] ?? '',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  desc,
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                ),
              ],
            ),
          ),
          Icon(
            Icons.arrow_forward_ios_rounded,
            size: 16,
            color: Colors.grey.shade400,
          ),
        ],
      ),
    );
  }
}
