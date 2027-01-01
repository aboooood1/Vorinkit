import 'package:flutter/widgets.dart' show TextDirection;

/// Simple map-based localisation for the main app chrome (tabs, home,
/// settings, onboarding, common buttons) in English, Urdu and Arabic.
///
/// Honest scope: tool names, tool descriptions and in-tool screens stay
/// in English for now — Settings says so plainly. Urdu/Arabic are RTL.
class VkStrings {
  final String lang;
  const VkStrings._(this.lang);

  static VkStrings of(String? lang) =>
      VkStrings._(const {'en', 'ur', 'ar'}.contains(lang) ? lang! : 'en');

  bool get isRtl => lang == 'ur' || lang == 'ar';
  TextDirection get direction => isRtl ? TextDirection.rtl : TextDirection.ltr;

  String _pick(String en, String ur, String ar) => switch (lang) {
    'ur' => ur,
    'ar' => ar,
    _ => en,
  };

  // Tabs / chrome
  String get home => _pick('Home', 'ہوم', 'الرئيسية');
  String get tools => _pick('Tools', 'ٹولز', 'الأدوات');
  String get history => _pick('History', 'ہسٹری', 'السجل');
  String get settings => _pick('Settings', 'سیٹنگز', 'الإعدادات');
  String get search => _pick('Search', 'تلاش', 'بحث');
  String get searchHint => _pick(
    'Search 433 tools · 2 need AI pack',
    '433 ٹولز تلاش کریں · 2 کو AI پیک چاہیے',
    'دوّر في 433 أداة · اتنين محتاجين حزمة AI',
  );
  String get searchToolsHint =>
      _pick('Search tools', 'ٹولز تلاش کریں', 'دوّر على أداة');
  String get private => _pick('Private', 'نجی', 'خاص');
  String get favorites => _pick('FAVORITES', 'پسندیدہ', 'المفضلة');
  String get allTools => _pick('All tools', 'تمام ٹولز', 'كل الأدوات');
  String get all => _pick('All', 'تمام', 'الكل');
  String get clearAll => _pick('Clear all', 'سب صاف کریں', 'امسح الكل');
  String get clear => _pick('Clear', 'صاف کریں', 'امسح');
  String get keep => _pick('Keep', 'رکھیں', 'سيبها');
  String get cancel => _pick('Cancel', 'منسوخ', 'إلغاء');
  String get delete => _pick('Delete', 'حذف کریں', 'امسح');
  String get back => _pick('Back', 'واپس', 'رجوع');
  String get close => _pick('Close', 'بند کریں', 'اقفل');
  String get next => _pick('Next', 'اگلا', 'اللي بعده');
  String get skip => _pick('Skip', 'چھوڑیں', 'عدّي');
  String get getStarted => _pick('Get started', 'شروع کریں', 'يلا نبدأ');
  String get newTask => _pick('New task', 'نیا کام', 'مهمة جديدة');
  String get recent => _pick('RECENT', 'حالیہ', 'الأخيرة');
  String get toolsOffline => _pick(
    '433 tools · 2 need AI pack download',
    '433 ٹولز · 2 کو AI پیک ڈاؤن لوڈ چاہیے',
    '433 أداة، واتنين محتاجين تنزيل حزمة AI',
  );
  String get headlineA => _pick('Every tool.\n', 'ہر ٹول۔\n', 'كل أداة.\n');
  String get headlineB =>
      _pick('On your phone.', 'آپ کے فون پر۔', 'على موبايلك.');
  String homeSubtitle(bool ads) => ads
      ? _pick(
          'Tools work on your phone; ads need internet, and the AI pack downloads from its official model sources only when you tap Download. Speech tools may use your phone maker’s service. Files are never uploaded.',
          'ٹولز آپ کے فون پر چلتے ہیں؛ اشتہارات کے لیے انٹرنیٹ چاہیے، اور AI پیک صرف تب اپنے سرکاری ماڈل ذرائع سے ڈاؤن لوڈ ہوتا ہے جب آپ ڈاؤن لوڈ دبائیں۔ اسپیچ ٹولز فون بنانے والی کمپنی کی سروس استعمال کر سکتے ہیں۔ فائلیں کبھی اپ لوڈ نہیں ہوتیں۔',
          'تعمل الأدوات على هاتفك؛ تحتاج الإعلانات إلى الإنترنت، وتُنزَّل حزمة الذكاء الاصطناعي من مصادر نماذجها الرسمية فقط عندما تضغط تنزيل. قد تستخدم أدوات الكلام خدمة صانع هاتفك. لا تُرفع ملفاتك أبدًا.',
        )
      : _pick(
          'Tools work on your phone; this version has no ads, and internet is used only when you download the AI pack from its official model sources. Speech tools may use your phone maker’s service. Files are never uploaded.',
          'ٹولز آپ کے فون پر چلتے ہیں؛ اس ورژن میں اشتہارات نہیں، اور انٹرنیٹ صرف تب استعمال ہوتا ہے جب آپ AI پیک اس کے سرکاری ماڈل ذرائع سے ڈاؤن لوڈ کریں۔ اسپیچ ٹولز فون بنانے والی کمپنی کی سروس استعمال کر سکتے ہیں۔ فائلیں کبھی اپ لوڈ نہیں ہوتیں۔',
          'تعمل الأدوات على هاتفك؛ هذا الإصدار بلا إعلانات، ويُستخدم الإنترنت فقط عندما تنزّل حزمة الذكاء الاصطناعي من مصادر نماذجها الرسمية. قد تستخدم أدوات الكلام خدمة صانع هاتفك. لا تُرفع ملفاتك أبدًا.',
        );
  String noMatch(String q) => _pick(
    'No tools match "$q"',
    '"$q" سے کوئی ٹول نہیں ملا',
    'لا توجد أدوات تطابق "$q"',
  );
  String results(int n) =>
      _pick('$n result${n == 1 ? '' : 's'}', '$n نتائج', '$n نتيجة');
  String toolsOnPhone(int n) => _pick(
    '$n tools · on your phone',
    '$n ٹولز · آپ کے فون پر',
    '$n أداة · على هاتفك',
  );
  String get clearSearch => _pick('Clear search', 'تلاش صاف کریں', 'امسح البحث');
  String favoriteTool(String name, bool fav) => fav
      ? _pick(
          'Remove $name from favorites',
          '$name پسندیدہ سے ہٹائیں',
          'إزالة $name من المفضلة',
        )
      : _pick(
          'Add $name to favorites',
          '$name پسندیدہ میں شامل کریں',
          'إضافة $name إلى المفضلة',
        );

