import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'api.dart';

const teal = Color(0xFF0B5D57);
const tealLight = Color(0xFF14877E);
const accent = Color(0xFFE07A3F);
const amber = Color(0xFFB45309);
const amberBg = Color(0xFFFFF6E8);
const ink = Color(0xFF0F1F1E);
const canvas = Color(0xFFF3F6F5);

final softShadow = [
  BoxShadow(
    color: teal.withValues(alpha: 0.06),
    blurRadius: 18,
    offset: const Offset(0, 6),
  ),
  BoxShadow(
    color: Colors.black.withValues(alpha: 0.03),
    blurRadius: 4,
    offset: const Offset(0, 1),
  ),
];

String speakerLabel(String? role) => switch (role) {
  'doctor' => 'Doctor',
  'attendant' => 'Attendant',
  'patient' => 'Patient',
  'relative' => 'Relative',
  _ => 'Unknown',
};

IconData speakerIcon(String? role) => switch (role) {
  'doctor' => Icons.medical_services_rounded,
  'attendant' => Icons.support_agent_rounded,
  'patient' => Icons.person_rounded,
  'relative' => Icons.family_restroom_rounded,
  _ => Icons.help_outline_rounded,
};

Color speakerColor(String? role) => switch (role) {
  'doctor' => const Color(0xFF2563EB),
  'attendant' => const Color(0xFFE07A3F),
  'patient' => tealLight,
  'relative' => const Color(0xFF8B5CF6),
  _ => Colors.blueGrey,
};

String fmtDate(String? iso) {
  if (iso == null || iso.isEmpty) return '—';
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  // Date-only strings are wall dates; full timestamps are shown in IST.
  final day = iso.length <= 10
      ? d
      : d.toUtc().add(const Duration(hours: 5, minutes: 30));
  return DateFormat('d MMM yyyy').format(day);
}

String fmtSlot(String? iso) {
  if (iso == null) return '—';
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  // Clinic runs on IST regardless of the device's zone or the server's UTC output.
  final ist = d.toUtc().add(const Duration(hours: 5, minutes: 30));
  return DateFormat('d MMM · HH:mm').format(ist);
}

void showError(BuildContext context, Object e) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Row(
        children: [
          const Icon(Icons.error_outline, color: Colors.white),
          const SizedBox(width: 10),
          Expanded(child: Text(e.toString())),
        ],
      ),
      backgroundColor: Colors.red.shade700,
    ),
  );
}

void showInfo(BuildContext context, String msg) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(behavior: SnackBarBehavior.floating, content: Text(msg)),
  );
}

Future<void> showSuccess(
  BuildContext context,
  String title, [
  String? subtitle,
]) {
  return showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'success',
    barrierColor: Colors.black26,
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (ctx, _, _) {
      Future.delayed(const Duration(milliseconds: 1400), () {
        if (ctx.mounted && Navigator.of(ctx).canPop()) Navigator.of(ctx).pop();
      });
      return Center(
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: 260,
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(28),
              boxShadow: softShadow,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SuccessCheck(),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
    transitionBuilder: (_, anim, _, child) => ScaleTransition(
      scale: CurvedAnimation(parent: anim, curve: Curves.easeOutBack),
      child: FadeTransition(opacity: anim, child: child),
    ),
  );
}

class SuccessCheck extends StatefulWidget {
  final double size;
  const SuccessCheck({super.key, this.size = 84});
  @override
  State<SuccessCheck> createState() => _SuccessCheckState();
}

class _SuccessCheckState extends State<SuccessCheck>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..forward();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, _) => SizedBox(
      width: widget.size,
      height: widget.size,
      child: CustomPaint(painter: _CheckPainter(_c.value)),
    ),
  );
}

class _CheckPainter extends CustomPainter {
  final double t;
  _CheckPainter(this.t);
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final circleT = Curves.easeOut.transform((t / 0.5).clamp(0, 1));
    canvas.drawCircle(c, r * circleT, Paint()..color = tealLight);
    final checkT = ((t - 0.45) / 0.55).clamp(0.0, 1.0);
    if (checkT <= 0) return;
    final p1 = Offset(size.width * 0.28, size.height * 0.52);
    final p2 = Offset(size.width * 0.44, size.height * 0.67);
    final p3 = Offset(size.width * 0.73, size.height * 0.37);
    final path = Path()..moveTo(p1.dx, p1.dy);
    final first = (checkT / 0.4).clamp(0.0, 1.0);
    path.lineTo(
      p1.dx + (p2.dx - p1.dx) * first,
      p1.dy + (p2.dy - p1.dy) * first,
    );
    if (checkT > 0.4) {
      final second = ((checkT - 0.4) / 0.6).clamp(0.0, 1.0);
      path.lineTo(
        p2.dx + (p3.dx - p2.dx) * second,
        p2.dy + (p3.dy - p2.dy) * second,
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * 0.08
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.t != t;
}

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets margin;
  final EdgeInsets padding;
  final Color? color;
  final Color? borderColor;
  final VoidCallback? onTap;
  const AppCard({
    super.key,
    required this.child,
    this.margin = const EdgeInsets.fromLTRB(16, 0, 16, 12),
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.borderColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => Container(
    margin: margin,
    decoration: BoxDecoration(
      color: color ?? Colors.white,
      borderRadius: BorderRadius.circular(20),
      boxShadow: softShadow,
      border: borderColor != null
          ? Border.all(color: borderColor!, width: 1.2)
          : null,
    ),
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

class PrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool busy;
  final Color? color;
  const PrimaryButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.busy = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: 56,
    child: FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: color ?? teal,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      onPressed: busy ? null : onPressed,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: busy
            ? const SizedBox(
                key: ValueKey('busy'),
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Colors.white,
                ),
              )
            : Row(
                key: ValueKey(label),
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[Icon(icon), const SizedBox(width: 10)],
                  Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
                ],
              ),
      ),
    ),
  );
}

