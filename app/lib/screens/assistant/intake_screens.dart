import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../api.dart';
import '../../form_view.dart';
import '../../live_capture_screen.dart';
import '../../widgets.dart';
import 'patient_search_screen.dart';
import 'start_visit_screen.dart';

const homeRoute = '/home';

(String, Color) visitStatus(String? s) => switch (s) {
  'intake' => ('Recording intake', Colors.red.shade600),
  'intake_extracting' ||
  'consult_extracting' ||
  'extracting' => ('Filling form…', Colors.blueGrey),
  'intake_review' => ('Checking intake', amber),
  'waiting' => ('Waiting for doctor', const Color(0xFF2563EB)),
  'consulting' => ('With doctor', Colors.red.shade600),
  'review' => ('Doctor reviewing', amber),
  'signed' => ('Done', Colors.green.shade700),
  _ => ('In progress', Colors.blueGrey),
};

class NewPatientCard extends StatelessWidget {
  const NewPatientCard({super.key});
  @override
  Widget build(BuildContext context) => AppCard(
    margin: const EdgeInsets.fromLTRB(16, 14, 16, 4),
    child: Row(
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.person_add_alt_1_rounded, color: accent),
        ),
        const SizedBox(width: 14),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'New patient',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
              ),
              SizedBox(height: 2),
              Text(
                'Details will be filled from the conversation',
                style: TextStyle(color: Colors.black54, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

Widget _patientOrNew(Json enc) {
  final p = enc['patient'];
  return p is Map && p['name'] != null
      ? PatientHeader(Json.from(p), visitDate: enc['visit_date'])
      : const NewPatientCard();
}

const _intakeSteps = ['Patient', 'Consent', 'Record', 'Check form'];

Widget intakeCapture(Json enc) => LiveCaptureScreen(
  encounterId: enc['id'],
  phase: 'intake',
  title: 'Patient intake',
  language: (enc['language'] ?? 'ta-IN') as String,
  stepper: const VisitStepper(current: 2, steps: _intakeSteps),
  header: _patientOrNew(enc),
  hint:
      'Tap Start and ask the usual questions: name, age, phone, allergies, '
      'current medicines, reason for visit and vitals.',
  overlayTitle: 'Filling the intake form',
  overlayDone: 'Intake form ready',
  initialTurns: List<Json>.from(enc['turns'] ?? const []),
  onFinish: (api) => api.intakeFinish(enc['id']),
  next: (e) => IntakeFormScreen(encounterId: e['id']),
);

class AttendantHomeScreen extends StatefulWidget {
  const AttendantHomeScreen({super.key});
  @override
  State<AttendantHomeScreen> createState() => _AttendantHomeScreenState();
}

class _AttendantHomeScreenState extends State<AttendantHomeScreen> {
  List<Json>? _visits;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final v = await context.read<Api>().encounters();
      if (mounted) setState(() => _visits = v);
    } catch (_) {
      if (mounted) setState(() => _visits = const []);
    }
  }

  Future<void> _go(Widget screen) async {
    HapticFeedback.selectionClick();
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    _load();
  }

  Future<void> _open(Json v) async {
    final api = context.read<Api>();
    switch (v['status']) {
      case 'intake':
        final enc = await api.encounter(v['id']);
        await _go(intakeCapture(enc));
      case 'intake_review':
        await _go(IntakeFormScreen(encounterId: v['id']));
      default:
        if (mounted) {
          showInfo(
            context,
            '${visitStatus(v['status']).$1} — nothing to do here',
          );
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = context.watch<Api>();
    final visits = _visits;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Front desk'),
        actions: [ModeBadge(api)],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: _BigAction(
                      icon: Icons.person_add_alt_1_rounded,
                      title: 'New patient',
                      subtitle: 'First visit',
                      color: accent,
                      onTap: () => _go(const StartVisitScreen()),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _BigAction(
                      icon: Icons.person_search_rounded,
                      title: 'Existing patient',
                      subtitle: 'Search & confirm',
                      color: teal,
                      onTap: () => _go(const PatientSearchScreen()),
                    ),
                  ),
                ],
              ),
            ),
            const SectionHeader('Today', icon: Icons.today_rounded),
            if (visits == null)
              const SkeletonList(count: 3)
            else if (visits.isEmpty)
              Padding(
                padding: const EdgeInsets.all(28),
                child: Text(
                  'No visits yet today.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade600),
                ),
              )
            else
              for (final v in visits) _visitTile(v),
          ],
        ),
      ),
    );
  }

  Widget _visitTile(Json v) {
    final p = v['patient'] is Map
        ? Json.from(v['patient'])
        : <String, dynamic>{};
    final (label, color) = visitStatus(v['status']);
    final name = (p['name'] ?? 'New patient') as String;
    return AppCard(
      onTap: () => _open(v),
      child: Row(
        children: [
          Initials(name, color: p['name'] == null ? accent : teal),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
                if (v['reason'] != null)
                  Text(
                    '${v['reason']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                  ),
              ],
            ),
          ),
          Pill(label, color: color),
        ],
      ),
    );
  }
}

class _BigAction extends StatelessWidget {
  final IconData icon;
  final String title, subtitle;
  final Color color;
  final VoidCallback onTap;
  const _BigAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Material(
    color: color,
    borderRadius: BorderRadius.circular(24),
    elevation: 0,
    child: InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: onTap,
      child: Container(
        height: 150,
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: Colors.white, size: 28),
            ),
            const Spacer(),
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
            Text(
              subtitle,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.85),
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class IntakeFormScreen extends StatefulWidget {
  final String encounterId;
  const IntakeFormScreen({super.key, required this.encounterId});
  @override
  State<IntakeFormScreen> createState() => _IntakeFormScreenState();
}

class _IntakeFormScreenState extends State<IntakeFormScreen> {
  bool _saving = false;

  Future<void> _save() async {
    setState(() => _saving = true);
    HapticFeedback.mediumImpact();
    try {
      await context.read<Api>().intakeSave(widget.encounterId);
      if (!mounted) return;
      await showSuccess(
        context,
        'Sent to the doctor',
        'The patient is now in the doctor\'s queue',
      );
      if (!mounted) return;
      Navigator.of(
        context,
      ).popUntil((r) => r.settings.name == homeRoute || r.isFirst);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Check intake form'),
      actions: [ModeBadge(context.watch<Api>())],
    ),
    body: Column(
      children: [
        const VisitStepper(current: 3, steps: _intakeSteps),
        Expanded(
          child: EncounterFormView(
            encounterId: widget.encounterId,
            phase: 'intake',
            header: _patientOrNew,
            bottomBar: (enc, _) {
              final flagged = List<Json>.from(
                enc['items'] ?? const [],
              ).where((i) => i['phase'] == 'intake' && isUnresolved(i)).length;
              final filling = isFilling(enc);
              return _BottomBar(
                note: filling
                    ? 'Verifying the form with the transcript…'
                    : flagged > 0
                    ? '$flagged item(s) flagged — the doctor will confirm them'
                    : 'Check the fields, then send the patient in',
                child: PrimaryButton(
                  label: filling ? 'Verifying…' : 'Save & send to doctor',
                  icon: Icons.send_rounded,
                  busy: _saving,
                  onPressed: filling ? null : _save,
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _BottomBar extends StatelessWidget {
  final String note;
  final Widget child;
  const _BottomBar({required this.note, required this.child});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      boxShadow: softShadow,
    ),
    child: SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            note,
            style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    ),
  );
}
