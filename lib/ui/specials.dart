import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:image/image.dart' as img;
import 'package:just_audio/just_audio.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../core/registry_data.dart';
import '../core/store.dart';
import '../core/types.dart';
import '../engines/engines_files.dart';
import '../engines/engines_media.dart';
import '../core/kinds.dart';
import 'theme.dart';

class SpecialScreen extends StatelessWidget {
  final ToolDef tool;
  final Store store;
  const SpecialScreen({super.key, required this.tool, required this.store});

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: store,
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    Widget body;
    switch (tool.id) {
      case 'qr_code_scanner':
      case 'barcode_scanner':
        body = _ScannerBody(store: store);
        break;
      case 'text_to_speech':
        body = const _TtsBody();
        break;
      case 'speech_to_text':
        body = const _SttBody();
        break;
      case 'voice_recorder':
        body = const _RecorderBody();
        break;
      case 'stopwatch':
        body = const _StopwatchBody();
        break;
      case 'timer':
      case 'countdown_timer':
        body = const _TimerBody();
        break;
      case 'scientific_calculator':
        body = const _CalculatorBody();
        break;
      case 'document_scanner':
        body = _DocScanBody(store: store);
        break;
      case 'secure_notes_vault':
        body = const _VaultBody();
        break;
      case 'totp_authenticator':
        body = const _TotpBody();
        break;
      case 'color_picker_from_image':
        body = const _ColorPickerBody();
        break;
      case 'world_clock':
        body = const _WorldClockBody();
        break;
      default:
        body = const Center(child: Text('Coming with a pack.'));
    }
    final fav = store.isFav(tool.id);
    return Scaffold(
      body: AmbientBackground(
        dark: context.isDark,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                MediaQuery.of(context).padding.top + 14,
                20,
                10,
              ),
              child: Row(
                children: [
                  Pressable(
                    semanticLabel: 'Back',
                    onTap: () => Navigator.of(context).pop(),
                    child: Glass(
                      radius: 24,
                      // 22 icon + 13 padding each side = 48dp target.
                      padding: const EdgeInsets.all(13),
                      child: const Icon(LucideIcons.arrowLeft, size: 22),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tool.name,
                          softWrap: true,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          descOf(tool, lang: widget.store.language),
                          softWrap: true,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: context.vkMuted),
                        ),
                      ],
                    ),
                  ),
                  Pressable(
                    semanticLabel: fav
                        ? 'شيله من المفضلة'
                        : 'حُطّه في المفضلة',
                    selected: fav,
                    onTap: () => store.toggleFav(tool.id),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Center(
                        child: Icon(
                          LucideIcons.star,
                          color: fav ? context.vkSand : context.vkMuted,
                          size: 28,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

Widget _bigButton(BuildContext context, String label, VoidCallback? onTap) {
  return Pressable(
    semanticLabel: label,
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 18),
      decoration: BoxDecoration(
        color: onTap == null ? context.vkLine : VK.sand,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Center(
        child: Text(
          label,
          softWrap: true,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: Color(0xFF201A12),
          ),
        ),
      ),
    ),
  );
}

// ---------------- Scanner ----------------
class _ScannerBody extends StatefulWidget {
  final Store store;
  const _ScannerBody({required this.store});
  @override
  State<_ScannerBody> createState() => _ScannerBodyState();
}

class _ScannerBodyState extends State<_ScannerBody> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  String? _result;
  bool _torch = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: MobileScanner(
                controller: _controller,
                onDetect: (capture) {
                  if (!mounted) return;
                  final v = capture.barcodes.firstOrNull?.rawValue;
                  if (v != null && v != _result) {
                    setState(() => _result = v);
                    widget.store.addScan(v);
                    HapticFeedback.mediumImpact();
                  }
                },
                errorBuilder: (_, error) => Container(
                  color: context.vkCard,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(24),
                  child: const Text(
                    'Camera is not available. Allow camera permission, '
                    'or use “Read QR from image”.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 30),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_result != null) ...[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: context.vkCard,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: context.vkLine),
                  ),
                  child: SelectableText(
                    _result!,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _bigButton(
                        context,
                        'Copy',
                        () => Clipboard.setData(ClipboardData(text: _result!)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _bigButton(context, 'Scan again', () async {
                        setState(() => _result = null);
                        // noDuplicates would ignore the same code forever;
                        // restart detection so it can be scanned again.
                        try {
                          await _controller.stop();
                          await _controller.start();
                        } catch (_) {}
                      }),
                    ),
                  ],
                ),
              ] else
                Text(
                  'Point the camera at a code.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.vkMuted, fontSize: 16),
                ),
              const SizedBox(height: 10),
              TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () async {
                  try {
                    await _controller.toggleTorch();
                    if (mounted) setState(() => _torch = !_torch);
                  } catch (_) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Torch is not available here.'),
                        ),
                      );
                    }
                  }
                },
                icon: Icon(_torch ? LucideIcons.zap : LucideIcons.zapOff),
                label: const Text('Torch'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------- TTS / STT ----------------
class _TtsBody extends StatefulWidget {
  const _TtsBody();
  @override
  State<_TtsBody> createState() => _TtsBodyState();
}

class _TtsBodyState extends State<_TtsBody> {
  final _ctrl = TextEditingController();
  final _tts = FlutterTts();
  double _rate = 0.5;
  bool _speaking = false;

  @override
  void initState() {
    super.initState();
    // speak() only completes when speech actually finishes, so the
    // Stop button state is real.
    _tts.awaitSpeakCompletion(true);
    _tts.setCompletionHandler(() {
      if (mounted) setState(() => _speaking = false);
    });
    _tts.setErrorHandler((_) {
      if (mounted) setState(() => _speaking = false);
    });
  }

  @override
  void dispose() {
    _tts.stop();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
      children: [
        TextField(
          controller: _ctrl,
          minLines: 6,
          maxLines: 12,
          decoration: const InputDecoration(hintText: 'Type text to hear it…'),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            const Text('Speed'),
            Expanded(
              child: Slider(
                value: _rate,
                onChanged: (v) => setState(() => _rate = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _bigButton(context, _speaking ? 'Stop' : 'Speak', () async {
          if (_speaking) {
            await _tts.stop();
            if (mounted) setState(() => _speaking = false);
          } else {
            if (_ctrl.text.trim().isEmpty) return;
            await _tts.setSpeechRate(_rate);
            if (!mounted) return;
            setState(() => _speaking = true);
            try {
              await _tts.speak(_ctrl.text);
            } catch (_) {}
            if (mounted) setState(() => _speaking = false);
          }
        }),
        const SizedBox(height: 12),
        Text(
          'Uses your phone’s voice service. Installed voices work '
          'offline; some phones may process speech off-device.',
          style: TextStyle(color: context.vkMuted, fontSize: 13),
        ),
      ],
    );
  }
}

class _SttBody extends StatefulWidget {
  const _SttBody();
  @override
  State<_SttBody> createState() => _SttBodyState();
}

class _SttBodyState extends State<_SttBody> {
  final _stt = SpeechToText();
  String _text = '';
  bool _listening = false;
  String? _error;

  @override
  void dispose() {
    // Never leave the microphone running after leaving the screen.
    _stt.cancel();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_listening) {
      await _stt.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    final ok = await _stt.initialize(
      onError: (e) {
        if (!mounted) return;
        setState(() {
          _error = 'Speech recognition is not available on this phone.';
          _listening = false;
        });
      },
      onStatus: (status) {
        // The OS ends listening on its own (silence/timeout): reflect it.
        if (!mounted) return;
        if (status == 'done' || status == 'notListening') {
          setState(() => _listening = false);
        }
      },
    );
    if (!mounted) return;
    if (!ok) {
      setState(
        () => _error = 'Speech recognition is not available on this phone.',
      );
      return;
    }
    setState(() {
      _listening = true;
      _error = null;
    });
    await _stt.listen(
      onResult: (r) {
        if (!mounted) return;
        setState(() {
          _text = r.recognizedWords;
          if (r.finalResult) _listening = false;
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
      children: [
        Container(
          constraints: const BoxConstraints(minHeight: 180),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: context.vkCard,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.vkLine),
          ),
          child: SelectableText(
            _text.isEmpty ? 'Your words will appear here.' : _text,
            style: TextStyle(
              fontSize: 19,
              height: 1.45,
              color: _text.isEmpty ? context.vkMuted : context.vkText,
            ),
          ),
        ),
        const SizedBox(height: 18),
        _bigButton(
          context,
          _listening ? 'Stop listening' : 'Start listening',
          _toggle,
        ),
        if (_text.isNotEmpty) ...[
          const SizedBox(height: 12),
          _bigButton(
            context,
            'Copy text',
            () => Clipboard.setData(ClipboardData(text: _text)),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 14),
          Text(_error!, style: const TextStyle(color: Color(0xFFB08D8D))),
        ],
        const SizedBox(height: 12),
        Text(
          'Note: some phones send speech to their maker’s service. '
          'Vorinkit itself never uploads anything.',
          style: TextStyle(color: context.vkMuted, fontSize: 13),
        ),
      ],
    );
  }
}

// ---------------- Recorder ----------------
class _RecorderBody extends StatefulWidget {
  const _RecorderBody();
  @override
  State<_RecorderBody> createState() => _RecorderBodyState();
}

class _RecorderBodyState extends State<_RecorderBody> {
  final _recorder = AudioRecorder();
  final _player = AudioPlayer();
  bool _recording = false;
  String? _path;
  Timer? _timer;
  int _seconds = 0;

  @override
  void dispose() {
    _timer?.cancel();
    _recorder.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_recording) {
      final p = await _recorder.stop();
      _timer?.cancel();
      if (!mounted) return;
      setState(() {
        _recording = false;
        _path = p;
      });
      return;
    }
    if (!await _recorder.hasPermission()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Microphone permission is needed to record.'),
          ),
        );
      }
      return;
    }
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/outputs');
    await dir.create(recursive: true);
    final path =
        '${dir.path}/recording-${DateTime.now().millisecondsSinceEpoch}.wav';
    await _recorder.start(
      const RecordConfig(encoder: AudioEncoder.wav),
      path: path,
    );
    if (!mounted) {
      await _recorder.stop();
      return;
    }
    setState(() {
      _recording = true;
      _seconds = 0;
      _path = null;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _seconds++);
    });
  }

  @override
  Widget build(BuildContext context) {
    final mm = (_seconds ~/ 60).toString().padLeft(2, '0');
    final ss = (_seconds % 60).toString().padLeft(2, '0');
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 30, 20, 30),
      children: [
        Center(
          child: Text(
            '$mm:$ss',
            style: TextStyle(
              fontSize: 72,
              fontWeight: FontWeight.w800,
              color: _recording ? const Color(0xFFC08552) : context.vkSand,
            ),
          ),
        ),
        const SizedBox(height: 30),
        _bigButton(
          context,
          _recording ? 'Stop recording' : 'Start recording',
          _toggle,
        ),
        if (_path != null) ...[
          const SizedBox(height: 14),
          _bigButton(context, 'Play recording', () async {
            await _player.setFilePath(_path!);
            await _player.play();
          }),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _bigButton(context, 'Share', () async {
                  await SharePlus.instance.share(
                    ShareParams(files: [XFile(_path!)]),
                  );
                }),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _bigButton(context, 'Delete', () async {
                  if (!await confirmDestructive(
                    context,
                    title: 'Delete recording?',
                    body: 'This recording will be deleted from your phone.',
                  )) {
                    return;
                  }
                  await _player.stop();
                  try {
                    await File(_path!).delete();
                  } catch (_) {}
                  if (mounted) {
                    setState(() {
                      _path = null;
                      _seconds = 0;
                    });
                  }
                }),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Saved on your phone: ${_path!.split('/').last}. '
            'Recordings are cleaned up after 7 days unless you share '
            'or save them elsewhere.',
            style: TextStyle(color: context.vkMuted, fontSize: 13),
          ),
        ],
      ],
    );
  }
}

