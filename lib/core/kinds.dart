import 'registry_data.dart';

enum ToolKind { text, file, files, image, images, form, special }

const _special = {
  'qr_code_scanner',
  'barcode_scanner',
  'text_to_speech',
  'speech_to_text',
  'voice_recorder',
  'stopwatch',
  'timer',
  'countdown_timer',
  'scientific_calculator',
  'document_scanner',
  'secure_notes_vault',
  'totp_authenticator',
  'color_picker_from_image',
  'world_clock',
};

ToolKind kindOf(ToolDef t) {
  if (_special.contains(t.id)) return ToolKind.special;
  switch (t.category) {
    case 'PDF':
      if (t.id == 'merge_pdf' || t.id == 'images_to_pdf') {
        return ToolKind.files;
      }
      if (t.id == 'text_to_pdf' ||
          t.id == 'markdown_to_pdf' ||
          t.id == 'html_to_pdf')
        return ToolKind.text;
      if (t.id == 'compare_pdfs_text_diff') return ToolKind.files;
      if (t.id == 'scan_to_pdf') return ToolKind.images;
      return ToolKind.file;
    case 'Image':
      if (t.id == 'photo_collage_maker' ||
          t.id == 'gif_maker_from_images' ||
          t.id == 'join_images_horizontally' ||
          t.id == 'join_images_vertically' ||
          t.id == 'find_duplicate_images')
        return ToolKind.images;
      return ToolKind.image;
    case 'Video':
    case 'Audio':
      // add_audio_cover_art needs the MP3 *and* the cover image.
      // replace_video_audio needs video + audio; burn_subtitles
      // needs video + .srt (the text box is not shown for file
      // tools, so both must be multi-pick).
      if (t.id == 'merge_videos' ||
          t.id == 'merge_audio' ||
          t.id == 'add_audio_cover_art' ||
          t.id == 'replace_video_audio' ||
          t.id == 'burn_subtitles_into_video') {
        return ToolKind.files;
      }
      return ToolKind.file;
    case 'Archive & files':
      if (t.id == 'create_zip' ||
          t.id == 'create_tar' ||
          t.id == 'create_tar_gz' ||
          t.id == 'password_protected_zip' ||
          t.id == 'join_files' ||
          t.id == 'find_duplicate_files' ||
          t.id == 'batch_rename_files' ||
          t.id == 'folder_size_analyzer' ||
          t.id == 'compare_two_files')
        return ToolKind.files;
      if (t.id == 'text_encoding_converter' || t.id == 'line_ending_converter')
        return ToolKind.text;
      return ToolKind.file;
    case 'Text & writing':
      return ToolKind.text;
    case 'Developer & data':
      return ToolKind.text;
    case 'Units & converters':
      return ToolKind.form;
    case 'QR & barcode':
      if (t.id == 'read_qr_from_image') return ToolKind.image;
      if (t.id == 'qr_designer_colors_logo') return ToolKind.form;
      return ToolKind.form;
    case 'Security & privacy':
      if (t.id == 'encrypt_file' ||
          t.id == 'decrypt_file' ||
          t.id == 'hide_text_in_image_steganography' ||
          t.id == 'extract_hidden_text_from_image') {
        return ToolKind.file;
      }
      return ToolKind.form;
    case 'OCR & scanning':
      if (t.id == 'batch_ocr') return ToolKind.images;
      if (t.id == 'ocr_language_manager') return ToolKind.form;
      return ToolKind.image;
    case 'Office & documents':
      if (t.id == 'text_to_docx' || t.id == 'markdown_to_docx') {
        return ToolKind.text;
      }
      if (t.id == 'csv_to_excel_xlsx') return ToolKind.file;
      if (t.id == 'merge_docx_files') return ToolKind.files;
      return ToolKind.file;
    case 'Color & design':
      if (t.id == 'social_media_image_resizer') return ToolKind.image;
      return ToolKind.form;
    case 'Math, date & time':
      return ToolKind.form;
    default:
      return ToolKind.form;
  }
}

/// Plain-language one-liners. Fallback is generated from the name.
/// Egyptian Arabic one-liners for the tools that have a hand-written English
/// one. Everything else uses [kArabicToolDescGeneric].
const Map<String, String> kArabicToolDesc = {
  'merge_pdf': 'ضُمّ ملفات PDF في ملف واحد',
  'split_pdf': 'قسّم PDF لملفات منفصلة',
  'compress_pdf': 'صغّر حجم PDF',
  'compress_image': 'صغّر حجم الصورة',
  'compress_video': 'صغّر حجم الفيديو',
  'word_counter': 'عدّ الكلمات والحروف والجمل',
  'password_generator': 'اعمل باسورد قوي',
  'qr_code_generator_text': 'اعمل QR من نص',
  'image_to_text_ocr': 'اقرا النص من صورة',
  'create_zip': 'حُطّ ملفات في ZIP',
  'extract_zip': 'فكّ ضغط ملف ZIP',
};

const String kArabicToolDescGeneric = 'بيشتغل على موبايلك، ومفيش حاجة بتترفع';
const String kArabicToolDescSpeech = 'بيستخدم خدمة الكلام بتاعة موبايلك، وممكن تعالج الصوت بره الجهاز حسب إعداداتك';

const Map<String, String> kToolDesc = {
  'merge_pdf': 'Combine PDFs into one file',
  'split_pdf': 'Split a PDF into separate files',
  'compress_pdf': 'Make a PDF smaller',
  'compress_image': 'Make an image smaller',
  'compress_video': 'Make a video smaller',
  'word_counter': 'Count words, characters and sentences',
  'password_generator': 'Create a strong password',
  'qr_code_generator_text': 'Make a QR code from text',
  'image_to_text_ocr': 'Read text from an image',
  'create_zip': 'Pack files into a ZIP',
  'extract_zip': 'Unpack a ZIP file',
};

String descOf(ToolDef t, {String lang = 'en'}) {
  final known = kToolDesc[t.id];
  final speech = t.id == 'speech_to_text' || t.id == 'text_to_speech';
  final english = known ??
      (speech
          ? '${t.nameEnglish} — uses your phone\'s speech service, which may '
              'process audio off-device depending on your settings'
          : '${t.nameEnglish} — done on your phone, nothing uploaded');
  if (lang != 'ar') return english;
  // Arabic line with the English kept underneath.
  final arabic = kArabicToolDesc[t.id] ??
      (speech ? kArabicToolDescSpeech : kArabicToolDescGeneric);
  return '$arabic\n$english';
}

/// Tools whose screen shows the quality slider (Small/Balanced/Best).
bool hasQualitySlider(ToolDef t) =>
    // Only tools whose handler actually reads the slider.
    // compress_video maps Small/Balanced/Best to 20/50/90% of the
    // source bitrate. Field-driven ones (compress_audio_bitrate,
    // pdf_to_* via DPI field, resize_image via size fields) must not
    // show a dead control.
    t.id == 'compress_pdf' ||
    t.id == 'compress_image' ||
    t.id == 'compress_video';

/// Tools whose screen shows a generic amount slider.
bool hasAmountSlider(ToolDef t) => const {
  'brightness_contrast',
  'saturation_hue',
  'blur_image_region',
  'pixelate_image',
  'sharpen_image',
  'denoise_image',
  'audio_volume_booster',
  'audio_noise_reduction',
  'photo_filters',
  'sepia_image',
  'grayscale_image',
  'invert_image_colors',
}.contains(t.id);