  // Tool of the day / tip / packs note
  String get toolOfDay => _pick('Tool of the day', 'آج کا ٹول', 'أداة النهاردة');
  String get tipLabel => _pick('Tip', 'مشورہ', 'نصيحة');
  String get packsNote => _pick(
    '2 AI tools need the AI pack download (9.4 MB) — get it here',
    '2 AI ٹولز کے لیے AI پیک ڈاؤن لوڈ (9.4 MB) چاہیے — یہاں سے لیں',
    'اتنين أدوات AI محتاجين تنزيل الحزمة (9.4 MB) — نزّلها من هنا',
  );

  List<String> get tips => switch (lang) {
    'ur' => const [
      'کسی ٹول پر ستارہ لگائیں، وہ ہوم پر پسندیدہ میں آ جائے گا۔',
      'تصویر شیئر کرنے سے پہلے Remove EXIF data سے لوکیشن ہٹا دیں۔',
      'حالیہ نتائج History میں ملتے ہیں، اور وہیں سے دوبارہ چلا سکتے ہیں۔',
      'نیچے والا + بٹن حالیہ ٹولز اور کلپ بورڈ سے متن چسپاں کرتا ہے۔',
      'نتائج والی فائلیں Outputs میں رہتی ہیں؛ وہاں سے شیئر یا حذف کریں۔',
      'سیٹنگز میں زمرے اوپر نیچے کریں یا چھپا دیں — ہوم آپ کے مطابق ہوگا۔',
      'زیادہ تر ٹولز مکمل آف لائن چلتے ہیں؛ فائلیں فون سے باہر نہیں جاتیں۔',
    ],
    'ar' => const [
      'حط نجمة على أي أداة وهتلاقيها في المفضلة على الرئيسية.',
      'قبل ما تشارك صورة، امسح مكانها بأداة إزالة بيانات EXIF.',
      'نتايجك الأخيرة في السجل، وتقدر تشغّل الأداة تاني من هناك.',
      'زر + تحت بيفتح الأدوات اللي استخدمتها ويلزق نص من الحافظة.',
      'ملفات النتايج بتتحفظ في المخرجات؛ شاركها أو امسحها من هناك.',
      'رتّب الأقسام أو خبّيها من الإعدادات عشان الرئيسية تبقى على مزاجك.',
      'معظم الأدوات بتشتغل أوفلاين تمامًا؛ ملفاتك مش بتسيب الموبايل.',
],
    _ => const [
      'Star any tool and it appears under Favorites on Home.',
      'Before sharing a photo, strip its location with Remove EXIF data.',
      'Recent results live in History — tap one to run that tool again.',
      'The + button opens recent tools and pastes text from your clipboard.',
      'Result files live in Outputs; share or delete them from there.',
      'Reorder or hide categories in Settings to make Home yours.',
      'Most tools work fully offline; your files never leave the phone.',
    ],
  };

  // History
  String get historySubtitle => _pick(
    'Kept only on this phone. Delete anything, any time.',
    'صرف اس فون پر محفوظ۔ کچھ بھی، کبھی بھی حذف کریں۔',
    'محفوظ على الموبايل ده بس. امسح أي حاجة وقت ما تحب.',
  );
  String get historyEmpty => _pick(
    'Nothing yet. Finished tools will appear here.',
    'ابھی کچھ نہیں۔ مکمل ٹولز یہاں نظر آئیں گے۔',
    'لسه مفيش حاجة. الأدوات اللي تخلص هتظهر هنا.',
  );
  String get searchHistoryHint =>
      _pick('Search history', 'ہسٹری تلاش کریں', 'دوّر في السجل');
  String get scannedCodes =>
      _pick('Scanned codes', 'اسکین شدہ کوڈز', 'الأكواد اللي اتقرت');
  String get clearScans =>
      _pick('Clear scans', 'اسکین صاف کریں', 'امسح السكانات');
  String get clearHistoryTitle =>
      _pick('Clear all history?', 'ساری ہسٹری صاف کریں؟', 'نمسح كل السجل؟');
  String get clearHistoryBody => _pick(
    'Tool history on this phone will be deleted.',
    'اس فون کی ٹول ہسٹری حذف ہو جائے گی۔',
    'سجل الأدوات اللي على الموبايل ده هيتشال.',
  );
  String get deleteEntry =>
      _pick('Delete entry', 'اندراج حذف کریں', 'امسح العنصر');
  String get copyScan => _pick('Copy scan', 'اسکین کاپی کریں', 'انسخ السكان');
  String get deleteScan => _pick('Delete scan', 'اسکین حذف کریں', 'امسح السكان');
  String get today => _pick('Today', 'آج', 'النهاردة');
  String get noHistoryMatch => _pick(
    'No history matches your search or filter.',
    'آپ کی تلاش یا فلٹر سے کوئی ہسٹری نہیں ملی۔',
    'مفيش سجل مطابق لبحثك أو الفلتر.',
  );