// ---------------- Stopwatch / Timer ----------------
class _StopwatchBody extends StatefulWidget {
  const _StopwatchBody();
  @override
  State<_StopwatchBody> createState() => _StopwatchBodyState();
}

class _StopwatchBodyState extends State<_StopwatchBody> {
  final _sw = Stopwatch();
  Timer? _t;
  final List<Duration> _laps = [];

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    final cs = ((d.inMilliseconds % 1000) ~/ 10).toString().padLeft(2, '0');
    return '$m:$s.$cs';
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 30, 20, 30),
      children: [
        Center(
          child: Text(
            _fmt(_sw.elapsed),
            style: TextStyle(
              fontSize: 64,
              fontWeight: FontWeight.w800,
              color: context.vkSand,
            ),
          ),
        ),
        const SizedBox(height: 28),
        Row(
          children: [
            Expanded(
              child: _bigButton(context, _sw.isRunning ? 'Pause' : 'Start', () {
                setState(() {
                  if (_sw.isRunning) {
                    _sw.stop();
                    _t?.cancel();
                  } else {
                    _sw.start();
                    _t = Timer.periodic(
                      const Duration(milliseconds: 33),
                      (_) => setState(() {}),
                    );
                  }
                });
              }),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _bigButton(context, 'Lap', () {
                setState(() => _laps.insert(0, _sw.elapsed));
              }),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _bigButton(context, 'Reset', () {
                setState(() {
                  _sw.stop();
                  _sw.reset();
                  _t?.cancel();
                  _laps.clear();
                });
              }),
            ),
          ],
        ),
        const SizedBox(height: 22),
        for (var i = 0; i < _laps.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Lap ${_laps.length - i}',
                  style: TextStyle(color: context.vkMuted),
                ),
                Text(
                  _fmt(_laps[i]),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _TimerBody extends StatefulWidget {
  const _TimerBody();
  @override
  State<_TimerBody> createState() => _TimerBodyState();
}

class _TimerBodyState extends State<_TimerBody> {
  final _min = TextEditingController(text: '5');
  Timer? _t;
  DateTime? _endsAt;
  int _left = 0;
  bool _running = false;
  String? _error;

  @override
  void dispose() {
    _t?.cancel();
    _min.dispose();
    super.dispose();
  }

  void _start() {
    final mins = double.tryParse(_min.text.trim());
    if (mins == null || !mins.isFinite || mins <= 0) {
      setState(() => _error = 'Type a number of minutes above zero.');
      return;
    }
    // End-time based: display stays correct even if ticks are delayed
    // or the app is briefly backgrounded.
    _endsAt = DateTime.now().add(Duration(seconds: (mins * 60).round()));
    setState(() {
      _error = null;
      _left = (mins * 60).round();
      _running = true;
    });
    _t?.cancel();
    _t = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted || _endsAt == null) return;
      final remaining = _endsAt!.difference(DateTime.now()).inSeconds;
      setState(() {
        _left = remaining < 0 ? 0 : remaining;
        if (remaining <= 0) {
          _running = false;
          _endsAt = null;
          _t?.cancel();
          HapticFeedback.heavyImpact();
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final mm = (_left ~/ 60).toString().padLeft(2, '0');
    final ss = (_left % 60).toString().padLeft(2, '0');
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
      children: [
        Center(
          child: Text(
            '$mm:$ss',
            style: TextStyle(
              fontSize: 72,
              fontWeight: FontWeight.w800,
              color: context.vkSand,
            ),
          ),
        ),
        const SizedBox(height: 24),
        TextField(
          controller: _min,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Minutes'),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            for (final m in [1, 5, 10, 25])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Pressable(
                    semanticLabel: '$m minutes',
                    onTap: () => setState(() => _min.text = '$m'),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 48),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                        color: context.vkCard,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: context.vkLine),
                      ),
                      child: Center(child: Text('$m min')),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        _bigButton(context, _running ? 'Restart timer' : 'Start timer', _start),
        if (_running) ...[
          const SizedBox(height: 12),
          _bigButton(context, 'Stop', () {
            _t?.cancel();
            setState(() {
              _running = false;
              _endsAt = null;
            });
          }),
        ],
        if (_error != null) ...[
          const SizedBox(height: 14),
          Text(_error!, style: const TextStyle(color: Color(0xFFB08D8D))),
        ],
        const SizedBox(height: 12),
        Text(
          'Keep Vorinkit open for the finish buzz — if the app is '
          'closed, the timer cannot alert you.',
          style: TextStyle(color: context.vkMuted, fontSize: 13),
        ),
      ],
    );
  }
}

// ---------------- Calculator ----------------
class _CalculatorBody extends StatefulWidget {
  const _CalculatorBody();
  @override
  State<_CalculatorBody> createState() => _CalculatorBodyState();
}

class _CalculatorBodyState extends State<_CalculatorBody> {
  String _expr = '';
  String _result = '';

  double _eval(String e) {
    // Small safe evaluator: + - * / % ^ parentheses, sqrt, pi.
    // Implicit multiplication works: 2π, 2(3+1), (1+1)(2+2), 3√9.
    // ^ is right-associative: 2^3^2 = 2^(3^2).
    final s = e
        .replaceAll('×', '*')
        .replaceAll('÷', '/')
        .replaceAll('π', '(${math.pi})')
        .replaceAll('√', 'sqrt');
    var pos = 0;
    late double Function() parseExpr;
    late double Function() parseTerm;
    late double Function() parseFactor;
    late double Function() parseAtom;
    void skip() {
      while (pos < s.length && s[pos] == ' ') pos++;
    }

    parseExpr = () {
      var v = parseTerm();
      while (true) {
        skip();
        if (pos >= s.length || (s[pos] != '+' && s[pos] != '-')) break;
        final op = s[pos++];
        final r = parseTerm();
        v = op == '+' ? v + r : v - r;
      }
      return v;
    };

    parseTerm = () {
      var v = parseFactor();
      while (true) {
        skip();
        if (pos >= s.length) break;
        final c = s[pos];
        if (c == '*' || c == '/' || c == '%') {
          pos++;
          final r = parseFactor();
          v = c == '*'
              ? v * r
              : c == '/'
              ? v / r
              : v % r;
        } else if (c == '(' ||
            c == '.' ||
            RegExp(r'[0-9]').hasMatch(c) ||
            s.startsWith('sqrt', pos)) {
          v = v * parseFactor(); // implicit multiplication
        } else {
          break;
        }
      }
      return v;
    };

    parseFactor = () {
      skip();
      if (pos < s.length && s[pos] == '-') {
        pos++;
        return -parseFactor();
      }
      final v = parseAtom();
      skip();
      if (pos < s.length && s[pos] == '^') {
        pos++;
        return math.pow(v, parseFactor()).toDouble(); // right-assoc
      }
      return v;
    };

    parseAtom = () {
      skip();
      if (pos >= s.length) throw const FormatException();
      if (s.startsWith('sqrt', pos)) {
        pos += 4;
        return math.sqrt(parseFactor());
      }
      if (s[pos] == '(') {
        pos++;
        final v = parseExpr();
        skip();
        if (pos >= s.length || s[pos] != ')') {
          throw const FormatException();
        }
        pos++;
        return v;
      }
      if (s[pos] == '-') {
        pos++;
        return -parseAtom();
      }
      final start = pos;
      var dots = 0;
      while (pos < s.length && RegExp(r'[0-9.]').hasMatch(s[pos])) {
        if (s[pos] == '.') dots++;
        pos++;
      }
      if (start == pos || dots > 1) throw const FormatException();
      return double.parse(s.substring(start, pos));
    };

    final v = parseExpr();
    skip();
    if (pos < s.length) throw const FormatException();
    return v;
  }

  String _fmtResult(double v) {
    if (!v.isFinite) return 'Error';
    if (v == v.roundToDouble() && v.abs() < 1e15) return '${v.toInt()}';
    if (v.abs() >= 1e15 || (v != 0 && v.abs() < 1e-9)) {
      // Keep the exponent intact; only trim mantissa zeros.
      final parts = v.toStringAsExponential(6).split('e');
      final mantissa = parts[0].replaceAll(RegExp(r'\.?0+$'), '');
      return '${mantissa}e${parts[1]}';
    }
    return v.toStringAsPrecision(10).replaceAll(RegExp(r'\.?0+$'), '');
  }

  void _press(String k) {
    setState(() {
      if (k == 'C') {
        _expr = '';
        _result = '';
      } else if (k == '⌫') {
        if (_expr.isNotEmpty) _expr = _expr.substring(0, _expr.length - 1);
      } else if (k == '=') {
        try {
          final v = _eval(_expr);
          _result = _fmtResult(v);
        } catch (_) {
          _result = 'Error';
        }
      } else {
        _expr += k;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    const keys = [
      'C',
      '(',
      ')',
      '÷',
      '7',
      '8',
      '9',
      '×',
      '4',
      '5',
      '6',
      '-',
      '1',
      '2',
      '3',
      '+',
      'π',
      '0',
      '.',
      '=',
      '√',
      '^',
      '%',
      '⌫',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 26),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: context.vkCard,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: context.vkLine),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  _expr.isEmpty ? '0' : _expr,
                  style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (_result.isNotEmpty)
                  Text(
                    _result,
                    style: TextStyle(
                      fontSize: 44,
                      fontWeight: FontWeight.w800,
                      color: context.vkSand,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: GridView.count(
              crossAxisCount: 4,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.25,
              children: [
                for (final k in keys)
                  Pressable(
                    semanticLabel: switch (k) {
                      '⌫' => 'Delete',
                      'C' => 'Clear',
                      '÷' => 'Divide',
                      '×' => 'Multiply',
                      '-' => 'Minus',
                      '+' => 'Plus',
                      '=' => 'Equals',
                      '.' => 'Decimal point',
                      'π' => 'Pi',
                      '√' => 'Square root',
                      '^' => 'Power',
                      '%' => 'Percent',
                      '(' => 'Open bracket',
                      ')' => 'Close bracket',
                      _ => k,
                    },
                    onTap: () => _press(k),
                    child: Container(
                      decoration: BoxDecoration(
                        color: k == '=' ? VK.sand : context.vkCard,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: context.vkLine),
                      ),
                      child: Center(
                        child: Text(
                          k,
                          style: TextStyle(
                            fontSize: 23,
                            fontWeight: FontWeight.w700,
                            color: k == '='
                                ? const Color(0xFF201A12)
                                : context.vkText,
                          ),
                        ),
                      ),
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

// ---------------- Document scanner (pick + OCR/PDF) ----------------
class _DocScanBody extends StatefulWidget {
  final Store store;
  const _DocScanBody({required this.store});
  @override
  State<_DocScanBody> createState() => _DocScanBodyState();
}

class _DocScanBodyState extends State<_DocScanBody> {
  List<File> _pages = [];
  String? _status;
  String? _ocrText;
  File? _pdf;
  bool _busy = false;

  Future<void> _pick() async {
    final res = await FilePicker.pickFiles(type: FileType.image);
    final files = res
        .where((f) => f.path != null)
        .map((f) => File(f.path!))
        .toList();
    if (files.isEmpty || !mounted) return;
    setState(() {
      _pages = files;
      _pdf = null;
      _ocrText = null;
      _status = '${files.length} page photo(s) ready.';
    });
  }

  Future<Directory> _outDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/outputs');
    await dir.create(recursive: true);
    return dir;
  }

  Future<void> _makePdf() async {
    if (_pages.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _status = 'Cleaning up pages and making your PDF…';
    });
    try {
      final handler = fileHandlers()['scan_to_pdf']!;
      final r = await handler(
        ToolInput(files: _pages, outDir: await _outDir()),
        (_) {},
      );
      if (!mounted) return;
      setState(() {
        _pdf = r.file;
        _status = r.note ?? 'PDF ready.';
      });
      widget.store.addHistory(
        'document_scanner',
        'Document scanner',
        'Scanned PDF',
      );
    } on ToolError catch (e) {
      if (mounted) setState(() => _status = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _status =
              'Could not make a PDF from those photos. Try clearer images.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _readText() async {
    if (_pages.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _status = 'Reading the text on your phone…';
    });
    try {
      final handler = fileHandlers()['image_to_text_ocr']!;
      final outDir = await _outDir();
      final parts = <String>[];
      for (final page in _pages) {
        final r = await handler(
          ToolInput(files: [page], outDir: outDir),
          (_) {},
        );
        if ((r.text ?? '').trim().isNotEmpty) parts.add(r.text!.trim());
      }
      if (!mounted) return;
      setState(() {
        _ocrText = parts.isEmpty
            ? 'No readable text found in those photos.'
            : parts.join('\n\n');
        _status = 'Done — text read on your phone, nothing uploaded.';
      });
    } on ToolError catch (e) {
      if (mounted) setState(() => _status = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _status = 'Could not read text from those photos.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
      children: [
        Icon(LucideIcons.scanText, size: 64, color: context.vkSand),
        const SizedBox(height: 18),
        const Text(
          'Pick photos of document pages. Vorinkit can clean them up '
          'into a PDF or read the text — all on your phone. '
          '(It uses photos you pick; it does not auto-crop edges.)',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16, height: 1.45),
        ),
        const SizedBox(height: 24),
        _bigButton(
          context,
          _pages.isEmpty ? 'Pick page photos' : 'Pick different photos',
          _busy ? null : _pick,
        ),
        if (_pages.isNotEmpty) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _bigButton(context, 'Make PDF', _busy ? null : _makePdf),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _bigButton(
                  context,
                  'Read text',
                  _busy ? null : _readText,
                ),
              ),
            ],
          ),
        ],
        if (_busy) ...[
          const SizedBox(height: 16),
          const Center(child: CircularProgressIndicator()),
        ],
        if (_status != null) ...[
          const SizedBox(height: 16),
          Text(
            _status!,
            textAlign: TextAlign.center,
            style: TextStyle(color: context.vkMuted),
          ),
        ],
        if (_pdf != null) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _bigButton(context, 'Share PDF', () async {
                  await SharePlus.instance.share(
                    ShareParams(files: [XFile(_pdf!.path)]),
                  );
                }),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _bigButton(context, 'Save PDF', () async {
                  await FilePicker.saveFile(
                    dialogTitle: 'Save PDF',
                    fileName: _pdf!.path.split('/').last,
                    bytes: await _pdf!.readAsBytes(),
                  );
                }),
              ),
            ],
          ),
        ],
        if (_ocrText != null) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.vkCard,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: context.vkLine),
            ),
            child: SelectableText(
              _ocrText!,
              style: const TextStyle(fontSize: 15, height: 1.45),
            ),
          ),
          const SizedBox(height: 12),
          _bigButton(
            context,
            'Copy text',
            () => Clipboard.setData(ClipboardData(text: _ocrText!)),
          ),
        ],
      ],
    );
  }
}

