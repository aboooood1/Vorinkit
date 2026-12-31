import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/i18n.dart';
import '../core/pack_manager.dart';
import '../core/registry_data.dart';
import '../core/store.dart';
import '../engines/engines_files.dart' show filePackTools;
import 'theme.dart';

/// The packs, derived from the engines' own pack sets so this screen
/// can never drift from what the tools actually require. The AI pack
/// is downloadable (9.4 MB of on-device models).
/// Media tools are built in since 1.3.0 (Android codecs + LAME MP3);
/// the explicit list drives the "Included" card only.
const Set<String> kAiPackIds = {
  'remove_image_background_ai_pack',
  'upscale_image_ai_pack',
}; // == kAiPackToolIds in pack_manager.dart
const Set<String> kArchivePackIds = {'extract_7z'};
const Set<String> kMediaPackIds = {
  'mp3_to_wav',
  'wav_to_mp3',
  'm4a_to_mp3',
  'flac_to_mp3',
  'ogg_to_mp3',
  'mp3_to_ogg',
  'mp3_to_aac',
  'mp3_to_opus',
  'mov_to_mp4',
  'mkv_to_mp4',
  'webm_to_mp4',
  'avi_to_mp4',
  'mp4_to_webm',
  'mp4_to_gif',
  'gif_to_mp4',
  'compress_video',
  'trim_video',
  'crop_video',
  'resize_video',
  'rotate_video',
  'flip_video',
  'change_video_speed',
  'reverse_video',
  'extract_audio_as_mp3',
  'extract_audio_as_wav',
  'extract_video_frames',
  'video_thumbnail_maker',
  'replace_video_audio',
  'merge_videos',
  'video_watermark',
  'burn_subtitles_into_video',
  'change_video_fps',
  'loop_video',
  'boomerang_video',
  'blur_video_region',
  'convert_video_to_hevc',
};

/// 7z is built into the app (pure-Dart LZMA), so extract_7z is NOT a
/// pack tool anymore; kArchivePackIds only drives the "Included" card.
bool isPackToolId(String id) =>
    kAiPackIds.contains(id) || filePackTools.contains(id);

class _PackDef {
  final String id;
  final IconData icon;
  final String Function(VkStrings s) name;
  final String Function(VkStrings s) blurb;
  final Set<String> toolIds;

  /// Archive/7z is being built into the app itself: shown for honesty,
  /// never offered as a download.
  final bool includedInApp;
  const _PackDef(
    this.id,
    this.icon,
    this.name,
    this.blurb,
    this.toolIds, {
    this.includedInApp = false,
  });
}

final List<_PackDef> _knownPacks = [
  _PackDef(
    'ai',
    LucideIcons.sparkles,
    (s) => s.aiPackName,
    (s) => s.aiPackBlurb,
    kAiPackIds,
  ),
  _PackDef(
    'media',
    LucideIcons.clapperboard,
    (s) => s.mediaPackName,
    (s) => s.mediaPackBlurb,
    kMediaPackIds,
    includedInApp: true,
  ),
  _PackDef(
    'archive',
    LucideIcons.folderArchive,
    (s) => s.archivePackName,
    (s) => s.archivePackBlurb,
    kArchivePackIds,
    includedInApp: true,
  ),
];

/// Pack manager screen. Both flavors download directly from the packs'
/// official sources when the user taps Download; manual zip import
/// (including a zip of the two AI model files) is an extra option. The
/// AI pack entry is embedded in the app ([kAiPackInfo]) as well as
/// listed in the online manifest, so its card always shows the real
/// download (9.4 MB) with progress/cancel, installed state + size,
/// delete-with-confirm, and update checks against the manifest.
class PacksPage extends StatefulWidget {
  final Store store;

  /// Injectable for tests; normally created from the app support dir.
  final PackManager? manager;
  const PacksPage({super.key, required this.store, this.manager});

  @override
  State<PacksPage> createState() => _PacksPageState();
}

class _PacksPageState extends State<PacksPage> {
  PackManager? _manager;
  List<PackInfo>? _manifest; // null until the first fetch settles
  PackException? _manifestError;
  Map<String, InstalledPack> _installed = {};
  bool _checking = true;
  String? _busyPackId; // downloading / importing / deleting
  double? _downloadFraction; // null = indeterminate
  PackCancelToken? _cancelToken;
  String? _bannerError;

  VkStrings get _s => VkStrings.of(widget.store.language);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<PackManager> _ensureManager() async =>
      _manager ??= widget.manager ?? await PackManager.create();