class Pill extends StatelessWidget {
  final String text;
  final Color color;
  final bool filled;
  final IconData? icon;
  const Pill(
    this.text, {
    super.key,
    this.color = teal,
    this.filled = false,
    this.icon,
  });
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: filled ? color : color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 13, color: filled ? Colors.white : color),
          const SizedBox(width: 4),
        ],
        Text(
          text,
          style: TextStyle(
            color: filled ? Colors.white : color,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.3,
          ),
        ),
      ],
    ),
  );
}

class SpeakerPill extends StatelessWidget {
  final String? role;
  const SpeakerPill(this.role, {super.key});
  @override
  Widget build(BuildContext context) => Pill(
    speakerLabel(role),
    color: speakerColor(role),
    icon: speakerIcon(role),
  );
}

class ModeBadge extends StatelessWidget {
  final Api api;
  const ModeBadge(this.api, {super.key});
  @override
  Widget build(BuildContext context) {
    final h = api.health;
    if (h == null) return const SizedBox.shrink();
    final demo = h['mode'] == 'demo';
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: demo ? accent : Colors.white.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                demo ? Icons.science_rounded : Icons.bolt_rounded,
                size: 14,
                color: Colors.white,
              ),
              const SizedBox(width: 4),
              Text(
                demo ? 'DEMO' : 'LIVE',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final IconData? icon;
  const SectionHeader(this.title, {super.key, this.trailing, this.icon});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
    child: Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 16, color: Colors.grey.shade600),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Text(
            title.toUpperCase(),
            style: TextStyle(
              fontSize: 12,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w800,
              color: Colors.grey.shade600,
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class Initials extends StatelessWidget {
  final String name;
  final double size;
  final Color color;
  const Initials(this.name, {super.key, this.size = 44, this.color = teal});
  @override
  Widget build(BuildContext context) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    final text = parts.isEmpty
        ? '?'
        : parts.take(2).map((p) => p[0].toUpperCase()).join();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [color, Color.lerp(color, accent, 0.35)!],
        ),
        shape: BoxShape.circle,
      ),
      child: Text(
        text,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: size * 0.36,
        ),
      ),
    );
  }
}

String patientFacts(Json p) => [
  if (p['age'] != null) '${p['age']} yrs',
  if (p['gender'] != null && '${p['gender']}'.isNotEmpty) '${p['gender']}',
  if (p['dob'] != null) 'DOB ${fmtDate(p['dob'])}',
  if (p['mrn'] != null) 'MRN ${p['mrn']}',
].join('  ·  ');

class PatientHeader extends StatelessWidget {
  final Json patient;
  final String? visitDate;
  const PatientHeader(this.patient, {super.key, this.visitDate});
  @override
  Widget build(BuildContext context) => AppCard(
    margin: const EdgeInsets.fromLTRB(16, 14, 16, 4),
    child: Row(
      children: [
        Hero(
          tag: 'patient-${patient['id']}',
          child: Initials(patient['name'] ?? '', size: 48),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                patient['name'] ?? '',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                patientFacts(patient),
                style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
              ),
              if (visitDate != null)
                Text(
                  'Visit ${fmtDate(visitDate)}',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String text;
  const EmptyState(this.icon, this.text, {super.key});
  @override
  Widget build(BuildContext context) => ListView(
    children: [
      const SizedBox(height: 110),
      Center(
        child: Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: teal.withValues(alpha: 0.07),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 44, color: teal.withValues(alpha: 0.6)),
        ),
      ),
      const SizedBox(height: 14),
      Center(
        child: Text(
          text,
          style: TextStyle(color: Colors.grey.shade600, fontSize: 15),
        ),
      ),
    ],
  );
}

class Skeleton extends StatefulWidget {
  final double height;
  final double? width;
  final double radius;
  const Skeleton({super.key, this.height = 14, this.width, this.radius = 8});
  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, _) => Container(
      height: widget.height,
      width: widget.width,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(widget.radius),
        gradient: LinearGradient(
          begin: Alignment(-1 + 3 * _c.value - 1, 0),
          end: Alignment(-1 + 3 * _c.value, 0),
          colors: const [
            Color(0xFFE8EEED),
            Color(0xFFF6F9F8),
            Color(0xFFE8EEED),
          ],
        ),
      ),
    ),
  );
}