  // Settings
  String get theme => _pick('Theme', 'تھیم', 'المظهر');
  String get themeSubtitle => _pick(
    'System, light or dark ember glass',
    'سسٹم، ہلکی یا گہری ایمبَر گلاس',
    'النظام أو فاتح أو غامق',
  );
  String get themeSystem => _pick('System', 'سسٹم', 'النظام');
  String get themeLight => _pick('Light', 'ہلکی', 'فاتح');
  String get themeDark => _pick('Dark', 'گہری', 'غامق');
  String get language => _pick('Language', 'زبان', 'اللغة');
  String get languageSubtitle => _pick(
    'App screens in English, Urdu or Arabic. Tool names stay in English for now.',
    'ایپ کی اسکرینیں انگریزی، اردو یا عربی میں۔ ٹولز کے نام فی الحال انگریزی میں رہیں گے۔',
    'شاشات التطبيق بالإنجليزي أو الأردي أو العربي. أسماء الأدوات بالعربي وتحتها الإنجليزي.',
  );
  String get haptics => _pick('Haptic ticks', 'ہیپٹک ٹکس', 'اهتزاز اللمس');
  String get hapticsSubtitle => _pick(
    'Small vibration on taps',
    'ٹیپ پر ہلکی وائبریشن',
    'اهتزازة خفيفة مع اللمس',
  );
  String get uiSounds => _pick('UI sounds', 'UI آوازیں', 'أصوات الواجهة');
  String get uiSoundsSubtitle => _pick(
    'Small click when switching tabs or opening tools',
    'ٹیب بدلنے یا ٹول کھولنے پر ہلکی کلک',
    'نقرة خفيفة عند تبديل التبويبات أو فتح الأدوات',
  );
  String get reduceMotion =>
      _pick('Reduce motion', 'حرکت کم کریں', 'قلّل الحركة');
  String get reduceMotionSubtitle =>
      _pick('Calmer animations', 'پُرسکون اینیمیشنز', 'أنيميشن أهدى');
  String get outputs => _pick('Outputs', 'آؤٹ پٹس', 'المخرجات');
  String get outputsSubtitle => _pick(
    'Result files saved on this phone',
    'اس فون پر محفوظ نتائج کی فائلیں',
    'ملفات النتايج المحفوظة على الموبايل',
  );
  String get packs => _pick('Extra packs', 'اضافی پیکس', 'حزم إضافية');
  String get packsSubtitle => _pick(
    'AI pack (9.4 MB) downloads on tap; Media and Archive are built in',
    'AI پیک (9.4 MB) دبانے پر ڈاؤن لوڈ ہوتا ہے؛ میڈیا اور آرکائیو شامل ہیں',
    'حزمة AI (9.4 MB) تتنزّل لما تضغط؛ الوسائط والأرشيف جوه التطبيق',
  );
  String get customizeHome =>
      _pick('Customize Home', 'ہوم اپنی مرضی کا بنائیں', 'ظبّط الرئيسية');
  String get customizeHomeSubtitle => _pick(
    'Reorder or hide categories',
    'زمرے اوپر نیچے کریں یا چھپائیں',
    'رتّب الأقسام أو خبّيها',
  );
  String get privacyPolicy =>
      _pick('Privacy policy', 'پرائیویسی پالیسی', 'سياسة الخصوصية');
  String get privacyPolicySubtitle => _pick(
    'How your files and data are handled',
    'آپ کی فائلیں اور ڈیٹا کیسے سنبھالا جاتا ہے',
    'بيتعامل إزاي مع ملفاتك وبياناتك',
  );
  String get privacyOptions =>
      _pick('Privacy options', 'پرائیویسی آپشنز', 'خيارات الخصوصية');
  String get privacyOptionsSubtitle => _pick(
    'Ad consent choices',
    'اشتہار کی رضامندی کے انتخاب',
    'اختيارات موافقة الإعلانات',
  );
  String get about =>
      _pick('About Vorinkit', 'Vorinkit کے بارے میں', 'عن Vorinkit');
  String get aboutSubtitle => _pick(
    'Version, tools and publisher',
    'ورژن، ٹولز اور ناشر',
    'الإصدار والأدوات والناشر',
  );
  String aboutBody(bool ads) => ads
      ? _pick(
          '433 tools: 431 work fully on your phone now, and 2 AI tools work after the one-time AI pack download (9.4 MB). Your files are never uploaded. Internet is used by ads and by the AI pack download from its official model sources when you tap Download; speech tools may use your phone maker’s speech service.',
          '433 ٹولز: 431 ابھی مکمل طور پر آپ کے فون پر چلتے ہیں، اور 2 AI ٹولز ایک بار AI پیک ڈاؤن لوڈ (9.4 MB) کے بعد چلتے ہیں۔ آپ کی فائلیں کبھی اپ لوڈ نہیں ہوتیں۔ انٹرنیٹ اشتہارات اور، جب آپ ڈاؤن لوڈ دبائیں، سرکاری ماڈل ذرائع سے AI پیک ڈاؤن لوڈ استعمال کرتے ہیں؛ اسپیچ ٹولز فون بنانے والی کمپنی کی سروس استعمال کر سکتے ہیں۔',
          '433 أداة: 431 تعمل بالكامل على هاتفك الآن، وأداتا ذكاء اصطناعي تعملان بعد تنزيل حزمة الذكاء الاصطناعي مرة واحدة (9.4 MB). لا تُرفع ملفاتك أبدًا. تستخدم الإعلانات الإنترنت، وكذلك تنزيل حزمة الذكاء الاصطناعي من مصادر نماذجها الرسمية عندما تضغط تنزيل؛ وقد تستخدم أدوات الكلام خدمة صانع هاتفك.',
        )
      : _pick(
          '433 tools: 431 work fully on your phone now, and 2 AI tools work after the one-time AI pack download (9.4 MB). Your files are never uploaded. This version has no ads; internet is used only when you download the AI pack from its official model sources, and speech tools may use your phone maker’s speech service.',
          '433 ٹولز: 431 ابھی مکمل طور پر آپ کے فون پر چلتے ہیں، اور 2 AI ٹولز ایک بار AI پیک ڈاؤن لوڈ (9.4 MB) کے بعد چلتے ہیں۔ آپ کی فائلیں کبھی اپ لوڈ نہیں ہوتیں۔ اس ورژن میں اشتہارات نہیں؛ انٹرنیٹ صرف تب استعمال ہوتا ہے جب آپ AI پیک اس کے سرکاری ماڈل ذرائع سے ڈاؤن لوڈ کریں، اور اسپیچ ٹولز فون بنانے والی کمپنی کی سروس استعمال کر سکتے ہیں۔',
          '433 أداة: 431 تعمل بالكامل على هاتفك الآن، وأداتا ذكاء اصطناعي تعملان بعد تنزيل حزمة الذكاء الاصطناعي مرة واحدة (9.4 MB). لا تُرفع ملفاتك أبدًا. هذا الإصدار بلا إعلانات؛ يُستخدم الإنترنت فقط عندما تنزّل حزمة الذكاء الاصطناعي من مصادر نماذجها الرسمية، وقد تستخدم أدوات الكلام خدمة صانع هاتفك.',
        );
  String get licences => _pick(
    'Open-source licences',
    'اوپن سورس لائسنسز',
    'تراخيص المصادر المفتوحة',
  );

