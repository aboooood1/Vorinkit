#!/usr/bin/env python3
"""Egyptian Arabic pass over Vorinkit.

1. lib/core/i18n.dart: replace the Arabic column of every _pick(...) with
   Egyptian dialect wording (Urdu and English are left alone).
2. lib/core/registry_data.dart: make ToolDef.name return the Egyptian name
   from lib/core/arabic_names.dart with the English name underneath. Tool ids
   and the positional constructor arguments are untouched.

Idempotent: running it twice changes nothing the second time.
"""
import re
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent

# getter name -> Egyptian Arabic text
EG = {
    'home': 'الرئيسية',
    'tools': 'الأدوات',
    'history': 'السجل',
    'settings': 'الإعدادات',
    'search': 'بحث',
    'searchHint': 'دوّر في 433 أداة · اتنين محتاجين حزمة AI',
    'searchToolsHint': 'دوّر على أداة',
    'private': 'خاص',
    'favorites': 'المفضلة',
    'allTools': 'كل الأدوات',
    'all': 'الكل',
    'clearAll': 'امسح الكل',
    'clear': 'امسح',
    'keep': 'سيبها',
    'cancel': 'إلغاء',
    'delete': 'امسح',
    'back': 'رجوع',
    'close': 'اقفل',
    'next': 'اللي بعده',
    'skip': 'عدّي',
    'getStarted': 'يلا نبدأ',
    'newTask': 'مهمة جديدة',
    'recent': 'الأخيرة',
    'toolsOffline': '433 أداة · اتنين محتاجين تنزيل حزمة AI',
    'headlineA': 'كل أداة.\\n',
    'headlineB': 'على موبايلك.',
    'clearSearch': 'امسح البحث',
    'toolOfDay': 'أداة النهاردة',
    'tipLabel': 'نصيحة',
    'packsNote': 'اتنين أدوات AI محتاجين تنزيل الحزمة (9.4 MB) — نزّلها من هنا',
    'historySubtitle': 'محفوظ على الموبايل ده بس. امسح أي حاجة وقت ما تحب.',
    'historyEmpty': 'لسه مفيش حاجة. الأدوات اللي تخلص هتظهر هنا.',
    'searchHistoryHint': 'دوّر في السجل',
    'scannedCodes': 'الأكواد اللي اتقرت',
    'clearScans': 'امسح السكانات',
    'clearHistoryTitle': 'نمسح كل السجل؟',
    'clearHistoryBody': 'سجل الأدوات اللي على الموبايل ده هيتشال.',
    'deleteEntry': 'امسح العنصر',
    'copyScan': 'انسخ السكان',
    'deleteScan': 'امسح السكان',
    'today': 'النهاردة',
    'noHistoryMatch': 'مفيش سجل مطابق لبحثك أو الفلتر.',
    'theme': 'المظهر',
    'themeSubtitle': 'النظام أو فاتح أو غامق',
    'themeSystem': 'النظام',
    'themeLight': 'فاتح',
    'themeDark': 'غامق',
    'language': 'اللغة',
    'languageSubtitle': 'شاشات التطبيق بالإنجليزي أو الأردي أو العربي. أسماء الأدوات بالعربي وتحتها الإنجليزي.',
    'haptics': 'اهتزاز اللمس',
    'hapticsSubtitle': 'اهتزازة خفيفة مع اللمس',
    'uiSounds': 'أصوات الواجهة',
    'uiSoundsSubtitle': 'نقرة خفيفة عند تبديل التبويبات أو فتح الأدوات',
    'reduceMotion': 'قلّل الحركة',
    'reduceMotionSubtitle': 'أنيميشن أهدى',
    'outputs': 'المخرجات',
    'outputsSubtitle': 'ملفات النتايج المحفوظة على الموبايل',
    'packs': 'حزم إضافية',
    'packsSubtitle': 'حزمة AI (9.4 MB) تتنزّل لما تضغط؛ الوسائط والأرشيف جوه التطبيق',
    'customizeHome': 'ظبّط الرئيسية',
    'customizeHomeSubtitle': 'رتّب الأقسام أو خبّيها',
    'privacyPolicy': 'سياسة الخصوصية',
    'privacyPolicySubtitle': 'بيتعامل إزاي مع ملفاتك وبياناتك',
    'privacyOptions': 'خيارات الخصوصية',
    'privacyOptionsSubtitle': 'اختيارات موافقة الإعلانات',
    'about': 'عن Vorinkit',
    'aboutSubtitle': 'الإصدار والأدوات والناشر',
    'licences': 'تراخيص المصادر المفتوحة',
    'customizeNote': 'الأقسام المخبّية بتختفي من الرئيسية ومن فلتر الأدوات. البحث لسه بيلاقي كل أداة.',
    'reset': 'رجّع الافتراضي',
    'outputsEmpty': 'لسه مفيش ملفات. النتايج اللي تعملها هتظهر هنا.',
    'outputsNote': 'محفوظة على الموبايل ده بس. الملفات الأقدم من 7 أيام بتتمسح لوحدها — احفظ أو شارك أي حاجة عايزها.',
    'share': 'شارك',
    'openWith': 'افتح / شارك',
    'saveCopy': 'احفظ نسخة',
    'refresh': 'حدّث',
    'clearAllOutputsTitle': 'نمسح كل المخرجات؟',
    'clearAllOutputsBody': 'كل ملفات النتايج هتتشال من الموبايل ده. النسخ اللي حفظتها أو شاركتها في مكان تاني مش هتتأثر.',
    'deleteFileBody': 'ملف النتيجة ده هيتشال من الموبايل.',
    'outputsLoadError': 'مش قادر أقرا فولدر المخرجات.',
    'packsIntro': 'حزمة AI (9.4 MB، موديلين على الجهاز) بتتنزّل من مصادرها الرسمية بس لما تضغط تنزيل، وكل ملف بيتشاف بصمة SHA-256 قبل ما يتثبّت. أدوات الوسائط والأرشيف جوه التطبيق أصلًا — مفيش حاجة تتنزّل.',
    'notAvailableYet': 'لسه مش متاح',
    'sizeTbd': 'الحجم: لسه',
    'notifyMe': 'بلّغني',
    'notifyMeSubtitle': 'محفوظ على الموبايل ده بس — مفيش حساب، ومفيش حاجة بتتبعت.',
    'toolsUnlocked': 'أدوات الحزمة دي',
    'aiPackName': 'حزمة AI',
    'aiPackBlurb': 'موديلات AI على الجهاز لشيل الخلفية وتكبير التفاصيل الحقيقية (تنزيل 9.4 MB مرة واحدة). بتشتغل على الموبايل؛ الصور مش بتترفع.',
    'mediaPackName': 'حزمة الوسائط',
    'mediaPackBlurb': 'تحويل وتعديل الفيديو والصوت جوه التطبيق، بترميزات موبايلك ومعاه مشفّر LAME MP3. مفيش حاجة تتنزّل. شوية صيغ بتعتمد على موبايلك (HEVC/WebM/AVI) والتطبيق بيقولها بصراحة.',
    'archivePackName': 'حزمة الأرشيف',
    'archivePackBlurb': 'فكّ 7z جوه التطبيق نفسه، فمفيش حاجة تتنزّل. فكّ ZIP وTAR وGZIP شغال كمان.',
    'includedInApp': 'جوه التطبيق',
    'packNotPublished': 'لسه مش منشورة',
    'packNotPublishedNote': 'الحزمة دي لسه مش منشورة، فمفيش حاجة تتنزّل النهاردة. مفيش وعد بحجم لحد ما تتنشر.',
    'packAvailable': 'متاح',
    'packInstalled': 'متثبّت',
    'packUpdateAvailable': 'فيه تحديث',
    'downloadPack': 'نزّل',
    'updatePack': 'حدّث',
    'importPack': 'استورد ملف حزمة',
    'importPackNote': 'معاك ملفات الحزمة؟ استورد zip فيه ملفي موديل AI (u2netp.onnx وrealesr-general-x4v3.onnx) من ملفاتك — كل موديل بيتشاف بصمته.',
    'cancelDownload': 'إلغي التنزيل',
    'installingPack': 'بيتثبّت…',
    'checkingPacks': 'بيتأكد من الحزم…',
    'checkAgain': 'جرّب تاني',
    'packReadyNote': 'متثبّتة وجاهزة — أدواتها بتشتغل على الموبايل. امسحها وقت ما تحب تفضي مساحة.',
    'deletePackBody': 'بيانات الحزمة هتتشال من الموبايل. تقدر تنزّلها تاني بعدين.',
    'unverifiedPackTitle': 'ملف حزمة مش موثّق',
    'importAnyway': 'استورد برضه',
    'packErrorNotPublished': 'الحزمة دي لسه مش منشورة، فمفيش حاجة تتنزّل النهاردة.',
    'packErrorNetwork': 'مش قادر أوصل لسيرفر التنزيل. اتأكد من النت وجرّب تاني.',
    'packErrorInvalidManifest': 'مش قادر أقرا قائمة الحزم، فمفيش حاجة اتنزّلت.',
    'packErrorHashMismatch': 'الملف فشل في فحص SHA-256، فمش متثبّت. ممكن يكون تالف أو اتغيّر.',
    'packErrorInvalidPack': 'الملف ده مش حزمة Vorinkit صالحة، فمش متثبّت.',
    'packErrorZipSlip': 'الحزمة فيها مسارات ملفات مش آمنة، فمش متثبّتة.',
    'packErrorCancelled': 'التنزيل اتلغى. مفيش حاجة اتثبّتت.',
    'packErrorIo': 'حصلت مشكلة وإحنا بنحفظ الحزمة على الموبايل. اتأكد من المساحة الفاضية وجرّب تاني.',
    'shareTitle': 'افتح بأداة',
    'shareSubtitle': 'اختار تعمل إيه باللي شاركته. بيفضل على موبايلك.',
    'splashTagline': '433 أداة. على موبايلك.',
}

