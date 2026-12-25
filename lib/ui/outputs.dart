import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/i18n.dart';
import '../core/store.dart';
import '../core/types.dart';
import 'theme.dart';

class _OutFile {
  final File file;
  final int size;
  final DateTime modified;
  const _OutFile(this.file, this.size, this.modified);
  String get name => baseName(file.path);
}

/// Output manager for `<app documents>/outputs` — the same directory
/// tool engines write to (see tool_screen.dart) and main.dart prunes
/// after 7 days. Share / save-a-copy / delete; "open" goes through the
/// system share sheet because no open-file plugin is bundled.
class OutputsPage extends StatefulWidget {
  final Store store;
  const OutputsPage({super.key, required this.store});
  @override
  State<OutputsPage> createState() => _OutputsPageState();
}

class _OutputsPageState extends State<OutputsPage> {
  List<_OutFile>? _files;
  bool _error = false;

  VkStrings get _s => VkStrings.of(widget.store.language);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<Directory> _dir() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory('${docs.path}/outputs');
  }

  Future<void> _load() async {
    try {
      final dir = await _dir();
      final out = <_OutFile>[];
      if (await dir.exists()) {
        await for (final e in dir.list()) {
          if (e is File) {
            final st = await e.stat();
            out.add(_OutFile(e, st.size, st.modified));
          }
        }
      }
      out.sort((a, b) => b.modified.compareTo(a.modified));
      if (mounted) {
        setState(() {
          _files = out;
          _error = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _files = const [];
          _error = true;
        });
      }
    }
  }

  String _when(DateTime d) {
    final now = DateTime.now();
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    if (d.year == now.year && d.month == now.month && d.day == now.day) {
      return '${_s.today} $hh:$mm';
    }
    return '${d.day}/${d.month}/${d.year} $hh:$mm';
  }

  Future<void> _share(_OutFile f) async {
    try {
      await SharePlus.instance.share(ShareParams(files: [XFile(f.file.path)]));
    } catch (_) {
      _snack(_s.outputsLoadError);
    }
  }

  Future<void> _saveCopy(_OutFile f) async {
    try {
      await FilePicker.saveFile(
        dialogTitle: _s.saveCopy,
        fileName: f.name,
        bytes: await f.file.readAsBytes(),
      );
    } catch (_) {
      _snack(_s.outputsLoadError);
    }
  }

  void _snack(String msg) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(_s.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _delete(_OutFile f) async {
    if (!await _confirm(
      _s.deleteFileTitle(f.name),
      _s.deleteFileBody,
      _s.delete,
    )) {
      return;
    }
    try {
      await f.file.delete();
    } catch (_) {}
    await _load();
  }

  Future<void> _clearAll() async {
    if (!await _confirm(
      _s.clearAllOutputsTitle,
      _s.clearAllOutputsBody,
      _s.delete,
    )) {
      return;
    }
    for (final f in _files ?? const <_OutFile>[]) {
      try {
        await f.file.delete();
      } catch (_) {}
    }
    await _load();
  }

  IconData _iconFor(String name) {
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    return switch (ext) {
      'pdf' => LucideIcons.fileText,
      'jpg' || 'jpeg' || 'png' || 'webp' || 'gif' || 'bmp' => LucideIcons.image,
      'mp3' || 'wav' || 'm4a' || 'ogg' || 'flac' => LucideIcons.audioLines,
      'mp4' || 'mov' || 'mkv' || 'webm' => LucideIcons.circlePlay,
      'zip' || 'tar' || 'gz' || '7z' => LucideIcons.folderArchive,
      'txt' || 'md' || 'csv' || 'json' => LucideIcons.fileText,
      _ => LucideIcons.file,
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final files = _files;
    final total = files?.fold<int>(0, (a, f) => a + f.size) ?? 0;
    return Scaffold(
      body: AmbientBackground(
        dark: context.isDark,
        child: Directionality(
          textDirection: s.direction,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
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
                        Semantics(
                          button: true,
                          label: s.back,
                          child: Pressable(
                            onTap: () => Navigator.of(context).pop(),
                            child: Glass(
                              radius: 24,
                              padding: const EdgeInsets.all(13),
                              child: const Icon(
                                LucideIcons.arrowLeft,
                                size: 22,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            s.outputs,
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(LucideIcons.refreshCw),
                          tooltip: s.refresh,
                          onPressed: _load,
                        ),
                        if (files != null && files.isNotEmpty)
                          TextButton(
                            onPressed: _clearAll,
                            child: Text(s.clearAll),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
                      children: [
                        Text(
                          s.outputsNote,
                          style: TextStyle(color: context.vkMuted, height: 1.4),
                        ),
                        const SizedBox(height: 16),
                        if (files == null)
                          const Padding(
                            padding: EdgeInsets.only(top: 60),
                            child: Center(child: EmberSpinner()),
                          )
                        else if (_error)
                          Padding(
                            padding: const EdgeInsets.only(top: 40),
                            child: Text(
                              s.outputsLoadError,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: context.vkMuted,
                                fontSize: 16,
                              ),
                            ),
                          )
                        else if (files.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 50),
                            child: Column(
                              children: [
                                Icon(
                                  LucideIcons.folderOpen,
                                  size: 52,
                                  color: context.vkMuted,
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  s.outputsEmpty,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: context.vkMuted,
                                    fontSize: 16,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else ...[
                          Text(
                            s.totalStorage(fmtBytes(total), files.length),
                            style: TextStyle(
                              color: context.vkMuted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 12),
                          for (final f in files) _row(context, f),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, _OutFile f) {
    final s = _s;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
              color: VK.sand.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(_iconFor(f.name), size: 21, color: context.vkSand),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  f.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '${fmtBytes(f.size)} · ${_when(f.modified)}',
                  style: TextStyle(fontSize: 13, color: context.vkMuted),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(LucideIcons.share2),
            tooltip: s.share,
            onPressed: () => _share(f),
          ),
          PopupMenuButton<String>(
            tooltip: s.outputs,
            icon: const Icon(LucideIcons.ellipsisVertical),
            onSelected: (v) => switch (v) {
              'open' => _share(f),
              'save' => _saveCopy(f),
              _ => _delete(f),
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'open', child: Text(s.openWith)),
              PopupMenuItem(value: 'save', child: Text(s.saveCopy)),
              PopupMenuItem(value: 'delete', child: Text(s.delete)),
            ],
          ),
        ],
      ),
    );
  }
}