  // Customize home
  String get customizeNote => _pick(
    'Hidden categories disappear from Home and the Tools filter. Search still finds every tool.',
    'چھپے زمرے ہوم اور ٹولز فلٹر سے غائب ہو جاتے ہیں۔ تلاش پھر بھی ہر ٹول ڈھونڈ لیتی ہے۔',
    'الأقسام المخبّية بتختفي من الرئيسية ومن فلتر الأدوات. البحث لسه بيلاقي كل أداة.',
  );
  String get reset =>
      _pick('Reset to default', 'ڈیفالٹ پر واپس', 'رجّع الافتراضي');
  String moveUp(String c) =>
      _pick('Move $c up', '$c اوپر کریں', 'نقل $c لأعلى');
  String moveDown(String c) =>
      _pick('Move $c down', '$c نیچے کریں', 'نقل $c لأسفل');
  String showCategory(String c) => _pick('Show $c', '$c دکھائیں', 'إظهار $c');
  String hideCategory(String c) => _pick('Hide $c', '$c چھپائیں', 'إخفاء $c');

  // Outputs
  String get outputsEmpty => _pick(
    'No output files yet. Results you create will appear here.',
    'ابھی کوئی آؤٹ پٹ فائل نہیں۔ آپ کے بنائے نتائج یہاں نظر آئیں گے۔',
    'لسه مفيش ملفات. النتايج اللي تعملها هتظهر هنا.',
  );
  String get outputsNote => _pick(
    'Kept only on this phone. Outputs older than 7 days are deleted automatically — save or share anything you want to keep.',
    'صرف اس فون پر محفوظ۔ 7 دن سے پرانی آؤٹ پٹس خود حذف ہو جاتی ہیں — جو رکھنا ہے اسے محفوظ یا شیئر کر لیں۔',
    'محفوظة على الموبايل ده بس. الملفات الأقدم من 7 أيام بتتمسح لوحدها — احفظ أو شارك أي حاجة عايزها.',
  );
  String totalStorage(String size, int n) => _pick(
    '$n file${n == 1 ? '' : 's'} · $size total',
    '$n فائلیں · کل $size',
    '$n ملف · $size إجمالًا',
  );
  String get share => _pick('Share', 'شیئر کریں', 'شارك');
  String get openWith =>
      _pick('Open / share', 'کھولیں / شیئر کریں', 'افتح / شارك');
  String get saveCopy => _pick('Save a copy', 'کاپی محفوظ کریں', 'احفظ نسخة');
  String get refresh => _pick('Refresh', 'تازہ کریں', 'حدّث');
  String get clearAllOutputsTitle => _pick(
    'Delete all outputs?',
    'ساری آؤٹ پٹس حذف کریں؟',
    'نمسح كل المخرجات؟',
  );
  String get clearAllOutputsBody => _pick(
    'Every result file in Outputs will be deleted from this phone. Copies you saved or shared elsewhere are untouched.',
    'آؤٹ پٹس کی ہر نتیجہ فائل اس فون سے حذف ہو جائے گی۔ جو کاپیاں آپ نے کہیں اور محفوظ یا شیئر کیں وہ محفوظ رہیں گی۔',
    'كل ملفات النتايج هتتشال من الموبايل ده. النسخ اللي حفظتها أو شاركتها في مكان تاني مش هتتأثر.',
  );
  String deleteFileTitle(String name) =>
      _pick('Delete $name?', '$name حذف کریں؟', 'حذف $name؟');
  String get deleteFileBody => _pick(
    'This output file will be deleted from this phone.',
    'یہ آؤٹ پٹ فائل اس فون سے حذف ہو جائے گی۔',
    'ملف النتيجة ده هيتشال من الموبايل.',
  );
  String get outputsLoadError => _pick(
    'Could not read the outputs folder.',
    'آؤٹ پٹس فولڈر نہیں پڑھا جا سکا۔',
    'مش قادر أقرا فولدر المخرجات.',
  );

