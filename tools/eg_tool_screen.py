#!/usr/bin/env python3
"""Egyptian Arabic for the tool screens and the tool descriptions.

- lib/core/kinds.dart: adds kArabicToolDesc and makes descOf() take the app
  language, returning the Arabic line with the English one underneath.
- lib/ui/tool_screen.dart and lib/ui/specials.dart: swap the visible English
  literals for Egyptian Arabic in place (so const widgets stay const), and
  pass the language into descOf().

Idempotent.
"""
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent

# Exact single-quoted literals, English -> Egyptian.
UI = {
    'This tool needs an extra pack. See Settings → Extra packs.':
        'الأداة دي محتاجة حزمة إضافية. شوف الإعدادات ← حزم إضافية.',
    'No files in batch.': 'مفيش ملفات في الدفعة.',
    'AI pack installed. This tool is ready to use.':
        'حزمة AI متثبتة. الأداة جاهزة.',
    'Something went wrong downloading the AI pack. ':
        'حصلت مشكلة وإحنا بننزّل حزمة AI. ',
    'Check your connection and free storage, then try again.':
        'اتأكد من النت والمساحة الفاضية وجرّب تاني.',
    'Download the AI pack first, then run this tool.':
        'نزّل حزمة AI الأول وبعدين شغّل الأداة.',
    'Something went wrong with that file. Try another one, or check it is not damaged.':
        'حصلت مشكلة في الملف ده. جرّب ملف تاني أو اتأكد إنه مش تالف.',
    'Could not open the output folder on this phone.':
        'مش قادر أفتح فولدر المخرجات على الموبايل.',
    'Something went wrong with that file. It may be damaged.':
        'حصلت مشكلة في الملف ده. ممكن يكون تالف.',
    'Sharing did not work on this phone.': 'المشاركة مش شغالة على الموبايل ده.',
    'Save file': 'احفظ الملف',
    'Copied. Other apps may be able to read the clipboard.':
        'اتنسخ. تطبيقات تانية ممكن تقرا الحافظة.',
    'No app on this phone could open that file.':
        'مفيش تطبيق على الموبايل يقدر يفتح الملف ده.',
    'Saving did not work. Try Share instead.': 'الحفظ مش شغال. جرّب شارك بدل كده.',
    'Remove from favorites': 'شيله من المفضلة',
    'Add to favorites': 'حُطّه في المفضلة',
    'Download the AI pack first': 'نزّل حزمة AI الأول',
    'Needs extra pack': 'محتاجة حزمة إضافية',
    'Download AI pack first': 'نزّل حزمة AI الأول',
    'Done on your phone. Nothing is uploaded.':
        'بيشتغل على موبايلك. مفيش حاجة بتترفع.',
    'Batch mode': 'وضع الدفعة',
    'Clear batch': 'امسح الدفعة',
    'One file failing does not stop the others.': 'ملف يفشل مش بيوقف الباقي.',
    'Batch: pick multiple files': 'الدفعة: اختار كذا ملف',
    'Batch: pick different files': 'الدفعة: اختار ملفات تانية',
    'Share all batch results': 'شارك نتايج الدفعة كلها',
    'Share all': 'شارك الكل',
    'Save all batch results': 'احفظ نتايج الدفعة كلها',
    'Saving did not work. Try Share all instead.': 'الحفظ مش شغال. جرّب شارك الكل.',
    'Save all': 'احفظ الكل',
    'Run another': 'شغّلها تاني',
    'Checking AI pack…': 'بيتأكد من حزمة AI…',
    'Downloading AI pack…': 'بينزّل حزمة AI…',
    'Downloading AI pack… ': 'بينزّل حزمة AI… ',
    'Cancel download': 'إلغي التنزيل',
    'Type or paste here…': 'اكتب أو الصق هنا…',
    'Add files': 'ضيف ملفات',
    'Add a file': 'ضيف ملف',
    'Change selected file': 'غيّر الملف المختار',
    'Tap to browse. Files stay on your phone.':
        'اضغط تختار. الملفات بتفضل على موبايلك.',
    'Add a logo image (optional)': 'ضيف صورة لوجو (اختياري)',
    'Or pick a file to hash (optional)': 'أو اختار ملف تحسب هاشه (اختياري)',
    'Remove selected file': 'شيل الملف المختار',
    'Copy result': 'انسخ النتيجة',
    'Share result': 'شارك النتيجة',
    'Open result with another app': 'افتح النتيجة بتطبيق تاني',
    'Open with…': 'افتح بـ…',
    'Save result files': 'احفظ ملفات النتيجة',
    'Save result file': 'احفظ ملف النتيجة',
    'Save files': 'احفظ الملفات',
    'Small': 'صغير',
    'Balanced': 'متوازن',
    'Best': 'أحسن',
}

