import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/i18n.dart';
import '../core/registry_data.dart';
import '../core/store.dart';
import 'packs.dart' show isPackToolId;
import '../core/arabic_names.dart';
import 'theme.dart';

/// Called with the chosen tool plus whatever was shared. [filePath] is
/// the first shared file (null for text shares). ToolScreen currently
/// accepts only initialText, so the caller opens the tool and tells the
/// user to pick the (already on-device) file inside it.
typedef ShareToolCallback = void Function(
  ToolDef tool,
  String? text,
  String? filePath,
);

/// Relevant, working (non-pack) tools per shared content type. Ids are
/// real registry ids; anything missing from the registry is skipped.
const Map<String, List<String>> kShareToolIds = {
  'image': [
    'remove_exif_data',
    'compress_image',
    'resize_image',
    'image_to_text_ocr',
    'view_exif_data',
    'crop_image',
    'jpg_to_png',
    'images_to_pdf',
  ],
  'pdf': [
    'compress_pdf',
    'merge_pdf',
    'split_pdf',
    'pdf_to_text',
    'remove_pdf_metadata',
    'pdf_to_jpg',
  ],
  'text': [
    'word_counter',
    'qr_code_generator_text',
    'title_case_converter',
    'uppercase_converter',
    'lowercase_converter',
  ],
};

List<ToolDef> shareToolsFor(String? shareType) {
  final ids = kShareToolIds[shareType] ?? kShareToolIds['text']!;
  return [
    for (final id in ids)
      ...kTools.where((t) => t.id == id && !isPackToolId(t.id)),
  ];
}

Future<void> showShareChooser(
  BuildContext context, {
  required Store store,
  required String? shareType,
  String? text,
  List<String> files = const [],
  List<String> names = const [],
  required ShareToolCallback onPick,
}) {
  final s = VkStrings.of(store.language);
  final tools = shareToolsFor(shareType);
  final preview = (text != null && text.trim().isNotEmpty)
      ? text.trim()
      : names.where((n) => n.isNotEmpty).join(', ');
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => Directionality(
      textDirection: s.direction,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
        ),
        child: Glass(
          radius: 32,
          padding: EdgeInsets.fromLTRB(
            22,
            14,
            22,
            30 + MediaQuery.of(sheetContext).padding.bottom,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(sheetContext).size.height * 0.82,
              maxWidth: 640,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 5,
                      decoration: BoxDecoration(
                        color: sheetContext.vkMuted.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          s.shareTitle,
                          style: const TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Semantics(
                        button: true,
                        label: s.close,
                        child: Pressable(
                          onTap: () => Navigator.of(sheetContext).pop(),
                          child: Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: sheetContext.vkCard,
                              shape: BoxShape.circle,
                              border: Border.all(color: sheetContext.vkLine),
                            ),
                            child: const Icon(LucideIcons.x, size: 20),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.shareSubtitle,
                    style: TextStyle(color: sheetContext.vkMuted),
                  ),
                  if (preview.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: sheetContext.vkCard,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: sheetContext.vkLine),
                      ),
                      child: Text(
                        preview,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  for (final tool in tools)
                    Pressable(
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        onPick(tool, text, files.isEmpty ? null : files.first);
                      },
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 15,
                        ),
                        decoration: BoxDecoration(
                          color: sheetContext.vkCard,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: sheetContext.vkLine),
                        ),
                        child: Row(
                          children: [
                            Icon(switch (shareType) {
                              'image' => LucideIcons.image,
                              'pdf' => LucideIcons.fileText,
                              _ => LucideIcons.type,
                            }, color: sheetContext.vkSand),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tool.name,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    catName(tool.category),
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: sheetContext.vkMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              LucideIcons.chevronRight,
                              color: sheetContext.vkMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