  // Packs
  String get packsTitle => packs;
  String get packsIntro => _pick(
    'The AI pack (9.4 MB, two on-device models) downloads from its official model sources only when you tap Download, and every file is checked against its SHA-256 hash before it installs. Media and Archive tools are already built in — nothing to download for them.',
    'AI پیک (9.4 MB، فون پر چلنے والے دو ماڈلز) صرف تب اپنے سرکاری ماڈل ذرائع سے ڈاؤن لوڈ ہوتا ہے جب آپ ڈاؤن لوڈ دبائیں، اور ہر فائل انسٹال ہونے سے پہلے اس کے SHA-256 ہیش سے جانچی جاتی ہے۔ میڈیا اور آرکائیو ٹولز پہلے سے شامل ہیں — ان کے لیے کچھ ڈاؤن لوڈ نہیں کرنا۔',
    'حزمة AI (9.4 MB، موديلين على الجهاز) بتتنزّل من مصادرها الرسمية بس لما تضغط تنزيل، وكل ملف بيتشاف بصمة SHA-256 قبل ما يتثبّت. أدوات الوسائط والأرشيف جوه التطبيق أصلًا — مفيش حاجة تتنزّل.',
  );
  String get notAvailableYet =>
      _pick('Not available yet', 'ابھی دستیاب نہیں', 'لسه مش متاح');
  String get sizeTbd =>
      _pick('Size TBD', 'سائز: ابھی طے ہونا ہے', 'الحجم: لسه');
  String get notifyMe => _pick('Notify me', 'مجھے بتائیں', 'بلّغني');
  String get notifyMeSubtitle => _pick(
    'Saved on this phone only — no account, nothing is sent.',
    'صرف اس فون پر محفوظ — کوئی اکاؤنٹ نہیں، کچھ بھیجا نہیں جاتا۔',
    'محفوظ على الموبايل ده بس — مفيش حساب، ومفيش حاجة بتتبعت.',
  );
  String packToolsCount(int n) =>
      _pick(n == 1 ? '1 tool' : '$n tools', '$n ٹولز', '$n أداة');
  String get toolsUnlocked =>
      _pick('Tools in this pack', 'اس پیک کے ٹولز', 'أدوات الحزمة دي');