# Tool descriptions (the 11 hand-written ones) + the generated lines.
DESC = {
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
}

GENERIC_AR = 'بيشتغل على موبايلك، ومفيش حاجة بتترفع'
SPEECH_AR = ('بيستخدم خدمة الكلام بتاعة موبايلك، وممكن تعالج الصوت '
             'بره الجهاز حسب إعداداتك')

DESC_BLOCK = '''

/// Egyptian Arabic one-liners for the tools that have a hand-written English
/// one. Everything else uses [kArabicToolDescGeneric].
const Map<String, String> kArabicToolDesc = {
%s};

const String kArabicToolDescGeneric = '%s';
const String kArabicToolDescSpeech = '%s';
''' % (''.join("  '%s': '%s',\n" % (k, v) for k, v in DESC.items()),
       GENERIC_AR, SPEECH_AR)


def patch_desc():
    p = ROOT / 'lib/core/kinds.dart'
    s = p.read_text(encoding='utf-8')
    if 'kArabicToolDesc' in s:
        print('kinds.dart: already patched')
        return
    anchor = "String descOf(ToolDef t) {"
    if anchor not in s:
        print('  WARN kinds.dart: descOf not found')
        return
    s = s.replace("const Map<String, String> kToolDesc = {",
                  DESC_BLOCK.strip() + "\n\nconst Map<String, String> kToolDesc = {", 1)
    old_fn = """String descOf(ToolDef t) {
  final known = kToolDesc[t.id];
  if (known != null) return known;
  // Speech tools may use the phone maker's speech service; don't claim
  // they are purely on-device.
  if (t.id == 'speech_to_text' || t.id == 'text_to_speech') {
    return '${t.name} — uses your phone\\'s speech service, which may '
        'process audio off-device depending on your settings';
  }
  return '${t.name} — done on your phone, nothing uploaded';
}"""
    new_fn = """String descOf(ToolDef t, {String lang = 'en'}) {
  final known = kToolDesc[t.id];
  final speech = t.id == 'speech_to_text' || t.id == 'text_to_speech';
  final english = known ??
      (speech
          ? '${t.nameEnglish} — uses your phone\\'s speech service, which may '
              'process audio off-device depending on your settings'
          : '${t.nameEnglish} — done on your phone, nothing uploaded');
  if (lang != 'ar') return english;
  // Arabic line with the English kept underneath.
  final arabic = kArabicToolDesc[t.id] ??
      (speech ? kArabicToolDescSpeech : kArabicToolDescGeneric);
  return '$arabic\\n$english';
}"""
    if old_fn not in s:
        print('  WARN kinds.dart: descOf body not as expected')
        return
    s = s.replace(old_fn, new_fn, 1)
    p.write_text(s, encoding='utf-8')
    print('kinds.dart: descOf is language aware')