STR = r"'(?:[^'\\]|\\.)*'"
PICK = re.compile(
    r"(String get (\w+)\s*=>\s*_pick\(\s*" + STR + r"\s*,\s*" + STR + r"\s*,\s*)" + STR,
    re.S,
)


def patch_i18n():
    p = ROOT / 'lib/core/i18n.dart'
    s = p.read_text(encoding='utf-8')
    hits = [0]

    def repl(m):
        getter = m.group(2)
        if getter not in EG:
            return m.group(0)
        hits[0] += 1
        return m.group(1) + "'" + EG[getter].replace("'", r"\'") + "'"

    out = PICK.sub(repl, s)
    p.write_text(out, encoding='utf-8')
    print('i18n.dart: replaced', hits[0], 'Arabic strings')


OLD_CLASS = """class ToolDef {
  final String id;
  final String name;
  final String category;
  const ToolDef(this.id, this.name, this.category);
}"""

NEW_CLASS = """class ToolDef {
  final String id;
  final String nameEnglish;
  final String category;
  const ToolDef(this.id, this.nameEnglish, this.category);

  /// Name shown in the UI: the Egyptian Arabic name from arabic_names.dart
  /// with the English name kept underneath. Tool ids never change.
  String get name {
    final ar = kArabicToolNames[id];
    return ar == null ? nameEnglish : '$ar\\n$nameEnglish';
  }
}"""