// ---------------- Vault ----------------
class _VaultBody extends StatefulWidget {
  const _VaultBody();
  @override
  State<_VaultBody> createState() => _VaultBodyState();
}

class _VaultBodyState extends State<_VaultBody> {
  final _pass = TextEditingController();
  final _note = TextEditingController();
  String? _msg;
  bool _unlocked = false;

  @override
  void dispose() {
    _pass.dispose();
    _note.dispose();
    super.dispose();
  }

  void _lock() {
    setState(() {
      _note.clear();
      _pass.clear();
      _unlocked = false;
      _msg = 'Locked. Plaintext cleared from this screen.';
    });
  }

  Future<String> _vault(String mode, String text) async {
    final handler = mediaHandlers()['secure_notes_vault']!;
    final r = await handler(
      ToolInput(
        text: text,
        fields: {'password': _pass.text, 'mode': mode},
        outDir: Directory.systemTemp,
      ),
      (_) {},
    );
    return r.text ?? '';
  }

  Future<void> _save() async {
    if (_pass.text.length < 8) {
      setState(() => _msg = 'Use a password of at least 8 characters.');
      return;
    }
    final p = await SharedPreferences.getInstance();
    final existing = p.getString('vault');
    if (existing != null && !_unlocked) {
      // Never silently overwrite a vault the user hasn't opened: a typo
      // or a stranger with the phone could destroy the note.
      if (!mounted) return;
      final replace = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Replace saved note?'),
          content: const Text(
            'A vault note already exists and is not unlocked. '
            'Replacing it destroys the old note forever. '
            'Open it first if you want to keep it.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep old note'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Replace it'),
            ),
          ],
        ),
      );
      if (replace != true) return;
    }
    try {
      final locked = await _vault('lock', _note.text);
      await p.setString('vault', locked);
      await p.remove('vaultCheck');
      if (!mounted) return;
      setState(() {
        _unlocked = true;
        _msg = 'Saved. Locked with your password (AES-256).';
      });
    } on ToolError catch (e) {
      if (mounted) setState(() => _msg = e.message);
    }
  }

  Future<void> _open() async {
    final p = await SharedPreferences.getInstance();
    final locked = p.getString('vault');
    if (locked == null) {
      setState(() => _msg = 'No note yet. Write one and tap Save.');
      return;
    }
    try {
      final plain = await _vault('unlock', locked);
      if (!mounted) return;
      setState(() {
        _note.text = plain;
        _unlocked = true;
        _msg = 'Unlocked.';
      });
    } catch (_) {
      if (mounted) setState(() => _msg = 'Wrong password.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
      children: [
        TextField(
          controller: _pass,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'Vault password'),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _note,
          minLines: 8,
          maxLines: 14,
          decoration: const InputDecoration(hintText: 'Your private note…'),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(child: _bigButton(context, 'Open', _open)),
            const SizedBox(width: 12),
            Expanded(child: _bigButton(context, 'Save', _save)),
            if (_unlocked) ...[
              const SizedBox(width: 12),
              Expanded(child: _bigButton(context, 'Lock', _lock)),
            ],
          ],
        ),
        if (_msg != null) ...[
          const SizedBox(height: 14),
          Text(_msg!, style: TextStyle(color: context.vkMuted)),
        ],
        const SizedBox(height: 12),
        Text(
          'The note is scrambled with your password and kept only on '
          'this phone. If you forget the password it cannot be recovered.',
          style: TextStyle(color: context.vkMuted, fontSize: 13),
        ),
      ],
    );
  }
}

