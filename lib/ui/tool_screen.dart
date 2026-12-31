import 'dart:async';
import 'dart:io';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/registry_data.dart';
import '../core/store.dart';
import '../core/kinds.dart';
import '../core/pack_manager.dart';
import '../core/types.dart';
import '../engines/engines_text.dart';
import '../engines/engines_files.dart';
import '../engines/engines_media.dart';
import 'theme.dart';
import 'specials.dart';

Map<String, ToolHandler> allHandlers() => {
  ...textDevHandlers(),
  ...fileHandlers(),
  ...mediaHandlers(),
};

List<String> fieldsFor(ToolDef t) => [
  ...(textDevFields[t.id] ?? const []),
  ...(fileFields[t.id] ?? const []),
  ...(mediaFields[t.id] ?? const []),
];

bool isPackTool(ToolDef t) =>
    filePackTools.contains(t.id) || mediaPackTools.contains(t.id);

/// The two tools that run on the downloadable AI pack models. Kept
/// independent of the engines' pack sets so the download UI works
/// whichever way the engines classify them.
bool isAiPackTool(ToolDef t) => kAiPackToolIds.contains(t.id);

/// Which extra pack a pack tool needs, in plain language.
String packExplanation(ToolDef t) {
  if (t.id == 'upscale_image_ai_pack') {
    return 'This needs the AI pack: an on-device super-resolution '
        'model that invents real detail when enlarging. Download it '
        'once (9.4 MB) below; then it runs on your phone and photos '
        'are never uploaded. Resize image works now for plain '
        'enlarging.';
  }
  if (t.id == 'remove_image_background_ai_pack') {
    return 'This needs the AI pack: an on-device segmentation model '
        'that finds the subject. Download it once (9.4 MB) below; '
        'then it runs on your phone and photos are never uploaded.';
  }
  return 'This tool needs an extra pack. See Settings → Extra packs.';
}

/// Batch mode cap: sequential on-device runs, so keep it bounded.
const int kBatchCap = 20;

enum BatchStatus { pending, running, done, error }

class _BatchItem {
  final File file;
  final String name;
  BatchStatus status = BatchStatus.pending;
  double progress = 0;
  String? message;
  ToolResult? result;
  _BatchItem(this.file, this.name);
}

/// Plain-language batch summary, e.g. "3 of 5 done · 2 failed".
String batchSummaryText(int done, int failed, int total) {
  if (total == 0) return 'No files in batch.';
  if (failed == 0) return 'All $total ${total == 1 ? 'file' : 'files'} done.';
  return '$done of $total done · $failed failed.';
}

class ToolScreen extends StatefulWidget {
  final ToolDef tool;
  final Store store;

  /// Pre-filled main text box (e.g. magic-plus "Paste text").
  final String? initialText;

  /// Pre-selected file (e.g. shared into the app), shown exactly as if
  /// the user had picked it. [initialFileName] is the display name to
  /// use when [initialFilePath] is a cache/temp path whose own name is
  /// meaningless. Ignored by special screens, which have no file input.
  final String? initialFilePath;
  final String? initialFileName;

  /// Injectable for tests; normally created from the app support dir.
  /// Only used by the AI pack tools' download UI.
  final PackManager? packManager;
  const ToolScreen({
    super.key,
    required this.tool,
    required this.store,
    this.initialText,
    this.initialFilePath,
    this.initialFileName,
    this.packManager,
  });
  @override
  State<ToolScreen> createState() => _ToolScreenState();
}

class _ToolScreenState extends State<ToolScreen> {
  final _textCtrl = TextEditingController();
  final Map<String, TextEditingController> _fieldCtrls = {};
  List<File> _files = [];
  double _slider = 0.5;
  String _quality = 'Balanced';
  String _modeChoice = '';
  bool _running = false;
  double _progress = 0;
  ToolResult? _result;
  String? _error;
  int _runToken = 0;
  // Display names by path (picked files + shared-in initial file).
  final Map<String, String> _displayNames = {};
  List<_BatchItem> _batch = [];
  String? _batchNote;
  // AI pack state (AI tools only): null = still checking.
  bool? _aiPackInstalled;
  bool _aiDownloading = false;
  double? _aiDownloadFraction;
  PackCancelToken? _aiCancelToken;
  String? _aiPackError;

  ToolDef get tool => widget.tool;
  ToolKind get kind => kindOf(tool);

  @override
  void initState() {
    super.initState();
    if (widget.initialText != null) _textCtrl.text = widget.initialText!;
    final initialPath = widget.initialFilePath;
    if (initialPath != null && initialPath.isNotEmpty) {
      _files = [File(initialPath)];
      final name = widget.initialFileName;
      if (name != null && name.isNotEmpty) {
        _displayNames[initialPath] = name;
      }
    }
    for (final f in fieldsFor(tool)) {
      _fieldCtrls[f.split(':').first] = TextEditingController();
    }
    _modeChoice = textDevChoices[tool.id]?.first ?? '';
    if (isAiPackTool(tool)) _checkAiPack();
  }

