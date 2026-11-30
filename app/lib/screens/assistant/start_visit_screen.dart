import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../api.dart';
import '../../widgets.dart';
import 'intake_screens.dart';

class StartVisitScreen extends StatefulWidget {
  final Json? patient;
  const StartVisitScreen({super.key, this.patient});
  @override
  State<StartVisitScreen> createState() => _StartVisitScreenState();
}

class _StartVisitScreenState extends State<StartVisitScreen> {
  String _language = 'ta-IN';
  bool _patient = false, _relative = false, _doctor = false;
  bool _relativePresent = true;
  final _manual = TextEditingController();
  bool _busy = false;

  bool get _allAgreed =>
      _patient && _doctor && (!_relativePresent || _relative);

  Future<void> _start({required bool manual}) async {
    setState(() => _busy = true);
    HapticFeedback.mediumImpact();
    try {
      final enc = await context.read<Api>().createEncounter({
        'patient_id': widget.patient?['id'],
        'doctor_id': 'u_doctor',
        'language': _language,
        'consent': {
          'patient': _patient,
          'relative': _relativePresent ? _relative : null,
          'doctor': _doctor,
        },
        if (manual) 'manual_note': _manual.text.trim(),
      });
      if (!mounted) return;
      final next = manual
          ? IntakeFormScreen(encounterId: enc['id'])
          : intakeCapture(enc);
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute(builder: (_) => next));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _consent(
    String label,
    IconData icon,
    bool v,
    ValueChanged<bool> onChanged,
  ) => SwitchListTile(
    value: v,
    onChanged: (x) {
      HapticFeedback.selectionClick();
      onChanged(x);
    },
    secondary: Icon(icon, color: v ? tealLight : Colors.grey),
    title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: Text(
      v ? 'Agreed' : 'Not yet',
      style: TextStyle(color: v ? tealLight : Colors.grey),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final api = context.watch<Api>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Consent & language'),
        actions: [ModeBadge(api)],
      ),
      body: Column(
        children: [
          const VisitStepper(current: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                widget.patient != null
                    ? PatientHeader(widget.patient!)
                    : const NewPatientCard(),
                const SectionHeader(
                  'Visit language',
                  icon: Icons.translate_rounded,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SegmentedButton<String>(
                    style: SegmentedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                    ),
                    segments: const [
                      ButtonSegment(
                        value: 'ta-IN',
                        label: Text('தமிழ் + English'),
                      ),
                      ButtonSegment(value: 'en-IN', label: Text('English')),
                    ],
                    selected: {_language},
                    onSelectionChanged: (s) =>
                        setState(() => _language = s.first),
                  ),
                ),
                const SectionHeader(
                  'Recording consent',
                  icon: Icons.verified_user_rounded,
                ),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    children: [
                      _consent(
                        'Patient agrees',
                        Icons.person_rounded,
                        _patient,
                        (v) => setState(() => _patient = v),
                      ),
                      _consent(
                        'Clinic staff agree',
                        Icons.medical_services_rounded,
                        _doctor,
                        (v) => setState(() => _doctor = v),
                      ),
                      CheckboxListTile(
                        value: _relativePresent,
                        onChanged: (v) =>
                            setState(() => _relativePresent = v ?? false),
                        secondary: const Icon(Icons.family_restroom_rounded),
                        title: const Text('Family member present'),
                      ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 250),
                        child: _relativePresent
                            ? _consent(
                                'Family member agrees',
                                Icons.family_restroom_rounded,
                                _relative,
                                (v) => setState(() => _relative = v),
                              )
                            : const SizedBox(width: double.infinity),
                      ),
                    ],
                  ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 300),
                  child: _allAgreed
                      ? const SizedBox(width: double.infinity)
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SectionHeader(
                              'Manual note (no recording)',
                              icon: Icons.edit_note_rounded,
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: TextField(
                                controller: _manual,
                                maxLines: 4,
                                decoration: const InputDecoration(
                                  hintText:
                                      'If anyone declines, type the visit note here instead.',
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: _allAgreed
                    ? PrimaryButton(
                        key: const ValueKey('rec'),
                        label: 'Enable microphone & start',
                        icon: Icons.mic_rounded,
                        busy: _busy,
                        onPressed: () => _start(manual: false),
                      )
                    : PrimaryButton(
                        key: const ValueKey('manual'),
                        label: 'Save manual note for review',
                        icon: Icons.edit_note_rounded,
                        color: Colors.blueGrey.shade700,
                        busy: _busy,
                        onPressed: () => _start(manual: true),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