// ---------------- TOTP ----------------
class _TotpBody extends StatefulWidget {
  const _TotpBody();
  @override
  State<_TotpBody> createState() => _TotpBodyState();
}

class _TotpBodyState extends State<_TotpBody> {
  final _name = TextEditingController();
  final _secret = TextEditingController();
  static const _storage = FlutterSecureStorage();
  static const _storageKey = 'totp_entries_v1';
  List<(String, String)> _entries = [];
  Timer? _t;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _name.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _persist() async {
    // JSON in secure storage (Keychain/Keystore-backed), never
    // pipe-joined plaintext in SharedPreferences.
    await _storage.write(
      key: _storageKey,
      value: jsonEncode([
        for (final e in _entries) {'name': e.$1, 'secret': e.$2},
      ]),
    );
  }

  Future<void> _load() async {
    try {
      final raw = await _storage.read(key: _storageKey);
      if (raw != null) {
        final list = jsonDecode(raw) as List;
        if (!mounted) return;
        setState(() {
          _entries = [
            for (final e in list)
              if (e is Map && e['name'] is String && e['secret'] is String)
                (e['name'] as String, e['secret'] as String),
          ];
        });
        return;
      }
    } catch (_) {}
    // Migrate legacy plaintext SharedPreferences entries, then delete
    // the plaintext copy.
    try {
      final p = await SharedPreferences.getInstance();
      final legacy = p.getStringList('totp') ?? [];
      if (legacy.isEmpty) return;
      final migrated = <(String, String)>[];
      for (final e in legacy) {
        final cut = e.lastIndexOf('|');
        if (cut <= 0) continue;
        final secret = e.substring(cut + 1).trim().toUpperCase();
        if (_isValidBase32(secret)) {
          migrated.add((e.substring(0, cut), secret));
        }
      }
      _entries = migrated;
      await _persist();
      await p.remove('totp');
      if (mounted) setState(() {});
    } catch (_) {}
  }