def patch_ui():
    for rel in ('lib/ui/tool_screen.dart', 'lib/ui/specials.dart'):
        p = ROOT / rel
        s = p.read_text(encoding='utf-8')
        n = 0
        for en, ar in UI.items():
            src = "'" + en + "'"
            if src in s:
                n += s.count(src)
                s = s.replace(src, "'" + ar + "'")
        # SpecialScreen is a StatelessWidget (store is a field), ToolScreen is
        # stateful (widget.store).
        lang = 'store.language' if rel.endswith('specials.dart') else 'widget.store.language'
        s = s.replace('descOf(tool)', 'descOf(tool, lang: %s)' % lang)
        s = s.replace('descOf(tool, lang: widget.store.language)',
                      'descOf(tool, lang: %s)' % lang)
        p.write_text(s, encoding='utf-8')
        print(rel, 'literals swapped:', n)


CAT_AR = {
    'PDF': 'PDF',
    'Image': 'صور',
    'Video': 'فيديو',
    'Audio': 'صوت',
    'Archive & files': 'أرشيف وملفات',
    'Text & writing': 'نصوص وكتابة',
    'Developer & data': 'برمجة وبيانات',
    'Units & converters': 'وحدات وتحويلات',
    'QR & barcode': 'QR وباركود',
    'Security & privacy': 'أمان وخصوصية',
    'OCR & scanning': 'OCR ومسح',
    'Office & documents': 'أوفيس ومستندات',
    'Color & design': 'ألوان وتصميم',
    'Math, date & time': 'حساب وتاريخ ووقت',
}


def patch_categories():
    names = ROOT / 'lib/core/arabic_names.dart'
    s = names.read_text(encoding='utf-8')
    if 'catName' not in s:
        lines = ['', 'const Map<String, String> kCatAr = {']
        for en, ar in CAT_AR.items():
            lines.append("  '%s': '%s'," % (en.replace("'", "\\'"), ar))
        lines += ['};', '', "String catName(String c) => kCatAr[c] ?? c;", '']
        s = s.rstrip() + '\n' + '\n'.join(lines)
        names.write_text(s, encoding='utf-8')
    for rel in ('lib/ui/home.dart', 'lib/ui/share_chooser.dart'):
        p = ROOT / rel
        s = p.read_text(encoding='utf-8')
        if "core/arabic_names.dart" not in s:
            s = s.replace("import 'theme.dart';",
                          "import '../core/arabic_names.dart';\nimport 'theme.dart';", 1)
        out = []
        for line in s.split('\n'):
            st = line.strip()
            ind = line[: len(line) - len(line.lstrip())]
            if st == 'tool.category,':
                out.append(ind + 'catName(tool.category),')
            elif st == 'category,':
                out.append(ind + 'catName(category),')
            elif st == "c == 'All' ? strings.all : c,":
                out.append(ind + "c == 'All' ? strings.all : catName(c),")
            else:
                out.append(line)
        p.write_text('\n'.join(out), encoding='utf-8')
        print(rel, 'category labels localised')


AR_TIPS = [
    'حط نجمة على أي أداة وهتلاقيها في المفضلة على الرئيسية.',
    'قبل ما تشارك صورة، امسح مكانها بأداة إزالة بيانات EXIF.',
    'نتايجك الأخيرة في السجل، وتقدر تشغّل الأداة تاني من هناك.',
    'زر + تحت بيفتح الأدوات اللي استخدمتها ويلزق نص من الحافظة.',
    'ملفات النتايج بتتحفظ في المخرجات؛ شاركها أو امسحها من هناك.',
    'رتّب الأقسام أو خبّيها من الإعدادات عشان الرئيسية تبقى على مزاجك.',
    'معظم الأدوات بتشتغل أوفلاين تمامًا؛ ملفاتك مش بتسيب الموبايل.',
]


def patch_tips():
    p = ROOT / 'lib/core/i18n.dart'
    s = p.read_text(encoding='utf-8')
    i = s.find("'ar' => const [")
    if i < 0:
        print('tips: ar list not found')
        return
    j = s.find('],', i)
    new = "'ar' => const [\n" + ''.join('      ' + repr(t) + ',\n' for t in AR_TIPS)
    p.write_text(s[:i] + new + s[j:], encoding='utf-8')
    print('tips: arabic list rewritten')


if __name__ == '__main__':
    patch_desc()
    patch_ui()
    patch_categories()
    patch_tips()