  String get aiPackName => _pick('AI pack', 'AI پیک', 'حزمة AI');
  String get aiPackBlurb => _pick(
    'On-device AI models for background removal and real detail upscaling (9.4 MB download, once). Models run on the phone; photos are never uploaded.',
    'پس منظر ہٹانے اور اصل تفصیل بڑھانے کے لیے فون پر چلنے والے AI ماڈلز (9.4 MB ڈاؤن لوڈ، ایک بار)۔ ماڈلز فون پر چلتے ہیں؛ تصاویر کبھی اپ لوڈ نہیں ہوتیں۔',
    'موديلات AI على الجهاز لشيل الخلفية وتكبير التفاصيل الحقيقية (تنزيل 9.4 MB مرة واحدة). بتشتغل على الموبايل؛ الصور مش بتترفع.',
  );
  String get mediaPackName => _pick('Media pack', 'میڈیا پیک', 'حزمة الوسائط');
  String get mediaPackBlurb => _pick(
    'Video and audio converting/editing is built in, using your phone\'s own codecs plus the LAME MP3 encoder. Nothing to download. A few formats depend on your phone (HEVC/WebM/AVI) and the app says so plainly.',
    'ویڈیو اور آڈیو بدلنا/ایڈٹ کرنا ایپ میں شامل ہے، فون کے اپنے کوڈیکس اور LAME MP3 انکوڈر کے ساتھ۔ کچھ ڈاؤن لوڈ نہیں کرنا۔ چند فارمیٹس فون پر منحصر ہیں (HEVC/WebM/AVI) اور ایپ صاف بتاتی ہے۔',
    'تحويل وتعديل الفيديو والصوت جوه التطبيق، بترميزات موبايلك ومعاه مشفّر LAME MP3. مفيش حاجة تتنزّل. شوية صيغ بتعتمد على موبايلك (HEVC/WebM/AVI) والتطبيق بيقولها بصراحة.',
  );
  String get archivePackName =>
      _pick('Archive pack', 'آرکائیو پیک', 'حزمة الأرشيف');
  String get archivePackBlurb => _pick(
    '7z extraction is built into the app itself, so there is nothing to download for it. ZIP, TAR and GZIP extraction work too.',
    '7z کھولنا ایپ کے اندر شامل ہے، اس لیے اس کے لیے کچھ ڈاؤن لوڈ نہیں کرنا۔ ZIP، TAR اور GZIP کھولنا بھی کام کرتا ہے۔',
    'فكّ 7z جوه التطبيق نفسه، فمفيش حاجة تتنزّل. فكّ ZIP وTAR وGZIP شغال كمان.',
  );
  String get includedInApp =>
      _pick('Included in app', 'ایپ میں شامل', 'جوه التطبيق');
  String get packNotPublished =>
      _pick('Not published yet', 'ابھی شائع نہیں ہوا', 'لسه مش منشورة');
  String get packNotPublishedNote => _pick(
    'This pack is not published yet, so there is nothing to download today. No size is promised until it is published.',
    'یہ پیک ابھی شائع نہیں ہوا، اس لیے آج ڈاؤن لوڈ کرنے کو کچھ نہیں۔ شائع ہونے تک کوئی سائز وعدہ نہیں۔',
    'الحزمة دي لسه مش منشورة، فمفيش حاجة تتنزّل النهاردة. مفيش وعد بحجم لحد ما تتنشر.',
  );
  String get packAvailable => _pick('Available', 'دستیاب', 'متاح');
  String get packInstalled => _pick('Installed', 'انسٹال شدہ', 'متثبّت');
  String get packUpdateAvailable =>
      _pick('Update available', 'اپڈیٹ دستیاب', 'فيه تحديث');
  String get downloadPack => _pick('Download', 'ڈاؤن لوڈ کریں', 'نزّل');
  String get updatePack => _pick('Update', 'اپڈیٹ کریں', 'حدّث');
  String get importPack =>
      _pick('Import pack file', 'پیک فائل درآمد کریں', 'استورد ملف حزمة');
  String get importPackNote => _pick(
    'Already have the pack files? Import a zip containing the two AI model files (u2netp.onnx and realesr-general-x4v3.onnx) from your files instead — each model is hash-checked.',
    'پیک فائلیں پہلے سے موجود ہیں؟ دو AI ماڈل فائلوں (u2netp.onnx اور realesr-general-x4v3.onnx) والی zip اپنی فائلوں سے درآمد کریں — ہر ماڈل ہیش سے جانچا جاتا ہے۔',
    'معاك ملفات الحزمة؟ استورد zip فيه ملفي موديل AI (u2netp.onnx وrealesr-general-x4v3.onnx) من ملفاتك — كل موديل بيتشاف بصمته.',
  );
  String get cancelDownload =>
      _pick('Cancel download', 'ڈاؤن لوڈ منسوخ کریں', 'إلغي التنزيل');
  String downloadingPercent(int percent) => _pick(
    'Downloading… $percent%',
    'ڈاؤن لوڈ ہو رہا ہے… $percent٪',
    'جارٍ التنزيل… $percent٪',
  );
  String get installingPack =>
      _pick('Installing…', 'انسٹال ہو رہا ہے…', 'بيتثبّت…');
  String get checkingPacks => _pick(
    'Checking for packs…',
    'پیکس دیکھے جا رہے ہیں…',
    'بيتأكد من الحزم…',
  );
  String get checkAgain => _pick('Check again', 'دوبارہ دیکھیں', 'جرّب تاني');
  String packVersionLabel(String v) =>
      _pick('Version $v', 'ورژن $v', 'الإصدار $v');
  String packInstalledLabel(String v, String size) => _pick(
    'Installed · version $v · $size on this phone',
    'انسٹال شدہ · ورژن $v · اس فون پر $size',
    'مثبّت · الإصدار $v · $size على هذا الهاتف',
  );
  String packUpdateLabel(String installed, String available) => _pick(
    'Version $available is available (you have $installed).',
    'ورژن $available دستیاب ہے (آپ کے پاس $installed ہے)۔',
    'الإصدار $available متاح (لديك $installed).',
  );
  String packNeedsNewerApp(String v) => _pick(
    'Needs Vorinkit $v or newer — update the app first.',
    'Vorinkit $v یا نیا چاہیے — پہلے ایپ اپڈیٹ کریں۔',
    'يحتاج Vorinkit $v أو أحدث — حدّث التطبيق أولًا.',
  );
  String get packReadyNote => _pick(
    'Installed and ready — its tools run on this phone. Delete it any time to free the space.',
    'انسٹال اور تیار ہے — اس کے ٹولز اس فون پر چلتے ہیں۔ جگہ خالی کرنے کے لیے کسی بھی وقت حذف کریں۔',
    'متثبّتة وجاهزة — أدواتها بتشتغل على الموبايل. امسحها وقت ما تحب تفضي مساحة.',
  );
  String deletePackTitle(String name) =>
      _pick('Delete $name?', '$name حذف کریں؟', 'حذف $name؟');
  String deletePackBodyWithSize(String size) => _pick(
    'The downloaded pack ($size) will be deleted from this phone, freeing that space. You can download it again later.',
    'ڈاؤن لوڈ شدہ پیک ($size) اس فون سے حذف ہو جائے گا اور اتنی جگہ خالی ہو جائے گی۔ آپ اسے بعد میں دوبارہ ڈاؤن لوڈ کر سکتے ہیں۔',
    'ستُحذف الحزمة المنزّلة ($size) من هذا الهاتف، مما يحرر تلك المساحة. يمكنك تنزيلها مجددًا لاحقًا.',
  );
  String downloadPackWithSize(String size) =>
      _pick('Download · $size', 'ڈاؤن لوڈ کریں · $size', 'تنزيل · $size');
  String get deletePackBody => _pick(
    'The downloaded pack data will be deleted from this phone. You can download it again later.',
    'ڈاؤن لوڈ شدہ پیک ڈیٹا اس فون سے حذف ہو جائے گا۔ آپ اسے بعد میں دوبارہ ڈاؤن لوڈ کر سکتے ہیں۔',
    'بيانات الحزمة هتتشال من الموبايل. تقدر تنزّلها تاني بعدين.',
  );
  String packDeleted(String name) =>
      _pick('$name deleted.', '$name حذف ہو گیا۔', 'حُذف $name.');
  String packInstalledDone(String name) => _pick(
    '$name installed. Its tools are ready to use.',
    '$name انسٹال ہو گیا۔ اس کے ٹولز استعمال کے لیے تیار ہیں۔',
    'ثُبّتت $name. أدواتها جاهزة للاستخدام.',
  );
  String get unverifiedPackTitle => _pick(
    'Unverified pack file',
    'غیر تصدیق شدہ پیک فائل',
    'ملف حزمة مش موثّق',
  );
  String unverifiedPackBody(String name, String version) => _pick(
    'Vorinkit has no known SHA-256 for $name $version, so this file\'s source cannot be verified. Only import packs you got from official sources.',
    'Vorinkit کے پاس $name $version کا معلوم SHA-256 نہیں، اس لیے اس فائل کا ماخذ تصدیق نہیں ہو سکتا۔ صرف وہ پیکس درآمد کریں جو آپ نے سرکاری ذرائع سے لیے ہوں۔',
    'لا توجد لدى Vorinkit بصمة SHA-256 معروفة لـ $name $version، فلا يمكن التحقق من مصدر هذا الملف. استورد فقط الحزم التي حصلت عليها من مصادر رسمية.',
  );
  String get importAnyway =>
      _pick('Import anyway', 'پھر بھی درآمد کریں', 'استورد برضه');
  String get packErrorNotPublished => _pick(
    'That pack is not published yet, so there is nothing to download today.',
    'وہ پیک ابھی شائع نہیں ہوا، اس لیے آج ڈاؤن لوڈ کرنے کو کچھ نہیں۔',
    'الحزمة دي لسه مش منشورة، فمفيش حاجة تتنزّل النهاردة.',
  );
  String get packErrorNetwork => _pick(
    'Could not reach the download server. Check your internet connection and try again.',
    'ڈاؤن لوڈ سرور تک رسائی نہیں ہوئی۔ اپنا انٹرنیٹ دیکھیں اور دوبارہ کوشش کریں۔',
    'مش قادر أوصل لسيرفر التنزيل. اتأكد من النت وجرّب تاني.',
  );
  String packErrorHttp(int code) => _pick(
    'The download server returned HTTP $code. Try again later.',
    'ڈاؤن لوڈ سرور نے HTTP $code دیا۔ بعد میں دوبارہ کوشش کریں۔',
    'أعاد خادم التنزيل الخطأ HTTP $code. حاول لاحقًا.',
  );
  String get packErrorInvalidManifest => _pick(
    'The pack list could not be read, so nothing was downloaded.',
    'پیک فہرست پڑھی نہیں جا سکی، اس لیے کچھ ڈاؤن لوڈ نہیں ہوا۔',
    'مش قادر أقرا قائمة الحزم، فمفيش حاجة اتنزّلت.',
  );
  String get packErrorHashMismatch => _pick(
    'The file failed its SHA-256 check, so it was not installed. It may be damaged or changed.',
    'فائل SHA-256 جانچ میں ناکام رہی، اس لیے انسٹال نہیں ہوئی۔ یہ خراب یا بدلی ہوئی ہو سکتی ہے۔',
    'الملف فشل في فحص SHA-256، فمش متثبّت. ممكن يكون تالف أو اتغيّر.',
  );
  String get packErrorInvalidPack => _pick(
    'That file is not a valid Vorinkit pack, so it was not installed.',
    'وہ فائل درست Vorinkit پیک نہیں، اس لیے انسٹال نہیں ہوئی۔',
    'الملف ده مش حزمة Vorinkit صالحة، فمش متثبّت.',
  );
  String get packErrorZipSlip => _pick(
    'That pack contains unsafe file paths, so it was not installed.',
    'اس پیک میں غیر محفوظ فائل راستے ہیں، اس لیے انسٹال نہیں ہوا۔',
    'الحزمة فيها مسارات ملفات مش آمنة، فمش متثبّتة.',
  );
  String get packErrorCancelled => _pick(
    'Download cancelled. Nothing was installed.',
    'ڈاؤن لوڈ منسوخ ہو گیا۔ کچھ انسٹال نہیں ہوا۔',
    'التنزيل اتلغى. مفيش حاجة اتثبّتت.',
  );
  String get packErrorIo => _pick(
    'Something went wrong saving the pack on this phone. Check free storage and try again.',
    'اس فون پر پیک محفوظ کرنے میں مسئلہ ہوا۔ خالی جگہ دیکھیں اور دوبارہ کوشش کریں۔',
    'حصلت مشكلة وإحنا بنحفظ الحزمة على الموبايل. اتأكد من المساحة الفاضية وجرّب تاني.',
  );