  bool _isValidBase32(String secret) {
    final clean = secret.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
    if (clean.length < 16) return false; // at least ~10 bytes of key
    if (!RegExp(r'^[A-Z2-7]+={0,6}$').hasMatch(clean)) return false;
    try {
      return _base32Decode(clean).length >= 10;
    } catch (_) {
      return false;
    }
  }

  Future<void> _add() async {
    final secret = _secret.text.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
    if (!_isValidBase32(secret)) {
      setState(
        () => _error =
            'That secret key does not look valid. Paste the base32 key '
            '(letters A-Z and digits 2-7) from the service, at least '
            '16 characters.',
      );
      return;
    }
    setState(() {
      _error = null;
      _entries.add((
        _name.text.trim().isEmpty ? 'Account' : _name.text.trim(),
        secret,
      ));
    });
    await _persist();
    _name.clear();
    _secret.clear();
  }

  Future<void> _delete(int index) async {
    final name = _entries[index].$1;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete $name?'),
        content: const Text(
          'Its codes will stop working here. Make sure you can still '
          'sign in another way first.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _entries.removeAt(index));
    await _persist();
  }

  String _code(String secret) {
    try {
      final key = _base32Decode(secret);
      final counter = DateTime.now().millisecondsSinceEpoch ~/ 30000;
      final msg = ByteData(8)..setUint64(0, counter);
      final mac = Hmac(sha1, key).convert(msg.buffer.asUint8List()).bytes;
      final offset = mac.last & 0x0f;
      final binary =
          ((mac[offset] & 0x7f) << 24) |
          ((mac[offset + 1] & 0xff) << 16) |
          ((mac[offset + 2] & 0xff) << 8) |
          (mac[offset + 3] & 0xff);
      return (binary % 1000000).toString().padLeft(6, '0');
    } catch (_) {
      return '------';
    }
  }

  List<int> _base32Decode(String s) {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    var bits = 0, value = 0;
    final out = <int>[];
    for (final ch in s.replaceAll('=', '').split('')) {
      final idx = alphabet.indexOf(ch);
      if (idx < 0) throw const FormatException();
      value = (value << 5) | idx;
      bits += 5;
      if (bits >= 8) {
        out.add((value >> (bits - 8)) & 0xff);
        bits -= 8;
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final remain = 30 - (DateTime.now().second % 30);
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
      children: [
        for (var i = 0; i < _entries.length; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            decoration: BoxDecoration(
              color: context.vkCard,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: context.vkLine),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _entries[i].$1,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'New code in ${remain}s',
                        style: TextStyle(fontSize: 13, color: context.vkMuted),
                      ),
                    ],
                  ),
                ),
                Text(
                  _code(_entries[i].$2),
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 3,
                    color: context.vkSand,
                  ),
                ),
                IconButton(
                  icon: Icon(LucideIcons.trash2, color: context.vkMuted),
                  tooltip: 'Delete account',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () => _delete(i),
                ),
              ],
            ),
          ),
        const SizedBox(height: 10),
        TextField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _secret,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(labelText: 'Secret key (base32)'),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: Color(0xFFB08D8D))),
        ],
        const SizedBox(height: 16),
        _bigButton(context, 'Add account', _add),
        const SizedBox(height: 12),
        Text(
          'Codes are made on your phone. Secrets are kept in secure storage and never leave it.',
          style: TextStyle(color: context.vkMuted, fontSize: 13),
        ),
      ],
    );
  }
}