  Future<void> _load() async {
    setState(() {
      _checking = true;
      _bannerError = null;
    });
    try {
      final manager = await _ensureManager();
      final installed = await manager.installedPacks();
      if (!mounted) return;
      setState(() => _installed = {for (final p in installed) p.id: p});
    } on PackException catch (e) {
      if (mounted) setState(() => _bannerError = _errorText(e));
    } catch (_) {
      if (mounted) setState(() => _bannerError = _s.packErrorIo);
    }
    await _checkManifest();
  }

  Future<void> _checkManifest() async {
    if (mounted) setState(() => _checking = true);
    try {
      final manager = await _ensureManager();
      final manifest = await manager.fetchManifest();
      if (!mounted) return;
      setState(() {
        _manifest = manifest;
        _manifestError = null;
        _checking = false;
      });
    } on PackException catch (e) {
      if (!mounted) return;
      setState(() {
        _manifest = null;
        _manifestError = e;
        _checking = false;
        // A 404 is the honest "not published yet" state shown on the
        // cards, not an error banner. Anything else is a real error.
        if (e.kind != PackErrorKind.notPublished) {
          _bannerError = _errorText(e);
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _bannerError = _s.packErrorNetwork;
      });
    }
  }

  String _errorText(PackException e) {
    final s = _s;
    return switch (e.kind) {
      PackErrorKind.notPublished => s.packErrorNotPublished,
      PackErrorKind.network => s.packErrorNetwork,
      PackErrorKind.http => s.packErrorHttp(e.statusCode ?? 0),
      PackErrorKind.invalidManifest => s.packErrorInvalidManifest,
      PackErrorKind.hashMismatch => s.packErrorHashMismatch,
      PackErrorKind.invalidPack => s.packErrorInvalidPack,
      PackErrorKind.zipSlip => s.packErrorZipSlip,
      PackErrorKind.needsNewerApp => e.message,
      PackErrorKind.cancelled => s.packErrorCancelled,
      PackErrorKind.unverified => e.message,
      PackErrorKind.io => s.packErrorIo,
    };
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _refreshInstalled() async {
    final manager = await _ensureManager();
    final installed = await manager.installedPacks();
    if (!mounted) return;
    setState(() => _installed = {for (final p in installed) p.id: p});
  }

  Future<void> _download(PackInfo info, String displayName) async {
    final token = PackCancelToken();
    setState(() {
      _busyPackId = info.id;
      _cancelToken = token;
      _downloadFraction = null;
      _bannerError = null;
    });
    try {
      final manager = await _ensureManager();
      await manager.downloadAndInstall(
        info,
        cancelToken: token,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(
            () => _downloadFraction = (total != null && total > 0)
                ? (received / total).clamp(0.0, 1.0)
                : null,
          );
        },
      );
      await _refreshInstalled();
      _snack(_s.packInstalledDone(displayName));
    } on PackException catch (e) {
      if (mounted) setState(() => _bannerError = _errorText(e));
    } catch (_) {
      if (mounted) setState(() => _bannerError = _s.packErrorIo);
    } finally {
      if (mounted) {
        setState(() {
          _busyPackId = null;
          _cancelToken = null;
          _downloadFraction = null;
        });
      }
    }
  }

  Future<void> _import(_PackDef def) async {
    final s = _s;
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );
    final path = picked.isEmpty ? null : picked.first.path;
    if (path == null || !mounted) return;
    setState(() {
      _busyPackId = def.id;
      _bannerError = null;
    });
    try {
      final manager = await _ensureManager();
      final file = File(path);
      // Verify against the online manifest hash when we have one.
      // Multi-file packs (AI) verify per model file instead, so no
      // whole-zip hash is expected for them.
      String? expectedSha;
      for (final info in _manifest ?? const <PackInfo>[]) {
        if (info.id == def.id && !info.isMultiFile) {
          expectedSha = info.sha256;
        }
      }
      final inspection = await manager.inspectImport(
        file,
        expectedSha256: expectedSha,
      );
      if (inspection.manifest.id != def.id) {
        if (mounted) setState(() => _bannerError = s.packErrorInvalidPack);
        return;
      }
      var allowUnverified = false;
      if (!inspection.verified) {
        if (!mounted) return;
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(s.unverifiedPackTitle),
            content: Text(
              s.unverifiedPackBody(
                inspection.manifest.name,
                inspection.manifest.version,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(s.cancel),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(
                  s.importAnyway,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        );
        if (ok != true) return;
        allowUnverified = true;
      }
      await manager.importZipFile(
        file,
        expectedSha256: expectedSha,
        allowUnverified: allowUnverified,
      );
      await _refreshInstalled();
      _snack(s.packInstalledDone(def.name(s)));
    } on PackException catch (e) {
      if (mounted) setState(() => _bannerError = _errorText(e));
    } catch (_) {
      if (mounted) setState(() => _bannerError = s.packErrorIo);
    } finally {
      if (mounted) setState(() => _busyPackId = null);
    }
  }

  Future<void> _delete(_PackDef def) async {
    final s = _s;
    final installed = _installed[def.id];
    final ok = await confirmDestructive(
      context,
      title: s.deletePackTitle(def.name(s)),
      body: installed != null
          ? s.deletePackBodyWithSize(formatPackSize(installed.size))
          : s.deletePackBody,
      cancelLabel: s.cancel,
      confirmLabel: s.delete,
    );
    if (!ok || !mounted) return;
    setState(() {
      _busyPackId = def.id;
      _bannerError = null;
    });
    try {
      final manager = await _ensureManager();
      await manager.deletePack(def.id);
      await _refreshInstalled();
      _snack(s.packDeleted(def.name(s)));
    } on PackException catch (e) {
      if (mounted) setState(() => _bannerError = _errorText(e));
    } catch (_) {
      if (mounted) setState(() => _bannerError = s.packErrorIo);
    } finally {
      if (mounted) setState(() => _busyPackId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    // Known packs first (AI, Media, Archive-included), then any extra
    // pack the manifest lists that this build does not know by name.
    final defs = [..._knownPacks];
    for (final info in _manifest ?? const <PackInfo>[]) {
      if (!defs.any((d) => d.id == info.id)) {
        defs.add(
          _PackDef(
            info.id,
            LucideIcons.package,
            (_) => info.name,
            (_) => '',
            info.tools.toSet(),
          ),
        );
      }
    }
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
                            s.packsTitle,
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Semantics(
                          button: true,
                          label: s.checkAgain,
                          child: Pressable(
                            onTap: _checking || _busyPackId != null
                                ? null
                                : _load,
                            child: Glass(
                              radius: 24,
                              padding: const EdgeInsets.all(13),
                              child: _checking
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.4,
                                      ),
                                    )
                                  : const Icon(LucideIcons.refreshCw, size: 22),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      physics: const BouncingScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(
                        20,
                        8,
                        20,
                        MediaQuery.of(context).padding.bottom + 40,
                      ),
                      children: [
                        Text(
                          s.packsIntro,
                          style: TextStyle(
                            color: context.vkMuted,
                            height: 1.45,
                          ),
                        ),
                        if (_checking && _manifest == null) ...[
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  s.checkingPacks,
                                  style: TextStyle(color: context.vkMuted),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (_bannerError != null) ...[
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFD98A8A)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: const Color(0xFFD98A8A)
                                    .withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  LucideIcons.circleAlert,
                                  size: 20,
                                  color: Color(0xFFD98A8A),
                                ),
                                const SizedBox(width: 10),
                                Expanded(child: Text(_bannerError!)),
                                TextButton(
                                  onPressed: _checking ? null : _load,
                                  child: Text(s.checkAgain),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        for (final def in defs) _card(context, def),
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

  Widget _card(BuildContext context, _PackDef def) {
    final s = _s;
    final tools = kTools.where((t) => def.toolIds.contains(t.id)).toList();
    PackInfo? info;
    for (final p in _manifest ?? const <PackInfo>[]) {
      if (p.id == def.id) info = p;
    }
    // The AI pack is embedded in the app, so it stays downloadable
    // (real size/hashes) even if the online manifest cannot be fetched.
    info ??= def.id == kAiPackId ? kAiPackInfo : null;
    final installed = _installed[def.id];
    final busy = _busyPackId == def.id;
    final notPublished =
        !def.includedInApp &&
        info == null &&
        (_manifest != null ||
            _manifestError?.kind == PackErrorKind.notPublished);
    final updateAvailable =
        info != null && PackManager.isUpdateAvailable(info, installed);
    final manager = _manager;
    final needsNewer =
        info != null &&
        manager != null &&
        manager.needsNewerApp(info.minAppVersion);

    final String stateLabel;
    if (def.includedInApp) {
      stateLabel = s.includedInApp;
    } else if (busy && _cancelToken != null) {
      stateLabel = _downloadFraction == null
          ? s.installingPack
          : s.downloadingPercent((_downloadFraction! * 100).round());
    } else if (busy) {
      stateLabel = s.installingPack;
    } else if (updateAvailable) {
      stateLabel = s.packUpdateAvailable;
    } else if (installed != null) {
      stateLabel = s.packInstalled;
    } else if (info != null) {
      stateLabel = s.packAvailable;
    } else if (notPublished) {
      stateLabel = s.packNotPublished;
    } else {
      stateLabel = s.notAvailableYet;
    }

    final sizeLabel = info != null && info.totalSize > 0
        ? formatPackSize(info.totalSize)
        : (installed != null ? formatPackSize(installed.size) : s.sizeTbd);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.vkCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.vkLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: VK.sand.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(def.icon, color: context.vkSand, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      def.name(s),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${s.packToolsCount(tools.length)} · $sizeLabel'
                      '${info != null ? ' · ${s.packVersionLabel(info.version)}' : ''}',
                      style: TextStyle(fontSize: 13, color: context.vkMuted),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: context.vkLine.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        stateLabel,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (def.blurb(s).isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              def.blurb(s),
              style: TextStyle(color: context.vkMuted, height: 1.4),
            ),
          ],
          if (notPublished && installed == null) ...[
            const SizedBox(height: 8),
            Text(
              s.packNotPublishedNote,
              style: TextStyle(color: context.vkMuted, height: 1.4),
            ),
          ],
          if (installed != null) ...[
            const SizedBox(height: 8),
            Text(
              s.packInstalledLabel(
                installed.version,
                formatPackSize(installed.size),
              ),
              style: TextStyle(color: context.vkMuted, height: 1.4),
            ),
            const SizedBox(height: 4),
            Text(
              s.packReadyNote,
              style: TextStyle(color: context.vkMuted, height: 1.4),
            ),
          ],
          if (updateAvailable && installed != null) ...[
            const SizedBox(height: 8),
            Text(
              s.packUpdateLabel(installed.version, info.version),
              style: TextStyle(color: context.vkMuted, height: 1.4),
            ),
          ],
          if (needsNewer) ...[
            const SizedBox(height: 8),
            Text(
              s.packNeedsNewerApp(info.minAppVersion),
              style: TextStyle(color: context.vkMuted, height: 1.4),
            ),
          ],
          if (busy && _cancelToken != null) ...[
            const SizedBox(height: 14),
            LinearProgressIndicator(
              value: _downloadFraction,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
              color: context.vkSand,
              backgroundColor: context.vkLine,
            ),
          ],
          const SizedBox(height: 6),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 8),
              title: Text(
                s.toolsUnlocked,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              children: [
                for (final t in tools)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Icon(
                          installed != null || def.includedInApp
                              ? LucideIcons.packageCheck
                              : LucideIcons.lock,
                          size: 14,
                          color: context.vkMuted,
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: Text(t.name)),
                        Text(
                          t.category,
                          style: TextStyle(
                            fontSize: 12,
                            color: context.vkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (!def.includedInApp) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (busy && _cancelToken != null)
                  OutlinedButton.icon(
                    onPressed: () => _cancelToken?.cancel(),
                    icon: const Icon(LucideIcons.x, size: 18),
                    label: Text(s.cancelDownload),
                  )
                else if (info != null && (installed == null || updateAvailable))
                  FilledButton.icon(
                    onPressed: _busyPackId != null || needsNewer
                        ? null
                        : () => _download(info!, def.name(s)),
                    icon: const Icon(LucideIcons.download, size: 18),
                    label: Text(
                      updateAvailable
                          ? s.updatePack
                          : info.totalSize > 0
                          ? s.downloadPackWithSize(
                              formatPackSize(info.totalSize),
                            )
                          : s.downloadPack,
                    ),
                  ),
                if (!busy)
                  OutlinedButton.icon(
                    onPressed: _busyPackId != null ? null : () => _import(def),
                    icon: const Icon(LucideIcons.folderOpen, size: 18),
                    label: Text(s.importPack),
                  ),
                if (installed != null && !busy)
                  OutlinedButton.icon(
                    onPressed: _busyPackId != null ? null : () => _delete(def),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFD98A8A),
                    ),
                    icon: const Icon(LucideIcons.trash2, size: 18),
                    label: Text(s.delete),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              s.importPackNote,
              style: TextStyle(fontSize: 12, color: context.vkMuted),
            ),
            if (installed == null && info == null) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.notifyMe,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          s.notifyMeSubtitle,
                          style: TextStyle(
                            fontSize: 12,
                            color: context.vkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: widget.store.packNotifyFor(def.id),
                    activeThumbColor: VK.sand,
                    onChanged: (v) =>
                        setState(() => widget.store.setPackNotify(def.id, v)),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}