  // Share chooser
  String get shareTitle =>
      _pick('Open with a tool', 'کسی ٹول سے کھولیں', 'افتح بأداة');
  String get shareSubtitle => _pick(
    'Pick what to do with what you shared. It stays on your phone.',
    'منتخب کریں شیئر کی گئی چیز کے ساتھ کیا کرنا ہے۔ یہ آپ کے فون پر ہی رہتی ہے۔',
    'اختار تعمل إيه باللي شاركته. بيفضل على موبايلك.',
  );
  String fileReady(String name) => _pick(
    'File ready: $name — pick it in the tool',
    'فائل تیار ہے: $name — ٹول میں اسے منتخب کریں',
    'الملف جاهز: $name — اختره في الأداة',
  );

  // Onboarding / splash
  String get splashTagline => _pick(
    '433 tools. On your phone.',
    '433 ٹولز۔ آپ کے فون پر۔',
    '433 أداة. على موبايلك.',
  );

  /// (title, body) per onboarding page.
  List<(String, String)> onboardingPages(bool ads) => [
    (
      _pick('433 tools, one app', '433 ٹولز، ایک ایپ', '433 أداة، تطبيق واحد'),
      _pick(
        'PDF, image, audio, QR, OCR, security, converters and more — everything runs on your phone, nothing is uploaded. 2 AI tools need the one-time AI pack download (9.4 MB) first.',
        'PDF، تصویر، آڈیو، QR، OCR، سیکیورٹی، کنورٹرز اور بہت کچھ — سب آپ کے فون پر چلتا ہے، کچھ اپ لوڈ نہیں ہوتا۔ 2 AI ٹولز کے لیے پہلے ایک بار AI پیک ڈاؤن لوڈ (9.4 MB) چاہیے۔',
        'PDF وصور وصوت وQR وOCR وأمان ومحوّلات والمزيد — كل شيء يعمل على هاتفك، ولا يُرفع شيء. أداتا ذكاء اصطناعي تحتاجان أولًا تنزيل حزمة الذكاء الاصطناعي مرة واحدة (9.4 MB).',
      ),
    ),
    (
      _pick('Private by design', 'ڈیزائن سے نجی', 'خاص بالتصميم'),
      ads
          ? _pick(
              'Your files never leave the phone. Internet is used by small banner ads and by the AI pack download from its official model sources when you tap Download — and the speech tools use your phone maker\'s speech service.',
              'آپ کی فائلیں فون سے باہر نہیں جاتیں۔ انٹرنیٹ چھوٹے بینر اشتہارات اور، جب آپ ڈاؤن لوڈ دبائیں، سرکاری ماڈل ذرائع سے AI پیک ڈاؤن لوڈ استعمال کرتے ہیں — اور اسپیچ ٹولز فون بنانے والی کمپنی کی سروس استعمال کرتے ہیں۔',
              'ملفاتك لا تغادر الهاتف أبدًا. تستخدم إعلانات البانر الصغيرة الإنترنت، وكذلك تنزيل حزمة الذكاء الاصطناعي من مصادر نماذجها الرسمية عندما تضغط تنزيل — وتستخدم أدوات الكلام خدمة صانع هاتفك.',
            )
          : _pick(
              'This version has no ads. Internet is used only when you download the AI pack from its official model sources, and the speech tools can use your phone maker\'s speech service.',
              'اس ورژن میں اشتہارات نہیں۔ انٹرنیٹ صرف تب استعمال ہوتا ہے جب آپ AI پیک اس کے سرکاری ماڈل ذرائع سے ڈاؤن لوڈ کریں، اور اسپیچ ٹولز فون بنانے والی کمپنی کی سروس استعمال کر سکتے ہیں۔',
              'هذا الإصدار بلا إعلانات. يُستخدم الإنترنت فقط عندما تنزّل حزمة الذكاء الاصطناعي من مصادر نماذجها الرسمية، وقد تستخدم أدوات الكلام خدمة صانع هاتفك.',
            ),
    ),
    (
      _pick(
        'Made for daily use',
        'روزانہ استعمال کے لیے',
        'مصمم للاستخدام اليومي',
      ),
      _pick(
        'Star your favorites, pick up from recents and history, and share or save every result. 433 tools in all: 2 AI tools need the AI pack download (9.4 MB, once); the rest work right away.',
        'پسندیدہ پر ستارہ لگائیں، حالیہ اور ہسٹری سے جاری رکھیں، اور ہر نتیجہ شیئر یا محفوظ کریں۔ کل 433 ٹولز: 2 AI ٹولز کے لیے AI پیک ڈاؤن لوڈ (9.4 MB، ایک بار) چاہیے؛ باقی فوراً چلتے ہیں۔',
        'ضع نجمة على المفضلة، وتابع من الأخيرة والسجل، وشارك أو احفظ كل نتيجة. 433 أداة في المجموع: أداتا ذكاء اصطناعي تحتاجان تنزيل حزمة الذكاء الاصطناعي (9.4 MB مرة واحدة)؛ والباقي يعمل فورًا.',
      ),
    ),
  ];
}