// ---------------- Color picker ----------------
class _ColorPickerBody extends StatefulWidget {
  const _ColorPickerBody();
  @override
  State<_ColorPickerBody> createState() => _ColorPickerBodyState();
}

class _ColorPickerBodyState extends State<_ColorPickerBody> {
  Uint8List? _bytes;
  img.Image? _image;
  String? _picked;
  Color? _pickedColor;
  String? _error;

  Future<void> _pick() async {
    final res = await FilePicker.pickFiles(type: FileType.image);
    final path = res.firstOrNull?.path;
    if (path == null) return;
    try {
      final bytes = await File(path).readAsBytes();
      final decoded = img.decodeImage(bytes);
      if (!mounted) return;
      if (decoded == null) {
        setState(
          () =>
              _error = 'That image could not be read. Try a JPG or PNG photo.',
        );
        return;
      }
      // Bake EXIF orientation so tap coordinates match what is shown;
      // re-encode the displayed bytes from the oriented image.
      final oriented = img.bakeOrientation(decoded);
      setState(() {
        _image = oriented;
        _bytes = Uint8List.fromList(img.encodePng(oriented));
        _picked = null;
        _pickedColor = null;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'That image could not be read.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
      children: [
        if (_error != null) ...[
          Text(_error!, style: const TextStyle(color: Color(0xFFB08D8D))),
          const SizedBox(height: 14),
        ],
        if (_bytes == null)
          _bigButton(context, 'Pick an image', _pick)
        else ...[
          LayoutBuilder(
            builder: (context, c) {
              return GestureDetector(
                onTapDown: (d) {
                  final image = _image;
                  if (image == null) return;
                  final dx = (d.localPosition.dx / c.maxWidth * image.width)
                      .clamp(0, image.width - 1)
                      .toInt();
                  // height unknown until layout; approximate with width ratio
                  final displayH = c.maxWidth * image.height / image.width;
                  final dy = (d.localPosition.dy / displayH * image.height)
                      .clamp(0, image.height - 1)
                      .toInt();
                  final px = image.getPixel(dx, dy);
                  String h(num v) =>
                      v.toInt().toRadixString(16).padLeft(2, '0');
                  final a = px.a.toInt();
                  // Include alpha when the pixel is not fully opaque.
                  final hex =
                      (a < 255
                              ? '#${h(px.a)}${h(px.r)}${h(px.g)}${h(px.b)}'
                              : '#${h(px.r)}${h(px.g)}${h(px.b)}')
                          .toUpperCase();
                  setState(() {
                    _picked = hex;
                    _pickedColor = Color.fromARGB(
                      a,
                      px.r.toInt(),
                      px.g.toInt(),
                      px.b.toInt(),
                    );
                  });
                },
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Image.memory(_bytes!, fit: BoxFit.contain),
                ),
              );
            },
          ),
          const SizedBox(height: 18),
          if (_picked != null)
            Row(
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: _pickedColor,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: context.vkLine),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    _picked!,
                    style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                _bigButton(
                  context,
                  'Copy',
                  () => Clipboard.setData(ClipboardData(text: _picked!)),
                ),
              ],
            )
          else
            Text(
              'Tap anywhere on the image to pick its color.',
              style: TextStyle(color: context.vkMuted),
            ),
          const SizedBox(height: 16),
          _bigButton(context, 'Pick another image', _pick),
        ],
      ],
    );
  }
}

