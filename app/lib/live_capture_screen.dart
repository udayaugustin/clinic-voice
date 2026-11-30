import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';
import 'audio/audio_bytes.dart';
import 'form_view.dart';
import 'live_widgets.dart';
import 'widgets.dart';

enum _Rec { idle, recording, paused, stopping }

/// Continuous recording split into fixed chunks that upload in the background,
/// so the transcript fills in live while the conversation continues.
class LiveCaptureScreen extends StatefulWidget {
  final String encounterId;
  final String phase;
  final String title;
  final String language;
  final Widget? header;
  final Widget? stepper;
  final String hint;
  final String overlayTitle;
  final String overlayDone;
  final List<Json> initialTurns;
  final Future<Json> Function(Api api) onFinish;
  final Widget Function(Json encounter) next;

  const LiveCaptureScreen({
    super.key,
    required this.encounterId,
    required this.phase,
    required this.title,
    required this.language,
    required this.onFinish,
    required this.next,
    required this.overlayTitle,
    required this.overlayDone,
    this.header,
    this.stepper,
    this.hint = 'Tap Start and talk normally. The transcript appears here.',
    this.initialTurns = const [],
  });

  @override
  State<LiveCaptureScreen> createState() => _LiveCaptureScreenState();
}

class _LiveCaptureScreenState extends State<LiveCaptureScreen> {
  final _rec = AudioRecorder();
  final _scroll = ScrollController();
  final List<Json> _turns = [];
  final List<(String, int)> _queue = [];
  final List<Completer<void>> _drainWaiters = [];

  _Rec _state = _Rec.idle;
  RecordConfig? _cfg;
  String _ext = 'wav';
  int _chunk = 0;
  DateTime _segStart = DateTime.now();
  int _elapsed = 0;
  double _level = 0;
  bool _uploading = false;
  bool _rotating = false;
  bool _finishing = false;
  bool _done = false;
  Timer? _tick;
  Timer? _rotate;
  StreamSubscription<Amplitude>? _amp;

  // Streaming path: raw PCM over a WebSocket, server cuts at pauses.
  WebSocketChannel? _ws;
  StreamSubscription<dynamic>? _wsSub;
  StreamSubscription<Uint8List>? _pcm;
  Completer<void>? _stopped;
  Completer<bool>? _readyWaiter;
  bool _streaming = false;
  bool _speaking = false;
  final List<int> _pendingSegments = [];
  List<Json> _draft = [];
  final Set<String> _fresh = {};
  bool _noteOpen = true;
  Timer? _freshTimer;

  int get _chunkSeconds {
    final s = context.read<Api>().health?['chunk_seconds'];
    return s is int && s > 2 ? s : 10;
  }

  String get _uploadLang => widget.language == 'en-IN' ? 'en-IN' : 'unknown';

  @override
  void initState() {
    super.initState();
    _turns.addAll(widget.initialTurns.where((t) => t['phase'] == widget.phase));
  }

  @override
  void dispose() {
    _tick?.cancel();
    _rotate?.cancel();
    _amp?.cancel();
    _freshTimer?.cancel();
    _pcm?.cancel();
    _wsSub?.cancel();
    _ws?.sink.close();
    _rec.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<RecordConfig> _config() async {
    if (_cfg != null) return _cfg!;
    if (!kIsWeb && await _rec.isEncoderSupported(AudioEncoder.wav)) {
      _ext = 'wav';
      return _cfg = const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 16000,
        numChannels: 1,
      );
    }
    _ext = kIsWeb ? 'webm' : 'm4a';
    return _cfg = RecordConfig(
      encoder: kIsWeb ? AudioEncoder.opus : AudioEncoder.aacLc,
      sampleRate: 16000,
      numChannels: 1,
    );
  }

  Future<void> _startSegment() async {
    final path = await newRecordingPath(_ext);
    await _rec.start(await _config(), path: path);
    _segStart = DateTime.now();
  }

  static const _pcmConfig = RecordConfig(
    encoder: AudioEncoder.pcm16bits,
    sampleRate: 16000,
    numChannels: 1,
  );

  Uri _liveUri(Api api) {
    final base = Uri.parse(api.baseUrl);
    return base.replace(
      scheme: base.scheme == 'https' ? 'wss' : 'ws',
      path: '/live',
      queryParameters: {
        'encounter': widget.encounterId,
        'user': api.userId ?? '',
      },
    );
  }