def patch_registry():
    p = ROOT / 'lib/core/registry_data.dart'
    s = p.read_text(encoding='utf-8')
    if 'nameEnglish' in s:
        print('registry_data.dart: already patched')
        return
    if OLD_CLASS not in s:
        raise SystemExit('registry_data.dart: ToolDef class not found as expected')
    s = s.replace(OLD_CLASS, NEW_CLASS, 1)
    if "import 'arabic_names.dart';" not in s:
        s = "import 'arabic_names.dart';\n\n" + s
    p.write_text(s, encoding='utf-8')
    print('registry_data.dart: ToolDef now returns Arabic + English')



STORE_OLD = "  String language = 'en'; // 'en' | 'ur' | 'ar' (chrome only; see i18n.dart)"
STORE_NEW = "  String language = 'ar'; // 'en' | 'ur' | 'ar' (chrome only; see i18n.dart)"
LOAD_OLD = "    language = const {'en', 'ur', 'ar'}.contains(lang) ? lang! : 'en';"
LOAD_NEW = "    language = const {'en', 'ur', 'ar'}.contains(lang) ? lang! : 'ar';"


def patch_store():
    p = ROOT / 'lib/core/store.dart'
    s = p.read_text(encoding='utf-8')
    if STORE_OLD in s:
        s = s.replace(STORE_OLD, STORE_NEW, 1)
        print('store.dart: default language is Arabic')
    if LOAD_OLD in s:
        s = s.replace(LOAD_OLD, LOAD_NEW, 1)
        print('store.dart: saved-language fallback is Arabic')
    p.write_text(s, encoding='utf-8')



HEADER_OLD = """              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Vorinkit',"""
HEADER_NEW = """              Expanded(
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Vorinkit',"""

HEADER_END_OLD = """                  ),
                ],
              ),
              const Spacer(),"""
HEADER_END_NEW = """                  ),
                ],
              ),
              ),
              const Spacer(),"""


def patch_layout():
    """The home header Row has no width constraint, so the longer Egyptian
    subtitle overflowed it by 94px. Expanded lets it wrap instead."""
    p = ROOT / 'lib/ui/home.dart'
    s = p.read_text(encoding='utf-8')
    # The Spacer halves the width the Expanded title column gets, which
    # wrapped "Vorinkit" onto two lines. Expanded already pushes the pill
    # right, so the Spacer goes whether or not the wrap is already in place.
    if '              ),\n              ),\n              const Spacer(),\n' in s:
        s = s.replace('              ),\n              ),\n              const Spacer(),\n',
                      '              ),\n              ),\n', 1)
        p.write_text(s, encoding='utf-8')
        print('home.dart: header Spacer removed')
    if 'Expanded(\n                child: Column(' in s:
        print('home.dart: header already wrapped')
        return
    if HEADER_OLD not in s or HEADER_END_OLD not in s:
        print('  WARN home.dart: header pattern not found')
        return
    s = s.replace(HEADER_OLD, HEADER_NEW, 1)
    s = s.replace(HEADER_END_OLD, HEADER_END_NEW, 1)
    # The Spacer would halve the width the Expanded title column gets, which
    # wrapped "Vorinkit" onto two lines. Expanded already pushes the pill right.
    s = s.replace('              ),\n              ),\n              const Spacer(),\n',
                  '              ),\n              ),\n', 1)
    p.write_text(s, encoding='utf-8')
    print('home.dart: header Column wrapped in Expanded, Spacer removed')


if __name__ == '__main__':
    patch_i18n()
    patch_registry()
    patch_store()
    patch_layout()
