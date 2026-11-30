import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../api.dart';
import '../../widgets.dart';
import 'start_visit_screen.dart';

class PatientSearchScreen extends StatefulWidget {
  const PatientSearchScreen({super.key});
  @override
  State<PatientSearchScreen> createState() => _PatientSearchScreenState();
}

class _PatientSearchScreenState extends State<PatientSearchScreen> {
  final _q = TextEditingController();
  List<Json>? _results;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _search('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _search(String q) async {
    try {
      final r = await context.read<Api>().patients(q);
      if (mounted) setState(() => _results = r);
    } catch (e) {
      if (mounted) {
        setState(() => _results = []);
        showError(context, e);
      }
    }
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(q));
  }

  Future<void> _confirm(Json p) async {
    HapticFeedback.selectionClick();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _IdentityCheckSheet(patient: p),
    );
    if (ok == true && mounted) {
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => StartVisitScreen(patient: p)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = context.watch<Api>();
    final results = _results;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Existing patient'),
        actions: [ModeBadge(api)],
      ),
      body: Column(
        children: [
          const VisitStepper(current: 0),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: TextField(
              controller: _q,
              onChanged: _onChanged,
              style: const TextStyle(fontSize: 16),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: 'Search name, phone or MRN',
              ),
            ),
          ),
          Expanded(
            child: results == null
                ? const SkeletonList()
                : RefreshIndicator(
                    onRefresh: () => _search(_q.text),
                    child: results.isEmpty
                        ? const EmptyState(
                            Icons.person_search_rounded,
                            'No patients found',
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.only(top: 8, bottom: 24),
                            itemCount: results.length,
                            itemBuilder: (_, i) {
                              final p = results[i];
                              return AppCard(
                                onTap: () => _confirm(p),
                                child: Row(
                                  children: [
                                    Hero(
                                      tag: 'patient-${p['id']}',
                                      child: Initials(p['name'] ?? ''),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            p['name'] ?? '',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 16,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'DOB ${fmtDate(p['dob'])}  ·  ${p['phone'] ?? ''}',
                                            style: TextStyle(
                                              color: Colors.grey.shade600,
                                              fontSize: 13,
                                            ),
                                          ),
                                          Text(
                                            'MRN ${p['mrn'] ?? ''}',
                                            style: TextStyle(
                                              color: Colors.grey.shade500,
                                              fontSize: 12,
                                            ),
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
                            },
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _IdentityCheckSheet extends StatefulWidget {
  final Json patient;
  const _IdentityCheckSheet({required this.patient});
  @override
  State<_IdentityCheckSheet> createState() => _IdentityCheckSheetState();
}

class _IdentityCheckSheetState extends State<_IdentityCheckSheet> {
  bool _name = false, _dob = false, _phone = false;

  Widget _check(
    String label,
    String value,
    IconData icon,
    bool v,
    ValueChanged<bool> onChanged,
  ) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: v ? tealLight.withValues(alpha: 0.08) : const Color(0xFFF6F8F8),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: v ? tealLight : Colors.transparent,
          width: 1.4,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          HapticFeedback.selectionClick();
          onChanged(!v);
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(icon, color: v ? tealLight : Colors.grey),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                      ),
                    ),
                    Text(
                      value,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: Icon(
                  v ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
                  key: ValueKey(v),
                  color: v ? tealLight : Colors.grey.shade400,
                  size: 28,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.patient;
    final ok = _name && (_dob || _phone);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Confirm two identifiers',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'Ask the patient. Tap each detail they confirm.',
              style: TextStyle(color: Colors.grey.shade600),
            ),
            const SizedBox(height: 16),
            _check(
              'Full name',
              p['name'] ?? '',
              Icons.badge_rounded,
              _name,
              (v) => setState(() => _name = v),
            ),
            _check(
              'Date of birth',
              fmtDate(p['dob']),
              Icons.cake_rounded,
              _dob,
              (v) => setState(() => _dob = v),
            ),
            _check(
              'Phone',
              p['phone'] ?? '',
              Icons.phone_rounded,
              _phone,
              (v) => setState(() => _phone = v),
            ),
            const SizedBox(height: 8),
            PrimaryButton(
              label: ok ? 'Identity confirmed' : 'Name + DOB or phone needed',
              icon: Icons.verified_user_rounded,
              onPressed: ok ? () => Navigator.pop(context, true) : null,
            ),
          ],
        ),
      ),
    );
  }
}