  // Opens the live socket; returns false so the caller can fall back to chunks.
  Future<bool> _connect() async {
    final api = context.read<Api>();
    final ready = Completer<bool>();
    _readyWaiter = ready;
    try {
      final ch = WebSocketChannel.connect(_liveUri(api));
      await ch.ready.timeout(const Duration(seconds: 3));
      _ws = ch;
      _wsSub = ch.stream.listen(
        _onMessage,
        onDone: _onSocketClosed,
        onError: (_) => _onSocketClosed(),
      );
      // The server only says ready once role, status and consent check out.
      final ok = await ready.future.timeout(
        const Duration(seconds: 3),
        onTimeout: () => false,
      );
      if (!ok) await _closeSocket();
      return ok;
    } catch (_) {
      await _closeSocket();
      return false;
    } finally {
      _readyWaiter = null;
    }
  }

  Future<void> _closeSocket() async {
    await _wsSub?.cancel();
    await _ws?.sink.close();
    _wsSub = null;
    _ws = null;
  }

  Future<void> _startStream() async {
    final stream = await _rec.startStream(_pcmConfig);
    _pcm = stream.listen((bytes) {
      _ws?.sink.add(bytes);
      _meter(bytes);
    });
  }

  // RMS of the PCM frame drives the waveform without a second audio tap.
  void _meter(Uint8List bytes) {
    if (bytes.length < 4 || !mounted || _state != _Rec.recording) return;
    final data = ByteData.sublistView(bytes);
    var sum = 0.0;
    final n = bytes.length ~/ 2;
    for (var i = 0; i < n; i += 4) {
      final s = data.getInt16(i * 2, Endian.little) / 32768.0;
      sum += s * s;
    }
    final rms = math.sqrt(sum / (n / 4).ceil());
    final level = (rms * 6).clamp(0.0, 1.0);
    if ((level - _level).abs() > 0.04) setState(() => _level = level);
  }

  void _send(Map<String, dynamic> msg) => _ws?.sink.add(jsonEncode(msg));

  void _onSocketClosed() {
    if (_readyWaiter != null && !_readyWaiter!.isCompleted) {
      _readyWaiter!.complete(false);
    }
    if (_stopped != null && !_stopped!.isCompleted) _stopped!.complete();
    _ws = null;
    if (_streaming && _state == _Rec.recording && mounted) {
      showError(context, 'Live connection dropped — switching to 10 s chunks');
      _switchToChunks();
    }
  }

  Future<void> _switchToChunks() async {
    _streaming = false;
    await _pcm?.cancel();
    _pcm = null;
    await _rec.stop();
    await _startSegment();
    _armRotation();
    if (mounted) setState(() {});
  }

  void _onMessage(dynamic raw) {
    if (raw is! String || !mounted) return;
    final Json m;
    try {
      m = Json.from(jsonDecode(raw) as Map);
    } catch (_) {
      return;
    }
    switch (m['type']) {
      case 'ready':
        if (_readyWaiter != null && !_readyWaiter!.isCompleted) {
          _readyWaiter!.complete(true);
        }
      case 'level':
        setState(() => _speaking = m['speaking'] == true);
      case 'segment':
        final id = m['id'];
        if (id is int && !_pendingSegments.contains(id)) {
          setState(() => _pendingSegments.add(id));
          _scrollToEnd();
        }
      case 'turns':
        setState(() => _pendingSegments.remove(m['segment']));
        _addTurns(List<Json>.from(m['turns'] ?? const []));
      case 'segment_failed':
        setState(() => _pendingSegments.remove(m['id']));
        final turn = m['turn'];
        _addTurns([
          turn is Map
              ? Json.from(turn)
              : {
                  'id': 'gap-${m['id']}',
                  'status': 'failed',
                  'speaker_role': 'unknown',
                  'seq': 1 << 30,
                  'error': 'A few seconds could not be transcribed',
                },
        ]);
      case 'draft':
        _applyDraft(List<Json>.from(m['items'] ?? const []));
      case 'stopped':
        if (_stopped != null && !_stopped!.isCompleted) _stopped!.complete();
      case 'error':
        // Before ready, an error just means fall back to chunks quietly.
        if (_readyWaiter != null && !_readyWaiter!.isCompleted) {
          _readyWaiter!.complete(false);
        } else {
          showError(context, m['error'] ?? 'Live transcription error');
        }
    }
  }

