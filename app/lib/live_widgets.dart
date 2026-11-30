import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'widgets.dart';

class BusyOverlay extends StatefulWidget {
  final int turnCount;
  final bool usesClaude;
  final bool done;
  final String title;
  final String doneTitle;
  const BusyOverlay({
    super.key,
    required this.turnCount,
    required this.usesClaude,
    required this.done,
    this.title = 'Filling the form',
    this.doneTitle = 'Form ready',
  });
  @override
  State<BusyOverlay> createState() => BusyOverlayState();
}

class BusyOverlayState extends State<BusyOverlay> {
  int _step = 0;
  final List<Timer> _timers = [];

  @override
  void initState() {
    super.initState();
    _timers.add(Timer(const Duration(milliseconds: 1400), () => _advance(1)));
    _timers.add(Timer(const Duration(seconds: 9), () => _advance(2)));
  }

  void _advance(int s) {
    if (mounted && _step < s) setState(() => _step = s);
  }

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final steps = [
      ('Reading ${widget.turnCount} turns', Icons.forum_rounded),
      (
        widget.usesClaude
            ? 'Filling fields with Claude'
            : 'Filling fields with clinic rules',
        Icons.auto_awesome_rounded,
      ),
      ('Checking safety rules', Icons.health_and_safety_rounded),
    ];
    final current = widget.done ? steps.length : _step;
    return Material(
      color: teal.withValues(alpha: 0.97),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: widget.done
                    ? const SuccessCheck(key: ValueKey('ok'), size: 96)
                    : const SizedBox(
                        key: ValueKey('spin'),
                        width: 96,
                        height: 96,
                        child: CircularProgressIndicator(
                          strokeWidth: 5,
                          color: Colors.white,
                        ),
                      ),
              ),
              const SizedBox(height: 28),
              Text(
                widget.done ? widget.doneTitle : widget.title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Usually under a minute',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.7)),
              ),
              const SizedBox(height: 28),
              for (var i = 0; i < steps.length; i++)
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 300),
                  opacity: i <= current ? 1 : 0.4,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 26,
                          height: 26,
                          child: i < current
                              ? const Icon(
                                  Icons.check_circle_rounded,
                                  color: accent,
                                  size: 26,
                                )
                              : i == current
                              ? const Padding(
                                  padding: EdgeInsets.all(3),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(
                                  steps[i].$2,
                                  color: Colors.white54,
                                  size: 22,
                                ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                steps[i].$1,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (i == 2)
                                Text(
                                  'Attribution · allergies · no invented orders',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.7),
                                    fontSize: 13,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 20),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: widget.done ? 1 : null,
                  minHeight: 6,
                  color: accent,
                  backgroundColor: Colors.white24,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class MicButton extends StatefulWidget {
  final bool active;
  final bool enabled;
  final double level;
  final String? label;
  final VoidCallback onTap;
  const MicButton({
    super.key,
    required this.active,
    required this.enabled,
    required this.level,
    required this.onTap,
    this.label,
  });
  @override
  State<MicButton> createState() => MicButtonState();
}

class MicButtonState extends State<MicButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = !widget.enabled
        ? Colors.grey.shade300
        : widget.active
        ? const Color(0xFFDC2626)
        : teal;
    return GestureDetector(
      onTap: widget.enabled ? widget.onTap : null,
      child: SizedBox(
        width: 96,
        height: 96,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => Stack(
            alignment: Alignment.center,
            children: [
              if (widget.active)
                for (final offset in [0.0, 0.5])
                  Builder(
                    builder: (_) {
                      final t = (_c.value + offset) % 1.0;
                      return Container(
                        width: 76 + 22 * t + 10 * widget.level,
                        height: 76 + 22 * t + 10 * widget.level,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: color.withValues(alpha: 0.28 * (1 - t)),
                        ),
                      );
                    },
                  ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: widget.active ? 74 + 6 * widget.level : 74,
                height: widget.active ? 74 + 6 * widget.level : 74,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: widget.enabled
                      ? LinearGradient(
                          colors: [
                            color,
                            Color.lerp(color, Colors.black, 0.15)!,
                          ],
                        )
                      : null,
                  color: widget.enabled ? null : color,
                  boxShadow: widget.enabled
                      ? [
                          BoxShadow(
                            color: color.withValues(alpha: 0.45),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ]
                      : null,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      widget.active ? Icons.stop_rounded : Icons.mic_rounded,
                      color: Colors.white,
                      size: 34,
                    ),
                    if (widget.label != null)
                      Text(
                        widget.label!,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SlideIn extends StatefulWidget {
  final Widget child;
  final Duration delay;
  final bool animate;
  const SlideIn({
    super.key,
    required this.child,
    required this.delay,
    required this.animate,
  });
  @override
  State<SlideIn> createState() => SlideInState();
}

class SlideInState extends State<SlideIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) {
      Future.delayed(widget.delay, () {
        if (mounted) _c.forward();
      });
    } else {
      _c.value = 1;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.25),
          end: Offset.zero,
        ).animate(curve),
        child: widget.child,
      ),
    );
  }
}