  Future<PackManager> _ensurePackManager() async =>
      widget.packManager ?? await PackManager.create();

  Future<void> _checkAiPack() async {
    try {
      final manager = await _ensurePackManager();
      final installed = await manager.isPackInstalled(kAiPackId);
      if (mounted) setState(() => _aiPackInstalled = installed);
    } catch (_) {
      // Treat an unreadable registry as not installed; downloading
      // again repairs it, and the download surfaces real errors.
      if (mounted) setState(() => _aiPackInstalled = false);
    }
  }

  /// Download + install the AI pack from this tool screen, with
  /// progress and cancel. Uses the online manifest entry when it can
  /// be fetched (so updates are picked up), else the embedded entry.
  Future<void> _downloadAiPack() async {
    if (_aiDownloading) return;
    final token = PackCancelToken();
    setState(() {
      _aiDownloading = true;
      _aiCancelToken = token;
      _aiDownloadFraction = null;
      _aiPackError = null;
    });
    try {
      final manager = await _ensurePackManager();
      var info = kAiPackInfo;
      try {
        for (final p in await manager.fetchManifest(cancelToken: token)) {
          if (p.id == kAiPackId) info = p;
        }
      } on PackException catch (e) {
        if (e.kind == PackErrorKind.cancelled) rethrow;
        // Manifest unreachable: the embedded entry has the same real
        // URLs/hashes, so the download can still proceed honestly.
      }
      await manager.downloadAndInstall(
        info,
        cancelToken: token,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(
            () => _aiDownloadFraction = (total != null && total > 0)
                ? (received / total).clamp(0.0, 1.0)
                : null,
          );
        },
      );
      if (!mounted) return;
      setState(() => _aiPackInstalled = true);
      _snack('AI pack installed. This tool is ready to use.');
    } on PackException catch (e) {
      if (mounted) setState(() => _aiPackError = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _aiPackError =
              'Something went wrong downloading the AI pack. '
              'Check your connection and free storage, then try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _aiDownloading = false;
          _aiCancelToken = null;
          _aiDownloadFraction = null;
        });
      }
    }
  }

  /// True while this tool cannot run because its pack is missing.
  bool get _needsPack =>
      isAiPackTool(tool) ? _aiPackInstalled != true : isPackTool(tool);

  @override
  void dispose() {
    _textCtrl.dispose();
    for (final c in _fieldCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Form tools whose handler also reads an optional file: QR designer
  /// logo, and hash generators in file mode.
  bool get _wantsOptionalFile => const {
    'qr_designer_colors_logo',
    'md5_hash_generator',
    'sha_1_hash_generator',
    'sha_256_hash_generator',
    'sha_512_hash_generator',
  }.contains(tool.id);

  String _nameOf(File f) => _displayNames[f.path] ?? f.path.split('/').last;

  /// Batch is only honest for single-file tools: multi-file tools
  /// (merge, collage…) already take many files as one job.
  bool get _batchEligible =>
      (kind == ToolKind.file || kind == ToolKind.image) &&
      !isPackTool(tool) &&
      !isAiPackTool(tool);

  void _hapticSuccess() {
    if (widget.store.haptics) HapticFeedback.mediumImpact();
  }

  void _hapticError() {
    if (!widget.store.haptics) return;
    HapticFeedback.heavyImpact();
    // Second buzz so an error feels different from a success tick.
    unawaited(
      Future<void>.delayed(
        const Duration(milliseconds: 140),
        HapticFeedback.vibrate,
      ),
    );
  }

  double get _sliderValue => _quality == 'Small'
      ? 0.2
      : _quality == 'Best'
      ? 0.9
      : hasAmountSlider(tool)
      ? _slider
      : 0.5;

  /// One input construction shared by single and batch runs, so batch
  /// reuses the current text, field values, slider and mode per file.
  ToolInput _buildInput(Directory outDir, List<File> files) => ToolInput(
    text: _textCtrl.text,
    files: files,
    fields: {for (final e in _fieldCtrls.entries) e.key: e.value.text},
    slider: _sliderValue,
    choice: _modeChoice,
    outDir: outDir,
  );

  Future<Directory> _outDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/outputs');
    await dir.create(recursive: true);
    return dir;
  }

  Future<void> _pickFiles() async {
    final multi = kind == ToolKind.files || kind == ToolKind.images;
    final res = multi
        ? await FilePicker.pickFiles()
        : [await FilePicker.pickFile()].whereType<PlatformFile>().toList();
    if (res.isEmpty || !mounted) return;
    setState(() {
      _files = res
          .where((f) => f.path != null)
          .map((f) => File(f.path!))
          .toList();
      for (final f in res) {
        if (f.path != null && f.name.isNotEmpty) {
          _displayNames[f.path!] = f.name;
        }
      }
      _result = null;
      _error = null;
    });
  }

  Future<void> _run() async {
    final handler = allHandlers()[tool.id];
    if (handler == null) {
      setState(
        () => _error = isAiPackTool(tool)
            ? 'Download the AI pack first, then run this tool.'
            : 'This tool needs an extra pack. See Settings → Extra packs.',
      );
      _hapticError();
      return;
    }
    final token = ++_runToken;
    setState(() {
      _running = true;
      _progress = 0;
      _error = null;
      _result = null;
    });
    try {
      final input = _buildInput(await _outDir(), _files);
      final result = await handler(input, (p) {
        if (mounted && token == _runToken) {
          setState(() => _progress = p.clamp(0, 1));
        }
      });
      if (!mounted || token != _runToken) return;
      setState(() {
        _result = result;
        _running = false;
      });
      _hapticSuccess();
      widget.store.addHistory(
        tool.id,
        tool.name,
        result.bigNumber ?? result.file?.path.split('/').last ?? '',
      );
    } on ToolError catch (e) {
      if (!mounted || token != _runToken) return;
      setState(() {
        _error = e.message;
        _running = false;
      });
      _hapticError();
    } catch (e) {
      if (!mounted || token != _runToken) return;
      setState(() {
        _error = 'Something went wrong with that file. Try another one, or check it is not damaged.';
        _running = false;
      });
      _hapticError();
    }
  }

  // ---------------- Batch mode (single-file tools) ----------------

  Future<void> _pickBatch() async {
    final res = await FilePicker.pickFiles();
    if (res.isEmpty || !mounted) return;
    final picked = res.where((f) => f.path != null).toList();
    if (picked.isEmpty) return;
    setState(() {
      _batch = picked
          .take(kBatchCap)
          .map((f) => _BatchItem(File(f.path!), f.name))
          .toList();
      _batchNote = picked.length > kBatchCap
          ? 'Batch is capped at $kBatchCap files, so the first '
                '$kBatchCap were kept.'
          : null;
      _result = null;
      _error = null;
    });
  }

  /// Runs the handler once per batch file, sequentially, reusing the
  /// current field/text/slider/mode values for every file. One file
  /// failing never stops the rest.
  Future<void> _runBatch() async {
    final handler = allHandlers()[tool.id];
    if (handler == null || _batch.isEmpty || _running) return;
    final token = ++_runToken;
    setState(() {
      _running = true;
      _progress = 0;
      _error = null;
      _result = null;
      for (final item in _batch) {
        item.status = BatchStatus.pending;
        item.progress = 0;
        item.message = null;
        item.result = null;
      }
    });
    Directory outDir;
    try {
      outDir = await _outDir();
    } catch (_) {
      if (!mounted || token != _runToken) return;
      setState(() {
        _running = false;
        _error = 'Could not open the output folder on this phone.';
      });
      _hapticError();
      return;
    }
    var done = 0, failed = 0;
    for (final item in _batch) {
      if (!mounted || token != _runToken) return; // stopped
      setState(() => item.status = BatchStatus.running);
      try {
        final result = await handler(_buildInput(outDir, [item.file]), (p) {
          if (mounted && token == _runToken) {
            setState(() {
              item.progress = p.clamp(0, 1);
              _progress = (done + failed + item.progress) / _batch.length;
            });
          }
        });
        if (!mounted || token != _runToken) return;
        done++;
        setState(() {
          item.status = BatchStatus.done;
          item.progress = 1;
          item.result = result;
          item.message =
              result.bigNumber ??
              result.file?.path.split('/').last ??
              (result.files.isNotEmpty
                  ? '${result.files.length} files created'
                  : result.note);
        });
      } on ToolError catch (e) {
        if (!mounted || token != _runToken) return;
        failed++;
        setState(() {
          item.status = BatchStatus.error;
          item.message = e.message;
        });
      } catch (_) {
        if (!mounted || token != _runToken) return;
        failed++;
        setState(() {
          item.status = BatchStatus.error;
          item.message =
              'Something went wrong with that file. It may be damaged.';
        });
      }
    }
    if (!mounted || token != _runToken) return;
    setState(() {
      _running = false;
      _progress = 1;
    });
    if (failed == 0) {
      _hapticSuccess();
    } else {
      _hapticError();
    }
    widget.store.addHistory(
      tool.id,
      tool.name,
      'Batch: ${batchSummaryText(done, failed, _batch.length)}',
    );
  }

  /// All output files across finished batch items (deduped), writing
  /// image-only results to temp PNGs so they can be shared/saved.
  Future<List<File>> _batchOutputFiles() async {
    final seen = <String>{};
    final out = <File>[];
    for (final item in _batch) {
      final r = item.result;
      if (r == null) continue;
      for (final f in await _filesForResult(r)) {
        if (seen.add(f.path)) out.add(f);
      }
    }
    return out;
  }

  Future<void> _shareBatch() async {
    try {
      final files = await _batchOutputFiles();
      if (files.isNotEmpty) {
        await SharePlus.instance.share(
          ShareParams(files: files.map((f) => XFile(f.path)).toList()),
        );
        return;
      }
      // Text-only results: share them combined, labelled per file.
      final texts = [
        for (final item in _batch)
          if (item.result?.text != null) '${item.name}:\n${item.result!.text}',
      ];
      if (texts.isNotEmpty) {
        await SharePlus.instance.share(ShareParams(text: texts.join('\n\n')));
      }
    } catch (_) {
      _snack('Sharing did not work on this phone.');
    }
  }

  Future<void> _saveFiles(List<File> files) async {
    for (final f in files) {
      final bytes = await f.readAsBytes();
      await FilePicker.saveFile(
        dialogTitle: files.length > 1
            ? 'Save file (one of ${files.length})'
            : 'Save file',
        fileName: f.path.split('/').last,
        bytes: bytes,
      );
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// "Run another": back to a clean screen for the next job.
  void _resetAll() {
    _runToken++;
    setState(() {
      _textCtrl.clear();
      for (final c in _fieldCtrls.values) {
        c.clear();
      }
      _files = [];
      _batch = [];
      _batchNote = null;
      _result = null;
      _error = null;
      _running = false;
      _progress = 0;
      _slider = 0.5;
      _quality = 'Balanced';
      _modeChoice = textDevChoices[tool.id]?.first ?? '';
    });
  }

  void _cancel() {
    _runToken++;
    setState(() {
      _running = false;
      for (final item in _batch) {
        if (item.status == BatchStatus.running) {
          item.status = BatchStatus.error;
          item.message = 'Stopped.';
        }
      }
      // Honest: we stop waiting, but a running engine can't always be
      // interrupted and may still finish (and write its output) in the
      // background. Its result is discarded here.
      _error =
          'Stopped waiting. The tool may still finish in the '
          'background; check History/outputs if a file appears.';
    });
  }

  /// Every distinct output file of a result (r.file is often also
  /// r.files.first — never share/save it twice), plus image results
  /// written to a temp PNG so they can be shared/saved too.
  Future<List<File>> _filesForResult(ToolResult r) async {
    final seen = <String>{};
    final out = <File>[];
    for (final f in [if (r.file != null) r.file!, ...r.files]) {
      if (seen.add(f.path)) out.add(f);
    }
    if (out.isEmpty && r.imageBytes != null) {
      final tmp = await getTemporaryDirectory();
      out.add(
        await writeOut(
          Directory('${tmp.path}/vorinkit-share'),
          '${tool.id}-result.png',
          r.imageBytes!,
        ),
      );
    }
    return out;
  }

  String? _resultText(ToolResult r) =>
      (r.text != null && r.text!.isNotEmpty) ? r.text : r.bigNumber;

  Future<void> _copyResult() async {
    final r = _result;
    final text = r == null ? null : _resultText(r);
    if (text == null) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (widget.store.haptics) HapticFeedback.lightImpact();
    _snack('Copied. Other apps may be able to read the clipboard.');
  }

  Future<void> _shareResult() async {
    final r = _result;
    if (r == null) return;
    try {
      final files = await _filesForResult(r);
      if (files.isNotEmpty) {
        await SharePlus.instance.share(
          ShareParams(files: files.map((f) => XFile(f.path)).toList()),
        );
      } else if (_resultText(r) != null) {
        await SharePlus.instance.share(ShareParams(text: _resultText(r)));
      }
    } catch (_) {
      _snack('Sharing did not work on this phone.');
    }
  }

  /// Open-with: there is no open-file plugin in this build, so this
  /// hands the file(s) to the system share sheet, where the user can
  /// pick another app to open them with. Labelled honestly in the UI
  /// as "Open with…" because that is what the sheet offers.
  Future<void> _openWithResult() async {
    final r = _result;
    if (r == null) return;
    try {
      final files = await _filesForResult(r);
      if (files.isEmpty) return;
      await SharePlus.instance.share(
        ShareParams(
          files: files.map((f) => XFile(f.path)).toList(),
          subject: tool.name,
        ),
      );
    } catch (_) {
      _snack('No app on this phone could open that file.');
    }
  }

  Future<void> _saveResult() async {
    final r = _result;
    if (r == null) return;
    try {
      await _saveFiles(await _filesForResult(r));
    } catch (_) {
      _snack('Saving did not work. Try Share instead.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (kind == ToolKind.special) {
      return SpecialScreen(tool: tool, store: widget.store);
    }
    // Rebuild on Store changes so the favorite star (and settings like
    // reduced motion) refresh immediately.
    return AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) => _scaffold(context),
    );
  }

  Widget _scaffold(BuildContext context) {
    final store = widget.store;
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
                6,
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
                          descOf(tool),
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
                        ? 'Remove from favorites'
                        : 'Add to favorites',
                    selected: fav,
                    onTap: () => store.toggleFav(tool.id),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Center(
                        child: AnimatedScale(
                          scale: fav ? 1.2 : 1,
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.elasticOut,
                          child: Icon(
                            LucideIcons.star,
                            color: fav ? context.vkSand : context.vkMuted,
                            size: 28,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
                children: [
                  if (isPackTool(tool) || isAiPackTool(tool))
                    _packNotice(context),
                  ..._inputWidgets(context),
                  if (_batchEligible) ...[
                    const SizedBox(height: 16),
                    _batchSection(context),
                  ],
                  const SizedBox(height: 20),
                  if ((textDevChoices[tool.id] ?? const []).isNotEmpty)
                    _modeChips(context),
                  if (hasQualitySlider(tool)) _qualitySlider(context),
                  if (hasAmountSlider(tool)) _amountSlider(context),
                  const SizedBox(height: 8),
                  if (_running)
                    ProcessingCard(
                      label: _batch.any((i) => i.status == BatchStatus.running)
                          ? '${tool.name} — batch'
                          : tool.name,
                      progress: _progress,
                      onStop: _cancel,
                    )
                  else
                    Pressable(
                      semanticLabel: _needsPack
                          ? isAiPackTool(tool)
                                ? 'Download the AI pack first'
                                : 'Needs extra pack'
                          : _batch.isNotEmpty
                          ? 'Run batch of ${_batch.length} files'
                          : tool.name,
                      onTap: _needsPack
                          ? null
                          : _batch.isNotEmpty
                          ? _runBatch
                          : _run,
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        decoration: BoxDecoration(
                          color: _needsPack ? context.vkLine : VK.sand,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Center(
                          child: Text(
                            _needsPack
                                ? isAiPackTool(tool)
                                      ? 'Download AI pack first'
                                      : 'Needs extra pack'
                                : _batch.isNotEmpty
                                ? 'Run batch (${_batch.length} files)'
                                : tool.name,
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
                    ),
                  const SizedBox(height: 12),
                  Center(
                    child: Text(
                      'Done on your phone. Nothing is uploaded.',
                      style: TextStyle(color: context.vkMuted, fontSize: 13),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 20),
                    ErrorCard(
                      message: _error!,
                      onRetry: _needsPack ? null : _run,
                      onDismiss: () => setState(() => _error = null),
                    ),
                  ],
                  if (_result != null) ...[
                    const SizedBox(height: 26),
                    const SuccessHeader(),
                    const SizedBox(height: 14),
                    Entrance(
                      index: 1,
                      enabled: !store.reducedMotion,
                      child: _resultWidgets(context, _result!),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Batch mode for single-file tools: pick many files, run the tool
  /// on each one by one with the settings on this screen.
  Widget _batchSection(BuildContext context) {
    final done = _batch.where((i) => i.status == BatchStatus.done).length;
    final failed = _batch.where((i) => i.status == BatchStatus.error).length;
    final finished = !_running && _batch.isNotEmpty && done + failed > 0;
    final pending = _batch.where((i) => i.status == BatchStatus.pending).length;
    final hasFileOutputs = _batch.any(
      (i) =>
          i.result != null &&
          (i.result!.file != null ||
              i.result!.files.isNotEmpty ||
              i.result!.imageBytes != null),
    );
    final hasOutputs = _batch.any(
      (i) =>
          i.result != null &&
          (i.result!.file != null ||
              i.result!.files.isNotEmpty ||
              i.result!.imageBytes != null ||
              i.result!.text != null),
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.vkCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.vkLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(LucideIcons.layers, color: context.vkSand),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Batch mode',
                  softWrap: true,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
              if (_batch.isNotEmpty && !_running)
                Pressable(
                  semanticLabel: 'Clear batch',
                  onTap: () => setState(() {
                    _batch = [];
                    _batchNote = null;
                  }),
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Icon(LucideIcons.x, color: context.vkMuted),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'For this single-file tool only: run it on up to $kBatchCap '
            'files, one by one, using the settings on this screen. '
            'One file failing does not stop the others.',
            style: TextStyle(color: context.vkMuted, fontSize: 13, height: 1.4),
          ),
          if (_batchNote != null) ...[
            const SizedBox(height: 8),
            Text(
              _batchNote!,
              style: TextStyle(color: context.vkSand, fontSize: 13),
            ),
          ],
          const SizedBox(height: 12),
          Pressable(
            semanticLabel: 'Batch: pick multiple files',
            onTap: _running ? null : _pickBatch,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: context.vkSand),
              ),
              child: Center(
                child: Text(
                  _batch.isEmpty
                      ? 'Batch: pick multiple files'
                      : 'Batch: pick different files',
                  softWrap: true,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ),
          for (final item in _batch) ...[
            const SizedBox(height: 10),
            Semantics(
              label:
                  '${item.name}: ${switch (item.status) {
                    BatchStatus.pending => 'waiting',
                    BatchStatus.running => 'running',
                    BatchStatus.done => 'done',
                    BatchStatus.error => 'failed',
                  }}${item.message == null ? '' : '. ${item.message}'}',
              child: Row(
                children: [
                  Icon(
                    switch (item.status) {
                      BatchStatus.pending => LucideIcons.clock,
                      BatchStatus.running => LucideIcons.loaderCircle,
                      BatchStatus.done => LucideIcons.circleCheck,
                      BatchStatus.error => LucideIcons.circleX,
                    },
                    size: 20,
                    color: switch (item.status) {
                      BatchStatus.done => context.vkSand,
                      BatchStatus.error => const Color(0xFFD98A8A),
                      _ => context.vkMuted,
                    },
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          switch (item.status) {
                            BatchStatus.pending => 'Waiting',
                            BatchStatus.running =>
                              item.progress > 0
                                  ? 'Running · ${(item.progress * 100).round()}%'
                                  : 'Running…',
                            BatchStatus.done => item.message ?? 'Done',
                            BatchStatus.error => item.message ?? 'Failed',
                          },
                          softWrap: true,
                          style: TextStyle(
                            fontSize: 13,
                            color: item.status == BatchStatus.error
                                ? const Color(0xFFD98A8A)
                                : context.vkMuted,
                          ),
                        ),
                        if (item.status == BatchStatus.running) ...[
                          const SizedBox(height: 6),
                          LinearProgressIndicator(
                            value: item.progress > 0 ? item.progress : null,
                            minHeight: 5,
                            color: context.vkSand,
                            backgroundColor: context.vkLine,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (finished) ...[
            const SizedBox(height: 14),
            Semantics(
              header: true,
              child: Text(
                pending > 0
                    ? '${batchSummaryText(done, failed, _batch.length)} '
                          '$pending not run.'
                    : batchSummaryText(done, failed, _batch.length),
                softWrap: true,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (hasOutputs) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  Pressable(
                    semanticLabel: 'Share all batch results',
                    onTap: _shareBatch,
                    child: _actionBox(context, LucideIcons.share2, 'Share all'),
                  ),
                  if (hasFileOutputs)
                    Pressable(
                      semanticLabel: 'Save all batch results',
                      onTap: () async {
                        try {
                          await _saveFiles(await _batchOutputFiles());
                        } catch (_) {
                          _snack('Saving did not work. Try Share all instead.');
                        }
                      },
                      child: _actionBox(
                        context,
                        LucideIcons.download,
                        'Save all',
                      ),
                    ),
                  Pressable(
                    semanticLabel: 'Run another',
                    onTap: _resetAll,
                    child: _actionBox(
                      context,
                      LucideIcons.rotateCcw,
                      'Run another',
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _packNotice(BuildContext context) {
    final ai = isAiPackTool(tool);
    final installed = ai && _aiPackInstalled == true;
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.vkCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.vkSand),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                installed ? LucideIcons.packageCheck : LucideIcons.package,
                color: context.vkSand,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  installed
                      ? 'AI pack installed — this tool runs on your '
                            'phone. Photos are never uploaded.'
                      : packExplanation(tool),
                ),
              ),
            ],
          ),
          if (ai && !installed) ...[
            const SizedBox(height: 14),
            if (_aiPackInstalled == null && !_aiDownloading)
              const Row(
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 10),
                  Text('Checking AI pack…'),
                ],
              )
            else if (_aiDownloading) ...[
              LinearProgressIndicator(
                value: _aiDownloadFraction,
                minHeight: 6,
                borderRadius: BorderRadius.circular(3),
                color: context.vkSand,
                backgroundColor: context.vkLine,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _aiDownloadFraction == null
                          ? 'Downloading AI pack…'
                          : 'Downloading AI pack… '
                                '${(_aiDownloadFraction! * 100).round()}%',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _aiCancelToken?.cancel(),
                    icon: const Icon(LucideIcons.x, size: 18),
                    label: const Text('Cancel download'),
                  ),
                ],
              ),
            ] else
              FilledButton.icon(
                onPressed: _downloadAiPack,
                icon: const Icon(LucideIcons.download, size: 18),
                label: Text(
                  'Download AI pack · ${formatPackSize(kAiPackTotalSize)}',
                ),
              ),
            if (_aiPackError != null) ...[
              const SizedBox(height: 10),
              Text(
                _aiPackError!,
                style: const TextStyle(color: Color(0xFFD98A8A)),
              ),
            ],
          ],
        ],
      ),
    );
  }

  List<Widget> _inputWidgets(BuildContext context) {
    final widgets = <Widget>[];
    // Form tools get the text box too: barcode/QR generators, HMAC,
    // encrypt/decrypt text, secret sharing etc. read i.text *and* fields.
    if (kind == ToolKind.text || kind == ToolKind.form) {
      widgets.add(
        TextField(
          controller: _textCtrl,
          minLines: 5,
          maxLines: 12,
          decoration: const InputDecoration(
            hintText: 'Type or paste here…',
            alignLabelWithHint: true,
          ),
        ),
      );
      widgets.add(const SizedBox(height: 10));
      widgets.add(
        Row(
          children: [
            TextButton.icon(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () async {
                final data = await Clipboard.getData('text/plain');
                if (data?.text != null) {
                  setState(() => _textCtrl.text = data!.text!);
                }
              },
              icon: const Icon(LucideIcons.clipboardPaste, size: 18),
              label: const Text('Paste'),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => setState(() => _textCtrl.clear()),
              icon: const Icon(LucideIcons.x, size: 18),
              label: const Text('Clear'),
            ),
          ],
        ),
      );
    }
    if (kind == ToolKind.file ||
        kind == ToolKind.files ||
        kind == ToolKind.image ||
        kind == ToolKind.images) {
      widgets.add(
        Pressable(
          semanticLabel: _files.isEmpty
              ? (kind == ToolKind.files || kind == ToolKind.images
                    ? 'Add files'
                    : 'Add a file')
              : 'Change selected file',
          onTap: _pickFiles,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 20),
            decoration: BoxDecoration(
              color: context.vkCard,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: context.vkSand,
                style: BorderStyle.solid,
                width: 1.2,
              ),
            ),
            child: Column(
              children: [
                Icon(LucideIcons.fileUp, size: 40, color: context.vkSand),
                const SizedBox(height: 12),
                Text(
                  _files.isEmpty
                      ? (kind == ToolKind.files || kind == ToolKind.images
                            ? 'Add files'
                            : 'Add a file')
                      : 'Change file${_files.length > 1 ? 's' : ''}',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Tap to browse. Files stay on your phone.',
                  style: TextStyle(color: context.vkMuted, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      );
      for (final f in _files) {
        widgets.add(const SizedBox(height: 10));
        widgets.add(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: context.vkCard,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: context.vkLine),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: const Color(0xFFC08552).withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(LucideIcons.file, color: context.vkSand),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _nameOf(f),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      FutureBuilder<int>(
                        future: f.length(),
                        builder: (_, s) => Text(
                          s.hasData ? fmtBytes(s.data!) : '',
                          style: TextStyle(
                            fontSize: 13,
                            color: context.vkMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Pressable(
                  semanticLabel: 'Remove ${_nameOf(f)}',
                  onTap: () => setState(() {
                    _files = _files.where((e) => e.path != f.path).toList();
                    _result = null;
                    _error = null;
                  }),
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Icon(LucideIcons.x, color: context.vkMuted),
                  ),
                ),
              ],
            ),
          ),
        );
      }
    }
    if (kind == ToolKind.form && _wantsOptionalFile) {
      widgets.add(const SizedBox(height: 12));
      widgets.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: context.vkCard,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.vkLine),
          ),
          child: Row(
            children: [
              Expanded(
                child: Pressable(
                  semanticLabel: _files.isEmpty
                      ? (tool.id == 'qr_designer_colors_logo'
                            ? 'Add a logo image (optional)'
                            : 'Or pick a file to hash (optional)')
                      : 'Change selected file ${_nameOf(_files.first)}',
                  onTap: _pickFiles,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    alignment: Alignment.centerLeft,
                    child: Row(
                      children: [
                        Icon(LucideIcons.fileUp, color: context.vkSand),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _files.isEmpty
                                ? (tool.id == 'qr_designer_colors_logo'
                                      ? 'Add a logo image (optional)'
                                      : 'Or pick a file to hash (optional)')
                                : _nameOf(_files.first),
                            softWrap: true,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_files.isNotEmpty)
                Pressable(
                  semanticLabel: 'Remove selected file',
                  onTap: () => setState(() => _files = []),
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Icon(LucideIcons.x, color: context.vkMuted),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    for (final f in fieldsFor(tool)) {
      // Split on the FIRST colon only: labels may contain ':' themselves.
      final cut = f.indexOf(':');
      final key = cut < 0 ? f : f.substring(0, cut);
      final label = cut < 0 ? key : f.substring(cut + 1);
      final secret = _isSecretField(key, label);
      widgets.add(const SizedBox(height: 12));
      widgets.add(
        TextField(
          controller: _fieldCtrls[key],
          obscureText: secret,
          autocorrect: !secret,
          enableSuggestions: !secret,
          decoration: InputDecoration(labelText: label),
          keyboardType: _isNumericKey(key, label)
              ? const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                )
              : TextInputType.text,
        ),
      );
    }
    return widgets;
  }

  bool _isSecretField(String key, String label) {
    final hay = '${key.toLowerCase()} ${label.toLowerCase()}';
    return hay.contains('password') ||
        hay.contains('passphrase') ||
        hay.contains('secret') ||
        hay.contains('private key') ||
        key == 'key' ||
        key.endsWith('_key');
  }

  bool _isNumericKey(String k, String label) {
    if (const {
      'value',
      'amount',
      'rate',
      'years',
      'count',
      'min',
      'max',
      'a',
      'b',
      'width',
      'height',
      'angle',
      'length',
      'price',
      'percent',
      'days',
      'weight',
      'size',
      'quality',
      'sides',
      'radius',
      'principal',
      'interest',
      'term',
      'tip',
      'people',
      'x',
      'y',
      'w',
      'h',
      'dpi',
      'degrees',
      'start',
      'end',
      'every',
      'times',
      'speed',
      'fps',
      'at',
      'bits',
      'threshold',
      'shares',
      'latitude',
      'longitude',
      'lat',
      'lon',
    }.contains(k)) {
      return true;
    }
    final l = label.toLowerCase();
    return l.contains('(seconds)') ||
        l.contains(' px') ||
        l.contains('%') ||
        l.contains('(hz') ||
        l.contains('number');
  }

  Widget _modeChips(BuildContext context) {
    final options = textDevChoices[tool.id] ?? const <String>[];
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final o in options)
            Pressable(
              semanticLabel: o,
              selected: o == _modeChoice,
              onTap: () => setState(() => _modeChoice = o),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: o == _modeChoice ? VK.sand : context.vkCard,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: o == _modeChoice ? VK.sand : context.vkLine,
                  ),
                ),
                child: Text(
                  o,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: o == _modeChoice
                        ? const Color(0xFF201A12)
                        : context.vkText,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _qualitySlider(BuildContext context) {
    const labels = ['Small', 'Balanced', 'Best'];
    final idx = labels.indexOf(_quality);
    return Column(
      children: [
        Slider(
          value: idx.toDouble(),
          min: 0,
          max: 2,
          divisions: 2,
          label: _quality,
          semanticFormatterCallback: (v) => 'Quality ${labels[v.round()]}',
          onChanged: (v) => setState(() => _quality = labels[v.round()]),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final l in labels)
              Text(
                l,
                style: TextStyle(
                  fontWeight: l == _quality ? FontWeight.w800 : FontWeight.w500,
                  color: l == _quality ? context.vkSand : context.vkMuted,
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _amountSlider(BuildContext context) {
    return Column(
      children: [
        Slider(
          value: _slider,
          label: '${(_slider * 100).round()}%',
          semanticFormatterCallback: (v) => 'Amount ${(v * 100).round()}%',
          onChanged: (v) => setState(() => _slider = v),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Less', style: TextStyle(color: context.vkMuted)),
            Text(
              '${(_slider * 100).round()}%',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: context.vkSand,
              ),
            ),
            Text('More', style: TextStyle(color: context.vkMuted)),
          ],
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _resultWidgets(BuildContext context, ToolResult r) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(LucideIcons.circleCheck, color: context.vkSand),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Done!',
                softWrap: true,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (r.bigNumber != null) ...[
          if (r.bigLabel != null)
            Center(
              child: Text(
                r.bigLabel!,
                style: TextStyle(fontSize: 17, color: context.vkMuted),
              ),
            ),
          Center(
            child: CountUpText(
              text: r.bigNumber!,
              animate: !widget.store.reducedMotion,
              style: TextStyle(
                fontFamily: vkDisplay,
                fontSize: 58,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: context.vkSand,
                height: 1.05,
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (r.imageBytes != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Image.memory(r.imageBytes!, fit: BoxFit.contain),
          ),
        if (r.file != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: context.vkCard,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: context.vkLine),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.file, color: context.vkSand),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    r.file!.path.split('/').last,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                FutureBuilder<int>(
                  future: r.file!.length(),
                  builder: (_, s) => Text(
                    s.hasData ? fmtBytes(s.data!) : '',
                    style: TextStyle(color: context.vkMuted),
                  ),
                ),
              ],
            ),
          ),
        if (r.files.isNotEmpty)
          Text(
            '${r.files.length} files created.',
            style: TextStyle(color: context.vkMuted),
          ),
        if (r.text != null && r.text!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.vkCard,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: context.vkLine),
            ),
            child: SelectableText(
              r.text!,
              style: const TextStyle(fontSize: 15, height: 1.45),
            ),
          ),
        ],
        if (r.note != null) ...[
          const SizedBox(height: 12),
          Text(r.note!, style: TextStyle(color: context.vkMuted)),
        ],
        const SizedBox(height: 18),
        // Consistent actions on every result; Wrap so 1.3x text
        // scaling reflows instead of clipping.
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            if (_resultText(r) != null)
              Pressable(
                semanticLabel: 'Copy result',
                onTap: _copyResult,
                child: _actionBox(context, LucideIcons.copy, 'Copy'),
              ),
            Pressable(
              semanticLabel: 'Share result',
              onTap: _shareResult,
              child: _actionBox(context, LucideIcons.share2, 'Share'),
            ),
            if (r.file != null || r.files.isNotEmpty || r.imageBytes != null)
              Pressable(
                semanticLabel: 'Open result with another app',
                onTap: _openWithResult,
                child: _actionBox(
                  context,
                  LucideIcons.externalLink,
                  'Open with…',
                ),
              ),
            if (r.file != null || r.files.isNotEmpty || r.imageBytes != null)
              Pressable(
                semanticLabel: r.files.length > 1
                    ? 'Save result files'
                    : 'Save result file',
                onTap: _saveResult,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 15,
                  ),
                  decoration: BoxDecoration(
                    color: VK.sand,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        LucideIcons.download,
                        size: 19,
                        color: Color(0xFF201A12),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          r.files.length > 1 ? 'Save files' : 'Save file',
                          softWrap: true,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF201A12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Pressable(
              semanticLabel: 'Run another',
              onTap: _resetAll,
              child: _actionBox(context, LucideIcons.rotateCcw, 'Run another'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _actionBox(BuildContext context, IconData icon, String label) {
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
      decoration: BoxDecoration(
        color: context.vkCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.vkLine),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 19),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              softWrap: true,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