  String _draftKey(Json i) => '${i['field'] ?? i['category']}|${i['text']}';

  void _applyDraft(List<Json> items) {
    final old = _draft.map(_draftKey).toSet();
    final fresh = items.map(_draftKey).where((k) => !old.contains(k)).toSet();
    setState(() {
      _draft = items;
      _fresh
        ..clear()
        ..addAll(fresh);
    });
    _freshTimer?.cancel();
    _freshTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(_fresh.clear);
    });
  }

  Future<void> _start() async {
    if (!await _rec.hasPermission()) {
      if (mounted) showError(context, 'Please allow microphone access');
      return;
    }
    _streaming = _ws != null || await _connect();
    if (_streaming) {
      await _startStream();
    } else {
      await _startSegment();
    }
    HapticFeedback.heavyImpact();
    if (!_streaming) {
      _amp ??= _rec.onAmplitudeChanged(const Duration(milliseconds: 90)).listen(
        (a) {
          if (mounted && _state == _Rec.recording && !_streaming) {
            setState(() => _level = ((a.current + 50) / 50).clamp(0.0, 1.0));
          }
        },
      );
      _armRotation();
    }
    _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _state == _Rec.recording) setState(() => _elapsed++);
    });
    setState(() => _state = _Rec.recording);
  }

  void _armRotation() {
    _rotate?.cancel();
    _rotate = Timer.periodic(
      Duration(seconds: _chunkSeconds),
      (_) => _rotateChunk(),
    );
  }

  // Closes the current chunk and starts the next one straight away.
  Future<void> _rotateChunk() async {
    if (_state != _Rec.recording || _rotating) return;
    _rotating = true;
    try {
      final path = await _rec.stop();
      final dur = DateTime.now().difference(_segStart);
      if (_state == _Rec.recording) await _startSegment();
      _enqueue(path, dur);
    } finally {
      _rotating = false;
    }
  }

  Future<void> _pause() async {
    if (_streaming) {
      await _pcm?.cancel();
      _pcm = null;
      await _rec.stop();
      _send({'type': 'pause'});
    } else {
      _rotate?.cancel();
      final path = await _rec.stop();
      _enqueue(path, DateTime.now().difference(_segStart));
    }
    HapticFeedback.selectionClick();
    setState(() {
      _state = _Rec.paused;
      _level = 0;
      _speaking = false;
    });
  }

  Future<void> _resume() async {
    if (_streaming) {
      _send({'type': 'resume'});
      await _startStream();
    } else {
      await _startSegment();
      _armRotation();
    }
    HapticFeedback.selectionClick();
    setState(() => _state = _Rec.recording);
  }

  Future<void> _stop() async {
    _rotate?.cancel();
    while (_rotating) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    final wasRecording = _state == _Rec.recording;
    if (_streaming) {
      await _pcm?.cancel();
      _pcm = null;
      if (wasRecording) await _rec.stop();
    } else if (wasRecording) {
      final path = await _rec.stop();
      _enqueue(path, DateTime.now().difference(_segStart));
    }
    HapticFeedback.mediumImpact();
    setState(() {
      _state = _Rec.stopping;
      _level = 0;
      _speaking = false;
    });
    if (_streaming && _ws != null) {
      // Server flushes the last utterance and replies once every segment is back.
      _stopped = Completer<void>();
      _send({'type': 'stop'});
      await _stopped!.future.timeout(
        const Duration(seconds: 30),
        onTimeout: () {},
      );
      await _wsSub?.cancel();
      await _ws?.sink.close();
      _ws = null;
      _wsSub = null;
      _streaming = false;
      if (mounted) setState(_pendingSegments.clear);
    }
    await _drained();
    if (!mounted) return;
    if (!_turns.any((t) => t['status'] == 'ok')) {
      setState(() => _state = _Rec.idle);
      showError(
        context,
        'Nothing was heard yet. Try again or use Demo script.',
      );
      return;
    }
    await _finish();
  }

  void _enqueue(String? path, Duration dur) {
    // Skip slivers shorter than a word; they only add noise.
    if (path == null || dur.inMilliseconds < 700) return;
    _queue.add((path, _chunk++));
    setState(() {});
    _pump();
  }

  Future<void> _pump() async {
    if (_uploading) return;
    _uploading = true;
    final api = context.read<Api>();
    while (_queue.isNotEmpty) {
      final (path, idx) = _queue.removeAt(0);
      if (mounted) setState(() {});
      try {
        final bytes = await readRecording(path);
        final turns = await api.uploadChunk(
          widget.encounterId,
          bytes,
          'chunk_$idx.$_ext',
          idx,
          _uploadLang,
        );
        _addTurns(turns);
      } catch (e) {
        _addTurns([
          {
            'id': 'gap-$idx',
            'status': 'failed',
            'speaker_role': 'unknown',
            'seq': idx * 100,
            'error': 'A few seconds could not be transcribed',
          },
        ]);
      }
    }
    _uploading = false;
    for (final w in _drainWaiters) {
      w.complete();
    }
    _drainWaiters.clear();
    if (mounted) setState(() {});
  }

  Future<void> _drained() {
    if (!_uploading && _queue.isEmpty) return Future.value();
    final c = Completer<void>();
    _drainWaiters.add(c);
    return c.future;
  }

  void _addTurns(List<Json> turns) {
    if (!mounted || turns.isEmpty) return;
    setState(() {
      final ids = _turns.map((t) => t['id']).toSet();
      _turns.addAll(turns.where((t) => !ids.contains(t['id'])));
      _turns.sort((a, b) => ((a['seq'] ?? 0) as num).compareTo(b['seq'] ?? 0));
    });
    _scrollToEnd();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _finish() async {
    setState(() => _finishing = true);
    final api = context.read<Api>();
    try {
      final enc = await widget.onFinish(api);
      if (!mounted) return;
      setState(() => _done = true);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!mounted) return;
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute(builder: (_) => widget.next(enc)));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _finishing = false;
        _state = _Rec.idle;
      });
      showError(context, e);
    }
  }

  Future<void> _demoScript() async {
    final api = context.read<Api>();
    try {
      final enc = await api.demoScript(widget.encounterId);
      _addTurns(
        List<Json>.from(
          enc['turns'] ?? const [],
        ).where((t) => t['phase'] == widget.phase).toList(),
      );
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _typeLine() async {
    final staffRole = widget.phase == 'intake' ? 'attendant' : 'doctor';
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _TypeLineDialog(staffRole: staffRole),
    );
    if (result == null || !mounted) return;
    final api = context.read<Api>();
    try {
      final turn = await api.textTurn(widget.encounterId, {
        'speaker_role': result.$1,
        'original_text': result.$2,
        'original_lang': RegExp(r'[஀-௿]').hasMatch(result.$2)
            ? 'ta-IN'
            : 'en-IN',
      });
      _addTurns([turn]);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  String get _clock {
    final m = (_elapsed ~/ 60).toString().padLeft(2, '0');
    final s = (_elapsed % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final busy = !_streaming && (_uploading || _queue.isNotEmpty);
    return PopScope(
      canPop: _state == _Rec.idle && !_finishing,
      child: Stack(
        children: [
          Scaffold(
            appBar: AppBar(
              title: Text(widget.title),
              actions: [ModeBadge(context.watch<Api>())],
            ),
            body: Column(
              children: [
                ?widget.stepper,
                _banner(),
                Expanded(
                  child: ListView(
                    controller: _scroll,
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      ?widget.header,
                      if (_draft.isNotEmpty)
                        _LiveNote(
                          items: _draft,
                          fresh: _fresh,
                          keyOf: _draftKey,
                          fields: widget.phase == 'intake'
                              ? intakeFields
                              : consultFields,
                          open: _noteOpen,
                          onToggle: () =>
                              setState(() => _noteOpen = !_noteOpen),
                        ),
                      SectionHeader(
                        'Live transcript',
                        icon: Icons.subtitles_rounded,
                        trailing: _turns.isEmpty
                            ? null
                            : Text(
                                '${_turns.where((t) => t['status'] == 'ok').length} lines',
                                style: TextStyle(color: Colors.grey.shade600),
                              ),
                      ),
                      if (_turns.isEmpty && !busy && _pendingSegments.isEmpty)
                        _emptyHint(),
                      for (final t in _turns)
                        SlideIn(
                          key: ValueKey(t['id']),
                          delay: Duration.zero,
                          animate: true,
                          child: TurnCard(turn: t),
                        ),
                      for (final id in _pendingSegments)
                        SlideIn(
                          key: ValueKey('seg-$id'),
                          delay: Duration.zero,
                          animate: true,
                          child: const _TranscribingRow(
                            text: 'Transcribing what was just said…',
                          ),
                        ),
                      if (busy) const _TranscribingRow(),
                      if (_state == _Rec.idle) _fallbacks(),
                    ],
                  ),
                ),
                _controls(),
              ],
            ),
          ),
          if (_finishing)
            Positioned.fill(
              child: BusyOverlay(
                turnCount: _turns.where((t) => t['status'] == 'ok').length,
                usesClaude: context.read<Api>().health?['llm'] == true,
                done: _done,
                title: widget.overlayTitle,
                doneTitle: widget.overlayDone,
              ),
            ),
        ],
      ),
    );
  }

  Widget _banner() {
    final (color, text) = switch (_state) {
      _Rec.recording => (
        Colors.red.shade600,
        _streaming
            ? 'LIVE · text appears as you pause'
            : 'RECORDING · live text every $_chunkSeconds s',
      ),
      _Rec.paused => (Colors.orange.shade700, 'PAUSED'),
      _Rec.stopping => (
        Colors.blueGrey.shade700,
        'FINISHING · transcribing the last seconds',
      ),
      _Rec.idle => (teal, 'READY'),
    };
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      color: color,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        children: [
          Row(
            children: [
              PulsingDot(active: _state == _Rec.recording),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              Text(
                _clock,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          if (_state == _Rec.recording) ...[
            const SizedBox(height: 8),
            SizedBox(height: 34, child: Waveform(level: _level, active: true)),
            const SizedBox(height: 6),
            Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _speaking
                        ? Colors.greenAccent.shade400
                        : Colors.white54,
                  ),
                ),
                const SizedBox(width: 7),
                Text(
                  _streaming
                      ? (_speaking ? 'Hearing speech' : 'Listening…')
                      : 'Recording',
                  style: const TextStyle(color: Colors.white, fontSize: 12.5),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _streaming ? 'Streaming' : '10 s chunks',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _emptyHint() => Padding(
    padding: const EdgeInsets.fromLTRB(32, 24, 32, 12),
    child: Column(
      children: [
        Icon(
          Icons.graphic_eq_rounded,
          size: 46,
          color: teal.withValues(alpha: 0.35),
        ),
        const SizedBox(height: 10),
        Text(
          widget.hint,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.grey.shade600,
            fontSize: 15,
            height: 1.4,
          ),
        ),
      ],
    ),
  );

  Widget _fallbacks() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
    child: Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _demoScript,
            icon: const Icon(Icons.play_circle_outline_rounded),
            label: const Text('Demo script'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _typeLine,
            icon: const Icon(Icons.keyboard_alt_outlined),
            label: const Text('Type a line'),
          ),
        ),
      ],
    ),
  );

  Widget _controls() {
    final hasTurns = _turns.any((t) => t['status'] == 'ok');
    final recording = _state == _Rec.recording;
    final paused = _state == _Rec.paused;
    final stopping = _state == _Rec.stopping;
    final caption = switch (_state) {
      _Rec.idle when hasTurns =>
        'Tap Finish to fill the form, or Start to add more',
      _Rec.idle => 'Tap to start recording',
      _Rec.recording => 'Tap to stop and fill the form',
      _Rec.paused => 'Paused — resume or stop',
      _Rec.stopping => 'Almost done…',
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: softShadow,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: (recording || paused)
                      ? OutlinedButton.icon(
                          onPressed: paused ? _resume : _pause,
                          icon: Icon(
                            paused
                                ? Icons.play_arrow_rounded
                                : Icons.pause_rounded,
                          ),
                          label: Text(paused ? 'Resume' : 'Pause'),
                        )
                      : const SizedBox(),
                ),
                const SizedBox(width: 12),
                MicButton(
                  active: recording,
                  enabled: !stopping && !_finishing,
                  level: _level,
                  label: recording ? _clock : null,
                  onTap: () {
                    if (_state == _Rec.idle) {
                      _start();
                    } else if (recording || paused) {
                      _stop();
                    }
                  },
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: (_state == _Rec.idle && hasTurns)
                      ? FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: accent,
                            minimumSize: const Size(0, 48),
                          ),
                          onPressed: _finish,
                          icon: const Icon(Icons.auto_awesome_rounded),
                          label: const Text('Finish'),
                        )
                      : paused
                      ? FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.red.shade600,
                            minimumSize: const Size(0, 48),
                          ),
                          onPressed: _stop,
                          icon: const Icon(Icons.stop_rounded),
                          label: const Text('Stop'),
                        )
                      : const SizedBox(),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              caption,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

/// The form filling itself in while the conversation is still going.
class _LiveNote extends StatelessWidget {
  final List<Json> items;
  final Set<String> fresh;
  final String Function(Json) keyOf;
  final List<FieldDef> fields;
  final bool open;
  final VoidCallback onToggle;
  const _LiveNote({
    required this.items,
    required this.fresh,
    required this.keyOf,
    required this.fields,
    required this.open,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final filled = fields
        .where((f) => items.any((i) => (i['field'] ?? i['category']) == f.$1))
        .toList();
    return AppCard(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      color: const Color(0xFFF2FBF9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onToggle,
            child: Row(
              children: [
                const Icon(Icons.auto_awesome_rounded, size: 18, color: teal),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Live note',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                ),
                Text(
                  '${filled.length}/${fields.length} fields',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                ),
                Icon(
                  open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  color: Colors.grey.shade600,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 6),
            child: Text(
              'Draft — filling in while you talk',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
            ),
          ),
          if (open)
            for (final (key, label, icon) in filled)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 16, color: tealLight),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 96,
                      child: Text(
                        label,
                        style: TextStyle(
                          color: Colors.grey.shade700,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final i in items.where(
                            (i) => (i['field'] ?? i['category']) == key,
                          ))
                            _DraftChip(
                              text: '${i['text'] ?? ''}',
                              flagged: i['flagged'] == true,
                              relative: i['subject'] == 'relative',
                              fresh: fresh.contains(keyOf(i)),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _DraftChip extends StatelessWidget {
  final String text;
  final bool flagged;
  final bool relative;
  final bool fresh;
  const _DraftChip({
    required this.text,
    required this.flagged,
    required this.relative,
    required this.fresh,
  });

  @override
  Widget build(BuildContext context) {
    final color = flagged ? Colors.orange.shade800 : teal;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOut,
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: fresh
            ? accent.withValues(alpha: 0.22)
            : color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: fresh ? accent : color.withValues(alpha: 0.2),
          width: fresh ? 1.4 : 1,
        ),
      ),
      child: Text(
        relative ? '$text · relative' : text,
        style: TextStyle(color: color, fontSize: 12.5, height: 1.25),
      ),
    );
  }
}

class _TranscribingRow extends StatelessWidget {
  final String text;
  const _TranscribingRow({this.text = 'Transcribing the last few seconds…'});
  @override
  Widget build(BuildContext context) => AppCard(
    margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
    color: teal.withValues(alpha: 0.05),
    child: Row(
      children: [
        const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2.2, color: tealLight),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                text,
                style: TextStyle(color: Colors.grey.shade700, fontSize: 13.5),
              ),
              const SizedBox(height: 8),
              const Skeleton(height: 10, width: 180),
            ],
          ),
        ),
      ],
    ),
  );
}

class _TypeLineDialog extends StatefulWidget {
  final String staffRole;
  const _TypeLineDialog({required this.staffRole});
  @override
  State<_TypeLineDialog> createState() => _TypeLineDialogState();
}

class _TypeLineDialogState extends State<_TypeLineDialog> {
  late String _speaker = widget.staffRole;
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Type a line'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final r in [widget.staffRole, 'patient', 'relative'])
              ChoiceChip(
                label: Text(speakerLabel(r)),
                selected: _speaker == r,
                onSelected: (_) => setState(() => _speaker = r),
              ),
          ],
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _text,
          autofocus: true,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(
            hintText: 'What was said (Tamil or English)',
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (_text.text.trim().isEmpty) return;
          Navigator.pop(context, (_speaker, _text.text.trim()));
        },
        child: const Text('Add'),
      ),
    ],
  );
}
