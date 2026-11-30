import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';

import '../../api.dart';
import '../../audio/audio_bytes.dart';
import '../../widgets.dart';
import 'sent_screen.dart';

enum _Session { live, paused, stopped }

class CaptureScreen extends StatefulWidget {
  final String encounterId;
  const CaptureScreen({super.key, required this.encounterId});
  @override
  State<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends State<CaptureScreen> {
  final _rec = AudioRecorder();
  final _scroll = ScrollController();
  final Set<String> _seen = {};
  final Map<String, int> _stagger = {};
  StreamSubscription<Amplitude>? _ampSub;
  Json? _enc;
  String _speaker = 'doctor';
  _Session _session = _Session.live;
  bool _turnActive = false;
  bool _uploading = false;
  bool _finishing = false;
  bool _draftDone = false;
  double _level = 0;
  int _elapsed = 0;
  int _turnElapsed = 0;
  Timer? _ticker;
  String _ext = 'wav';

  List<Json> get _turns => List<Json>.from(_enc?['turns'] ?? const []);

  @override
  void initState() {
    super.initState();
    _load();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_session == _Session.live && mounted) {
        setState(() {
          _elapsed++;
          if (_turnActive) _turnElapsed++;
        });
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _ampSub?.cancel();
    _rec.dispose();
    super.dispose();
  }

  void _setEncounter(Json e) {
    var n = 0;
    for (final t in List<Json>.from(e['turns'] ?? const [])) {
      final id = t['id'] as String;
      // First load shows instantly; later arrivals slide in one after another.
      if (_seen.add(id) && _enc != null) _stagger[id] = n++;
    }
    setState(() => _enc = e);
    _scrollToEnd();
  }

  Future<void> _load() async {
    try {
      final e = await context.read<Api>().encounter(widget.encounterId);
      if (mounted) _setEncounter(e);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  void _scrollToEnd() {
    Future.delayed(const Duration(milliseconds: 120), () {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<RecordConfig> _config() async {
    if (await _rec.isEncoderSupported(AudioEncoder.wav)) {
      _ext = 'wav';
      return const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 16000,
        numChannels: 1,
      );
    }
    _ext = kIsWeb ? 'webm' : 'm4a';
    return RecordConfig(
      encoder: kIsWeb ? AudioEncoder.opus : AudioEncoder.aacLc,
      sampleRate: 16000,
      numChannels: 1,
    );
  }

  Future<void> _toggleTurn() async {
    if (_turnActive) return _endTurn();
    if (!await _rec.hasPermission()) {
      if (mounted) showError(context, 'Microphone permission denied');
      return;
    }
    final config = await _config();
    final path = await newRecordingPath(_ext);
    await _rec.start(config, path: path);
    HapticFeedback.heavyImpact();
    _ampSub?.cancel();
    _ampSub = _rec.onAmplitudeChanged(const Duration(milliseconds: 90)).listen((
      a,
    ) {
      if (mounted) {
        setState(() => _level = ((a.current + 50) / 50).clamp(0.0, 1.0));
      }
    });
    setState(() {
      _turnActive = true;
      _turnElapsed = 0;
    });
  }

  Future<void> _endTurn() async {
    final path = await _rec.stop();
    HapticFeedback.mediumImpact();
    _ampSub?.cancel();
    setState(() {
      _turnActive = false;
      _level = 0;
    });
    if (path == null || !mounted) return;
    setState(() => _uploading = true);
    _scrollToEnd();
    final api = context.read<Api>();
    try {
      final bytes = await readRecording(path);
      final lang = _enc?['language'] == 'en-IN' ? 'en-IN' : 'unknown';
      await api.uploadTurn(
        widget.encounterId,
        bytes,
        'turn.$_ext',
        _speaker,
        lang,
      );
    } catch (e) {
      if (mounted) showError(context, 'Upload failed: $e');
    } finally {
      if (mounted) setState(() => _uploading = false);
      await _load();
    }
  }

  Future<void> _pause() async {
    if (_turnActive) await _rec.pause();
    HapticFeedback.selectionClick();
    setState(() => _session = _Session.paused);
  }

  Future<void> _resume() async {
    if (_turnActive) await _rec.resume();
    HapticFeedback.selectionClick();
    setState(() => _session = _Session.live);
  }

  Future<void> _stop() async {
    if (_turnActive) await _endTurn();
    HapticFeedback.mediumImpact();
    setState(() => _session = _Session.stopped);
  }

  Future<void> _demoScript() async {
    setState(() => _uploading = true);
    try {
      final e = await context.read<Api>().demoScript(widget.encounterId);
      if (mounted) _setEncounter(e);
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _typedTurn() async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Type a turn · ${speakerLabel(_speaker)}'),
        content: TextField(controller: ctrl, maxLines: 3, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, ctrl.text),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty || !mounted) return;
    try {
      final hasTamil = RegExp(r'[஀-௿]').hasMatch(text);
      await context.read<Api>().textTurn(widget.encounterId, {
        'speaker_role': _speaker,
        'original_text': text.trim(),
        'original_lang': hasTamil ? 'ta-IN' : 'en-IN',
      });
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _finish() async {
    final api = context.read<Api>();
    if (_turnActive) await _endTurn();
    setState(() => _finishing = true);
    try {
      final e = await api.finish(widget.encounterId);
      if (!mounted) return;
      setState(() => _draftDone = true);
      HapticFeedback.heavyImpact();
      await Future.delayed(const Duration(milliseconds: 700));
      if (!mounted) return;
      final items = List<Json>.from(e['items'] ?? const []);
      final flagged = items.where((i) => i['flagged'] == true).length;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) =>
              SentScreen(itemCount: items.length, flaggedCount: flagged),
        ),
      );
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) {
        setState(() {
          _finishing = false;
          _draftDone = false;
        });
      }
    }
  }

  String _clock(int s) =>
      '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final api = context.watch<Api>();
    return Stack(
      children: [
        _scaffold(api),
        if (_finishing)
          Positioned.fill(
            child: _DraftingOverlay(
              turnCount: _turns.where((t) => t['status'] != 'failed').length,
              usesClaude: api.health?['llm'] == true,
              done: _draftDone,
            ),
          ),
      ],
    );
  }

  Widget _scaffold(Api api) {
    final enc = _enc;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Record visit'),
        actions: [ModeBadge(api)],
      ),
      body: enc == null
          ? const SkeletonList()
          : Column(
              children: [
                const VisitStepper(current: 2),
                _statusBar(),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      controller: _scroll,
                      padding: const EdgeInsets.only(bottom: 16),
                      children: [
                        PatientHeader(
                          Json.from(enc['patient'] ?? {}),
                          visitDate: enc['visit_date'],
                        ),
                        if (_turns.isEmpty) _emptyHint(api),
                        for (final t in _turns)
                          _SlideIn(
                            key: ValueKey(t['id']),
                            delay: Duration(
                              milliseconds: 140 * (_stagger[t['id']] ?? 0),
                            ),
                            animate: _stagger.containsKey(t['id']),
                            child: TurnCard(turn: t),
                          ),
                        if (_uploading) _transcribing(),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                          child: Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: _uploading ? null : _demoScript,
                                  icon: const Icon(
                                    Icons.play_circle_outline_rounded,
                                  ),
                                  label: const Text('Demo script'),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: _typedTurn,
                                  icon: const Icon(Icons.keyboard_rounded),
                                  label: const Text('Type a turn'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                _controls(api),
              ],
            ),
    );
  }

  Widget _emptyHint(Api api) => Padding(
    padding: const EdgeInsets.fromLTRB(32, 28, 32, 12),
    child: Column(
      children: [
        Icon(
          Icons.forum_rounded,
          size: 52,
          color: teal.withValues(alpha: 0.25),
        ),
        const SizedBox(height: 10),
        Text(
          api.isDemo
              ? 'Demo mode: the server has no speech keys.\nTap “Demo script” to load the scripted visit.'
              : 'Choose who is speaking, then tap the mic.\nTap again to send that turn.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey.shade600, height: 1.4),
        ),
      ],
    ),
  );

  Widget _transcribing() => AppCard(
    margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text(
              'Transcribing & translating…',
              style: TextStyle(color: Colors.grey.shade700),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Skeleton(height: 14),
        const SizedBox(height: 8),
        const Skeleton(height: 14, width: 180),
      ],
    ),
  );

  Widget _statusBar() {
    final (color, label) = switch (_session) {
      _Session.live => (
        _turnActive ? const Color(0xFFDC2626) : teal,
        _turnActive
            ? 'RECORDING · ${speakerLabel(_speaker).toUpperCase()}'
            : 'READY · tap the mic per turn',
      ),
      _Session.paused => (amber, 'PAUSED'),
      _Session.stopped => (
        Colors.blueGrey.shade700,
        'STOPPED · review turns, then finish',
      ),
    };
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      color: color,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        children: [
          Row(
            children: [
              _PulsingDot(active: _turnActive && _session == _Session.live),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    fontSize: 13,
                  ),
                ),
              ),
              Text(
                _clock(_elapsed),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                  fontSize: 16,
                ),
              ),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            child: _turnActive
                ? Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Waveform(
                      level: _level,
                      active: _session == _Session.live,
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  Widget _controls(Api api) {
    final stopped = _session == _Session.stopped;
    final paused = _session == _Session.paused;
    final micEnabled = !api.isDemo && !stopped && !paused && !_uploading;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  for (final r in ['doctor', 'patient', 'relative', 'unknown'])
                    Expanded(child: _speakerButton(r)),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: stopped
                        ? OutlinedButton.icon(
                            onPressed: () =>
                                setState(() => _session = _Session.live),
                            icon: const Icon(Icons.undo_rounded),
                            label: const Text('Reopen'),
                          )
                        : OutlinedButton.icon(
                            onPressed: paused ? _resume : _pause,
                            icon: Icon(
                              paused
                                  ? Icons.play_arrow_rounded
                                  : Icons.pause_rounded,
                            ),
                            label: Text(paused ? 'Resume' : 'Pause'),
                          ),
                  ),
                  const SizedBox(width: 14),
                  _MicButton(
                    active: _turnActive,
                    enabled: micEnabled || _turnActive,
                    level: _level,
                    label: _turnActive ? _clock(_turnElapsed) : null,
                    onTap: _toggleTurn,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: stopped
                        ? FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                            ),
                            onPressed: _finishing || _turns.isEmpty
                                ? null
                                : _finish,
                            icon: const Icon(Icons.auto_awesome_rounded),
                            label: const Text('Finish'),
                          )
                        : OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.red.shade700,
                            ),
                            onPressed: _stop,
                            icon: const Icon(Icons.stop_circle_rounded),
                            label: const Text('Stop'),
                          ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: Text(
                  key: ValueKey('$_turnActive$_speaker$stopped$paused'),
                  stopped
                      ? 'Recording stopped. Tap Finish to draft the note.'
                      : paused
                      ? 'Paused. Nothing is being recorded.'
                      : _turnActive
                      ? 'Recording ${speakerLabel(_speaker)} · tap to send'
                      : api.isDemo
                      ? 'Mic needs a speech key on the server'
                      : 'Tap the mic to record ${speakerLabel(_speaker)}',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _speakerButton(String r) {
    final selected = _speaker == r;
    final color = speakerColor(r);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: 58,
        decoration: BoxDecoration(
          color: selected ? color : color.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(16),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: color.withValues(alpha: 0.35),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: _turnActive
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  setState(() => _speaker = r);
                },
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                speakerIcon(r),
                size: 20,
                color: selected ? Colors.white : color,
              ),
              const SizedBox(height: 2),
              Text(
                speakerLabel(r),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DraftingOverlay extends StatefulWidget {
  final int turnCount;
  final bool usesClaude;
  final bool done;
  const _DraftingOverlay({
    required this.turnCount,
    required this.usesClaude,
    required this.done,
  });
  @override
  State<_DraftingOverlay> createState() => _DraftingOverlayState();
}

class _DraftingOverlayState extends State<_DraftingOverlay> {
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
            ? 'Drafting with Claude'
            : 'Drafting with clinic rules',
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
                widget.done ? 'Draft ready' : 'Preparing the visit draft',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Usually 10–20 seconds',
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

class _MicButton extends StatefulWidget {
  final bool active;
  final bool enabled;
  final double level;
  final String? label;
  final VoidCallback onTap;
  const _MicButton({
    required this.active,
    required this.enabled,
    required this.level,
    required this.onTap,
    this.label,
  });
  @override
  State<_MicButton> createState() => _MicButtonState();
}

class _MicButtonState extends State<_MicButton>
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

class _SlideIn extends StatefulWidget {
  final Widget child;
  final Duration delay;
  final bool animate;
  const _SlideIn({
    super.key,
    required this.child,
    required this.delay,
    required this.animate,
  });
  @override
  State<_SlideIn> createState() => _SlideInState();
}

class _SlideInState extends State<_SlideIn>
    with SingleTickerProviderStateMixin {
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
                        const SizedBox(width: 8),
                        Text(
                          '#${turn['seq']}',
                          style: TextStyle(
                            color: Colors.grey.shade500,
                            fontSize: 12,
                          ),
                        ),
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

class _PulsingDot extends StatefulWidget {
  final bool active;
  const _PulsingDot({required this.active});
  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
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