// ---------------- World clock ----------------
class _WorldClockBody extends StatefulWidget {
  const _WorldClockBody();
  @override
  State<_WorldClockBody> createState() => _WorldClockBodyState();
}

class _WorldClockBodyState extends State<_WorldClockBody> {
  Timer? _t;
  static const _cities = [
    ('Dubai', 'Asia/Dubai'),
    ('Karachi', 'Asia/Karachi'),
    ('London', 'Europe/London'),
    ('New York', 'America/New_York'),
    ('Los Angeles', 'America/Los_Angeles'),
    ('Tokyo', 'Asia/Tokyo'),
    ('Sydney', 'Australia/Sydney'),
    ('Moscow', 'Europe/Moscow'),
    ('Paris', 'Europe/Paris'),
    ('Singapore', 'Asia/Singapore'),
  ];

  @override
  void initState() {
    super.initState();
    tzdata.initializeTimeZones();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
      children: [
        for (final (city, zone) in _cities)
          Builder(
            builder: (context) {
              final now = tz.TZDateTime.now(tz.getLocation(zone));
              final hh = now.hour.toString().padLeft(2, '0');
              final mm = now.minute.toString().padLeft(2, '0');
              final ss = now.second.toString().padLeft(2, '0');
              const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
              const months = [
                'Jan',
                'Feb',
                'Mar',
                'Apr',
                'May',
                'Jun',
                'Jul',
                'Aug',
                'Sep',
                'Oct',
                'Nov',
                'Dec',
              ];
              final date =
                  '${days[now.weekday - 1]} ${now.day} ${months[now.month - 1]}';
              final off = now.timeZoneOffset;
              final sign = off.isNegative ? '-' : '+';
              final oh = off.inHours.abs().toString().padLeft(2, '0');
              final om = (off.inMinutes.abs() % 60).toString().padLeft(2, '0');
              final offset = 'UTC$sign$oh:$om';
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 16,
                ),
                decoration: BoxDecoration(
                  color: context.vkCard,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: context.vkLine),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            city,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '$date · $offset',
                            style: TextStyle(
                              fontSize: 13,
                              color: context.vkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '$hh:$mm:$ss',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: context.vkSand,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}