class SkeletonList extends StatelessWidget {
  final int count;
  const SkeletonList({super.key, this.count = 4});
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.only(top: 14),
    // Used inside other scroll views, so it must size itself.
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    children: [
      for (var i = 0; i < count; i++)
        AppCard(
          child: Row(
            children: [
              const Skeleton(height: 44, width: 44, radius: 22),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Skeleton(height: 14, width: 120 + (i % 3) * 30.0),
                    const SizedBox(height: 8),
                    const Skeleton(height: 12),
                  ],
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

/// Step indicator for the visit flow.
class VisitStepper extends StatelessWidget {
  final int current;
  final List<String> steps;
  const VisitStepper({
    super.key,
    required this.current,
    this.steps = const ['Identify', 'Consent', 'Record', 'Check form'],
  });
  List<String> get _steps => steps;

  @override
  Widget build(BuildContext context) => Container(
    color: Colors.white,
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    child: Row(
      children: [
        for (var i = 0; i < _steps.length; i++) ...[
          _dot(i),
          if (i < _steps.length - 1)
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 400),
                height: 3,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: i < current ? tealLight : Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
        ],
      ],
    ),
  );

  Widget _dot(int i) {
    final done = i < current;
    final active = i == current;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          width: active ? 28 : 24,
          height: active ? 28 : 24,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done ? tealLight : (active ? accent : Colors.grey.shade200),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.35),
                      blurRadius: 10,
                    ),
                  ]
                : null,
          ),
          child: Center(
            child: done
                ? const Icon(Icons.check, size: 15, color: Colors.white)
                : Text(
                    '${i + 1}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: active ? Colors.white : Colors.grey.shade600,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _steps[i],
          style: TextStyle(
            fontSize: 11,
            fontWeight: active ? FontWeight.w800 : FontWeight.w500,
            color: active ? ink : Colors.grey.shade600,
          ),
        ),
      ],
    );
  }
}

/// Animated bars driven by the recorder's amplitude (0..1).
class Waveform extends StatefulWidget {
  final double level;
  final bool active;
  final Color color;
  const Waveform({
    super.key,
    required this.level,
    required this.active,
    this.color = Colors.white,
  });
  @override
  State<Waveform> createState() => _WaveformState();
}

class _WaveformState extends State<Waveform>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, _) => CustomPaint(
      size: const Size(double.infinity, 36),
      painter: _WavePainter(
        _c.value,
        widget.active ? widget.level : 0,
        widget.color,
      ),
    ),
  );
}

class _WavePainter extends CustomPainter {
  final double t, level;
  final Color color;
  _WavePainter(this.t, this.level, this.color);
  @override
  void paint(Canvas canvas, Size size) {
    const bars = 32;
    final w = size.width / (bars * 1.6);
    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w;
    for (var i = 0; i < bars; i++) {
      final phase = (i / bars) * math.pi * 4 + t * math.pi * 2;
      final idle = 0.08 + 0.04 * math.sin(phase);
      final h =
          (idle + level * (0.5 + 0.5 * math.sin(phase * 1.3).abs())) *
          size.height;
      final x = (i + 0.5) * size.width / bars;
      canvas.drawLine(
        Offset(x, size.height / 2 - h / 2),
        Offset(x, size.height / 2 + h / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => true;
}

class ActionStatusTile extends StatelessWidget {
  final Json action;
  final VoidCallback? onRetry;
  const ActionStatusTile(this.action, {super.key, this.onRetry});
  @override
  Widget build(BuildContext context) {
    final status = action['status'] as String? ?? 'pending';
    final kind = action['kind'] as String? ?? '';
    final (label, dest, kindIcon) = switch (kind) {
      'note' => (
        'Signed note',
        'Saved to patient record',
        Icons.description_rounded,
      ),
      'followup' => (
        'Follow-up task',
        'Sent to front desk',
        Icons.event_rounded,
      ),
      'billing' => (
        'Billing draft',
        'Sent to front desk',
        Icons.receipt_long_rounded,
      ),
      _ => (kind, '', Icons.task_alt),
    };
    final (statusLabel, color, statusIcon) = switch (status) {
      'done' => ('Done', Colors.green.shade700, Icons.check_rounded),
      'failed' => ('Failed', Colors.red.shade700, Icons.error_outline_rounded),
      _ => ('Pending', amber, Icons.schedule_rounded),
    };
    final attempts = (action['attempts'] ?? 0) as int;
    final error = action['error'] as String?;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(kindIcon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        label,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Pill(statusLabel, color: color, icon: statusIcon),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (dest.isNotEmpty && status == 'done') dest,
                    if (attempts > 0) 'Attempt $attempts',
                  ].join(' · '),
                  style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
                ),
                if (error != null && status != 'done')
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      error,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Colors.red.shade700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (status != 'done' && onRetry != null)
            FilledButton.tonalIcon(
              onPressed: onRetry,
              icon: const Icon(Icons.replay_rounded, size: 18),
              label: const Text('Retry'),
            ),
        ],
      ),
    );
  }
}