class TurnCard extends StatelessWidget {
  final Json turn;
  const TurnCard({super.key, required this.turn});

  @override
  Widget build(BuildContext context) {
    if (turn['status'] == 'failed') {
      return AppCard(
        margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        color: Colors.red.shade50,
        borderColor: Colors.red.shade200,
        child: Row(
          children: [
            Icon(Icons.signal_wifi_bad_rounded, color: Colors.red.shade700),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Capture gap · turn ${turn['seq']}',
                    style: TextStyle(
                      color: Colors.red.shade900,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '${speakerLabel(turn['speaker_role'])} · ${turn['error'] ?? 'Transcription failed'}',
                    style: TextStyle(color: Colors.red.shade800, fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final original = (turn['original_text'] ?? '') as String;
    final translation =
        (turn['translation_edited'] ?? turn['translation_en'] ?? '') as String;
    final isEnglish =
        turn['original_lang'] == 'en-IN' ||
        original == translation ||
        translation.isEmpty;
    final color = speakerColor(turn['speaker_role']);
    return AppCard(
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      padding: EdgeInsets.zero,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 5,
              decoration: BoxDecoration(
                color: color,
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(20),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SpeakerPill(turn['speaker_role']),
                        const Spacer(),
                        if (turn['original_lang'] != null)
                          Pill(
                            turn['original_lang'] == 'ta-IN' ? 'தமிழ்' : 'EN',
                            color: Colors.blueGrey,
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (isEnglish)
                      Text(
                        original,
                        style: const TextStyle(fontSize: 15.5, height: 1.35),
                      )
                    else
                      SourceTranslationPair(
                        original: original,
                        translation: translation,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SourceTranslationPair extends StatelessWidget {
  final String original;
  final String translation;
  const SourceTranslationPair({
    super.key,
    required this.original,
    required this.translation,
  });

  @override
  Widget build(BuildContext context) {
    Widget block(String label, String text, Color bg, IconData icon) =>
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 13, color: Colors.grey.shade600),
                  const SizedBox(width: 4),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: Colors.grey.shade600,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(text, style: const TextStyle(fontSize: 15.5, height: 1.35)),
            ],
          ),
        );
    return Column(
      children: [
        block(
          'ORIGINAL',
          original,
          const Color(0xFFF1F5F4),
          Icons.record_voice_over_rounded,
        ),
        const SizedBox(height: 6),
        block(
          'ENGLISH',
          translation,
          const Color(0xFFE9F7F3),
          Icons.translate_rounded,
        ),
      ],
    );
  }
}

class PulsingDot extends StatefulWidget {
  final bool active;
  const PulsingDot({super.key, required this.active});
  @override
  State<PulsingDot> createState() => PulsingDotState();
}

class PulsingDotState extends State<PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: widget.active
        ? Tween(begin: 0.25, end: 1.0).animate(_c)
        : const AlwaysStoppedAnimation(1),
    child: Container(
      width: 12,
      height: 12,
      decoration: const BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
      ),
    ),
  );
}
